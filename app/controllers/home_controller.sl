# The shop's front page

class HomeController < Controller
  static {
    this.layout = "application"
  }

  # GET /
  def index
    data = Shopify.home
    @shop = data["shop"]
    @title = @shop["name"]
    @description = @shop["description"]
    @collections = data["collections"]["nodes"]
    @products = data["products"]["nodes"]
    @colourways = Colourways.family(@products)
  end

  # GET /health
  def health
    render_json({"status": "ok"})
  end
end
