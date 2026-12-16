# Market: the shopper's country and language, and the @inContext directive
# every Storefront query carries. The stub (bin/test) sells to CA (CAD, English
# and French), FR (EUR, French) and US (USD, English; it answers no name).

def reset_market
  Session.set("country", nil)
  Session.set("locale", nil)
  I18n.set_locale("en")
end

describe("Market") do
  before_each() do
    reset_market()
  end

  # The session is shared with the spec files after this one
  after_each() do
    reset_market()
  end

  test("a market key reads as its country and its language") do
    assert_eq(
      Market.parse_key("CA-fr"),
      {"country": "CA", "locale": "fr"}
    )
    assert_eq(
      Market.parse_key("US-en"),
      {"country": "US", "locale": "en"}
    )
  end

  test("a key that is not a country and a language the app ships reads as nil") do
    for key in ["CA-de", "CA", "ca-fr", "CA-fr-x", "", nil]
      assert_null(Market.parse_key(key), "key #{key}")
    end
  end

  test("countries come from the shop, with a name when it answers none") do
    countries = Market.countries
    assert_eq(countries.map(&{ |country|
      country["code"]
    }), ["CA", "FR", "US"])
    assert_eq(countries.map(&{ |country|
      country["name"]
    }), ["Canada", "France", "United States"])
    assert_eq(countries.map(&{ |country|
      country["currency"]
    }), ["CAD", "EUR", "USD"])
    assert_eq(countries[0]["languages"], ["EN", "FR"])
  end

  test("without a choice the market is the shop's country, in English") do
    assert_eq(Market.country, "CA")
    assert_eq(Market.locale, "en")
    assert_eq(Market.key, "CA-en")
    assert_eq(Market.directive, "@inContext(country: CA, language: EN)")
  end

  test("choosing a country and a language keeps both in the session") do
    assert(Market.choose("fr", "FR"))
    assert_eq(Session.get("country"), "FR")
    assert_eq(Session.get("locale"), "fr")
    assert_eq(Market.country, "FR")
    assert_eq(Market.locale, "fr")
    assert_eq(Market.directive, "@inContext(country: FR, language: FR)")
  end

  test("a country the shop does not sell to, or the same one, changes nothing") do
    assert_not(Market.choose("ZZ", ""))
    assert_not(Market.choose("CA", ""))
    assert_not(Market.choose("C A", ""))
    assert_eq(Market.country, "CA")
  end

  test("a language the app does not ship is ignored") do
    Market.choose("", "de")
    assert_eq(Market.locale, "en")
    assert_null(Session.get("locale"))
  end

  test("the shop's language follows the locale when the country offers it") do
    Market.choose("", "fr")
    assert_eq(Market.language, "FR")
    Market.choose("US", "fr")
    assert_eq(Market.language, "EN")
    Market.choose("FR", "en")
    assert_eq(Market.language, "FR")
  end

  test("a forged session country falls back to the shop's") do
    Session.set("country", "XX) { shop { name } } #")
    assert_eq(Market.country, "CA")
    assert_eq(Market.directive, "@inContext(country: CA, language: EN)")
  end

  test("every market's key, for the stock rooms") do
    assert_eq(Market.keys, [
      "CA-en",
      "CA-fr",
      "FR-en",
      "FR-fr",
      "US-en",
      "US-fr"
    ])
  end
end

describe("Shopify in the shopper's market") do
  before_each() do
    reset_market()
  end

  # The session is shared with the spec files after this one
  after_each() do
    reset_market()
  end

  test("the directive goes before the operation's selection set") do
    Market.choose("FR", "fr")
    assert_eq(
      Shopify.in_context("query Product($handle: String!) { product { id } }"),
      "query Product($handle: String!) @inContext(country: FR, language: FR) { product { id } }"
    )
    assert_eq(Shopify.in_context("query X @inContext(country: CA) { a }"), "query X @inContext(country: CA) { a }")
  end

  test("prices come in the market's currency") do
    assert_eq(Shopify.product("stub-slides")["variants"]["nodes"][0]["price"]["currencyCode"], "CAD")
    Market.choose("FR", "")
    assert_eq(Shopify.product("stub-slides")["variants"]["nodes"][0]["price"]["currencyCode"], "EUR")
    Market.choose("US", "")
    assert_eq(Shopify.home["products"]["nodes"][0]["priceRange"]["minVariantPrice"]["currencyCode"], "USD")
  end

  test("a cart moves to the new country; without a cart there is nothing to move") do
    assert_null(CartStore.relocate)
    CartStore.add("gid://shopify/ProductVariant/2", 1)
    Market.choose("FR", "")
    cart = CartStore.relocate
    assert_eq(cart["cost"]["subtotalAmount"]["currencyCode"], "EUR")
    Session.set("cart_id", nil)
    Session.set("cart_count", nil)
  end
end
