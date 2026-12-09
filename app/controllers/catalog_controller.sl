# Collections, product pages and search: catalog reads, cached in Shopify

class CatalogController < Controller
  static {
    this.layout = "application"
  }

  # GET /collections/:handle?opt=Size:Small|Color:Green&min=&max=&stock=1&sort=
  # The no-JS filter form sends opt[Size][]=Small; the live "filters" view
  # (live#filters) takes over the same markup once its socket is up.
  def collection
    @choice = CollectionFilters.choice(params)
    @filtered = CollectionFilters.load(params["handle"], @choice)
    halt(404, I18n.translate("filters.not_found")) if @filtered.nil?

    @collection = @filtered
    @title = @filtered["title"]
    @description = @filtered["description"]
    query = CollectionFilters.query_of(@choice)
    @mount_url = "/live/socket/filters?handle=#{url_encode(params["handle"])}"
    + (query.blank? ? "" : "&" + query)
  end

  # GET /products/:handle
  def product
    @product = Shopify.product(params["handle"])
    halt(404, I18n.translate("product.not_found")) if @product.nil?

    @variants = Stock.variants(@product)
    @first_available = @variants.find { |variant| variant["available"] }
    @market = Market.key
    @stock_room = Stock.room(@product["handle"], @market)
    @og_type = "product"
    @title = @product["title"]
    @description = @product["description"]
    @og_image = @product.dig("featuredImage", "url")
  end

  # GET /search?q=
  def search
    @term = params["q"].to_s.trim
    @products = @term.blank? ? [] : Shopify.search(@term)
    @title = @term.blank? ? "Search" : "Search: #{@term}"
  end
end
