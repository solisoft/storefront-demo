# One product sold in several colours ("Soft Cotton Hoodie in Jam", "… in
# Ocean"): the home page's hero shows its colourways, each on its own tone.
# Shopify has no such link between products; their titles make it.
class Colourways
  MAX = 6

  # The colour names a garment is often sold in, and the tone each one floods
  # the hero with ("ink": the text on it)
  TONES = {
    "jam": {"tone": "#7a2c3c", "ink": "#ffffff"},
    "clay": {"tone": "#a0634a", "ink": "#ffffff"},
    "ocean": {"tone": "#23557a", "ink": "#ffffff"},
    "violet": {"tone": "#57478a", "ink": "#ffffff"},
    "green": {"tone": "#36573c", "ink": "#ffffff"},
    "black": {"tone": "#232624", "ink": "#ffffff"},
    "navy": {"tone": "#1f2d4d", "ink": "#ffffff"},
    "red": {"tone": "#a12a24", "ink": "#ffffff"},
    "blue": {"tone": "#2c56a0", "ink": "#ffffff"},
    "grey": {"tone": "#6b706c", "ink": "#ffffff"},
    "gray": {"tone": "#6b706c", "ink": "#ffffff"},
    "sand": {"tone": "#d8c7a6", "ink": "#2a2620"},
    "white": {"tone": "#e9ebe6", "ink": "#18201c"}
  }
  FALLBACK = {"tone": "#2f5d46", "ink": "#ffffff"}

  # The largest family of products named "<name> in <colour>", at least two
  # of them: {"name": …, "ways": [{"handle", "title", "colour", "tone", "ink",
  # "image", "alt", "price"}, …]}; nil when the products hold none
  static def family(products)
    families = {}
    for product in products
      parts = product["title"].to_s.match("^(.+) in (.+)$")
      next if parts.blank?

      name = parts[1]
      families[name] = [] unless families.has_key(name)
      families[name].push(Colourways.way(product, parts[2]))
    end
    best = nil
    for name in families.keys
      best = name if families[name].length >= 2 && (best.nil? || families[name].length > families[best].length)
    end
    return nil if best.nil?

    {"name": best, "ways": families[best].first(Colourways.MAX)}
  end

  static def way(product, colour)
    tones = Colourways.TONES[colour.downcase] ?? Colourways.FALLBACK
    image = product["featuredImage"]
    {
      "handle": product["handle"],
      "title": product["title"],
      "colour": colour,
      "tone": tones["tone"],
      "ink": tones["ink"],
      "image": image&.url,
      "alt": image&.altText ?? product["title"],
      "price": product["priceRange"]["minVariantPrice"]
    }
  end
end
