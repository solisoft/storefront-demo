# A stand-in Shopify Customer Account API: OpenID discovery, OAuth 2.0 with
# PKCE (authorize auto-approves: a localhost test fixture, no password), the
# token endpoint (authorization_code and refresh_token), logout, and the
# customer GraphQL endpoint.
#
# Stateless tokens: the authorization code is the sign-in itself, base64url
# JSON (sub, challenge, nonce, redirect_uri, client_id, expires_in); an access
# token is "stub-at.<sub>.<expiry>.<random>", a refresh token
# "stub-rt.<sub>.<expires_in>[.revoked]". Each sign-in is a new customer
# (sub), whose data starts as fixtures/Customer.json and is kept in
# tmp/customers/<sub>.json, so specs running side by side never share one.
#
# Knobs for specs, on the authorize URL: `stub_expires_in=N` (access token
# lifetime, 3600 by default; 0 makes the next request refresh), and
# `stub_revoke=1` (the refresh token is refused).

class AccountController < Controller
  # GET /.well-known/openid-configuration
  def openid_configuration
    base = @_base
    render_json({
      "issuer": base,
      "authorization_endpoint": base + "/oauth/authorize",
      "token_endpoint": base + "/oauth/token",
      "end_session_endpoint": base + "/oauth/logout",
      "code_challenge_methods_supported": ["S256"]
    })
  end

  # GET /.well-known/customer-account-api
  def api_discovery
    render_json({"graphql_api": @_base + "/account/customer/api/graphql"})
  end

  # GET /oauth/authorize
  def authorize
    redirect_uri = params["redirect_uri"].to_s
    return halt(400, "redirect_uri missing") unless redirect_uri.starts_with?("http")
    return halt(400, "client_id missing") if params["client_id"].blank?
    return halt(400, "response_type must be code") if params["response_type"] != "code"
    return halt(400, "PKCE S256 required") if params["code_challenge_method"] != "S256"
    return halt(400, "code_challenge missing") if params["code_challenge"].blank?
    return halt(400, "scope missing openid") unless params["scope"].to_s.contains("openid")

    expires_in = params["stub_expires_in"].blank? ? 3600 : params["stub_expires_in"].to_i
    code = Base64.urlsafe_encode(json_stringify({
      "sub": "c" + Crypto.random_hex(6),
      "challenge": params["code_challenge"],
      "nonce": params["nonce"].to_s,
      "redirect_uri": redirect_uri,
      "client_id": params["client_id"],
      "expires_in": expires_in,
      "revoke": params["stub_revoke"] == "1"
    }))
    separator = redirect_uri.contains("?") ? "&" : "?"
    redirect_external(redirect_uri + separator + "code=" + url_encode(code) + "&state="
    + url_encode(params["state"].to_s))
  end

  # POST /oauth/token
  def token
    grant = params["grant_type"].to_s
    return @_token_for_code if grant == "authorization_code"
    return @_token_for_refresh if grant == "refresh_token"

    @_oauth_error("unsupported_grant_type")
  end

  # GET /oauth/logout
  def logout
    return halt(400, "id_token_hint missing") if params["id_token_hint"].to_s.split(".").length != 3

    target = params["post_logout_redirect_uri"].to_s
    return halt(400, "post_logout_redirect_uri missing") unless target.starts_with?("http")

    redirect_external(target)
  end

  # POST /account/customer/api/graphql
  def graphql
    sub = @_customer_sub
    return render_json({"errors": [{"message": "Unauthorized"}]}, 401) if sub.nil?

    body = req["json"] ?? {}
    heads = body["query"].to_s.match("(?:query|mutation)\\s+\\w+")
    return render_json({"errors": [{"message": "no operation name"}]}) if heads.blank?

    name = heads.first.split(" ").last
    variables = body["variables"] ?? {}
    customer = @_load(sub)
    return render_json({"data": {"customer": @_customer_view(customer)}}) if name == "Customer"

    if name == "Order"
      found = customer["orders"].find { |order| order["id"] == variables["id"] }
      return render_json({"data": {"order": found}})
    end
    if name == "AddressCreate"
      return render_json({"data": {"customerAddressCreate": @_address_create(sub, customer, variables)}})
    end

    if name == "AddressUpdate"
      return render_json({"data": {"customerAddressUpdate": @_address_update(sub, customer, variables)}})
    end

    if name == "AddressDelete"
      return render_json({"data": {"customerAddressDelete": @_address_delete(sub, customer, variables)}})
    end

    if name == "CustomerUpdate"
      return render_json({"data": {"customerUpdate": @_customer_update(sub, customer, variables)}})
    end

    render_json({"errors": [{"message": "unknown operation #{name}"}]})
  end

  private

  def _base
    "http://" + req["headers"]["host"].to_s
  end

  def _oauth_error(code)
    render_json({"error": code}, 400)
  end

  def _token_for_code
    grant = json_parse(Base64.urlsafe_decode(params["code"].to_s)) rescue nil
    return @_oauth_error("invalid_grant") unless grant.is_a?("hash")
    return @_oauth_error("invalid_client") if params["client_id"] != grant["client_id"]
    return @_oauth_error("invalid_grant") if params["redirect_uri"] != grant["redirect_uri"]

    verifier = params["code_verifier"].to_s
    challenge = Base64.urlsafe_encode(Hex.decode(Crypto.sha256(verifier)))
    return @_oauth_error("invalid_grant") if verifier.blank? || challenge != grant["challenge"]

    tokens = @_tokens(grant["sub"], grant["expires_in"], grant["revoke"] == true)
    claims = {
      "iss": @_base,
      "sub": grant["sub"],
      "aud": grant["client_id"],
      "nonce": grant["nonce"],
      "iat": DateTime.utc.to_unix,
      "exp": DateTime.utc.to_unix + 3600,
      "email": "ada@example.test"
    }
    # Unsigned (alg none would be refused by a verifier; the app reads the
    # payload only, see CustomerAccount.id_token_claims)
    tokens["id_token"] = [
      Base64.urlsafe_encode(json_stringify({
        "alg": "RS256",
        "typ": "JWT",
        "kid": "stub"
      })),
      Base64.urlsafe_encode(json_stringify(claims)),
      "stub-signature"
    ].join(".")
    render_json(tokens)
  end

  def _token_for_refresh
    parts = params["refresh_token"].to_s.split(".")
    return @_oauth_error("invalid_grant") if parts.length < 3 || parts[0] != "stub-rt"
    return @_oauth_error("invalid_grant") if parts.length == 4 && parts[3] == "revoked"

    # A refreshed token lives an hour, whatever the sign-in's knob said
    render_json(@_tokens(parts[1], 3600, false))
  end

  def _tokens(sub, expires_in, revoke)
    expiry = DateTime.utc.to_unix + expires_in
    refresh = "stub-rt.#{sub}.#{expires_in}" + (revoke ? ".revoked" : "")
    {
      "access_token": "stub-at.#{sub}.#{expiry}.#{Crypto.random_hex(8)}",
      "refresh_token": refresh,
      "token_type": "Bearer",
      "expires_in": expires_in
    }
  end

  # The customer an access token names, unless it expired. Shopify takes the
  # token as is: "Bearer <token>" is refused too.
  def _customer_sub
    parts = req["headers"]["authorization"].to_s.split(".")
    return nil if parts.length != 4 || parts[0] != "stub-at"
    return nil if parts[2].to_i <= DateTime.utc.to_unix

    parts[1]
  end

  def _path(sub)
    "tmp/customers/#{sub}.json"
  end

  def _load(sub)
    path = @_path(sub)
    return json_parse(slurp(path)) if File.exists(path)

    json_parse(slurp("fixtures/Customer.json"))
  end

  def _save(sub, customer)
    mkdir_p("tmp/customers")
    barf(@_path(sub), json_stringify(customer))
  end

  def _formatted(address)
    name = [address["firstName"].to_s, address["lastName"].to_s].filter { |part| part.present? }.join(" ")
    place = [address["city"].to_s, address["zoneCode"].to_s, address["zip"].to_s].filter do |part|
      part.present?
    end.join(" ")
    [
      name,
      address["company"].to_s,
      address["address1"].to_s,
      address["address2"].to_s,
      place,
      address["territoryCode"].to_s
    ].filter { |line| line.present? }
  end

  def _customer_view(customer)
    addresses = customer["addresses"].map { |address| address.merge({"formatted": @_formatted(address)}) }
    default = addresses.find { |address| address["id"] == customer["defaultAddressId"] }
    first = customer["firstName"].to_s
    {
      "id": customer["id"],
      "firstName": customer["firstName"],
      "lastName": customer["lastName"],
      "displayName": first.blank? ? customer["emailAddress"]["emailAddress"] : "#{first} #{customer["lastName"]}".trim,
      "emailAddress": customer["emailAddress"],
      "defaultAddress": default.nil? ? nil : {"id": default["id"]},
      "addresses": {"nodes": addresses},
      "orders": {"nodes": customer["orders"]}
    }
  end

  # As Shopify: address1, city and a two-letter territory are required
  def _address_errors(address)
    errors = []
    if address["address1"].blank?
      errors.push({"field": ["address", "address1"], "message": "Address line 1 is required"})
    end
    if address["city"].blank?
      errors.push({"field": ["address", "city"], "message": "City is required"})
    end
    if address["territoryCode"].to_s.length != 2
      errors.push({"field": ["address", "territoryCode"], "message": "Country is invalid"})
    end
    errors
  end

  def _address_create(sub, customer, variables)
    address = variables["address"] ?? {}
    errors = @_address_errors(address)
    if errors.any?
      return {"customerAddress": nil, "userErrors": errors}
    end

    id = "gid://shopify/CustomerAddress/#{customer["nextAddressId"]}"
    customer["nextAddressId"] = customer["nextAddressId"] + 1
    customer["addresses"].push(address.merge({"id": id}))
    if variables["defaultAddress"] == true || customer["addresses"].length == 1
      customer["defaultAddressId"] = id
    end
    @_save(sub, customer)
    {"customerAddress": {"id": id}, "userErrors": []}
  end

  def _address_update(sub, customer, variables)
    id = variables["addressId"]
    current = customer["addresses"].find { |address| address["id"] == id }
    if current.nil?
      return {"customerAddress": nil, "userErrors": [{
        "field": ["addressId"],
        "message": "Address not found"
      }]}
    end

    unless variables["address"].nil?
      updated = current.merge(variables["address"])
      errors = @_address_errors(updated)
      if errors.any?
        return {"customerAddress": nil, "userErrors": errors}
      end

      customer["addresses"] = customer["addresses"].map { |address| address["id"] == id ? updated : address }
    end
    customer["defaultAddressId"] = id if variables["defaultAddress"] == true
    @_save(sub, customer)
    {"customerAddress": {"id": id}, "userErrors": []}
  end

  def _address_delete(sub, customer, variables)
    id = variables["addressId"]
    kept = customer["addresses"].filter { |address| address["id"] != id }
    if kept.length == customer["addresses"].length
      return {"deletedAddressId": nil, "userErrors": [{
        "field": ["addressId"],
        "message": "Address not found"
      }]}
    end

    customer["addresses"] = kept
    customer["defaultAddressId"] = nil if customer["defaultAddressId"] == id
    @_save(sub, customer)
    {"deletedAddressId": id, "userErrors": []}
  end

  def _customer_update(sub, customer, variables)
    input = variables["input"] ?? {}
    if input.has_key("firstName") && input["firstName"].to_s.length > 255
      return {"customer": nil, "userErrors": [{
        "field": ["input", "firstName"],
        "message": "First name is too long"
      }]}
    end

    customer["firstName"] = input["firstName"] if input.has_key("firstName")
    customer["lastName"] = input["lastName"] if input.has_key("lastName")
    @_save(sub, customer)
    {"customer": {"firstName": customer["firstName"], "lastName": customer["lastName"]}, "userErrors": []}
  end
end
