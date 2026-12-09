# The signed-in customer's addresses (Customer Account API): list, create,
# update, delete, set the default. Plain forms with a CSRF token: they work
# without JavaScript. The address id travels in a hidden field, whole, as
# Shopify gives it.

class AddressesController < Controller
  static FIELDS = {
    "first_name": "firstName",
    "last_name": "lastName",
    "company": "company",
    "address1": "address1",
    "address2": "address2",
    "city": "city",
    "zone_code": "zoneCode",
    "territory_code": "territoryCode",
    "zip": "zip",
    "phone": "phoneNumber"
  }

  static {
    this.layout = "application"
    this.before_action = fn(req) {
      return redirect("/account/login") unless CustomerAccount.signed_in?

      req
    }
  }

  # GET /account/addresses
  def index
    @_list({})
  end

  # POST /account/addresses
  def create
    draft = @_address_input
    try
      CustomerAccount.address_create(draft, params["default"] == "1")
    catch CustomerAccountError e
      return @_refused(e, draft)
    end
    Session.flash("notice", I18n.translate("addresses.created"))
    redirect("/account/addresses")
  end

  # POST /account/addresses/update
  def update
    try
      CustomerAccount.address_update(@_address_id, @_address_input, params["default"] == "1")
    catch CustomerAccountError e
      return @_back_with(e)
    end
    Session.flash("notice", I18n.translate("addresses.updated"))
    redirect("/account/addresses")
  end

  # POST /account/addresses/default
  def make_default
    try
      CustomerAccount.address_update(@_address_id, nil, true)
    catch CustomerAccountError e
      return @_back_with(e)
    end
    Session.flash("notice", I18n.translate("addresses.made_default"))
    redirect("/account/addresses")
  end

  # POST /account/addresses/delete
  def destroy
    try
      CustomerAccount.address_delete(@_address_id)
    catch CustomerAccountError e
      return @_back_with(e)
    end
    Session.flash("notice", I18n.translate("addresses.deleted"))
    redirect("/account/addresses")
  end

  private

  def _address_id
    params["address_id"].to_s
  end

  # The form's fields as a CustomerAddressInput
  def _address_input
    input = {}
    for field in AddressesController.FIELDS.keys
      input[AddressesController.FIELDS[field]] = params[field].to_s.trim
    end
    input["territoryCode"] = input["territoryCode"].upcase
    input["zoneCode"] = input["zoneCode"].upcase
    input
  end

  def _list(draft, status = 200)
    @title = I18n.translate("addresses.title")
    try
      customer = CustomerAccount.customer
    catch CustomerAccountError e
      return @_failed(e)
    end
    @addresses = customer["addresses"]["nodes"]
    @default_id = customer["defaultAddress"]&.id
    @countries = Market.countries
    @draft = draft
    render("addresses/index", {}, {"status": status})
  end

  # A refused create shows the form again, filled in, with Shopify's reason
  def _refused(error, draft)
    return @_failed(error) unless CustomerAccount.signed_in?

    @error = error.message
    @_list(draft, 422)
  end

  def _back_with(error)
    return @_failed(error) unless CustomerAccount.signed_in?

    Session.flash("error", error.message)
    redirect("/account/addresses")
  end

  def _failed(error)
    print("[account] #{error.message}")
    @title = I18n.translate("account.error_title")
    @expired = !CustomerAccount.signed_in?
    render("account/error", {}, {"status": @expired ? 401 : 502})
  end
end
