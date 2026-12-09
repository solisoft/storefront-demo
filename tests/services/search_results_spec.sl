# SearchResults against the Shopify stub (bin/test).

describe("SearchResults") do
  test("keeps at most MAX products, in the order Shopify ranks them") do
    handles = SearchResults.suggest("many")["results"].map { |r| r["handle"] }
    assert_eq(handles, [
      "stub-1",
      "stub-2",
      "stub-3",
      "stub-4",
      "stub-5",
      "stub-6"
    ])
  end

  test("an entry without an image has no image and the title as alt") do
    entry = SearchResults.entry({
      "handle": "x",
      "title": "X",
      "featuredImage": nil,
      "priceRange": {"minVariantPrice": {
        "amount": "2.0",
        "currencyCode": "CAD"
      }}
    })
    assert_eq([entry["image"], entry["alt"]], [nil, "X"])
  end

  test("a short term is not searched") do
    assert_eq(
      SearchResults.suggest(" a "),
      {"results": [], "error": nil}
    )
  end

  test("a term the stub knows gives its products") do
    assert_eq(SearchResults.suggest("slides")["results"].map(&{ |r|
      r["handle"]
    }), ["stub-slides"])
  end

  test("another term finds other products: the term reaches the shop") do
    assert_eq(
      SearchResults.suggest("hoodie"),
      {"results": [], "error": nil}
    )
    assert_eq(SearchResults.suggest("SLID")["results"].length, 1)
  end
end
