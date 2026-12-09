# What crawlers read: robots.txt and the sitemap of every collection and
# product, each page with its alternates in the app's languages.

class SeoController < Controller
  # GET /robots.txt
  def robots
    body = "User-agent: *\nAllow: /\nDisallow: /cart\nDisallow: /checkout\nDisallow: /live/\n\n"
    + "Sitemap: #{Site.url("/sitemap.xml")}\n"
    {
      "status": 200,
      "headers": {"Content-Type": "text/plain; charset=utf-8"},
      "body": body
    }
  end

  # GET /sitemap.xml
  def sitemap
    data = Shopify.sitemap
    entries = [{"path": "/", "updated": nil}]
    for collection in data["collections"]["nodes"]
      entries.push({"path": "/collections/#{collection["handle"]}", "updated": collection["updatedAt"]})
    end
    for product in data["products"]["nodes"]
      entries.push({"path": "/products/#{product["handle"]}", "updated": product["updatedAt"]})
    end
    {
      "status": 200,
      "headers": {"Content-Type": "application/xml; charset=utf-8", "Cache-Control": "public, max-age=3600"},
      "body": @_sitemap_xml(entries)
    }
  end

  private

  def _sitemap_xml(entries)
    urls = entries.map { |entry| @_url_xml(entry) }.join("")
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    + "<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\" xmlns:xhtml=\"http://www.w3.org/1999/xhtml\">\n"
    + urls
    + "</urlset>\n"
  end

  def _url_xml(entry)
    path = entry["path"]
    alternates = Market.LOCALES.keys.map do |locale|
      "    <xhtml:link rel=\"alternate\" hreflang=\"#{locale}\" href=\"#{@_xml(Site.localized(path, locale))}\"/>\n"
    end.join("")
    updated = entry["updated"].to_s
    lastmod = updated.blank? ? "" : "    <lastmod>#{@_xml(updated)}</lastmod>\n"
    "  <url>\n    <loc>#{@_xml(Site.url(path))}</loc>\n" + lastmod + alternates + "  </url>\n"
  end

  def _xml(text)
    text.to_s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")
  end
end
