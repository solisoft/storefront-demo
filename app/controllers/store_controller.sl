# The shop's pages: the layout, and the shop's own 404 page. No actions: the
# page controllers inherit from it.

class StoreController < Controller
  static {
    this.layout = "application"
  }

  private

  # The shop's 404 page (app/views/errors/404.html.slv), in the shopper's
  # language. `halt(404, …)` would answer a bare text instead.
  def _not_found
    render("errors/404", {
      "status": 404,
      "message": "Not Found",
      "request_id": nil
    }, {"layout": false, "status": 404})
  end
end
