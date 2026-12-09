# ============================================================================
# Market from the query string (global)
# ============================================================================
#
# `?country=FR&locale=fr` on any page picks the shopper's market for this
# request and the next ones (Market keeps it in the session): the links the
# hreflang alternates and the sitemap give, a shared link to a market's page.
# A country the shop does not sell to, or a language the app does not ship,
# is ignored. The country selector in the header posts to /localization.
#
# ============================================================================

# order: 10
# global_only: true

def market_from_query(req)
  query = req["query"] ?? {}
  country = query["country"].to_s
  locale = query["locale"].to_s
  return req if country.blank? && locale.blank?

  CartStore.relocate if Market.choose(country, locale)
  req
end
