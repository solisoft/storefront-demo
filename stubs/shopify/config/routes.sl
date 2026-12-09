# A stand-in Shopify Storefront API for the app's test servers (bin/test)

post("/graphql", "graphql#answer")
get("/health", "graphql#health")

# Customer Account API (app/controllers/account_controller.sl): discovery,
# OAuth 2.0 + PKCE, logout, and the customer GraphQL endpoint
get("/.well-known/openid-configuration", "account#openid_configuration")
get("/.well-known/customer-account-api", "account#api_discovery")
get("/oauth/authorize", "account#authorize")
post("/oauth/token", "account#token")
get("/oauth/logout", "account#logout")
post("/account/customer/api/graphql", "account#graphql")
# The token endpoint takes a form post from another origin (the app's server)
skip_csrf("/oauth/token")
