# Storefront view helpers: money, Shopify CDN images, the cart badge.

# A Shopify MoneyV2 ({"amount": "105.0", "currencyCode": "CAD"}) in the
# shopper's language: "$105.00 CAD", "105,00 $ CAD". The currency is the one
# Shopify answered, the market's.
def money(price)
  return "" if price.nil?

  cents = (price["amount"].to_f * 100).round
  symbols = {
    "USD": "$",
    "CAD": "$",
    "AUD": "$",
    "EUR": "€",
    "GBP": "£",
    "JPY": "¥"
  }
  code = price["currencyCode"].to_s
  symbol = symbols[code].to_s
  units = cents / 100
  decimals = (cents % 100).to_s.lpad(2, "0")
  return "#{units},#{decimals} #{symbol} #{code}".replace("  ", " ") if I18n.locale() == "fr"

  "#{symbol}#{units}.#{decimals} #{code}"
end

# True when a compare-at price is above the price: the product is on sale
def on_sale?(price, compare_at)
  return false if compare_at.nil? || price.nil?

  compare_at["amount"].to_f > price["amount"].to_f
end

# The Shopify CDN resizes on the fly: ask for the width the layout shows
def sized_image(url, width)
  return "" if url.blank?

  separator = url.contains("?") ? "&" : "?"
  "#{url}#{separator}width=#{width}"
end

# Items in the shopper's cart, kept in the session after each cart change
# so a page render never asks Shopify for it
def cart_count
  Session.get("cart_count") ?? 0
end

# The buy box's variants with the levels live pages received laid over them
def with_live_levels(variants, live_levels)
  return variants if live_levels.nil? || live_levels.empty?

  variants.map do |variant|
    level = live_levels[variant["id"]]
    level.nil? ? variant : variant.merge({
      "available": level["available"],
      "quantity": level["quantity"]
    })
  end
end

# "Sold out", "Only 3 left", "In stock" for one variant, in the request's language
def stock_label(variant)
  return translated("product.sold_out") unless variant["available"]
  return translated("product.in_stock") unless stock_low?(variant)

  translated("product.only_left", {"count": variant["quantity"]})
end

# Few left: ten or fewer, and a count Shopify gave
def stock_low?(variant)
  quantity = variant["quantity"]
  variant["available"] && !quantity.nil? && quantity > 0 && quantity <= 10
end

# "1 product", "3 products" (French: 0 and 1 are singular)
def count_text(key, count)
  one = I18n.locale() == "fr" ? count <= 1 : count == 1
  translated("#{key}_#{one ? "one" : "other"}", {"count": count})
end

# t() for helpers, and for live templates and the partials they render: the
# template builtin t is missing from a live view's renders after an event
# ("Cannot call non-function value"). The key in the current locale, "{name}"
# replaced by values["name"]
def translated(key, values = {})
  text = I18n.translate(key)
  for name in values.keys
    text = text.replace("{#{name}}", values[name].to_s)
  end
  text
end

# A live view's language, from its state: some of its renders follow another
# view's event (the drawer opened by an add to cart) or a webhook. A helper,
# since a live template cannot call I18n itself.
def speak(locale)
  I18n.set_locale(locale) if locale.present?
  ""
end
