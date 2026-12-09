# Colourways: one product's colours, read from the products' titles

def titled(title)
  {
    "handle": title.downcase.replace(" ", "-"),
    "title": title,
    "featuredImage": {"url": "https://cdn.shopify.com/x.jpg", "altText": nil},
    "priceRange": {"minVariantPrice": {
      "amount": "90.0",
      "currencyCode": "CAD"
    }}
  }
end

describe("Colourways") do
  test("the largest family of '<name> in <colour>' products, in their order") do
    family = Colourways.family([
      titled("Slides"),
      titled("Tee in Red"),
      titled("Tee in Blue"),
      titled("Hoodie in Jam"),
      titled("Hoodie in Ocean"),
      titled("Hoodie in Clay")
    ])
    assert_eq(family["name"], "Hoodie")
    assert_eq(family["ways"].map(&{ |way|
      way["colour"]
    }), ["Jam", "Ocean", "Clay"])
  end

  test("each colour has its tone and its text colour; an unknown one the fallback") do
    ways = Colourways.family([
      titled("Cap in OCEAN"),
      titled("Cap in Moss"),
      titled("Cap in White")
    ])["ways"]
    assert_eq(ways.map(&{ |way|
      [way["tone"], way["ink"]]
    }), [["#23557a", "#ffffff"], ["#2f5d46", "#ffffff"], ["#e9ebe6", "#18201c"]])
    assert_eq([ways[0]["handle"], ways[0]["image"], ways[0]["alt"]], [
      "cap-in-ocean",
      "https://cdn.shopify.com/x.jpg",
      "Cap in OCEAN"
    ])
    assert_eq(ways[0]["price"]["amount"], "90.0")
  end

  test("one product in one colour is no family") do
    assert_null(Colourways.family([
      titled("Hoodie in Jam"),
      titled("Tee in Red"),
      titled("Slides")
    ]))
    assert_null(Colourways.family([]))
  end

  test("keeps at most MAX colours") do
    colours = ["Jam", "Clay", "Ocean", "Violet", "Green", "Black", "Navy", "Red"]
    family = Colourways.family(colours.map(&{ |colour|
      titled("Tee in #{colour}")
    }))
    assert_eq(family["ways"].length, Colourways.MAX)
    assert_eq(family["ways"].last["colour"], "Black")
  end

  test("a product without an image keeps its title as the alt text") do
    bare = titled("Sock in Red").merge({"featuredImage": nil})
    way = Colourways.family([bare, titled("Sock in Blue")])["ways"][0]
    assert_eq([way["image"], way["alt"]], [nil, "Sock in Red"])
  end
end
