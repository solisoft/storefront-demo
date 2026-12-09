# CollectionFilters: a choice read from params, written back, sent to Shopify
# and applied, against the Shopify stub (bin/test).

def handles(products)
  products.map { |product| product["handle"] }
end

describe("CollectionFilters.choice") do
  test("reads the compact query form and drops what it cannot use") do
    choice = CollectionFilters.choice({
      "opt": "Size:Small|Color:Green|nocolon|:x|Size:",
      "min": "10",
      "max": "1e3",
      "stock": "1",
      "sort": "price-desc"
    })
    assert_eq(
      choice,
      {
        "options": {"Size": ["Small"], "Color": ["Green"]},
        "min": "10",
        "max": "",
        "stock": true,
        "sort": "price-desc"
      }
    )
  end

  test("reads the form's opt[Size][]= hash, without blanks or repeats") do
    choice = CollectionFilters.choice({"opt": {
      "Size": ["Small", "Small", ""],
      "Color": "Red"
    }})
    assert_eq(
      choice["options"],
      {"Size": ["Small"], "Color": ["Red"]}
    )
  end

  test("an unknown sort is best selling; nothing chosen is blank") do
    assert_eq(CollectionFilters.choice({"sort": "random"}), CollectionFilters.blank)
  end

  test("writes the compact query back, defaults left out") do
    choice = CollectionFilters.choice({
      "opt": "Size:X-Large|Size:Small",
      "max": "50",
      "sort": "newest"
    })
    assert_eq(CollectionFilters.query_of(choice), "opt=Size%3AX-Large%7CSize%3ASmall&max=50&sort=newest")
    assert_eq(CollectionFilters.query_of(CollectionFilters.blank), "")
  end
end

describe("CollectionFilters changes") do
  test("toggle adds a value, then takes it away, and drops an empty option") do
    once = CollectionFilters.toggle(CollectionFilters.blank, "Size", "Small")
    assert_eq(once["options"], {"Size": ["Small"]})
    assert_eq(CollectionFilters.toggle(once, "Size", "Small")["options"], {})
  end

  test("clear keeps the sort only") do
    choice = CollectionFilters.choice({
      "opt": "Size:Small",
      "stock": "1",
      "sort": "newest"
    })
    assert_eq(CollectionFilters.clear(choice), CollectionFilters.blank.merge({"sort": "newest"}))
    assert(!CollectionFilters.active?(CollectionFilters.clear(choice)))
  end

  test("the Shopify filters name every option value, the price and the stock") do
    choice = CollectionFilters.choice({
      "opt": "Size:Small|Color:Red",
      "min": "5",
      "stock": "on"
    })
    assert_eq(CollectionFilters.shopify_filters(choice), [
      {"variantOption": {"name": "Size", "value": "Small"}},
      {"variantOption": {"name": "Color", "value": "Red"}},
      {"price": {"min": 5.0}},
      {"available": true}
    ])
  end
end

describe("CollectionFilters.load") do
  test("everything, with facets counted from the products when the shop has none") do
    loaded = CollectionFilters.load("stub-men", CollectionFilters.blank)
    assert_eq(loaded["count"], 4)
    assert_eq([loaded["price_floor"], loaded["price_ceiling"]], [20, 90])
    assert_eq(loaded["facets"][0]["name"], "Size")
    assert_eq(loaded["facets"][0]["values"].map(&{ |entry|
      [entry["value"], entry["count"]]
    }), [["Small", 2], ["Medium", 2], ["Large", 2]])
  end

  test("values of one option are any of them; two options are both") do
    either = CollectionFilters.load("stub-men", CollectionFilters.choice({"opt": "Size:Medium|Size:Large"}))
    assert_eq(handles(either["products"]), [
      "stub-slides",
      "stub-hoodie",
      "stub-tee"
    ])
    both = CollectionFilters.load("stub-men", CollectionFilters.choice({"opt": "Size:Small|Color:Red"}))
    assert_eq(handles(both["products"]), ["stub-hoodie"])
    assert(both["facets"][0]["values"][0]["selected"])
  end

  test("price bounds and stock") do
    cheap = CollectionFilters.load("stub-men", CollectionFilters.choice({"max": "35"}))
    assert_eq(handles(cheap["products"]), ["stub-slides", "stub-cap"])
    in_stock = CollectionFilters.load("stub-men", CollectionFilters.choice({
      "max": "35",
      "stock": "1"
    }))
    assert_eq(handles(in_stock["products"]), ["stub-slides"])
  end

  test("the sort reaches the shop") do
    reversed = CollectionFilters.load("stub-men", CollectionFilters.choice({"sort": "price-desc"}))
    assert_eq(handles(reversed["products"]), [
      "stub-tee",
      "stub-cap",
      "stub-hoodie",
      "stub-slides"
    ])
  end

  test("the shop's own variant-option facets win, other facets left out") do
    loaded = CollectionFilters.load("stub-faceted", CollectionFilters.choice({"opt": "Size:X-Small"}))
    assert_eq(loaded["facets"], [{
      "name": "Size",
      "values": [{
        "value": "Small",
        "count": 7,
        "selected": false
      }, {
        "value": "X-Small",
        "count": 2,
        "selected": true
      }]
    }])
  end

  test("facet values: words as listed, then numbers from the smallest") do
    assert_eq(CollectionFilters.ordered([
      "10",
      "Small",
      "4.5",
      "9",
      "X-Large"
    ]), ["Small", "X-Large", "4.5", "9", "10"])
  end

  test("an unknown collection is nil") do
    assert_null(CollectionFilters.load("missing-one", CollectionFilters.blank))
  end
end
