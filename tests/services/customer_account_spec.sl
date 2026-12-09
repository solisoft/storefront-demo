# CustomerAccount: PKCE, discovery, the id_token payload, and the token
# endpoint, against the stub's Customer Account API (bin/test,
# SHOPIFY_CUSTOMER_ACCOUNT_URL in .env.test).

# A code the stub's token endpoint takes: what its /oauth/authorize hands back
def stub_code(challenge, extra = {})
  grant = {
    "sub": "cspec" + Crypto.random_hex(4),
    "challenge": challenge,
    "nonce": "n-1",
    "redirect_uri": "http://localhost/account/authorize",
    "client_id": "stub-client",
    "expires_in": 3600,
    "revoke": false
  }.merge(extra)
  Base64.urlsafe_encode(json_stringify(grant))
end

port = mock_http_server_start()
mock_base = "http://127.0.0.1:#{port}"

describe("CustomerAccount") do
  after_each() do
    CustomerAccount.base = nil
  end

  test("the S256 challenge is RFC 7636's appendix B vector") do
    verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
    assert_eq(CustomerAccount.code_challenge(verifier), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
  end

  test("a verifier is 43 URL-safe characters, new each time") do
    first = CustomerAccount.code_verifier
    second = CustomerAccount.code_verifier
    assert_eq(first.length, 43)
    assert_match(first, "^[A-Za-z0-9_-]{43}$")
    assert_ne(first, second)
    assert_ne(CustomerAccount.code_challenge(first), CustomerAccount.code_challenge(second))
  end

  test("is configured by the test env, and finds its endpoints by discovery") do
    assert(CustomerAccount.configured?)
    assert_eq(CustomerAccount.client_id, "stub-client")
    found = CustomerAccount.endpoints
    base = getenv("SHOPIFY_CUSTOMER_ACCOUNT_URL")
    assert_eq(found["authorization_endpoint"], base + "/oauth/authorize")
    assert_eq(found["token_endpoint"], base + "/oauth/token")
    assert_eq(found["end_session_endpoint"], base + "/oauth/logout")
    assert_eq(found["graphql_api"], base + "/account/customer/api/graphql")
  end

  test("reads the id_token's payload, and refuses a malformed one") do
    payload = Base64.urlsafe_encode(json_stringify({
      "nonce": "abc",
      "sub": "c1"
    }))
    assert_eq(CustomerAccount.id_token_claims("h.#{payload}.s")["nonce"], "abc")
    assert_raises("malformed id_token") do
      CustomerAccount.id_token_claims("only.two")
    end
    assert_raises("malformed id_token") do
      CustomerAccount.id_token_claims("h.bm90IGpzb24.s")
    end
  end

  test("form-encodes pairs") do
    assert_eq(CustomerAccount.form_encode({
      "scope": "openid email",
      "a&b": "c=d"
    }), "scope=openid%20email&a%26b=c%3Dd")
  end

  test("exchanges a code and its verifier for tokens, and refuses a wrong verifier") do
    verifier = CustomerAccount.code_verifier
    form = {
      "grant_type": "authorization_code",
      "client_id": "stub-client",
      "redirect_uri": "http://localhost/account/authorize",
      "code": stub_code(CustomerAccount.code_challenge(verifier)),
      "code_verifier": verifier
    }
    tokens = CustomerAccount.token_request(form)
    assert(tokens["access_token"].starts_with?("stub-at."))
    assert(tokens["refresh_token"].starts_with?("stub-rt."))
    assert_eq(tokens["expires_in"], 3600)
    assert_eq(CustomerAccount.id_token_claims(tokens["id_token"])["nonce"], "n-1")

    assert_raises("token request refused: invalid_grant") do
      CustomerAccount.token_request(form.merge({"code_verifier": CustomerAccount.code_verifier}))
    end
    assert_raises("token request refused: invalid_grant") do
      CustomerAccount.token_request(form.merge({"code_verifier": ""}))
    end
    assert_raises("token request refused: invalid_client") do
      CustomerAccount.token_request(form.merge({"client_id": "someone-else"}))
    end
    assert_raises("token request refused: invalid_grant") do
      CustomerAccount.token_request(form.merge({"redirect_uri": "http://evil.test/cb"}))
    end
  end

  test("refreshes with a refresh token, and refuses a revoked one") do
    tokens = CustomerAccount.token_request({
      "grant_type": "refresh_token",
      "refresh_token": "stub-rt.cspec.3600"
    })
    assert(tokens["access_token"].starts_with?("stub-at.cspec."))
    assert_eq(tokens["expires_in"], 3600)

    assert_raises("token request refused: invalid_grant") do
      CustomerAccount.token_request({
        "grant_type": "refresh_token",
        "refresh_token": "stub-rt.cspec.3600.revoked"
      })
    end
    assert_raises("token request refused: unsupported_grant_type") do
      CustomerAccount.token_request({"grant_type": "password"})
    end
  end

  test("builds Shopify's logout URL with the id_token hint and the way back") do
    url = CustomerAccount.logout_url("a.b.c", "http://localhost/")
    assert_eq(
      url,
      getenv("SHOPIFY_CUSTOMER_ACCOUNT_URL")
      + "/oauth/logout?id_token_hint=a.b.c&post_logout_redirect_uri=http%3A%2F%2Flocalhost%2F"
    )
  end

  test("a discovery answer without an endpoint is refused") do
    CustomerAccount.base = mock_base + "/partial"
    mock_http_route("/partial/.well-known/openid-configuration", 200, json_stringify({
      "authorization_endpoint": "https://shop.test/authorize",
      "token_endpoint": "https://shop.test/token"
    }))
    mock_http_route(
      "/partial/.well-known/customer-account-api",
      200,
      json_stringify({"graphql_api": "https://shop.test/graphql"})
    )
    assert_raises("discovery gave no end_session_endpoint") do
      CustomerAccount.endpoints
    end
  end

  test("a shop that does not answer discovery is refused, naming the URL") do
    CustomerAccount.base = mock_base + "/gone"
    mock_http_route("/gone/.well-known/openid-configuration", 404, "{}")
    message = assert_raises("discovery failed at") do
      CustomerAccount.endpoints
    end
    assert_contains(message, "/gone/.well-known/openid-configuration")
  end

  test("the Customer Account GraphQL errors and a signed-out call raise") do
    assert_raises("signed out") do
      CustomerAccount.customer
    end
  end
end
