# Customer accounts through Shopify's Customer Account API (CustomerAccount):
# sign-in (OAuth 2.0 + PKCE), the account page, an order, the profile, and
# sign-out. Addresses are AddressesController's.

class AccountController < Controller
  static {
    this.layout = "application"
    this.before_action(:show, :order, :profile, :update_profile) = fn(req) {
      return redirect("/account/login") unless CustomerAccount.signed_in?

      req
    }
  }

  # GET /account/login
  def login
    @title = I18n.translate("account.sign_in")
    return render("account/unavailable", {}, {"status": 503}) unless CustomerAccount.configured?
    return redirect("/account") if CustomerAccount.signed_in?

    origin = Site.origin(req)
    try
      redirect_external(CustomerAccount.authorize_url(origin, origin + "/account/authorize", Market.locale))
    catch CustomerAccountError e
      @_failed(e, 502)
    end
  end

  # GET /account/authorize (Shopify's redirect back, ?code=&state=)
  def authorize
    try
      CustomerAccount.complete(params)
    catch CustomerAccountError e
      CustomerAccount.forget
      return @_failed(e, 400)
    end

    Session.regenerate
    # The cart, if any, becomes the customer's; the account page this
    # redirects to reads their name for the header
    unless Session.get("cart_id").nil?
      token = CustomerAccount.access_token
      CartStore.identify(token) unless token.nil?
    end
    Session.flash("notice", I18n.translate("account.signed_in"))
    redirect("/account")
  end

  # POST /account/logout
  def sign_out
    id_token = Session.get("customer_id_token").to_s
    Session.flash("notice", I18n.translate("account.signed_out"))
    CustomerAccount.forget
    return redirect("/") if id_token.blank? || !CustomerAccount.configured?

    try
      redirect_external(CustomerAccount.logout_url(id_token, Site.origin(req) + "/"))
    catch CustomerAccountError e
      redirect("/")
    end
  end

  # GET /account
  def show
    @title = I18n.translate("account.title")
    try
      @customer = CustomerAccount.customer
    catch CustomerAccountError e
      return @_failed(e, 502)
    end
    Session.set("customer_name", @_name_of(@customer))
    @orders = @customer["orders"]["nodes"]
    default_id = @customer["defaultAddress"]&.id
    @default_address = @customer["addresses"]["nodes"].find { |address| address["id"] == default_id }
  end

  # GET /account/orders/:id
  def order
    id = params["id"].to_s
    halt(404, I18n.translate("account.no_order")) if id.match("^[0-9]+$").blank?

    try
      @order = CustomerAccount.order("gid://shopify/Order/#{id}")
    catch CustomerAccountError e
      return @_failed(e, 502)
    end
    halt(404, I18n.translate("account.no_order")) if @order.nil?

    @title = I18n.translate("account.order_title").replace("{name}", @order["name"].to_s)
    @lines = @order["lineItems"]["nodes"]
  end

  # GET /account/profile
  def profile
    @title = I18n.translate("account.profile")
    try
      @customer = CustomerAccount.customer
    catch CustomerAccountError e
      return @_failed(e, 502)
    end
    @first_name = @customer["firstName"].to_s
    @last_name = @customer["lastName"].to_s
  end

  # POST /account/profile
  def update_profile
    @first_name = params["first_name"].to_s.trim
    @last_name = params["last_name"].to_s.trim
    try
      customer = CustomerAccount.customer_update({
        "firstName": @first_name,
        "lastName": @last_name
      })
      Session.set("customer_name", @_name_of(customer))
    catch CustomerAccountError e
      return @_failed(e, 422) unless CustomerAccount.signed_in?

      @title = I18n.translate("account.profile")
      @error = e.message
      return render("account/profile", {}, {"status": 422})
    end
    Session.flash("notice", I18n.translate("account.profile_saved"))
    redirect("/account")
  end

  private

  def _name_of(customer)
    first = customer["firstName"].to_s
    first.blank? ? I18n.translate("account.title") : first
  end

  # The friendly error page. A refresh that failed signed the customer out:
  # the page then offers to sign in again.
  def _failed(error, status)
    print("[account] #{error.message}")
    @title = I18n.translate("account.error_title")
    @expired = !CustomerAccount.signed_in?
    render("account/error", {}, {"status": @expired && status != 400 ? 401 : status})
  end
end
