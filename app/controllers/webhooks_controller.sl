# Shopify webhooks (products/update, collections/update, …): a catalog change
# drops the cached catalog so the next page view reads fresh data. A
# products/update also records each variant's stock and pushes it to every
# open product page (the live "stock" view).

class WebhooksController < Controller
  # POST /webhooks/shopify
  def shopify
    secret = getenv("SHOPIFY_WEBHOOK_SECRET")
    halt(503, "webhooks are not configured") if secret.blank?

    signature = req["headers"]["x-shopify-hmac-sha256"].to_s
    expected = Base64.encode(Hex.decode(Crypto.hmac(req["body"].to_s, secret)))
    halt(401, "bad signature") unless secure_compare(expected, signature)

    Shopify.flush_catalog
    @_push_stock if req["headers"]["x-shopify-topic"] == "products/update"
    render_text("ok")
  end

  private

  def _push_stock
    payload = json_parse(req["body"].to_s) rescue nil
    return if payload.nil? || payload["variants"].nil?

    recorded = Stock.record(payload["variants"])
    return if recorded["changes"].empty?

    handle = payload["handle"].to_s
    live_levels = Stock.remember_live(recorded["levels"])
    # Each market's room: its own language for the note
    for market in Market.keys
      locale = Market.parse_key(market)["locale"]
      assigns = {"live_levels": live_levels, "stock_note": {
        "handle": handle,
        "text": Stock.describe(recorded["changes"], locale)
      }}
      # The room renders here, in this request's language
      I18n.set_locale(locale)
      live_update("stock", assigns, {"room": Stock.room(handle, market)})
    end
    I18n.set_locale(Market.locale)
  end
end
