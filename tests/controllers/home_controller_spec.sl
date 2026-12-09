# HomeController, reading the Shopify stub (bin/test)

describe("HomeController") do
  before_each() do
    clear_cookies()
  end

  test("GET / shows the shop, its collections and best sellers") do
    response = get("/")
    assert_eq(res_status(response), 200)
    assert_eq(view_path(), "home/index.html")
    assert_eq(assigns()["title"], "Stub Shop")
    body = res_body(response)
    assert_contains(body, "Answers from the test stub")
    assert_contains(body, "href=\"/collections/stub-men\"")
    assert_contains(body, "href=\"/products/stub-hoodie\"")
    assert_contains(body, "https://cdn.shopify.com/stub/stub-slides.jpg?width=600")
  end

  test("a product on sale shows its compare-at price struck through") do
    assert_contains(res_body(get("/")), "<s>$45.00 CAD</s>")
  end

  test("GET /health answers ok") do
    response = get("/health")
    assert_eq(res_status(response), 200)
    assert_eq(json_parse(res_body(response))["status"], "ok")
  end
end
