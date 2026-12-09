# The header's search-as-you-type suggestions: a few products for a term, as
# small hashes the live "search" view renders (not the raw GraphQL nodes).
class SearchResults
  MAX = 6
  MIN_LENGTH = 2

  # {"results": [...], "error": nil | message} for a term; no search under
  # MIN_LENGTH characters
  static def suggest(term)
    text = term.to_s.trim
    if text.length < SearchResults.MIN_LENGTH
      return {"results": [], "error": nil}
    end

    try
      nodes = Shopify.search(text) ?? []
      {"results": nodes.first(SearchResults.MAX).map { |node| SearchResults.entry(node) }, "error": nil}
    catch ShopifyError e
      {"results": [], "error": I18n.translate("search.unavailable")}
    end
  end

  static def entry(node)
    image = node["featuredImage"]
    {
      "handle": node["handle"],
      "title": node["title"],
      "image": image&.url,
      "alt": image&.altText ?? node["title"],
      "price": node["priceRange"]["minVariantPrice"]
    }
  end
end
