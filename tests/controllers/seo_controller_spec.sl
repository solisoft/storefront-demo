# What crawlers read: robots.txt, the sitemap, each page's alternates and its
# schema.org data. The stub (bin/test) answers two products and a collection.

describe("SeoController") do
  before_each() do
    clear_cookies()
  end

  test("GET /robots.txt names the sitemap and keeps the cart out") do
    response = get("/robots.txt")
    assert_eq(res_status(response), 200)
    assert_contains(res_header(response, "Content-Type"), "text/plain")
    body = res_body(response)
    assert_contains(body, "Disallow: /cart")
    assert_contains(body, "Sitemap: ")
    assert_contains(body, "/sitemap.xml")
  end

  test("GET /sitemap.xml lists home, collections and products, each in both languages") do
    response = get("/sitemap.xml")
    assert_eq(res_status(response), 200)
    assert_contains(res_header(response, "Content-Type"), "application/xml")
    body = res_body(response)
    assert_eq(body.split("<url>").length - 1, 4)
    assert_contains(body, "/collections/stub-men</loc>")
    assert_contains(body, "<lastmod>2026-07-22T09:00:00Z</lastmod>")
    assert_contains(body, "hreflang=\"fr\" href=\"")
    assert_contains(body, "/products/stub-tee?locale=fr\"/>")
  end
end

# The JSON of each <script type="application/ld+json"> on a page
def structured_data(body)
  body.split("<script type=\"application/ld+json\">").drop(1).map do |part|
    json_parse(part.split("</script>").first)
  end
end

describe("structured data and alternates") do
  before_each() do
    clear_cookies()
  end

  test("a product page has a Product with an offer per variant, and its breadcrumbs") do
    body = res_body(get("/products/stub-slides"))
    data = structured_data(body)
    product = data.find { |item| item["@type"] == "Product" }
    assert_eq(product["name"], "Stub Slides")
    assert_eq(product["offers"].length, 2)
    assert_eq(product["offers"][0]["priceCurrency"], "CAD")
    assert_eq(product["offers"][0]["price"], "35.0")
    assert(product["offers"].any?(&{ |offer|
      offer["availability"] == "https://schema.org/InStock"
    }))
    crumbs = data.find { |item| item["@type"] == "BreadcrumbList" }
    assert_eq(crumbs["itemListElement"][0]["name"], "Home")
    assert_eq(crumbs["itemListElement"].last["name"], "Stub Slides")
    assert_contains(body, "<meta property=\"og:type\" content=\"product\">")
    assert_contains(body, "<meta name=\"twitter:title\" content=\"Stub Slides · Soli Storefront\">")
  end

  test("the home page has the Organization and the site search") do
    data = structured_data(res_body(get("/")))
    assert_eq(data[0].map(&{ |item|
      item["@type"]
    }), ["Organization", "WebSite"])
    assert_contains(data[0][1]["potentialAction"]["target"], "/search?q={search_term_string}")
  end

  test("each page names its alternates in the app's languages") do
    body = res_body(get("/collections/stub-men"))
    assert_contains(body, "hreflang=\"en\" href=\"")
    assert_contains(body, "/collections/stub-men?locale=fr\">")
    assert_contains(body, "hreflang=\"x-default\"")
  end

  test("a product text cannot close the structured data's script") do
    assert_eq(
      json_ld({"name": "a</script><b>"}),
      "<script type=\"application/ld+json\">{\"name\":\"a<\\/script><b>\"}</script>"
    )
  end
end
