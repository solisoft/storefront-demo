# Shopify Customer Account API: sign-in with OAuth 2.0 + PKCE, as a public
# client (no secret), the way Hydrogen's customer account handlers do it.
#
# Configuration (env):
#   SHOPIFY_CUSTOMER_ACCOUNT_CLIENT_ID  the Headless channel's Customer Account
#                                       API client id (public client)
#   SHOPIFY_SHOP_DOMAIN                 the shop's domain, where discovery is
#                                       answered (falls back to SHOPIFY_STORE_DOMAIN)
#   SHOPIFY_CUSTOMER_ACCOUNT_URL        a whole base URL instead of
#                                       https://<domain>: the stub (bin/test,
#                                       README), a proxy
#
# Discovery (/.well-known/openid-configuration and
# /.well-known/customer-account-api) gives the authorize, token and logout
# endpoints and the GraphQL endpoint. The session keeps the PKCE verifier,
# state and nonce between /account/login and /account/authorize, then the
# tokens and their expiry; an access token about to expire is refreshed first.

class CustomerAccountError < Error
end

class CustomerAccount
  static SCOPE = "openid email customer-account-api:full"
  static DISCOVERY_TTL = 3600

  # Refresh a token this many seconds before it expires
  static EXPIRY_MARGIN = 60

  # Set by specs to aim discovery at a local mock server
  static base = nil
  static SESSION_KEYS = [
    "customer_access_token",
    "customer_refresh_token",
    "customer_id_token",
    "customer_expires_at",
    "customer_name",
    "customer_origin"
  ]

  # ---- configuration ---------------------------------------------------
  static def client_id
    getenv("SHOPIFY_CUSTOMER_ACCOUNT_CLIENT_ID").to_s
  end

  # Where discovery is answered: SHOPIFY_CUSTOMER_ACCOUNT_URL, else the shop's domain
  static def base_url
    return this.base unless this.base.nil?

    url = getenv("SHOPIFY_CUSTOMER_ACCOUNT_URL").to_s
    return url.ends_with?("/") ? url.substring(0, url.length - 1) : url unless url.blank?

    domain = getenv("SHOPIFY_SHOP_DOMAIN").to_s
    domain = getenv("SHOPIFY_STORE_DOMAIN").to_s if domain.blank?
    domain.blank? ? "" : "https://#{domain}"
  end

  static def configured?
    this.client_id.present? && this.base_url.present?
  end

  # ---- discovery -------------------------------------------------------
  # {"authorization_endpoint", "token_endpoint", "end_session_endpoint", "graphql_api"}
  static def endpoints
    base = this.base_url
    key = "customer-account:discovery:" + Crypto.sha256(base)
    # No cache when the catalog has none (SHOPIFY_CACHE_TTL=0, the specs)
    ttl = Shopify.catalog_ttl > 0 ? this.DISCOVERY_TTL : 0
    if ttl > 0
      hit = Cache.get(key) rescue nil
      return hit unless hit.nil?
    end

    openid = this.get_json(base + "/.well-known/openid-configuration")
    api = this.get_json(base + "/.well-known/customer-account-api")
    found = {
      "authorization_endpoint": openid["authorization_endpoint"],
      "token_endpoint": openid["token_endpoint"],
      "end_session_endpoint": openid["end_session_endpoint"],
      "graphql_api": api["graphql_api"]
    }
    for name in found.keys
      throw CustomerAccountError.new("discovery gave no #{name}") if found[name].blank?
    end
    Cache.set(key, found, ttl) rescue nil if ttl > 0
    found
  end

  # ---- PKCE (RFC 7636) -------------------------------------------------
  static def code_verifier
    Crypto.random_token(32)
  end

  # S256: base64url (unpadded) of the verifier's SHA-256 digest
  static def code_challenge(verifier)
    Base64.urlsafe_encode(Hex.decode(Crypto.sha256(verifier)))
  end

  # ---- sign-in ---------------------------------------------------------
  # The authorize URL for a new sign-in; state, nonce and verifier go to the
  # session for /account/authorize to check
  # origin: the app's own (https://store.example.com), sent as the Origin of
  # token requests
  static def authorize_url(origin, redirect_uri, locale)
    state = Crypto.random_token()
    nonce = Crypto.random_token()
    verifier = this.code_verifier
    Session.set(
      "customer_oauth",
      {
        "state": state,
        "nonce": nonce,
        "verifier": verifier,
        "redirect_uri": redirect_uri
      }
    )
    Session.set("customer_origin", origin)
    query = this.form_encode({
      "client_id": this.client_id,
      "scope": this.SCOPE,
      "response_type": "code",
      "redirect_uri": redirect_uri,
      "state": state,
      "nonce": nonce,
      "code_challenge": this.code_challenge(verifier),
      "code_challenge_method": "S256",
      "ui_locales": locale
    })
    this.endpoints["authorization_endpoint"] + "?" + query
  end

  # Checks the callback's state, exchanges the code, checks the id_token's
  # nonce and keeps the tokens. Raises CustomerAccountError on any mismatch.
  static def complete(params)
    pending = Session.get("customer_oauth")
    Session.set("customer_oauth", nil)
    throw CustomerAccountError.new("no sign-in in progress") if pending.nil?
    throw CustomerAccountError.new("Shopify refused the sign-in: #{params["error"]}") unless params["error"].blank?

    state = params["state"].to_s
    throw CustomerAccountError.new("state mismatch") if state.blank? || state != pending["state"]

    code = params["code"].to_s
    throw CustomerAccountError.new("no authorization code") if code.blank?

    tokens = this.token_request({
      "grant_type": "authorization_code",
      "client_id": this.client_id,
      "redirect_uri": pending["redirect_uri"],
      "code": code,
      "code_verifier": pending["verifier"]
    })
    claims = this.id_token_claims(tokens["id_token"].to_s)
    throw CustomerAccountError.new("nonce mismatch") if claims["nonce"].to_s != pending["nonce"]

    this.store(tokens)
    tokens
  end

  # The id_token's payload. The signature is NOT verified here: the token
  # comes straight from the token endpoint over TLS (OIDC Core 3.1.3.7 allows
  # skipping it then); verifying against the shop's JWKS is left out.
  static def id_token_claims(id_token)
    parts = id_token.split(".")
    throw CustomerAccountError.new("malformed id_token") if parts.length != 3

    claims = json_parse(Base64.urlsafe_decode(parts[1])) rescue nil
    throw CustomerAccountError.new("malformed id_token") unless claims.is_a?("hash")

    claims
  end

  # ---- tokens ----------------------------------------------------------
  static def signed_in?
    Session.get("customer_access_token").present?
  end

  # A valid access token, refreshed when it is about to expire; nil when
  # signed out or when the refresh fails (the session is then cleared)
  static def access_token
    token = Session.get("customer_access_token")
    return nil if token.blank?

    expires_at = Session.get("customer_expires_at").to_s.to_i
    return token if expires_at - this.EXPIRY_MARGIN > DateTime.utc.to_unix

    try
      tokens = this.token_request({
        "grant_type": "refresh_token",
        "client_id": this.client_id,
        "refresh_token": Session.get("customer_refresh_token").to_s
      })
      this.store(tokens)
      tokens["access_token"]
    catch CustomerAccountError e
      this.forget
      nil
    end
  end

  # Keeps a token answer in the session; a refresh answer may carry no
  # id_token, the sign-in's stays then
  static def store(tokens)
    Session.set("customer_access_token", tokens["access_token"])
    Session.set("customer_refresh_token", tokens["refresh_token"])
    Session.set("customer_id_token", tokens["id_token"]) unless tokens["id_token"].blank?
    expires_in = tokens["expires_in"].to_s.to_i
    Session.set("customer_expires_at", DateTime.utc.to_unix + expires_in)
  end

  static def forget
    for key in this.SESSION_KEYS
      Session.delete(key)
    end
    Session.delete("customer_oauth")
  end

  # Shopify's logout URL: ends the shop's session too, then comes back
  static def logout_url(id_token, return_to)
    query = this.form_encode({"id_token_hint": id_token, "post_logout_redirect_uri": return_to})
    this.endpoints["end_session_endpoint"] + "?" + query
  end

  # POST to the token endpoint, form-encoded. Shopify wants an Origin header
  # from a public client.
  static def token_request(form)
    headers = {"Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json"}
    origin = Session.get("customer_origin").to_s
    headers["Origin"] = origin unless origin.blank?
    response = nil
    try
      response = HTTP.request("POST", this.endpoints["token_endpoint"], {
        "headers": headers,
        "timeout": 10
      }, this.form_encode(form))
    catch e
      throw CustomerAccountError.new("token endpoint unreachable: #{str(e)}")
    end
    body = json_parse(response["body"].to_s) rescue nil
    if response["status"] != 200 || !body.is_a?("hash") || body["access_token"].blank?
      reason = body.is_a?("hash") ? body["error"].to_s : "HTTP #{response["status"]}"
      throw CustomerAccountError.new("token request refused: #{reason}")
    end

    body
  end

  # ---- Customer Account GraphQL ---------------------------------------
  # The token is sent as is (no "Bearer"), as Shopify expects
  static def query(gql, variables = {})
    token = this.access_token
    throw CustomerAccountError.new("signed out") if token.nil?

    reply = nil
    try
      reply = HTTP.post_json(this.endpoints["graphql_api"], {
        "query": gql,
        "variables": variables
      }, {"headers": {"Authorization": token, "Accept": "application/json"}, "timeout": 10})
    catch e
      throw CustomerAccountError.new("customer account API unreachable: #{str(e)}")
    end
    unless reply["errors"].nil?
      throw CustomerAccountError.new(reply["errors"].map(&{ |err|
        err["message"]
      }).join("; "))
    end

    reply["data"]
  end

  # A mutation's payload; its userErrors raise
  static def mutate(name, gql, variables)
    payload = this.query(gql, variables)[name]
    errors = payload["userErrors"] ?? []
    if errors.any?
      throw CustomerAccountError.new(errors.map(&{ |err|
        err["message"]
      }).join("; "))
    end

    payload
  end

  static def customer
    this.query(
      """
      query Customer {
        customer {
          id firstName lastName displayName
          emailAddress { emailAddress }
          defaultAddress { id }
          addresses(first: 20) { nodes { ...AddressFields } }
          orders(first: 5, sortKey: PROCESSED_AT, reverse: true) {
            nodes {
              id name processedAt financialStatus
              fulfillments(first: 1) { nodes { status } }
              totalPrice { amount currencyCode }
            }
          }
        }
      }
    """
      + this.address_fragment,
      {}
    )["customer"]
  end

  static def order(id)
    this.query(
      """
      query Order($id: ID!) {
        order(id: $id) {
          id name processedAt financialStatus
          fulfillments(first: 1) { nodes { status } }
          subtotal { amount currencyCode }
          totalTax { amount currencyCode }
          totalShipping { amount currencyCode }
          totalPrice { amount currencyCode }
          shippingAddress { formatted }
          lineItems(first: 50) {
            nodes { title variantTitle quantity image { url altText } price { amount currencyCode } }
          }
        }
      }
    """,
      {"id": id}
    )["order"]
  end

  static def address_create(address, default)
    this.mutate(
      "customerAddressCreate",
      """
      mutation AddressCreate($address: CustomerAddressInput!, $defaultAddress: Boolean) {
        customerAddressCreate(address: $address, defaultAddress: $defaultAddress) {
          customerAddress { id } userErrors { field message }
        }
      }
    """,
      {"address": address, "defaultAddress": default}
    )
  end

  static def address_update(id, address, default)
    variables = {"addressId": id, "defaultAddress": default}
    variables["address"] = address unless address.nil?
    this.mutate(
      "customerAddressUpdate",
      """
      mutation AddressUpdate($addressId: ID!, $address: CustomerAddressInput, $defaultAddress: Boolean) {
        customerAddressUpdate(addressId: $addressId, address: $address, defaultAddress: $defaultAddress) {
          customerAddress { id } userErrors { field message }
        }
      }
    """,
      variables
    )
  end

  static def address_delete(id)
    this.mutate(
      "customerAddressDelete",
      """
      mutation AddressDelete($addressId: ID!) {
        customerAddressDelete(addressId: $addressId) { deletedAddressId userErrors { field message } }
      }
    """,
      {"addressId": id}
    )
  end

  static def customer_update(input)
    this.mutate(
      "customerUpdate",
      """
      mutation CustomerUpdate($input: CustomerUpdateInput!) {
        customerUpdate(input: $input) { customer { firstName lastName } userErrors { field message } }
      }
    """,
      {"input": input}
    )["customer"]
  end

  # ---- helpers -----------------------------------------------------------
  static def address_fragment
    """
      fragment AddressFields on CustomerAddress {
        id firstName lastName company address1 address2 city zoneCode territoryCode zip phoneNumber formatted
      }
    """
  end

  static def form_encode(pairs)
    pairs.keys.map { |key| url_encode(key) + "=" + url_encode(pairs[key].to_s) }.join("&")
  end

  static def get_json(url)
    try
      HTTP.get_json(url, {"timeout": 10})
    catch e
      throw CustomerAccountError.new("discovery failed at #{url}: #{str(e)}")
    end
  end
end
