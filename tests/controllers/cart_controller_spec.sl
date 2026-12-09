# CartController. The first tests run without a cart in the session; the
# rest build one through the Shopify stub (bin/test), whose cart holds two
# "Stub Slides" (Medium) at $35.00 CAD.

describe("CartController") do
  before_each() do
    clear_cookies()
  end

  test("GET /cart shows an empty cart") do
    response = get("/cart")
    assert_eq(res_status(response), 200)
    assert_eq(view_path(), "cart/show.html")
    assert_eq(assigns()["lines"], [])
    assert_contains(res_body(response), "Your cart is empty")
  end

  test("GET /checkout with an empty cart goes back to the cart with a message") do
    response = get("/checkout")
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "/cart")
    assert_contains(res_body(get("/cart")), "Your cart is empty.")
  end

  test("POST /cart/lines without a variant asks for one") do
    response = post("/cart/lines", {"quantity": "1"})
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "/cart")
    assert_contains(res_body(get("/cart")), "Pick a variant first.")
  end

  test("updating or removing a line without a cart goes back to the cart") do
    response = post(
      "/cart/lines/update",
      {"line_id": "gid://shopify/CartLine/1", "quantity": "2"}
    )
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "/cart")

    response = post("/cart/lines/remove", {"line_id": "gid://shopify/CartLine/1"})
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "/cart")
  end

  test("the header's cart badge counts nothing") do
    assert_contains(res_body(get("/cart")), "class=\"badge\">0</span>")
  end

  test("adding a variant creates the cart and remembers it") do
    response = post(
      "/cart/lines",
      {"variant_id": "gid://shopify/ProductVariant/2", "quantity": "2"}
    )
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "/cart")

    body = res_body(get("/cart"))
    assert_contains(body, "Added to your cart.")
    assert_contains(body, "class=\"badge\">2</span>")
    assert_contains(body, "Stub Slides")
    assert_contains(body, "$70.00 CAD")
  end

  test("adding again goes to the same cart") do
    post("/cart/lines", {"variant_id": "gid://shopify/ProductVariant/2"})
    response = post(
      "/cart/lines",
      {"variant_id": "gid://shopify/ProductVariant/2", "quantity": "1"}
    )
    assert_eq(res_status(response), 302)
    assert_contains(res_body(get("/cart")), "class=\"badge\">2</span>")
  end

  test("a quantity is updated, and a line removed, in the cart") do
    post("/cart/lines", {"variant_id": "gid://shopify/ProductVariant/2"})

    response = post(
      "/cart/lines/update",
      {"line_id": "gid://shopify/CartLine/1", "quantity": "3"}
    )
    assert_eq(res_location(response), "/cart")

    response = post("/cart/lines/remove", {"line_id": "gid://shopify/CartLine/1"})
    assert_eq(res_location(response), "/cart")
    assert_contains(res_body(get("/cart")), "Removed from your cart.")
  end

  test("GET /checkout hands the cart to Shopify's checkout") do
    post("/cart/lines", {"variant_id": "gid://shopify/ProductVariant/2"})

    response = get("/checkout")
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "https://stub.myshopify.test/cart/c/stub-cart?key=k")
  end
end
