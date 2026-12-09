# Shopify webhooks: only a body signed with SHOPIFY_WEBHOOK_SECRET (.env.test)
# is accepted. Shopify signs with base64(HMAC-SHA256(raw body)).

payload = "{\"id\":7982853619734,\"handle\":\"slides\"}"
# A product of this run's own: the stub gives it variant ids of its own
live_handle = "stub-live-" + Crypto.random_hex(4)

def shopify_signature(body, secret)
  Base64.encode(Hex.decode(Crypto.hmac(body, secret)))
end

def deliver(body, signature, topic = "products/update")
  headers = {
    "Content-Type": "application/json",
    "X-Shopify-Hmac-Sha256": signature,
    "X-Shopify-Topic": topic
  }
  post("/webhooks/shopify", body, {"headers": headers})
end

# A signed products/update setting both variants of `handle` to `quantity`
def update_stock(handle, quantity)
  variants = [[1, "Small"], [2, "Medium"]].map do |pair|
    {
      "admin_graphql_api_id": "gid://shopify/ProductVariant/#{handle}-#{pair[0]}",
      "title": pair[1],
      "inventory_management": "shopify",
      "inventory_policy": "deny",
      "inventory_quantity": quantity
    }
  end
  body = json_stringify({"handle": handle, "variants": variants})
  deliver(body, shopify_signature(body, "test-webhook-secret"))
end

describe("WebhooksController") do
  test("accepts a body signed with the shop's secret") do
    response = deliver(payload, shopify_signature(payload, "test-webhook-secret"))
    assert_eq(res_status(response), 200)
    assert_eq(res_body(response), "ok")
  end

  test("refuses a body signed with another secret") do
    response = deliver(payload, shopify_signature(payload, "someone-else"))
    assert_eq(res_status(response), 401)
  end

  test("refuses a body changed after signing") do
    response = deliver(payload + " ", shopify_signature(payload, "test-webhook-secret"))
    assert_eq(res_status(response), 401)
  end

  test("refuses a delivery without a signature") do
    response = post("/webhooks/shopify", payload, {"headers": {"Content-Type": "application/json"}})
    assert_eq(res_status(response), 401)
  end

  test("a products/update sets the stock the product page shows") do
    assert_contains(res_body(get("/products/#{live_handle}")), "In stock")

    assert_eq(res_status(update_stock(live_handle, 2)), 200)
    assert_contains(res_body(get("/products/#{live_handle}")), "Only 2 left")

    assert_eq(res_status(update_stock(live_handle, 0)), 200)
    body = res_body(get("/products/#{live_handle}"))
    assert_contains(body, "<button type=\"submit\" class=\"button\" disabled>Sold out</button>")
    assert_contains(body, "$35.00 CAD")
  end

  test("another topic changes no stock") do
    handle = live_handle + "-other"
    body = json_stringify({"handle": handle, "variants": [{
      "admin_graphql_api_id": "gid://shopify/ProductVariant/#{handle}-2",
      "title": "Medium",
      "inventory_management": "shopify",
      "inventory_quantity": 0
    }]})
    response = deliver(body, shopify_signature(body, "test-webhook-secret"), "collections/update")
    assert_eq(res_status(response), 200)
    assert_contains(res_body(get("/products/#{handle}")), "In stock")
  end
end
