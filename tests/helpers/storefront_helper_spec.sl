# Storefront view helpers: prices and Shopify CDN image sizes.

describe("StorefrontHelper") do
  test("money shows two decimals, the symbol and the currency code") do
    assert_eq(money({"amount": "105.0", "currencyCode": "CAD"}), "$105.00 CAD")
    assert_eq(money({"amount": "19.9", "currencyCode": "EUR"}), "€19.90 EUR")
    assert_eq(money({"amount": "0.05", "currencyCode": "GBP"}), "£0.05 GBP")
  end

  test("money rounds to the cent and keeps unknown currencies without a symbol") do
    assert_eq(money({"amount": "10.006", "currencyCode": "CHF"}), "10.01 CHF")
  end

  test("money of nil is empty") do
    assert_eq(money(nil), "")
  end

  test("on_sale? only when the compare-at price is higher") do
    price = {"amount": "30.0", "currencyCode": "CAD"}
    assert(on_sale?(
      price,
      {"amount": "40.0", "currencyCode": "CAD"}
    ))
    assert_not(on_sale?(
      price,
      {"amount": "30.0", "currencyCode": "CAD"}
    ))
    assert_not(on_sale?(price, nil))
  end

  test("sized_image asks the CDN for a width, after any query string") do
    assert_eq(sized_image("https://cdn.shopify.com/a.jpg", 600), "https://cdn.shopify.com/a.jpg?width=600")
    assert_eq(sized_image("https://cdn.shopify.com/a.jpg?v=2", 600), "https://cdn.shopify.com/a.jpg?v=2&width=600")
    assert_eq(sized_image("", 600), "")
  end

  test("with_live_levels lays live levels over the matching variants only") do
    variants = [{
      "id": "a",
      "available": true,
      "quantity": 9
    }, {
      "id": "b",
      "available": true,
      "quantity": 9
    }]
    shown = with_live_levels(variants, {"b": {
      "available": false,
      "quantity": 0
    }})
    assert_eq(shown[0]["quantity"], 9)
    assert_eq(shown[1]["available"], false)
    assert_eq(with_live_levels(variants, {}), variants)
  end

  test("stock_label says sold out, how many are left, or in stock") do
    assert_eq(stock_label({"available": false, "quantity": 0}), "Sold out")
    assert_eq(stock_label({"available": true, "quantity": 3}), "Only 3 left")
    assert_eq(stock_label({"available": true, "quantity": 50}), "In stock")
    assert_eq(stock_label({"available": true, "quantity": nil}), "In stock")
    assert_eq(stock_label({"available": true, "quantity": 0}), "In stock")
  end

  test("in French, money puts the amount first with a decimal comma") do
    I18n.set_locale("fr")
    assert_eq(money({"amount": "105.0", "currencyCode": "CAD"}), "105,00 $ CAD")
    assert_eq(money({"amount": "10.006", "currencyCode": "CHF"}), "10,01 CHF")
    I18n.set_locale("en")
  end

  test("stock_label and count_text speak the request's language") do
    I18n.set_locale("fr")
    assert_eq(stock_label({"available": false, "quantity": 0}), "Épuisé")
    assert_eq(stock_label({"available": true, "quantity": 3}), "Plus que 3")
    assert_eq(count_text("filters.count", 0), "0 produit")
    assert_eq(count_text("filters.count", 2), "2 produits")
    I18n.set_locale("en")
    assert_eq(count_text("filters.count", 0), "0 products")
    assert_eq(count_text("filters.count", 1), "1 product")
  end

  test("speak sets a live view's language from its state, and prints nothing") do
    assert_eq(speak("fr"), "")
    assert_eq(translated("cart.title"), "Votre panier")
    assert_eq(speak(nil), "")
    assert_eq(I18n.locale(), "fr")
    speak("en")
    assert_eq(translated("cart.title"), "Your cart")
  end
end
