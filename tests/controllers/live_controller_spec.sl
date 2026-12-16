# The live "stock" view's handler, called directly. Shopify is the stub (bin/test).

def connect_with(params)
  stock({
    "event": "connect",
    "params": params,
    "state": {}
  })
end

describe("live stock view") do
  test("connect without a product gives every key the template reads") do
    assert_eq(
      connect_with({}),
      {
        "handle": nil,
        "variants": [],
        "live_levels": {},
        "stock_note": nil,
        "market": nil,
        "locale": nil
      }
    )
  end

  test("connect in the product's room loads its variants") do
    state = connect_with({
      "handle": "stub-slides",
      "market": "CA-en",
      "room": "product-stub-slides-CA-en"
    })
    assert_eq(state["handle"], "stub-slides")
    assert_eq(state["market"], "CA-en")
    assert_eq(state["locale"], "en")
    assert_eq(state["variants"].map(&{ |variant|
      variant["title"]
    }), ["Small", "Medium"])
    assert_eq(state["variants"][1]["available"], true)
  end

  test("a handle that is not the room's mounts nothing") do
    assert_null(connect_with({
      "handle": "stub-slides",
      "market": "CA-en",
      "room": "product-stub-hoodie-CA-en"
    })["handle"])
    assert_null(connect_with({"handle": "stub-slides"})["handle"])
  end

  test("a market that is not the shopper's mounts nothing: its room is other shoppers'") do
    assert_null(connect_with({
      "handle": "stub-slides",
      "market": "FR-fr",
      "room": "product-stub-slides-FR-fr"
    })["handle"])
  end

  # The page took French from Accept-Language; the socket's session has no
  # language and resolves English. The room is still the page's.
  test("a page in the browser's language mounts its room, whatever the socket's language") do
    state = connect_with({
      "handle": "stub-slides",
      "market": "CA-fr",
      "room": "product-stub-slides-CA-fr"
    })
    assert_eq(state["handle"], "stub-slides")
    assert_eq(state["market"], "CA-fr")
    assert_eq(state["locale"], "fr")
  end

  test("a market in a language the app does not ship mounts nothing") do
    assert_null(connect_with({
      "handle": "stub-slides",
      "market": "CA-de",
      "room": "product-stub-slides-CA-de"
    })["handle"])
    assert_null(connect_with({
      "handle": "stub-slides",
      "market": "CA",
      "room": "product-stub-slides-CA"
    })["handle"])
  end

  test("an unknown product mounts nothing") do
    assert_null(connect_with({
      "handle": "missing-thing",
      "market": "CA-en",
      "room": "product-missing-thing-CA-en"
    })["handle"])
  end

  test("other events leave the state alone") do
    before = {
      "handle": "x",
      "variants": [],
      "live_levels": {},
      "stock_note": nil,
      "market": "CA-en",
      "locale": "en"
    }
    assert_eq(stock({
      "event": "tick",
      "params": {},
      "state": before
    }), before)
  end
end

def cart_event(event, params = {}, state = {})
  cart({
    "event": event,
    "params": params,
    "state": state
  })
end

describe("live stock view: add to cart") do
  test("adding leaves the room's state as it was") do
    room = {
      "handle": "stub-slides",
      "variants": [],
      "live_levels": {},
      "stock_note": nil,
      "market": "CA-en",
      "locale": "en"
    }
    after = stock({
      "event": "add",
      "params": {"variant_id": "gid://shopify/ProductVariant/2", "quantity": "1"},
      "state": room
    })
    assert_eq(after, room)
    # the shopper's cart, in their session (the stub's new cart: fixtures/Create.json)
    assert(Session.get("cart_id").to_s.starts_with?("gid://shopify/Cart/"))
    assert_eq(Session.get("cart_count"), 2)
  end

  test("adding without a variant leaves the room's state as it was") do
    room = {
      "handle": "stub-slides",
      "variants": [],
      "live_levels": {},
      "stock_note": nil,
      "market": "CA-en",
      "locale": "en"
    }
    assert_eq(stock({
      "event": "add",
      "params": {},
      "state": room
    }), room)
  end
end

describe("live cart drawer") do
  before_each() do
    Session.delete("cart_id")
    Session.delete("cart_count")
  end

  test("connect without a cart gives every key the template reads") do
    assert_eq(
      cart_event("connect"),
      {
        "open": false,
        "count": 0,
        "subtotal": nil,
        "lines": [],
        "error": nil,
        "locale": "en"
      }
    )
  end

  test("toggle opens and closes, and clears an error") do
    opened = cart_event("toggle", {}, {"error": "Shopify did not answer"})
    assert_eq(opened["open"], true)
    assert_null(opened["error"])
    assert_eq(cart_event("toggle", {}, {"open": true})["open"], false)
  end

  test("close closes") do
    assert_eq(cart_event("close", {}, {"open": true})["open"], false)
  end

  test("Escape closes; another key leaves the drawer open") do
    assert_eq(cart_event("key", {"key": "Escape"}, {"open": true})["open"], false)
    assert_eq(cart_event("key", {"key": "a"}, {"open": true})["open"], true)
  end

  test("a quantity change without a cart leaves an empty drawer") do
    state = cart_event("quantity", {
      "line": "gid://shopify/CartLine/1",
      "quantity": "2"
    }, {"open": true})
    assert_eq(state["count"], 0)
    assert_eq(state["lines"], [])
    assert_eq(state["open"], true)
  end
