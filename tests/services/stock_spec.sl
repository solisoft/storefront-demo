# Stock levels from products/update webhooks. Levels live in Cache (SoliKV),
# so each test uses variant ids of its own.

run = Crypto.random_hex(4)

def webhook_variant(gid, title, quantity)
  {
    "admin_graphql_api_id": gid,
    "title": title,
    "inventory_management": "shopify",
    "inventory_policy": "deny",
    "inventory_quantity": quantity
  }
end

describe("Stock") do
  test("a tracked variant at zero is sold out; above zero it says how many") do
    assert_eq(
      Stock.level_from_webhook(webhook_variant("g", "S", 0)),
      {"available": false, "quantity": 0}
    )
    assert_eq(
      Stock.level_from_webhook(webhook_variant("g", "S", 4)),
      {"available": true, "quantity": 4}
    )
  end

  test("untracked stock, or a variant sold when out, stays available") do
    untracked = webhook_variant("g", "S", 0).merge({"inventory_management": nil})
    assert_eq(
      Stock.level_from_webhook(untracked),
      {"available": true, "quantity": nil}
    )
    continues = webhook_variant("g", "S", 0).merge({"inventory_policy": "continue"})
    assert(Stock.level_from_webhook(continues)["available"])
  end

  test("record keeps each level and reports only the ones that moved") do
    gid = "gid://shopify/ProductVariant/spec-#{run}-a"
    first = Stock.record([webhook_variant(gid, "Small", 3)])
    assert_eq(
      first["levels"][gid],
      {"available": true, "quantity": 3}
    )
    assert_eq(first["changes"].length, 1)

    again = Stock.record([webhook_variant(gid, "Small", 3)])
    assert_eq(again["changes"], [])

    moved = Stock.record([webhook_variant(gid, "Small", 0)])
    assert_eq(moved["changes"][0]["title"], "Small")
  end

  test("a variant without a GID is skipped") do
    assert_eq(Stock.record([webhook_variant("", "Ghost", 1)])["levels"], {})
  end

  test("variants lay a recorded level over Shopify's") do
    gid = "gid://shopify/ProductVariant/spec-#{run}-b"
    product = {"variants": {"nodes": [
      {
        "id": gid,
        "title": "M",
        "availableForSale": true,
        "quantityAvailable": 40,
        "price": nil,
        "compareAtPrice": nil
      },
      {
        "id": gid + "-other",
        "title": "L",
        "availableForSale": true,
        "quantityAvailable": 7,
        "price": nil,
        "compareAtPrice": nil
      }
    ]}}
    Stock.record([webhook_variant(gid, "M", 0)])

    variants = Stock.variants(product)
    assert_eq(variants[0]["available"], false)
    assert_eq(variants[0]["quantity"], 0)
    assert_eq(variants[1]["available"], true)
    assert_eq(variants[1]["quantity"], 7)
  end

  test("remember_live adds to the levels live pages receive") do
    gid = "gid://shopify/ProductVariant/spec-#{run}-c"
    levels = {}
    levels[gid] = {"available": false, "quantity": 0}
    live = Stock.remember_live(levels)
    assert_eq(
      live[gid],
      {"available": false, "quantity": 0}
    )
    assert_eq(
      Stock.live_levels[gid],
      {"available": false, "quantity": 0}
    )
  end

  test("describe names at most three changes and counts the rest") do
    out = {"available": false, "quantity": 0}
    two = {"available": true, "quantity": 2}
    assert_eq(Stock.describe([{"title": "S", "level": out}, {
      "title": "M",
      "level": two
    }]), "S: sold out · M: 2 left")

    five = ["A", "B", "C", "D", "E"].map do |title|
      {"title": title, "level": two}
    end
    assert_eq(Stock.describe(five), "A: 2 left · B: 2 left · C: 2 left · 2 more")
  end

  test("room names a product's live room within the room-name rules") do
    assert_eq(Stock.room("sweatpants"), "product-sweatpants")
    assert_eq(Stock.room("t-shirt é/2"), "product-t-shirt2")
    assert_eq(Stock.room("x" * 100).length, 64)
  end

  test("a market has a room of its own, its key kept whole") do
    assert_eq(Stock.room("sweatpants", "FR-fr"), "product-sweatpants-FR-fr")
    assert_eq(Stock.room("x" * 100, "CA-en").length, 64)
    assert(Stock.room("x" * 100, "CA-en").ends_with?("-CA-en"))
  end

  test("describe speaks the room's language") do
    out = {"available": false, "quantity": 0}
    two = {"available": true, "quantity": 2}
    untracked = {"available": true, "quantity": nil}
    changes = [{"title": "S", "level": out}, {
      "title": "M",
      "level": two
    }, {"title": "L", "level": untracked}]
    assert_eq(Stock.describe(changes, "fr"), "S : épuisé · M : 2 restants · L : en stock")
  end
end
