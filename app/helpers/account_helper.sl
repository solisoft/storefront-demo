# Account pages: an order's statuses in the shopper's language

# The first fulfillment's status, "not shipped yet" without one
def fulfillment_status(order)
  nodes = order.dig("fulfillments", "nodes") ?? []
  return I18n.translate("account.unfulfilled") if nodes.empty?

  _status_text(nodes.first["status"])
end

# Shopify's OrderFinancialStatus (PAID, PENDING…)
def payment_status(order)
  _status_text(order["financialStatus"])
end

# A Shopify status enum, translated when the app knows it, else as Shopify
# spells it, in lower case
def _status_text(status)
  key = "account.statuses." + status.to_s.downcase
  text = I18n.translate(key)
  text == key || text.blank? ? status.to_s.downcase.replace("_", " ") : text
end