end

describe("live search box") do
  test("connect gives every key the template reads, with the page's term") do
    state = search({
      "event": "connect",
      "params": {"q": "slides"},
      "state": {}
    })
    assert_eq(
      state,
      {
        "q": "slides",
        "open": false,
        "results": [],
        "error": nil,
        "locale": "en"
      }
    )
  end

  test("connect without a term starts empty") do
    assert_eq(search({
      "event": "connect",
      "params": {},
      "state": {}
    })["q"], "")
  end

  test("under two characters nothing is searched and the list stays closed") do
    ["", "s", " s "].each do |typed|
      state = search({
        "event": "type",
        "params": {"value": typed},
        "state": {}
      })
      assert_eq([state["open"], state["results"]], [false, []])
    end
  end

  test("typing a term lists products as small hashes") do
    state = search({
      "event": "type",
      "params": {"value": "slides"},
      "state": {}
    })
    assert_eq(state["open"], true)
    assert_eq(state["q"], "slides")
    assert_eq(state["results"], [{
      "handle": "stub-slides",
      "title": "Stub Slides",
      "image": "https://cdn.shopify.com/stub/stub-slides.jpg",
      "alt": "Stub Slides",
      "price": {"amount": "35.0", "currencyCode": "CAD"}
    }])
  end

  test("a term with no product opens the empty state") do
    state = search({
      "event": "type",
      "params": {"value": "missing-thing"},
      "state": {}
    })
    assert_eq([state["open"], state["results"], state["error"]], [
      true,
      [],
      nil
    ])
  end

  test("Escape and a click away close the list, other keys do not") do
    opened = search({
      "event": "type",
      "params": {"value": "slides"},
      "state": {}
    })
    assert_eq(search({
      "event": "key",
      "params": {"key": "Escape"},
      "state": opened
    })["open"], false)
    assert_eq(search({
      "event": "close",
      "params": {},
      "state": opened
    })["open"], false)
    assert_eq(search({
      "event": "key",
      "params": {"key": "a"},
      "state": opened
    })["open"], true)
  end
end

def filters_event(event, params = {}, state = {})
  filters({
    "event": event,
    "params": params,
    "state": state
  })
end

def mounted_filters(params = {})
  filters_event("connect", {"handle": "stub-men"}.merge(params))
end

describe("live filters view") do
  test("connect without a collection keeps every key the template reads, and no handle") do
    state = filters_event("connect")
    assert_null(state["handle"])
    assert_eq(state.keys.sort, [
      "choice",
      "count",
      "error",
      "facets",
      "handle",
      "locale",
      "panel",
      "price_ceiling",
      "price_floor",
      "products"
    ])
    assert_eq(filters_event("toggle", {
      "option": "Size",
      "value": "Small"
    }, state), state)
  end

  test("connect reads the choice from the mount URL's query") do
    state = mounted_filters({"opt": "Color:Green", "sort": "price-desc"})
    assert_eq(state["count"], 2)
    assert_eq(state["choice"]["sort"], "price-desc")
  end

  test("a toggled facet reloads the products and writes the address bar") do
    reply = filters_event("toggle", {
      "option": "Color",
      "value": "Red"
    }, mounted_filters())
    assert_eq(reply["state"]["count"], 2)
    assert_eq(
      reply["patch"],
      {"url": "/collections/stub-men?opt=Color%3ARed", "replace": true}
    )
  end

  test("price, stock and sort change the choice") do
    state = filters_event("price", {
      "name": "max",
      "value": "40"
    }, mounted_filters())["state"]
    assert_eq(state["choice"]["max"], "40")
    state = filters_event("stock", {}, state)["state"]
    assert_eq(state["count"], 2)
    state = filters_event("sort", {"value": "newest"}, state)["state"]
    assert_eq(state["choice"]["sort"], "newest")
  end

  test("a price that is not one, or an unknown sort, changes nothing") do
    mounted = mounted_filters()
    assert_eq(filters_event("price", {
      "name": "max",
      "value": "abc"
    }, mounted), mounted)
    assert_eq(filters_event("sort", {"value": "random"}, mounted), mounted)
    assert_eq(filters_event("price", {
      "name": "other",
      "value": "3"
    }, mounted), mounted)
  end

  test("clear drops every filter and keeps the sort") do
    mounted = mounted_filters({"opt": "Size:Small", "sort": "newest"})
    reply = filters_event("clear", {}, mounted)
    assert_eq(reply["state"]["count"], 4)
    assert_eq(reply["patch"]["url"], "/collections/stub-men?sort=newest")
  end

  test("back and forward show what the address bar says, without patching it") do
    state = filters_event("patch", {"query": {"opt": "Size:Large"}}, mounted_filters())
    assert_eq(state["count"], 2)
    assert_null(state["patch"])
  end

  test("the Filters summary opens and closes the panel") do
    assert(filters_event("panel", {}, mounted_filters())["panel"])
  end
end

describe("live views in the shopper's language") do
  after_each() do
    Session.set("locale", nil)
    I18n.set_locale("en")
  end

  test("each view speaks the session's language, whatever the socket's locale") do
    Session.set("locale", "fr")
    I18n.set_locale("en")
    assert_eq(cart_event("connect")["locale"], "fr")
    assert_eq(search({
      "event": "type",
      "params": {"value": "s"},
      "state": {}
    })["locale"], "fr")
    assert_eq(filters_event("connect")["locale"], "fr")
  end
end
