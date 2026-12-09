# The market selector (POST /localization), ?country= / ?locale= on any page
# (app/middleware/market.sl), and the pages in French and in another currency.
# The stub (bin/test) sells to CA (CAD), FR (EUR) and US (USD).

describe("LocalizationController") do
  before_each() do
    clear_cookies()
  end

  # The session is shared with the spec files running alongside
  after_each() do
    post(
      "/localization",
      {
        "country": "CA",
        "locale": "en",
        "return_to": "/"
      }
    )
    Session.set("country", nil)
    Session.set("locale", nil)
    I18n.set_locale("en")
    clear_cookies()
  end

  test("every page offers the shop's countries and the app's languages") do
    body = res_body(get("/"))
    assert_contains(body, "<html lang=\"en\">")
    assert_contains(body, "action=\"/localization\"")
    assert_contains(body, "<option value=\"CA\" selected>Canada (CAD)</option>")
    assert_contains(body, "<option value=\"FR\">France (EUR)</option>")
    assert_contains(body, "<option value=\"US\">United States (USD)</option>")
    assert_contains(body, "<option value=\"fr\" lang=\"fr\">Français</option>")
  end

  test("POST /localization switches the market and goes back to the page") do
    response = post(
      "/localization",
      {
        "country": "FR",
        "locale": "fr",
        "return_to": "/products/stub-slides"
      }
    )
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "/products/stub-slides")

    body = res_body(get("/products/stub-slides"))
    assert_contains(body, "<html lang=\"fr\">")
    assert_contains(body, "Ajouter au panier")
    assert_contains(body, "35,00 € EUR")
    assert_contains(body, "<option value=\"FR\" selected>France (EUR)</option>")
    assert_contains(body, "data-live-room=\"product-stub-slides-FR-fr\"")
  end

  test("POST /localization goes back to this site only") do
    assert_eq(res_location(post(
      "/localization",
      {"locale": "fr", "return_to": "//evil.test/x"}
    )), "/")
    assert_eq(res_location(post(
      "/localization",
      {"locale": "fr", "return_to": "https://evil.test"}
    )), "/")
  end

  test("?locale= and ?country= on any page switch the market for the next pages too") do
    assert_contains(res_body(get("/collections/stub-men?locale=fr&country=US")), "Filtres")
    body = res_body(get("/cart"))
    assert_contains(body, "Votre panier est vide.")
    assert_contains(body, "<option value=\"US\" selected>")
  end

  test("a country the shop does not sell to is ignored") do
    get("/?country=ZZ")
    assert_contains(res_body(get("/")), "<option value=\"CA\" selected>")
  end

  test("a cart follows the country: its prices come back in the new currency") do
    post(
      "/cart/lines",
      {"variant_id": "gid://shopify/ProductVariant/2", "quantity": "1"}
    )
    post(
      "/localization",
      {"country": "FR", "return_to": "/cart"}
    )
    assert_contains(res_body(get("/cart")), "EUR")
  end
end
