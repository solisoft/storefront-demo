# Live views.
# - "stock": the product page's buy controls, one shared view per product (a
#   room). The mount URL names the product; stock changes arrive through
#   live_update from the Shopify webhook; "Add to cart" goes over the socket.
# - "cart": the header's cart button and drawer, one per session.
# - "search": the header's search box, which suggests products as one types,
#   one per session. Enter still submits to the full /search page.
# - "filters": a collection page's filters and products, one per session.
#   The mount URL names the collection and the choice; each change reloads
#   the products and writes the choice into the address bar.

# The stock view of the product the page shows
def stock(event_data)
  # A live template raises on a key the state lacks: start with every key
  state = {
    "handle": nil,
    "variants": [],
    "live_levels": {},
    "stock_note": nil,
    "market": nil,
    "locale": nil
  }.merge(event_data["state"] ?? {})
  # The room speaks its market's language, whoever sent the event
  I18n.set_locale(state["locale"].present? ? state["locale"] : Market.locale)
  params = event_data["params"]

  event = event_data["event"]
  return _stock_mount(state, params) if event == "connect"

  # The room's state is everyone's: adding changes only this shopper's cart
  _add_to_cart(params) if event == "add"
  state
end

# The session's language, for this event and the view it renders: the
# socket's own locale may not be the one the shopper picked
def _speak(state)
  state["locale"] = Market.locale
  I18n.set_locale(state["locale"])
  state
end

# The cart button and drawer of this session
def cart(event_data)
  state = {
    "open": false,
    "count": 0,
    "subtotal": nil,
    "lines": [],
    "error": nil
  }.merge(event_data["state"] ?? {})
  _speak(state)
  params = event_data["params"]

  event = event_data["event"]
  if event == "connect"
    state.merge(_drawer_of(fn() { CartStore.current }))
  elsif event == "toggle"
    state.merge({"open": !state["open"], "error": nil})
  elsif event == "close" || (event == "key" && params["key"] == "Escape")
    state.merge({"open": false})
  elsif event == "quantity"
    state.merge(_change_quantity(params))
  else
    state
  end
end

# A line's new quantity (0 removes it), from the drawer's buttons
def _change_quantity(params)
  quantity = CartStore.quantity(params["quantity"], 0)
  _drawer_of(fn() { CartStore.set_quantity(params["line"].to_s, quantity) })
end

# The product the mount URL names, when the mount joined that product's room.
# The room is shared by every visitor of the product in one market: only the
# room of the handle and the market asked for may be mounted with it, and only
# by a shopper of that market's country, or one visitor re-points it for all.
# The language is the page's, not the socket's: a page in French by the
# browser's Accept-Language may have a socket whose session says English.
def _stock_mount(state, params)
  handle = params["handle"].to_s
  market = params["market"].to_s
  parts = market.split("-")
  return state if handle.blank? || parts.length != 2

  locale = parts[1]
  return state if parts[0] != Market.country || !Market.LOCALES.has_key(locale)
  return state if params["room"] != Stock.room(handle, market)
  return state if state["handle"] == handle

  # The product's texts in the room's language (Market.language follows it)
  I18n.set_locale(locale)
  product = Shopify.product(handle)
  return state if product.nil?

  {
    "handle": handle,
    "variants": Stock.variants(product),
    "live_levels": Stock.live_levels,
    "stock_note": nil,
    "market": market,
    "locale": locale
  }
end

# Adds to the sender's cart, then opens their drawer (in every tab of theirs)
def _add_to_cart(params)
  variant_id = params["variant_id"].to_s
  drawer = if variant_id.blank?
    {"error": I18n.translate("product.pick_option")}
  else
    _drawer_of(fn() { CartStore.add(variant_id, CartStore.quantity(params["quantity"], 1)) })
  end
  live_update("cart", drawer.merge({"open": true}), {"session": Session.id})
end

# The drawer's keys for the cart the lambda loads; a Shopify failure is a message
def _drawer_of(load)
  try
    CartStore.drawer(load()).merge({"error": nil})
  catch ShopifyError e
    {"error": I18n.translate("cart.shopify_down")}
  end
end

# The header's search box and its suggestions
def search(event_data)
  state = {
    "q": "",
    "open": false,
    "results": [],
    "error": nil
  }.merge(event_data["state"] ?? {})
  _speak(state)
  params = event_data["params"]

  event = event_data["event"]
  if event == "connect"
    # The mount URL carries the page's term (/search?q=…) so the box keeps it
    state.merge({"q": params["q"].to_s, "open": false})
  elsif event == "type"
    _suggest(params["value"].to_s)
  elsif event == "close" || (event == "key" && params["key"] == "Escape")
    state.merge({"open": false})
  else
    state
  end
end

# The suggestions for what the box holds; closed under SearchResults.MIN_LENGTH
def _suggest(term)
  found = SearchResults.suggest(term)
  _speak({
    "q": term,
    "open": term.trim.length >= SearchResults.MIN_LENGTH,
    "results": found["results"],
    "error": found["error"]
  })
end

# A collection page's filters and products
def filters(event_data)
  state = {
    "handle": nil,
    "choice": CollectionFilters.blank,
    "facets": [],
    "products": [],
    "count": 0,
    "price_floor": 0,
    "price_ceiling": 0,
    "error": nil,
    "panel": false
  }.merge(event_data["state"] ?? {})
  _speak(state)
  params = event_data["params"]
  event = event_data["event"]
  return _filters_mount(state, params) if event == "connect"
  return state if state["handle"].nil?
  return state.merge({"panel": !state["panel"]}) if event == "panel"
  # Back / forward: the address bar already says what to show
  return _filtered(state, CollectionFilters.choice(params["query"] ?? {})) if event == "patch"

  choice = _next_choice(state["choice"], event, params)
  return state if choice == state["choice"]

  {"state": _filtered(state, choice), "patch": {
    "url": _collection_url(state["handle"], choice),
    "replace": true
  }}
end

def _filters_mount(state, params)
  handle = params["handle"].to_s
  return state if handle.blank?

  _filtered(state.merge({"handle": handle}), CollectionFilters.choice(params))
end

# The choice after one control changed
def _next_choice(choice, event, params)
  value = params["value"].to_s
  return CollectionFilters.toggle(choice, params["option"].to_s, value) if event == "toggle"
  return choice.merge({"stock": !choice["stock"]}) if event == "stock"
  return CollectionFilters.clear(choice) if event == "clear"
  return choice.merge({"sort": value}) if event == "sort" && CollectionFilters.SORTS.has_key(value)
  return choice unless event == "price" && ["min", "max"].includes?(params["name"])

  choice.merge({params["name"]: CollectionFilters.amount(value)})
end

# The state for a choice: the collection's products reloaded
def _filtered(state, choice)
  loaded = try
    CollectionFilters.load(state["handle"], choice)
  catch ShopifyError e
    {"error": I18n.translate("cart.shopify_down")}
  end
  loaded = {"error": I18n.translate("filters.gone")} if loaded.nil?
  state.merge(loaded).merge({"choice": choice})
end

def _collection_url(handle, choice)
  query = CollectionFilters.query_of(choice)
  "/collections/#{handle}" + (query.blank? ? "" : "?" + query)
end
