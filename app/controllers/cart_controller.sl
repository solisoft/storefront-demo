# The cart pages: the full cart, and the forms that work without JavaScript.
# With it, the live cart drawer (live#cart) does the same over the socket.
# The cart lives in Shopify; CartStore keeps its id and item count in the
# session. Checkout is Shopify's hosted checkout (a demo page on mock.shop).

class CartController < Controller
  static {
    this.layout = "application"
  }

  # GET /cart
  def show
    @title = I18n.translate("cart.title")
    @shopify_down = false
    @cart = try
      CartStore.current
    catch ShopifyError e
      @shopify_down = true
      nil
    end
    @lines = @cart.nil? ? [] : @cart["lines"]["nodes"]
  end

  # POST /cart/lines
  def add
    variant_id = params["variant_id"].to_s
    return @_back_with_error(I18n.translate("cart.pick_variant")) if variant_id.blank?

    quantity = CartStore.quantity(params["quantity"], 1)
    unless @_shopify_answered?(fn() { CartStore.add(variant_id, quantity) })
      return @_back_with_error(I18n.translate("cart.shopify_down"))
    end

    Session.flash("notice", I18n.translate("cart.added"))
    redirect("/cart")
  end

  # POST /cart/lines/update
  def update
    return redirect("/cart") if Session.get("cart_id").nil?

    line_id = params["line_id"].to_s
    quantity = CartStore.quantity(params["quantity"], 0)
    unless @_shopify_answered?(fn() { CartStore.set_quantity(line_id, quantity) })
      return @_back_with_error(I18n.translate("cart.shopify_down"))
    end

    redirect("/cart")
  end

  # POST /cart/lines/remove
  def remove
    return redirect("/cart") if Session.get("cart_id").nil?

    line_id = params["line_id"].to_s
    unless @_shopify_answered?(fn() { CartStore.set_quantity(line_id, 0) })
      return @_back_with_error(I18n.translate("cart.shopify_down"))
    end

    Session.flash("notice", I18n.translate("cart.removed"))
    redirect("/cart")
  end

  # GET /checkout
  def checkout
    cart_id = Session.get("cart_id")
    cart = nil
    # A statement `try`: a `return` in the `catch` of `x = try …` would only
    # leave the try
    try
      cart = Shopify.cart(cart_id) unless cart_id.nil?
    catch ShopifyError e
      return @_back_with_error(I18n.translate("cart.shopify_down"))
    end
    return @_back_with_error(I18n.translate("cart.empty")) if cart.nil? || cart["totalQuantity"] == 0

    if Shopify.mock?
      @title = I18n.translate("checkout.title")
      @cart = cart
      @lines = cart["lines"]["nodes"]
      return render("cart/checkout")
    end

    redirect_external(cart["checkoutUrl"])
  end

  private

  # Runs a cart change; false when Shopify did not answer (the cart is as it was)
  def _shopify_answered?(change)
    try
      change()
      true
    catch ShopifyError e
      false
    end
  end

  def _back_with_error(message)
    Session.flash("error", message)
    redirect("/cart")
  end
end
