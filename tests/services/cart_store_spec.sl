# CartStore: the quantities the forms send and what the live cart drawer shows.
# Shopify is the stub app (bin/test).

def stub_line(option)
  {
    "id": "gid://shopify/CartLine/9",
    "quantity": 3,
    "cost": {"totalAmount": {"amount": "30.0", "currencyCode": "CAD"}},
    "merchandise": {
      "id": "gid://shopify/ProductVariant/9",
      "title": option,
      "price": {"amount": "10.0", "currencyCode": "CAD"},
      "image": nil,
      "product": {"title": "Cap", "handle": "cap"}
    }
  }
end

describe("CartStore.quantity") do
  test("keeps a quantity between 0 and 99") do
    assert_eq(CartStore.quantity("3", 1), 3)
    assert_eq(CartStore.quantity("-4", 1), 0)
    assert_eq(CartStore.quantity("250", 1), 99)
  end

  test("falls back on a blank field") do
    assert_eq(CartStore.quantity("", 1), 1)
    assert_eq(CartStore.quantity(nil, 0), 0)
    assert_eq(CartStore.quantity("  ", 7), 7)
  end
end

describe("CartStore.drawer") do
  test("no cart is an empty drawer") do
    assert_eq(
      CartStore.drawer(nil),
      {
        "count": 0,
        "subtotal": nil,
        "lines": []
      }
    )
  end

  test("a cart gives its count, subtotal and lines") do
    drawer = CartStore.drawer(Shopify.cart("gid://shopify/Cart/stub-cart?key=k"))
    assert_eq(drawer["count"], 2)
    assert_eq(
      drawer["subtotal"],
      {"amount": "70.0", "currencyCode": "CAD"}
    )
    assert_eq(drawer["lines"].length, 1)
    line = drawer["lines"][0]
    assert_eq(line["id"], "gid://shopify/CartLine/1")
    assert_eq(line["quantity"], 2)
    assert_eq(line["title"], "Stub Slides")
    assert_eq(line["handle"], "stub-slides")
    assert_eq(line["option"], "Medium")
    assert_eq(line["image"], "https://cdn.shopify.com/stub/slides.jpg")
    assert_eq(line["alt"], "Stub Slides")
    assert_eq(
      line["price"],
      {"amount": "35.0", "currencyCode": "CAD"}
    )
    assert_eq(
      line["total"],
      {"amount": "70.0", "currencyCode": "CAD"}
    )
  end

  test("a variant named Default Title shows no option, and no image is nil") do
    line = CartStore.drawer_line(stub_line("Default Title"))
    assert_null(line["option"])
    assert_null(line["image"])
    assert_eq(line["alt"], "Cap")
    assert_eq(CartStore.drawer_line(stub_line("Large"))["option"], "Large")
  end
end
