# Routes: a headless Shopify storefront

get("/", "home#index")
get("/health", "home#health")
get("/robots.txt", "seo#robots")
get("/sitemap.xml", "seo#sitemap")
post("/localization", "localization#update")

get("/collections/:handle", "catalog#collection")
get("/products/:handle", "catalog#product")
get("/search", "catalog#search")

get("/cart", "cart#show")
post("/cart/lines", "cart#add")
post("/cart/lines/update", "cart#update")
post("/cart/lines/remove", "cart#remove")
get("/checkout", "cart#checkout")

# Customer accounts (Shopify Customer Account API, OAuth 2.0 + PKCE)
get("/account/login", "account#login")
get("/account/authorize", "account#authorize")
post("/account/logout", "account#sign_out")
get("/account", "account#show")
get("/account/orders/:id", "account#order")
get("/account/profile", "account#profile")
post("/account/profile", "account#update_profile")
get("/account/addresses", "addresses#index")
post("/account/addresses", "addresses#create")
post("/account/addresses/update", "addresses#update")
post("/account/addresses/default", "addresses#make_default")
post("/account/addresses/delete", "addresses#destroy")

post("/webhooks/shopify", "webhooks#shopify")

# Live views (app/controllers/live_controller.sl)
router_live("stock", "live#stock")
router_live("cart", "live#cart")
router_live("search", "live#search")
router_live("filters", "live#filters")
# One shared stock view per product: every visitor of a product joins its room
live_rooms("stock")
