# The shopper's cart, for the cart pages and the live cart drawer alike. The cart
# lives in Shopify; the session keeps its id and item count.
class CartStore
  # The session's cart, or nil
  static def current
    cart_id = Session.get("cart_id")
    return nil if cart_id.nil?

    cart = Shopify.cart(cart_id)
    this.remember(cart)
    cart
  end

  # Adds a variant, starting a cart when the session has none (or an expired one)
  static def add(variant_id, quantity)
    cart_id = Session.get("cart_id")
    cart = nil
    try
      cart = Shopify.cart_add(cart_id, variant_id, quantity) unless cart_id.nil?
    catch ShopifyError e
      # an expired or foreign cart id: start a new cart below
      cart = nil
    end
    cart = Shopify.cart_create(variant_id, quantity) if cart.nil?
    this.remember(cart)
    cart
  end

  # Moves the session's cart to the market's country (Shopify reprices it in
  # that country's currency). Nil without a cart; a cart Shopify refuses to
  # move stays as it was.
  static def relocate
    cart_id = Session.get("cart_id")
    return nil if cart_id.nil?

    try
      cart = Shopify.cart_relocate(cart_id, Market.country)
      this.remember(cart)
      cart
    catch ShopifyError e
      nil
    end
  end

  # Hands the session's cart to the customer who just signed in. Nil without
  # a cart; a cart Shopify refuses to tie to them stays as it was.
  static def identify(customer_access_token)
    cart_id = Session.get("cart_id")
    return nil if cart_id.nil?

    try
      cart = Shopify.cart_identify(cart_id, customer_access_token)
      this.remember(cart)
      cart
    catch ShopifyError e
      nil
    end
  end

  # Sets a line's quantity; 0 removes the line. Nil without a cart.
  static def set_quantity(line_id, quantity)
    cart_id = Session.get("cart_id")
    return nil if cart_id.nil?

    cart = if quantity == 0
      Shopify.cart_remove(cart_id, line_id)
    else
      Shopify.cart_update(cart_id, line_id, quantity)
    end
    this.remember(cart)
    cart
  end

  # Keeps the cart's id and count in the session; a vanished cart clears both
  static def remember(cart)
    if cart.nil?
      Session.delete("cart_id")
      Session.delete("cart_count")
    else
      Session.set("cart_id", cart["id"])
      Session.set("cart_count", cart["totalQuantity"])
    end
  end

  # A quantity from a form field, within 0..99
  static def quantity(raw, fallback)
    text = raw.to_s.trim
    return fallback if text.blank?

    [[text.to_i, 0].max, 99].min
  end

  # What the cart drawer shows of a cart (nil: an empty cart)
  static def drawer(cart)
    lines = cart.nil? ? [] : cart["lines"]["nodes"]
    {
      "count": cart.nil? ? 0 : cart["totalQuantity"],
      "subtotal": cart.nil? ? nil : cart["cost"]["subtotalAmount"],
      "lines": lines.map { |line| CartStore.drawer_line(line) }
    }
  end

  static def drawer_line(line)
    variant = line["merchandise"]
    product = variant["product"]
    {
      "id": line["id"],
      "quantity": line["quantity"],
      "title": product["title"],
      "handle": product["handle"],
      "option": variant["title"] == "Default Title" ? nil : variant["title"],
      "image": variant["image"]&.url,
      "alt": variant["image"]&.altText ?? product["title"],
      "price": variant["price"],
      "total": line["cost"]["totalAmount"]
    }
  end
end
