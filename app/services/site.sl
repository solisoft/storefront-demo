# The site's public address, for share tags, the canonical link, hreflang
# alternates and the sitemap: from APP_URL (https://myapp.example.com), else
# the first of SOLI_APP_HOSTS over https; never from the request's Host
# header, which the client controls. Without either, paths stay relative.
class Site
  static def url(path)
    base = getenv("APP_URL").to_s
    if base.blank?
      host = getenv("SOLI_APP_HOSTS").to_s.split(",").first.to_s.trim
      base = host.blank? ? "" : "https://" + host
    end
    base = base.substring(0, base.length - 1) if base.ends_with?("/")
    base + path
  end

  # The page in another language: the hreflang alternates' href
  static def localized(path, locale)
    separator = path.contains("?") ? "&" : "?"
    Site.url("#{path}#{separator}locale=#{locale}")
  end

  # The app's own origin for OAuth (redirect URI, the Origin of token
  # requests): APP_URL / SOLI_APP_HOSTS, else the request's host over http, as
  # in development (Shopify only redirects to the callback URLs registered
  # for the client, so a forged Host header leads nowhere)
  static def origin(req)
    configured = Site.url("")
    return configured unless configured.blank?

    "http://" + req["headers"]["host"].to_s
  end
end
