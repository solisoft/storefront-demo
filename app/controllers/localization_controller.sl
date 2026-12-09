# The header's country and language selector. A plain form: it works
# without JavaScript, and the page it came from reloads in the new market.

class LocalizationController < Controller
  # POST /localization
  def update
    CartStore.relocate if Market.choose(params["country"], params["locale"])
    redirect(@_back_to(params["return_to"].to_s))
  end

  private

  # Only a path of this site: never "//elsewhere" or a full URL
  def _back_to(path)
    return "/" unless path.starts_with?("/") && !path.starts_with?("//")

    path
  end
end
