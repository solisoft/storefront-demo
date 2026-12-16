# The signed-in customer's pages (AccountController, AddressesController):
# the error page their Customer Account API failures end on. No actions.

class CustomerController < StoreController
  private

  # The friendly error page. A refresh that failed signed the customer out:
  # the page then offers to sign in again (401), except after a refused
  # sign-in (400), which says so.
  def _failed(error, status = 502)
    print("[account] #{error.message}")
    @title = I18n.translate("account.error_title")
    @expired = !CustomerAccount.signed_in?
    render("account/error", {}, {"status": @expired && status != 400 ? 401 : status})
  end
end
