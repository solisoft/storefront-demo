# Stock levels: what Shopify's catalog says, with the latest levels its
# products/update webhooks reported laid over it.
#
# A level is {"available": Bool, "quantity": Int or nil}, keyed by the
# variant's GID (the Storefront and Admin APIs share it). Levels live in
# Cache for a day: a page rendered after a webhook shows the new stock even
# while the catalog answer it reads is older.

class Stock
  static LEVEL_TTL = 86400
  static LIVE_KEY = "stock:live"
  static LIVE_MAX = 500

  # Records the variants of a products/update payload. Answers their levels
  # by variant GID, and the variants whose level moved ({"title", "level"}).
  static def record(variants)
    levels = {}
    changes = []
    for variant in variants
      gid = variant["admin_graphql_api_id"].to_s
      next if gid.blank?

      level = this.level_from_webhook(variant)
      before = Cache.get("stock:" + gid) rescue nil
      if before != level
        changes.push({"title": variant["title"].to_s, "level": level})
      end
      Cache.set("stock:" + gid, level, this.LEVEL_TTL) rescue nil
      levels[gid] = level
    end
    {"levels": levels, "changes": changes}
  end

  # "Medium: sold out · Large: 3 left", at most three, for the live note,
  # in `locale` (each market's room gets its own)
  static def describe(changes, locale = "en")
    separator = locale == "fr" ? " : " : ": "
    parts = changes.first(3).map do |change|
      level = change["level"]
      left = if level["quantity"].nil?
        I18n.translate("product.in_stock", locale).downcase
      else
        I18n.translate("product.left", locale).replace("{count}", str(level["quantity"]))
      end
      sold_out = I18n.translate("product.sold_out", locale).downcase
      change["title"] + separator + (level["available"] ? left : sold_out)
    end
    parts.push(I18n.translate("product.more", locale).replace("{count}", str(changes.length - 3))) if changes.length > 3
    parts.join(" · ")
  end

  # A webhook variant's level. Untracked stock, or a variant that keeps
  # selling when out ("continue"), is always available.
  static def level_from_webhook(variant)
    tracked = variant["inventory_management"].present?
    quantity = variant["inventory_quantity"].to_s.to_i
    available = !tracked || quantity > 0 || variant["inventory_policy"] == "continue"
    {"available": available, "quantity": tracked ? quantity : nil}
  end

  # The product's variants for the buy box: id, title, prices, and the
  # level, the latest webhook's when there is one.
  static def variants(product)
    product["variants"]["nodes"].map do |variant|
      level = Cache.get("stock:" + variant["id"]) rescue nil
      {
        "id": variant["id"],
        "title": variant["title"],
        "sku": variant["sku"],
        "price": variant["price"],
        "compareAtPrice": variant["compareAtPrice"],
        "available": level.nil? ? variant["availableForSale"] : level["available"],
        "quantity": level.nil? ? variant["quantityAvailable"] : level["quantity"]
      }
    end
  end

  # Every level reported lately, by variant GID, with `levels` added: what
  # live product pages lay over the variants they mounted with. Bounded, so
  # the live state stays small; a page reload reads the per-variant entries.
  static def remember_live(levels)
    live = this.live_levels
    levels.each do |gid, level|
      live[gid] = level
    end
    if live.length > this.LIVE_MAX
      kept = {}
      live.keys().last(this.LIVE_MAX).each do |gid|
        kept[gid] = live[gid]
      end
      live = kept
    end
    Cache.set(this.LIVE_KEY, live, this.LEVEL_TTL) rescue nil
    live
  end

  # The live room of a product's page. Room names keep letters, digits, "-"
  # and "_", 64 at most: the page and the webhook both name it through here.
  # One room per market ("CA-fr"): a room renders once for all its visitors,
  # so its prices and words are that market's.
  static def room(handle, market = "")
    clean = fn(text) { Regex.replace_all("[^A-Za-z0-9_-]", text.to_s, "") }
    suffix = market.to_s.blank? ? "" : "-" + clean(market)
    name = "product-" + clean(handle)
    name.substring(0, 64 - suffix.length) + suffix
  end

  static def live_levels
    live = Cache.get(this.LIVE_KEY) rescue nil
    live ?? {}
  end
end
