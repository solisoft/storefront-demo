# Shopify Storefront API client.
#
# Every call is one GraphQL POST. Catalog reads go through Cache (SoliKV) for
# catalog_ttl seconds (SHOPIFY_CACHE_TTL, default 300); cart reads and writes never
# do. Without SHOPIFY_STORE_DOMAIN the app talks to mock.shop, Shopify's public
# demo catalog (no token needed). SHOPIFY_API_URL names a whole endpoint instead:
# the test stub (bin/test), a proxy.

class ShopifyError < Error
end

class Shopify
  static CACHE_PREFIX = "storefront:"

  # Set by specs to aim the client at a local mock server
  static api_url = nil

  # ---- catalog ---------------------------------------------------------
  static def home
    this.query(
      """
      query Home {
        shop { name description }
        collections(first: 6) { nodes { handle title image { url altText } } }
        products(first: 12, sortKey: BEST_SELLING) { nodes { ...Card } }
      }
    """
      + this.card_fragment,
      {},
      this.catalog_ttl
    )
  end

  static def collection(handle)
    this.query(
      """
      query Collection($handle: String!) {
        collection(handle: $handle) {
          handle title description
          image { url altText }
          products(first: 48) { nodes { ...Card } }
        }
      }
    """
      + this.card_fragment,
      {"handle": handle},
      this.catalog_ttl
    )["collection"]
  end

  # A collection's products for a filter and a sort, with the facets the shop
  # offers (Search & Discovery filters; mock.shop answers none and ignores
  # `filters`, CollectionFilters then filters and counts in the app)
  static def collection_products(handle, filters = [], sort_key = "BEST_SELLING", reverse = false)
    this.query(
      """
      query CollectionProducts(
        $handle: String!, $filters: [ProductFilter!], $sortKey: ProductCollectionSortKeys, $reverse: Boolean
      ) {
        collection(handle: $handle) {
          handle title description
          products(first: 48, filters: $filters, sortKey: $sortKey, reverse: $reverse) {
            filters { id label type values { id label count input } }
            nodes { ...Card availableForSale options { name optionValues { name } } }
          }
        }
      }
    """
      + this.card_fragment,
      {
        "handle": handle,
        "filters": filters,
        "sortKey": sort_key,
        "reverse": reverse
      },
      this.catalog_ttl
    )["collection"]
  end

  static def product(handle)
    this.query(
      """
      query Product($handle: String!) {
        product(handle: $handle) {
          id handle title vendor descriptionHtml description
          seo { title description }
          featuredImage { url altText }
          collections(first: 1) { nodes { handle title } }
          images(first: 8) { nodes { url altText } }
          options { name optionValues { name } }
          variants(first: 100) {
            nodes {
              id title sku availableForSale quantityAvailable
              price { amount currencyCode }
              compareAtPrice { amount currencyCode }
              image { url altText }
            }
          }
        }
      }
    """,
      {"handle": handle},
      this.catalog_ttl
    )["product"]
  end

  # The shop's countries, their currencies and languages, and its default
  # country. Sent without @inContext: Market builds the directive from it.
  static def localization
    this.query(
      """
      query Localization {
        localization {
          country { isoCode currency { isoCode } }
          availableCountries {
            isoCode name
            currency { isoCode symbol }
            availableLanguages { isoCode endonymName }
          }
        }
      }
    """,
      {},
      this.catalog_ttl,
      false
    )["localization"]
  end

  # Every product and collection handle, for /sitemap.xml
  static def sitemap
    this.query(
      """
      query Sitemap {
        products(first: 250) { nodes { handle updatedAt } }
        collections(first: 250) { nodes { handle updatedAt } }
      }
    """,
      {},
      this.catalog_ttl
    )
  end

  # Shopify's storefront search (`search`, not `products(query:)`: mock.shop
  # ignores that argument and answers the same products for every term)
  static def search(term)
    this.query(
      """
      query Search($term: String!) {
        search(first: 24, query: $term, types: PRODUCT) { nodes { ...Card } }
      }
    """
      + this.card_fragment,
      {"term": term},
      this.catalog_ttl
    )["search"]["nodes"]
  end

  # ---- cart (never cached: it is the shopper's own) ----------------------
  static def cart(cart_id)
    this.query("""
      query Cart($id: ID!) { cart(id: $id) { ...CartFields } }
    """ + this.cart_fragment, {"id": cart_id})["cart"]
  end

  static def cart_create(variant_id, quantity)
    this.cart_mutation(
      "cartCreate",
      """
      mutation Create($lines: [CartLineInput!], $buyer: CartBuyerIdentityInput) {
        cartCreate(input: { lines: $lines, buyerIdentity: $buyer }) { cart { ...CartFields } userErrors { message } }
      }
    """
      + this.cart_fragment,
      {"lines": [{"merchandiseId": variant_id, "quantity": quantity}], "buyer": this.buyer_identity(Market.country)}
    )
  end

  # The cart's country, when the shopper picks another: Shopify reprices it
  static def cart_relocate(cart_id, country)
    this.cart_buyer_update("Relocate", cart_id, this.buyer_identity(country))
  end

  # Ties the cart to the signed-in customer: Shopify's checkout then knows
  # them (email, addresses). The Customer Account API access token is what
  # the Storefront API takes as `customerAccessToken` (as Hydrogen does).
  static def cart_identify(cart_id, customer_access_token)
    this.cart_buyer_update("Identify", cart_id, {
      "customerAccessToken": customer_access_token,
      "countryCode": Market.country
    })
  end

  # One buyer identity update. `operation` names it (Relocate, Identify):
  # the test stub answers each its own way.
  static def cart_buyer_update(operation, cart_id, buyer)
    this.cart_mutation(
      "cartBuyerIdentityUpdate",
      "mutation " + operation
      + """($cartId: ID!, $buyer: CartBuyerIdentityInput!) {
        cartBuyerIdentityUpdate(cartId: $cartId, buyerIdentity: $buyer) {
          cart { ...CartFields } userErrors { message }
        }
      }
    """
      + this.cart_fragment,
      {"cartId": cart_id, "buyer": buyer}
    )
  end

  # The buyer identity for a country, with the customer's token when one is
  # signed in (a cart made or moved while signed in stays theirs)
  static def buyer_identity(country)
    buyer = {"countryCode": country}
    return buyer unless CustomerAccount.signed_in?

    token = CustomerAccount.access_token
    buyer["customerAccessToken"] = token unless token.nil?
    buyer
  end

  static def cart_add(cart_id, variant_id, quantity)
    this.cart_mutation(
      "cartLinesAdd",
      """
      mutation Add($cartId: ID!, $lines: [CartLineInput!]!) {
        cartLinesAdd(cartId: $cartId, lines: $lines) { cart { ...CartFields } userErrors { message } }
      }
    """
      + this.cart_fragment,
      {"cartId": cart_id, "lines": [{
        "merchandiseId": variant_id,
        "quantity": quantity
      }]}
    )
  end

  static def cart_update(cart_id, line_id, quantity)
    this.cart_mutation(
      "cartLinesUpdate",
      """
      mutation Update($cartId: ID!, $lines: [CartLineUpdateInput!]!) {
        cartLinesUpdate(cartId: $cartId, lines: $lines) { cart { ...CartFields } userErrors { message } }
      }
    """
      + this.cart_fragment,
      {"cartId": cart_id, "lines": [{
        "id": line_id,
        "quantity": quantity
      }]}
    )
  end

  static def cart_remove(cart_id, line_id)
    this.cart_mutation(
      "cartLinesRemove",
      """
      mutation Remove($cartId: ID!, $lineIds: [ID!]!) {
        cartLinesRemove(cartId: $cartId, lineIds: $lineIds) { cart { ...CartFields } userErrors { message } }
      }
    """
      + this.cart_fragment,
      {"cartId": cart_id, "lineIds": [line_id]}
    )
  end

  # ---- cache -----------------------------------------------------------

  # Drops every cached catalog answer (the products/update webhook calls it).
  static def flush_catalog
    keys = Cache.keys rescue []
    # `this` inside a block of a static method raises on the VM (card #1319)
    prefix = this.CACHE_PREFIX
    keys.filter do |key|
      key.starts_with?(prefix)
    end.each do |key|
      Cache.delete(key)
    end
  end

  # ---- transport -------------------------------------------------------

  # True without a real shop configured: the app reads mock.shop, whose
  # checkout cannot open our cart
  static def mock?
    this.endpoint == "https://mock.shop/api"
  end

  # Seconds a catalog answer is served from Cache; 0 turns the cache off
  static def catalog_ttl
    ttl = getenv("SHOPIFY_CACHE_TTL").to_s
    ttl.blank? ? 300 : ttl.to_i
  end

  static def endpoint
    return this.api_url unless this.api_url.nil?

    url = getenv("SHOPIFY_API_URL")
    return url unless url.blank?

    domain = getenv("SHOPIFY_STORE_DOMAIN")
    return "https://mock.shop/api" if domain.blank?

    version = getenv("SHOPIFY_API_VERSION")
    "https://#{domain}/api/#{version.blank? ? "2026-10" : version}/graphql.json"
  end

  # One GraphQL request, in the shopper's market (`in_context`). A positive
  # ttl serves it from Cache when present; the key covers the query text, so
  # each market has its own entries. A cache that is down (no SoliKV) only
  # costs the round trip.
  static def query(gql, variables = {}, ttl = 0, contextual = true)
    gql = this.in_context(gql) if contextual
    key = this.CACHE_PREFIX + Crypto.sha256(this.endpoint + gql + json_stringify(variables))
    if ttl > 0
      hit = Cache.get(key) rescue nil
      return hit unless hit.nil?
    end

    reply = this.post({"query": gql, "variables": variables})
    errors = reply["errors"] ?? []
    throw ShopifyError.new(this.messages(errors)) if errors.any?

    data = reply["data"]
    Cache.set(key, data, ttl) rescue nil if ttl > 0
    data
  end

  # The operation with Market's @inContext directive, before its selection
  # set (the first "{": variable definitions hold none)
  static def in_context(gql)
    return gql if gql.contains("@inContext")

    at = gql.index_of("{")
    return gql if at < 0

    gql.substring(0, at) + Market.directive + " " + gql.substring(at, gql.length)
  end

  # The GraphQL answer to one POST. Every way Shopify can fail to answer (an
  # HTTP error, a timeout, a refused connection, a body that is not JSON) is a
  # ShopifyError, the one failure callers turn into "Shopify is unavailable".
  static def post(body)
    headers = {"Accept": "application/json", "Content-Type": "application/json"}
    token = getenv("SHOPIFY_STOREFRONT_TOKEN")
    headers["X-Shopify-Storefront-Access-Token"] = token unless token.blank?
    let response = nil
    try
      response = HTTP.request("POST", this.endpoint, {
        "headers": headers,
        "timeout": 10
      }, json_stringify(body))
    catch e
      throw ShopifyError.new("Shopify unreachable: #{e}")
    end
    status = response["status"]
    throw ShopifyError.new("Shopify answered HTTP #{status}") unless status >= 200 && status < 300

    reply = json_parse(response["body"]) rescue nil
    throw ShopifyError.new("Shopify answered a body that is not JSON") unless reply.is_a?("hash")

    reply
  end

  # GraphQL errors and userErrors, as one message
  static def messages(errors)
    errors.map { |err| err["message"] }.join("; ")
  end

  static def cart_mutation(name, gql, variables)
    payload = this.query(gql, variables)[name]
    errors = payload["userErrors"] ?? []
    throw ShopifyError.new(this.messages(errors)) if errors.any?

    payload["cart"]
  end

  static def card_fragment
    """
    fragment Card on Product {
      id handle title
      featuredImage { url altText }
      priceRange { minVariantPrice { amount currencyCode } }
      compareAtPriceRange { minVariantPrice { amount currencyCode } }
    }
    """
  end

  static def cart_fragment
    """
    fragment CartFields on Cart {
      id checkoutUrl totalQuantity
      cost { subtotalAmount { amount currencyCode } totalAmount { amount currencyCode } }
      lines(first: 100) {
        nodes {
          id quantity
          cost { totalAmount { amount currencyCode } }
          merchandise {
            ... on ProductVariant {
              id title
              price { amount currencyCode }
              image { url altText }
              product { title handle }
            }
          }
        }
      }
    }
    """
  end
end
