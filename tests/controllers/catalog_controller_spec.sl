# Collections, product pages and search, reading the Shopify stub (bin/test).
# The stub answers null for a handle starting with "missing".

describe("CatalogController") do
  test("GET /collections/:handle lists the collection's products") do
    response = get("/collections/stub-men")
    assert_eq(res_status(response), 200)
    assert_eq(view_path(), "catalog/collection.html")
    assert_eq(assigns()["title"], "Stub Men")
    assert_eq(assigns()["filtered"]["count"], 4)
    body = res_body(response)
    assert_contains(body, "Stub Hoodie")
    assert_contains(body, "data-liveview-url=\"/live/socket/filters?handle=stub-men\"")
    assert_contains(body, "<button type=\"submit\" class=\"button\">Apply</button>")
  end

  test("the no-JS filter form's query filters the products and keeps the choice") do
    query = "opt%5BColor%5D%5B%5D=Green&min=30&stock=1&sort=price-desc"
    body = res_body(get("/collections/stub-men?" + query))
    assert_eq(assigns()["filtered"]["products"].map(&{ |product|
      product["handle"]
    }), ["stub-tee", "stub-hoodie"])
    assert_eq(assigns()["choice"]["options"], {"Color": ["Green"]})
    assert_contains(body, "2 products")
    assert_contains(body, "value=\"Green\" checked")
    assert_contains(body, "<option value=\"price-desc\" selected>")
    assert_contains(
      body,
      "/live/socket/filters?handle=stub-men&amp;opt=Color%3AGreen&amp;min=30&amp;stock=1&amp;sort=price-desc"
    )
  end

  test("a choice nothing matches says so") do
    body = res_body(get("/collections/stub-men?min=500"))
    assert_contains(body, "0 products")
    assert_contains(body, "No products match these filters.")
  end

  test("an unknown collection is a 404") do
    assert_eq(res_status(get("/collections/missing-one")), 404)
  end

  test("GET /products/:handle offers the variants, the sold-out one disabled") do
    response = get("/products/stub-slides")
    assert_eq(res_status(response), 200)
    assert_eq(view_path(), "catalog/product.html")
    body = res_body(response)
    assert_contains(body, "<option value=\"gid://shopify/ProductVariant/1\" disabled")
    assert_contains(body, "Small · $35.00 CAD · sold out")
    assert_contains(body, "<option value=\"gid://shopify/ProductVariant/2\"  selected>")
    assert_contains(body, "Add to cart")
  end

  test("the product page renders Shopify's description HTML and its vendor") do
    body = res_body(get("/products/stub-slides"))
    assert_contains(body, "<p>Slides <em>from</em> the stub.</p>")
    assert_contains(body, "Stub Vendor")
    assert_eq(assigns()["first_available"]["title"], "Medium")
  end

  test("an unknown product is a 404") do
    response = get("/products/missing-thing")
    assert_eq(res_status(response), 404)
    # The shop's own error page (app/views/errors/404.html.slv)
    assert_contains(res_body(response), "This page is not in the shop")
    assert_contains(res_body(response), "Back to the shop")
  end

  test("GET /search lists what Shopify found") do
    response = get("/search?q=slides")
    assert_eq(res_status(response), 200)
    assert_eq(assigns()["products"].length, 1)
    assert_contains(res_body(response), "Results for “slides”")
  end

  test("a search for nothing asks Shopify nothing") do
    response = get("/search?q=")
    assert_eq(res_status(response), 200)
    assert_eq(assigns()["products"], [])
  end

  test("a search that finds nothing says so") do
    assert_contains(res_body(get("/search?q=missing")), "No product matches")
  end

  test("a term no product holds finds nothing, not the last term's products") do
    get("/search?q=slides")
    response = get("/search?q=hoodie")
    assert_eq(assigns()["products"], [])
    assert_contains(res_body(response), "No product matches")
  end
end
