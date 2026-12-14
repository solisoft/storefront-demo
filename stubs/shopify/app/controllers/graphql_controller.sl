# Answers each GraphQL operation with fixtures/<Operation>.json. A handle or
# a search term starting with "missing" answers null, or no products, so specs
# reach the "not found" paths; a search for "many" answers eight products, any
# other search the fixture's products whose title holds the term, as a shop does.
# CollectionProducts answers its products reversed for `reverse: true` (the
# sort reached the shop), and the collection "stub-faceted" answers the shop's
# own facets, as a shop with Search & Discovery filters does.
#
# Markets: an operation sent `@inContext(country: FR)` (or US) answers its
# prices in that country's currency (EUR, USD) instead of CAD, as a shop that
# sells there does; the Localization fixture lists CA, FR and US. Relocate
# (cartBuyerIdentityUpdate) answers the Cart fixture in the new country's
# currency. Identify (cartBuyerIdentityUpdate with a customerAccessToken)
# answers the Cart fixture for a token the stub's Customer Account API issued
# (app/controllers/account_controller.sl), a userError for any other.
#
# Outage: an operation naming an id that ends in "/down" (a cart, a line, a
# variant) answers HTTP 503, as Shopify does when it is unavailable, so specs
# reach the "try again" paths.
#
# Colourways: the Home fixture sells the Stub Cotton Hoodie in three colours;
# the US market sells it in Jam only, so its home page has no colour family.

class GraphqlController < Controller
  # POST /graphql
  def answer
    body = req["json"] ?? {}
    heads = body["query"].to_s.match("(?:query|mutation)\\s+\\w+")
    return render_json({"errors": [{"message": "no operation name"}]}) if heads.blank?

    name = heads.first.split(" ").last
    variables = body["variables"] ?? {}
    return render_json({"errors": [{"message": "unavailable"}]}, 503) if @_outage?(variables)

    asked = (variables["handle"] ?? variables["term"]).to_s
    return render_json(@_nothing_for(name)) if asked.starts_with?("missing")
    return render_json(@_many_products) if name == "Search" && asked == "many"

    currency = @_currency_of(body["query"].to_s)
    if name == "CollectionProducts"
      return render_json(json_parse(@_priced(json_stringify(@_collection_products(variables)), currency)))
    end

    return render_json(@_identified(variables)) if name == "Identify"
    return render_json(json_parse(@_priced(json_stringify(@_found(asked)), currency))) if name == "Search"

    text = name == "Relocate" ? @_relocated : slurp("fixtures/#{name}.json")
    text = @_jam_only(text) if name == "Home" && currency == "USD"
    text = @_priced(text, currency)
    # Variant ids of their own for any product but stub-slides: stock a spec
    # records for one product never reaches another's page
    if name == "Product" && asked.present? && asked != "stub-slides"
      text = text.replace("gid://shopify/ProductVariant/", "gid://shopify/ProductVariant/#{asked}-")
    end
    render_json(json_parse(text))
  end

  # GET /health
  def health
    render_json({"status": "ok"})
  end

  private

  def _outage?(variables)
    json_stringify(variables).contains("/down\"")
  end

  # The currency the operation's @inContext country prices in; CAD by default
  def _currency_of(query)
    found = query.match("@inContext\\(country: ([A-Z]{2})")
    country = found.blank? ? "CA" : found.last
    {"FR": "EUR", "US": "USD"}[country] ?? "CAD"
  end

  def _priced(text, currency)
    currency == "CAD" ? text : text.replace("\"CAD\"", "\"#{currency}\"")
  end

  # cartBuyerIdentityUpdate: the stub cart, its prices in the new country's
  def _relocated
    cart = json_parse(slurp("fixtures/Cart.json"))["data"]["cart"]
    json_stringify({"data": {"cartBuyerIdentityUpdate": {
      "cart": cart,
      "userErrors": []
    }}})
  end

  # cartBuyerIdentityUpdate with a customer: the stub cart, its buyer the
  # customer, when the token is one the stub's Customer Account API issued
  def _identified(variables)
    token = variables.dig("buyer", "customerAccessToken").to_s
    unless token.starts_with?("stub-at.")
      return {"data": {"cartBuyerIdentityUpdate": {
        "cart": nil,
        "userErrors": [{"message": "Customer access token is invalid"}]
      }}}
    end

    cart = json_parse(slurp("fixtures/Cart.json"))["data"]["cart"]
    {"data": {"cartBuyerIdentityUpdate": {
      "cart": cart,
      "userErrors": []
    }}}
  end

  # The Home fixture without the hoodie's colours other than Jam
  def _jam_only(text)
    answer = json_parse(text)
    products = answer["data"]["products"]
    products["nodes"] = products["nodes"].filter do |node|
      !node["handle"].starts_with?("stub-cotton-hoodie-in-") || node["handle"].ends_with?("-jam")
    end
    json_stringify(answer)
  end

  def _many_products
    card = json_parse(slurp("fixtures/Search.json"))["data"]["search"]["nodes"][0]
    nodes = (1 .. 8).map do |i|
      card.merge({"handle": "stub-#{i}", "title": "Stub #{i}"})
    end
    {"data": {"search": {"nodes": nodes}}}
  end

  # The fixture's products whose title holds the term, case ignored
  def _found(term)
    nodes = json_parse(slurp("fixtures/Search.json"))["data"]["search"]["nodes"]
    {"data": {"search": {"nodes": nodes.filter { |node| node["title"].downcase.contains(term.downcase) }}}}
  end

  def _collection_products(variables)
    answer = json_parse(slurp("fixtures/CollectionProducts.json"))
    products = answer["data"]["collection"]["products"]
    products["nodes"] = products["nodes"].reverse if variables["reverse"] == true
    if variables["handle"] == "stub-faceted"
      products["filters"] = [{
        "id": "filter.v.option.size",
        "label": "Size",
        "type": "LIST",
        "values": [
          {
            "id": "s",
            "label": "Small",
            "count": 7,
            "input": "{\"variantOption\":{\"name\":\"Size\",\"value\":\"Small\"}}"
          },
          {
            "id": "x",
            "label": "X-Small",
            "count": 2,
            "input": "{\"variantOption\":{\"name\":\"Size\",\"value\":\"X-Small\"}}"
          },
          {
            "id": "a",
            "label": "In stock",
            "count": 9,
            "input": "{\"available\":true}"
          }
        ]
      }]
    end
    answer
  end

  def _nothing_for(name)
    return {"data": {"search": {"nodes": []}}} if name == "Search"

    {"data": {"product": nil, "collection": nil}}
  end
end
