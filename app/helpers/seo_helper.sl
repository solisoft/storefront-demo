# Structured data (schema.org JSON-LD) for search engines, and the hreflang
# alternates of a page.

# A <script type="application/ld+json"> holding `data`; "</" is escaped so a
# product text cannot close the script
def json_ld(data)
  "<script type=\"application/ld+json\">" + json_stringify(data).replace("</", "<\\/") + "</script>"
end

# A product with an offer per variant, in the market's currency
def product_ld(product, variants)
  image = product.dig("featuredImage", "url")
  url = absolute_url("/products/#{product["handle"]}")
  offers = variants.map do |variant|
    offer = {
      "@type": "Offer",
      "url": url,
      "price": variant.dig("price", "amount").to_s,
      "priceCurrency": variant.dig("price", "currencyCode").to_s,
      "availability": variant["available"] ? "https://schema.org/InStock" : "https://schema.org/OutOfStock",
      "itemCondition": "https://schema.org/NewCondition"
    }
    offer["sku"] = variant["sku"] if variant["sku"].present?
    offer
  end
  data = {
    "@context": "https://schema.org",
    "@type": "Product",
    "name": product["title"],
    "description": product["description"].to_s,
    "url": url,
    "offers": offers
  }
  data["image"] = image unless image.blank?
  if product["vendor"].present?
    data["brand"] = {"@type": "Brand", "name": product["vendor"]}
  end
  sku = variants.first&.sku
  data["sku"] = sku if sku.present?
  data
end

# Home > … > the page: [[name, path], …]
def breadcrumbs_ld(trail)
  items = trail.each_with_index.map do |step, index|
    {
      "@type": "ListItem",
      "position": index + 1,
      "name": step[0],
      "item": absolute_url(step[1])
    }
  end
  {
    "@context": "https://schema.org",
    "@type": "BreadcrumbList",
    "itemListElement": items
  }
end

# The shop, and the site's search box (Google's sitelinks search box)
def home_ld(shop)
  [
    {
      "@context": "https://schema.org",
      "@type": "Organization",
      "name": shop["name"],
      "url": absolute_url("/")
    },
    {
      "@context": "https://schema.org",
      "@type": "WebSite",
      "name": shop["name"],
      "url": absolute_url("/"),
      "potentialAction": {
        "@type": "SearchAction",
        "target": absolute_url("/search?q={search_term_string}"),
        "query-input": "required name=search_term_string"
      }
    }
  ]
end
