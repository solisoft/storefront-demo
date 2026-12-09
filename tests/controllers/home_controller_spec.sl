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
    assert_contains(body, "href=\"/collections/stub-men\"")
    assert_contains(body, "href=\"/products/stub-hoodie\"")
    assert_contains(body, "https://cdn.shopify.com/stub/stub-slides.jpg?width=600")
  end

  test("a product sold in several colours opens the page, one swatch and panel each") do
    body = res_body(get("/"))
    assert_eq(assigns()["colourways"]["name"], "Stub Cotton Hoodie")
    assert_eq(body.scan("class=\"cw-panel\"").length, 3)
    assert_eq(body.scan("type=\"radio\" name=\"colourway\"").length, 3)
    assert_eq(body.scan(" checked>").length, 1)
    assert_contains(body, "--tone: #7a2c3c; --ink: #ffffff; --i: 0; --letters: 3")
    assert_contains(body, "href=\"/products/stub-cotton-hoodie-in-ocean\">Shop it in Ocean</a>")
    assert_contains(body, ".cw:has(.swatch:nth-of-type(3) input:checked) .cw-panel:nth-child(3)")
    assert_not(body.contains("nth-of-type(4)"))
    assert_not(body.contains("class=\"lede\""))
  end

  test("in French the hero speaks French") do
    assert_contains(res_body(get("/?locale=fr")), "Le voir en Ocean")
  end

  test("a market that sells one colour keeps the plain hero") do
    body = res_body(get("/?country=US"))
    assert_null(assigns()["colourways"])
    assert_contains(body, "<p class=\"lede\">Answers from the test stub</p>")
    assert_not(body.contains("class=\"cw\""))
    assert_contains(body, "href=\"/products/stub-cotton-hoodie-in-jam\"")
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
