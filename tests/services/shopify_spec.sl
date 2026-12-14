# The Shopify client against a local mock server. Each test aims the client
# at its own path, so one test's scripted answer never replies in another's.

port = mock_http_server_start()
base = "http://127.0.0.1:#{port}"

def cart_json(quantity)
  json_stringify({
    "id": "gid://shopify/Cart/c1",
    "checkoutUrl": "https://shop.example/cart/c/c1?key=k",
    "totalQuantity": quantity,
    "cost": {"subtotalAmount": {
      "amount": "35.0",
      "currencyCode": "CAD"
    }, "totalAmount": {"amount": "35.0", "currencyCode": "CAD"}},
    "lines": {"nodes": []}
  })
end

describe("Shopify") do
  after_each() do
    Shopify.api_url = nil
  end

  test("reads the home page's shop, collections and products") do
    Shopify.api_url = base + "/home/api"
    mock_http_route("/home/api", 200, json_stringify({"data": {
      "shop": {"name": "Demo", "description": "A shop"},
      "collections": {"nodes": [{
        "handle": "men",
        "title": "Men"
      }]},
      "products": {"nodes": [{"handle": "slides", "title": "Slides"}]}
    }}))

    data = Shopify.home
    assert_eq(data["shop"]["name"], "Demo")
    assert_eq(data["collections"]["nodes"][0]["handle"], "men")
    assert_eq(data["products"]["nodes"][0]["title"], "Slides")
    assert_contains(mock_http_last_body("/home/api"), "fragment Card on Product")
  end

  test("sends the product handle and answers nil for an unknown product") do
    Shopify.api_url = base + "/product/api"
    mock_http_route("/product/api", 200, json_stringify({"data": {"product": nil}}))

    assert_null(Shopify.product("no-such-thing"))
    sent = json_parse(mock_http_last_body("/product/api"))
    assert_eq(sent["variables"]["handle"], "no-such-thing")
  end

  test("raises the GraphQL errors' messages") do
    Shopify.api_url = base + "/errors/api"
    mock_http_route(
      "/errors/api",
      200,
      json_stringify({"errors": [{"message": "Field 'nope' doesn't exist"}, {"message": "second"}]})
    )

    message = assert_raises() do
      Shopify.search("shirt")
    end
    assert_contains(message, "Field 'nope' doesn't exist; second")
  end

  # Every failure is a ShopifyError: the pages and live views catch that one
  # and show "Shopify is unavailable" instead of an error page
  test("raises a ShopifyError when Shopify answers an HTTP error") do
    Shopify.api_url = base + "/down/api"
    mock_http_route("/down/api", 503, "{\"error\":\"unavailable\"}")

    assert_raises("Shopify answered HTTP 503") do
      Shopify.collection("men")
    end
  end

  test("raises a ShopifyError when Shopify cannot be reached") do
    # Nothing listens on port 9 (discard) of the loopback
    Shopify.api_url = "http://127.0.0.1:9/api"

    assert_raises("Shopify unreachable") do
      Shopify.cart("gid://shopify/Cart/c1")
    end
  end

  test("raises a ShopifyError when Shopify answers a page that is not JSON") do
    Shopify.api_url = base + "/html/api"
    mock_http_route("/html/api", 200, "<html>maintenance</html>")

    assert_raises("not JSON") do
      Shopify.home
    end
  end

  test("adds a line to the cart it names") do
    Shopify.api_url = base + "/add/api"
    mock_http_route("/add/api", 200, "{\"data\":{\"cartLinesAdd\":{\"cart\":#{cart_json(3)},\"userErrors\":[]}}}")

    cart = Shopify.cart_add("gid://shopify/Cart/c1", "gid://shopify/ProductVariant/9", 2)
    assert_eq(cart["totalQuantity"], 3)
    sent = json_parse(mock_http_last_body("/add/api"))
    assert_eq(sent["variables"]["cartId"], "gid://shopify/Cart/c1")
    assert_eq(sent["variables"]["lines"][0]["merchandiseId"], "gid://shopify/ProductVariant/9")
    assert_eq(sent["variables"]["lines"][0]["quantity"], 2)
  end

  test("raises a cart mutation's user errors") do
    Shopify.api_url = base + "/user-errors/api"
    mock_http_route("/user-errors/api", 200, json_stringify({"data": {"cartLinesUpdate": {
      "cart": nil,
      "userErrors": [{"message": "The merchandise line does not exist"}]
    }}}))

    message = assert_raises() do
      Shopify.cart_update("gid://shopify/Cart/c1", "gid://shopify/CartLine/1", 4)
    end
    assert_contains(message, "The merchandise line does not exist")
  end

  test("never caches the cart: a second read sees the change") do
    Shopify.api_url = base + "/cart/api"
    mock_http_route("/cart/api", 200, "{\"data\":{\"cart\":#{cart_json(1)}}}")
    assert_eq(Shopify.cart("gid://shopify/Cart/c1")["totalQuantity"], 1)

    mock_http_route("/cart/api", 200, "{\"data\":{\"cart\":#{cart_json(5)}}}")
    assert_eq(Shopify.cart("gid://shopify/Cart/c1")["totalQuantity"], 5)
  end

  test("reads SHOPIFY_API_URL, and an api_url set in code wins over it") do
    assert_eq(Shopify.endpoint, getenv("SHOPIFY_API_URL"))
    assert_not(Shopify.mock?)

    Shopify.api_url = base + "/any/api"
    assert_eq(Shopify.endpoint, base + "/any/api")
  end

  test("serves the catalog without a cache in tests (SHOPIFY_CACHE_TTL=0)") do
    assert_eq(Shopify.catalog_ttl, 0)
  end

  test("ties a cart to a customer with their Customer Account API token") do
    # the stub (bin/test) takes a token its Customer Account API issued
    cart = Shopify.cart_identify("gid://shopify/Cart/c1", "stub-at.c1.9999999999.ab")
    assert_eq(cart["totalQuantity"], 2)

    message = assert_raises() do
      Shopify.cart_identify("gid://shopify/Cart/c1", "forged")
    end
    assert_contains(message, "Customer access token is invalid")
  end

  test("a signed-out buyer identity carries the country only") do
    assert_eq(Shopify.buyer_identity("FR"), {"countryCode": "FR"})
  end
end
