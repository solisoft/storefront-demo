# A collection page's filters: what the shopper chose ("a choice"), read from
# a query string, written back to one, sent to Shopify as ProductFilter
# inputs, and applied to the products.
#
# A choice: {"options": {"Size": ["Small"]}, "min": "", "max": "",
# "stock": false, "sort": "best"}. The query string carries it compactly
# (`?opt=Size:Small|Color:Green&min=10&max=50&stock=1&sort=price-asc`), the
# form the live view's mount URL and the address bar use. The no-JS form posts
# `opt[Size][]=Small` instead; both read the same.
#
# The filters go to Shopify, which applies them on a shop with Search &
# Discovery filters. mock.shop ignores them and offers no facets, so the
# products are filtered here too (a no-op on what a shop already filtered),
# and the facets are counted from the collection's products when the shop
# offers none.
class CollectionFilters
  # key => [Shopify sortKey, reverse, label]
  SORTS = {
    "best": ["BEST_SELLING", false, "Best selling"],
    "price-asc": ["PRICE", false, "Price: low to high"],
    "price-desc": ["PRICE", true, "Price: high to low"],
    "newest": ["CREATED", true, "Newest"]
  }

  static def blank
    {
      "options": {},
      "min": "",
      "max": "",
      "stock": false,
      "sort": "best"
    }
  end

  # The choice a request's or a mount URL's params name
  static def choice(params)
    sort = params["sort"].to_s
    {
      "options": CollectionFilters.options_of(params["opt"]),
      "min": CollectionFilters.amount(params["min"]),
      "max": CollectionFilters.amount(params["max"]),
      "stock": ["1", "true", "on"].includes?(params["stock"].to_s),
      "sort": CollectionFilters.SORTS.has_key(sort) ? sort : "best"
    }
  end

  # {"Size": ["Small"]} from "Size:Small|Color:Green" or from the form's
  # opt[Size][]=Small hash
  static def options_of(raw)
    options = {}
    return options if raw.nil?

    if type(raw) == "hash"
      raw.each do |name, values|
        picked = (type(values) == "array" ? values : [values]).map { |value| value.to_s }.filter do |value|
          value.present?
        end
        options[name.to_s] = picked.uniq if picked.any?
      end
      return options
    end

    raw.to_s.split("|").each do |pair|
      at = pair.index_of(":")
      next if at < 1

      name = pair.substring(0, at)
      value = pair.substring(at + 1, pair.length)
      next if value.blank?

      options[name] = (options[name] ?? []).push(value).uniq
    end
    options
  end

  # A price bound as the form shows it: digits (and cents) or ""
  static def amount(raw)
    text = raw.to_s.trim
    text.match("^[0-9]{1,7}(\\.[0-9]{1,2})?$").nil? ? "" : text
  end

  # The compact query string of a choice, defaults left out ("" for none)
  static def query_of(choice)
    parts = []
    pairs = []
    choice["options"].each do |name, values|
      values.each do |value|
        pairs.push("#{name}:#{value}")
      end
    end
    parts.push("opt=" + url_encode(pairs.join("|"))) if pairs.any?
    parts.push("min=" + choice["min"]) if choice["min"].present?
    parts.push("max=" + choice["max"]) if choice["max"].present?
    parts.push("stock=1") if choice["stock"]
    parts.push("sort=" + choice["sort"]) if choice["sort"] != "best"
    parts.join("&")
  end

  # The choice with one option value added, or taken away if it was there
  static def toggle(choice, name, value)
    options = choice["options"].merge({})
    values = options[name] ?? []
    values = values.includes?(value) ? values.filter { |picked| picked != value } : values + [value]
    if values.empty?
      options.delete(name)
    else
      options[name] = values
    end
    choice.merge({"options": options})
  end

  # No filter left; the sort stays
  static def clear(choice)
    CollectionFilters.blank.merge({"sort": choice["sort"]})
  end

  static def active?(choice)
    choice["options"].any? || choice["min"].present? || choice["max"].present? || choice["stock"]
  end

  # ProductFilter inputs for the Storefront API
  static def shopify_filters(choice)
    filters = []
    choice["options"].each do |name, values|
      values.each do |value|
        filters.push({"variantOption": {
          "name": name,
          "value": value
        }})
      end
    end
    price = {}
    price["min"] = choice["min"].to_f if choice["min"].present?
    price["max"] = choice["max"].to_f if choice["max"].present?
    filters.push({"price": price}) if price.any?
    filters.push({"available": true}) if choice["stock"]
    filters
  end

  # What a collection page shows for a choice; nil for an unknown collection.
  # {"handle", "title", "description", "products", "count", "facets",
  #  "price_floor", "price_ceiling", "error"}
  static def load(handle, choice)
    sort = CollectionFilters.SORTS[choice["sort"]]
    everything = Shopify.collection_products(handle, [], sort[0], sort[1])
    return nil if everything.nil?

    all_products = everything["products"]["nodes"]
    products = all_products
    if CollectionFilters.active?(choice)
      filtered = Shopify.collection_products(handle, CollectionFilters.shopify_filters(choice), sort[0], sort[1])
      products = filtered.nil? ? [] : filtered["products"]["nodes"]
    end
    products = products.filter { |product| CollectionFilters.matches?(product, choice) }

    prices = all_products.map { |product| CollectionFilters.price_of(product) }
    {
      "handle": everything["handle"],
      "title": everything["title"],
      "description": everything["description"],
      "products": products,
      "count": products.length,
      "facets": CollectionFilters.facets(everything["products"]["filters"] ?? [], all_products, choice),
      "price_floor": prices.empty? ? 0 : prices.min.floor,
      "price_ceiling": prices.empty? ? 0 : prices.max.ceil,
      "error": nil
    }
  end

  static def price_of(product)
    product.dig("priceRange", "minVariantPrice", "amount").to_s.to_f
  end

  # Does a product pass the choice (values of one option: any; options: all)
  static def matches?(product, choice)
    return false if choice["stock"] && product["availableForSale"] == false

    price = CollectionFilters.price_of(product)
    return false if choice["min"].present? && price < choice["min"].to_f
    return false if choice["max"].present? && price > choice["max"].to_f

    offered = CollectionFilters.option_values(product)
    choice["options"].all? { |name, values| CollectionFilters.offers_any?(offered[name] ?? [], values) }
  end

  static def offers_any?(offered, values)
    values.any? { |value| offered.includes?(value) }
  end

  # {"Size": ["Small", …]} of a product
  static def option_values(product)
    offered = {}
    (product["options"] ?? []).each do |option|
      offered[option["name"]] = (option["optionValues"] ?? []).map { |value| value["name"] }
    end
    offered
  end

  # [{"name": "Size", "values": [{"value", "count", "selected"}]}]: the shop's
  # variant-option facets when it offers some, else counted from the products
  static def facets(shop_filters, products, choice)
    from_shop = CollectionFilters.shop_facets(shop_filters)
    counts = from_shop.any? ? from_shop : CollectionFilters.counted_facets(products)
    counts.keys.map do |name|
      values = CollectionFilters.ordered(counts[name].keys).map do |value|
        {
          "value": value,
          "count": counts[name][value],
          "selected": (choice["options"][name] ?? []).includes?(value)
        }
      end
      {"name": name, "values": values}
    end.filter { |facet| facet["values"].length > 1 }
  end

  # Words in the order the products list them (Small, Medium, Large), then
  # numbers (shoe sizes) from the smallest: the same whatever the sort
  static def ordered(values)
    numbers = values.filter { |value| !value.match("^[0-9]+(\\.[0-9]+)?$").nil? }
    words = values.filter { |value| !numbers.includes?(value) }
    words + numbers.sort_by { |value| value.to_f }
  end

  # {"Size": {"Small": 3}} from the shop's LIST filters whose input is a variantOption
  static def shop_facets(shop_filters)
    counts = {}
    shop_filters.each do |filter|
      (filter["values"] ?? []).each do |entry|
        input = json_parse(entry["input"].to_s) rescue nil
        option = input&.variantOption
        next if option.nil?

        seen = counts[option["name"]] ?? {}
        seen[option["value"]] = entry["count"]
        counts[option["name"]] = seen
      end
    end
    counts
  end

  # {"Size": {"Small": 3}}: how many products offer each option value
  static def counted_facets(products)
    counts = {}
    products.each do |product|
      CollectionFilters.option_values(product).each do |name, values|
        seen = counts[name] ?? {}
        values.each do |value|
          seen[value] = (seen[value] ?? 0) + 1
        end
        counts[name] = seen
      end
    end
    counts
  end
end
