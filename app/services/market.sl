# The shopper's market: the country Shopify prices and stocks for, and the
# language the store speaks.
#
# The country comes from the shop's own list (Storefront `localization`):
# Shopify answers prices in that country's currency when the shop sells there.
# The language is the request's locale (Soli I18n: the session's "locale",
# then the cookie, then Accept-Language), from the locales the app ships.
# Every Storefront query is sent `@inContext(country:, language:)`, so a shop
# with Markets answers translated content and local prices; the cache keys
# follow, since the directive is part of the query.
#
# Both are kept in the session. `?country=CA&locale=fr` on any page sets them
# too (app/middleware/market.sl): a link to a market's page, the hreflang
# alternates.
class Market
  # The app's languages: code => name in that language
  static LOCALES = {"en": "English", "fr": "Français"}

  # Country names when the shop answers none (mock.shop answers "")
  static COUNTRY_NAMES = {
    "CA": "Canada",
    "US": "United States",
    "FR": "France",
    "GB": "United Kingdom",
    "DE": "Germany",
    "JP": "Japan",
    "AU": "Australia"
  }

  # The countries the shop sells to: [{"code", "name", "currency", "languages"}]
  static def countries
    localization = Shopify.localization
    return [] if localization.nil?

    (localization["availableCountries"] ?? []).map do |country|
      code = country["isoCode"].to_s
      name = country["name"].to_s
      {
        "code": code,
        "name": name.blank? ? (Market.COUNTRY_NAMES[code] ?? code) : name,
        "currency": country.dig("currency", "isoCode"),
        "languages": (country["availableLanguages"] ?? []).map { |language| language["isoCode"] }
      }
    end
  end

  # The shop's own default country, then CA
  static def default_country
    configured = getenv("SHOPIFY_COUNTRY").to_s.upcase
    return configured if Market.code?(configured)

    shop_country = Shopify.localization&.dig("country", "isoCode").to_s
    Market.code?(shop_country) ? shop_country : "CA"
  end

  # The session's country, when the shop sells there
  static def country
    chosen = Session.get("country").to_s
    return chosen if chosen.present? && Market.sells_to?(chosen)

    Market.default_country
  end

  # The session's language first: a live view's socket may resolve another
  # locale than the page's (it starts from Accept-Language)
  static def locale
    chosen = Session.get("locale").to_s
    return chosen if Market.LOCALES.has_key(chosen)

    current = I18n.locale().to_s
    Market.LOCALES.has_key(current) ? current : "en"
  end

  # The Storefront LanguageCode: the locale's, when the shop offers it in the
  # country, else the country's first language (the shop has no other text)
  static def language
    wanted = Market.locale.upcase
    found = Market.countries.find { |country| country["code"] == Market.country }
    offered = found.nil? ? [] : found["languages"]
    return wanted if offered.empty? || offered.includes?(wanted)

    offered.first
  end

  # The directive every Storefront query carries. Both values are checked
  # codes: they are written into the query text.
  static def directive
    country = Market.country
    language = Market.language.to_s
    language = "EN" unless Regex.matches("^[A-Z]{2}(_[A-Z]{2})?$", language)
    country = "CA" unless Market.code?(country)
    "@inContext(country: #{country}, language: #{language})"
  end

  # Sets the session's country and language (either may be blank: kept).
  # True when the country changed, so the cart follows it.
  static def choose(country, locale)
    language = locale.to_s.downcase
    if Market.LOCALES.has_key(language)
      Session.set("locale", language)
      I18n.set_locale(language)
    end

    code = country.to_s.upcase
    return false if code.blank? || !Market.sells_to?(code) || code == Market.country

    Session.set("country", code)
    true
  end

  # "CA-fr": names the live rooms of one market (one render per market)
  static def key
    "#{Market.country}-#{Market.locale}"
  end

  # A key's country and language ({"country": "CA", "locale": "fr"} for
  # "CA-fr"); nil for a key that is not a country and a language the app ships
  static def parse_key(key)
    parts = key.to_s.split("-")
    return nil unless parts.length == 2 && Market.code?(parts[0]) && Market.LOCALES.has_key(parts[1])

    {"country": parts[0], "locale": parts[1]}
  end

  # Every market's key: the rooms a stock change updates
  static def keys
    codes = Market.countries.map { |country| country["code"] }
    codes = [Market.default_country] if codes.empty?
    keys = []
    for code in codes
      for locale in Market.LOCALES.keys
        keys.push("#{code}-#{locale}")
      end
    end
    keys
  end

  static def sells_to?(code)
    Market.code?(code) && Market.countries.any? { |country| country["code"] == code }
  end

  static def code?(code)
    Regex.matches("^[A-Z]{2}$", code.to_s)
  end
end
