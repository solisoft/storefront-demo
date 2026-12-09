# Customer accounts end to end, against the stub's Customer Account API
# (bin/test): /account/login sends the browser to the stub's authorize URL,
# which approves at once and redirects back with a code; the spec follows
# those hops itself. Each sign-in is a new stub customer (Ada Lovelace, two
# orders, one address in Montréal), so specs never see another's changes.

# The stub's authorize URL /account/login redirected to
def authorize_location
  response = get("/account/login")
  assert_eq(res_status(response), 302)
  res_location(response)
end

# The app's callback path the stub sends the browser back to, for an
# authorize URL (a spec may have changed it)
def callback_for(location)
  answer = HTTP.request("GET", location, {"follow_redirects": false})
  assert_eq(answer["status"], 302)
  back = answer["headers"]["location"]
  "/account/authorize?" + back.split("?")[1]
end

# Signs in; `extra` goes on the authorize URL (the stub's knobs)
def sign_in(extra = "")
  get(callback_for(authorize_location + extra))
end

# The session cookie a response set
def session_cookie(response)
  for line in res_header(response, "set-cookie") ?? []
    pair = line.split(";")[0].split("=")
    return pair[1] if pair[0] == "session_id"
  end
  nil
end

# The value of a query parameter in a URL
def query_param(url, name)
  for pair in url.split("?")[1].split("&")
    parts = pair.split("=")
    return url_decode(parts[1]) if parts[0] == name
  end
  nil
end

describe("AccountController") do
  before_each() do
    clear_cookies()
  end

  # The session is shared with the spec files running alongside
  after_each() do
    Session.set("locale", nil)
    I18n.set_locale("en")
    clear_cookies()
  end

  test("the account pages send a signed-out visitor to the sign-in") do
    for path in ["/account", "/account/orders/1002", "/account/profile", "/account/addresses"]
      response = get(path)
      assert_eq(res_status(response), 302)
      assert_eq(res_location(response), "/account/login")
    end
    response = post(
      "/account/addresses",
      {
        "address1": "1 Main St",
        "city": "Ottawa",
        "territory_code": "CA"
      }
    )
    assert_eq(res_location(response), "/account/login")
    response = post("/account/profile", {"first_name": "Mallory"})
    assert_eq(res_location(response), "/account/login")
  end

  test("the header offers to sign in") do
    body = res_body(get("/"))
    assert_contains(body, "<a class=\"account-link\" href=\"/account/login\">Sign in</a>")
  end

  test("GET /account/login redirects to Shopify's authorize URL with PKCE S256") do
    location = authorize_location
    assert(location.starts_with?(getenv("SHOPIFY_CUSTOMER_ACCOUNT_URL") + "/oauth/authorize?"))
    assert_eq(query_param(location, "client_id"), "stub-client")
    assert_eq(query_param(location, "response_type"), "code")
    assert_eq(query_param(location, "scope"), "openid email customer-account-api:full")
    assert_eq(query_param(location, "code_challenge_method"), "S256")
    assert_eq(query_param(location, "code_challenge").length, 43)
    assert(query_param(location, "redirect_uri").ends_with?("/account/authorize"))
    assert_eq(query_param(location, "ui_locales"), "en")
    state = query_param(location, "state")
    nonce = query_param(location, "nonce")
    assert_eq(state.length, 43)
    assert_ne(state, nonce)

    # a second sign-in gets a new state, nonce and challenge
    again = authorize_location
    assert_ne(query_param(again, "state"), state)
    assert_ne(query_param(again, "code_challenge"), query_param(location, "code_challenge"))
  end

  test("the authorize URL asks Shopify for the shopper's language") do
    get("/?locale=fr")
    assert_eq(query_param(authorize_location, "ui_locales"), "fr")
  end

  test("signing in lands on the account: profile, last orders, default address") do
    response = sign_in
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "/account")

    response = get("/account")
    assert_eq(res_status(response), 200)
    assert_eq(view_path(), "account/show.html")
    body = res_body(response)
    assert_contains(body, "You are signed in.")
    assert_contains(body, "Hello, Ada")
    assert_contains(body, "ada@example.test")
    assert_contains(body, "#1002")
    assert_contains(body, "#1001")
    assert_contains(body, "href=\"/account/orders/1002\"")
    assert_contains(body, "$80.50")
    assert_contains(body, "Not shipped yet")
    assert_contains(body, "shipped")
    assert_contains(body, "12 Rue Sherbrooke")
    # the header now names the customer, on every page
    assert_contains(res_body(get("/")), "<a class=\"account-link\" href=\"/account\">Ada</a>")
    # and the sign-in page sends them to their account
    assert_eq(res_location(get("/account/login")), "/account")
  end

  test("the account speaks French") do
    sign_in
    body = res_body(get("/account?locale=fr"))
    assert_contains(body, "Bonjour, Ada")
    assert_contains(body, "Commandes récentes")
    assert_contains(body, "Pas encore expédiée")
    assert_contains(body, "Se déconnecter")
  end

  test("a state that does not match the session's is refused") do
    location = authorize_location
    path = callback_for(location)
    forged = path.replace("state=" + url_encode(query_param(location, "state")), "state=forged")
    assert_ne(forged, path)
    response = get(forged)
    assert_eq(res_status(response), 400)
    assert_contains(res_body(response), "Your account is unavailable")
    assert_eq(res_location(get("/account")), "/account/login")

    # the sign-in in progress is gone: the genuine callback is refused too
    assert_eq(res_status(get(path)), 400)
  end

  test("a callback with no sign-in in progress is refused") do
    response = get("/account/authorize?code=abc&state=xyz")
    assert_eq(res_status(response), 400)
    assert_eq(res_location(get("/account")), "/account/login")
  end

  test("an id_token whose nonce is not the session's is refused") do
    location = authorize_location
    tampered = location.replace("nonce=" + url_encode(query_param(location, "nonce")), "nonce=replayed")
    response = get(callback_for(tampered))
    assert_eq(res_status(response), 400)
    assert_eq(res_location(get("/account")), "/account/login")
  end

  test("a code made for another challenge is refused at the token endpoint (PKCE)") do
    location = authorize_location
    other = CustomerAccount.code_challenge(CustomerAccount.code_verifier)
    tampered = location.replace(
      "code_challenge=" + url_encode(query_param(location, "code_challenge")),
      "code_challenge=" + other
    )
    response = get(callback_for(tampered))
    assert_eq(res_status(response), 400)
    assert_eq(res_location(get("/account")), "/account/login")
  end

  test("Shopify's refusal comes back as a friendly page") do
    location = authorize_location
    state = url_encode(query_param(location, "state"))
    response = get("/account/authorize?error=access_denied&state=#{state}")
    assert_eq(res_status(response), 400)
    assert_contains(res_body(response), "Sign in again")
  end

  test("an expired access token is refreshed before the call") do
    # the stub's GraphQL refuses an expired token: the page shows only
    # because the app refreshed it first
    sign_in("&stub_expires_in=0")
    response = get("/account")
    assert_eq(res_status(response), 200)
    assert_contains(res_body(response), "Hello, Ada")
  end

  test("a refused refresh signs the customer out with a friendly page") do
    sign_in("&stub_expires_in=0&stub_revoke=1")
    response = get("/account")
    assert_eq(res_status(response), 401)
    assert_contains(res_body(response), "Your session has expired.")
    assert_contains(res_body(response), "href=\"/account/login\"")
    assert_eq(res_location(get("/account")), "/account/login")
  end

  test("GET /account/orders/:id shows the order, and 404s an unknown one") do
    sign_in
    response = get("/account/orders/1002")
    assert_eq(res_status(response), 200)
    body = res_body(response)
    assert_contains(body, "Order #1002")
    assert_contains(body, "Stub Slides")
    assert_contains(body, "Quantity 2")
    assert_contains(body, "$80.50")
    assert_contains(body, "$10.50")
    assert_contains(body, "paid")

    assert_eq(res_status(get("/account/orders/9999")), 404)
    assert_eq(res_status(get("/account/orders/abc")), 404)
  end

  test("the profile is edited through customerUpdate") do
    sign_in
    body = res_body(get("/account/profile"))
    assert_contains(body, "value=\"Ada\"")
    assert_contains(body, "value=\"Lovelace\"")

    response = post(
      "/account/profile",
      {"first_name": " Grace ", "last_name": "Hopper"}
    )
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "/account")
    body = res_body(get("/account"))
    assert_contains(body, "Your profile is saved.")
    assert_contains(body, "Hello, Grace")
    assert_contains(body, "<a class=\"account-link\" href=\"/account\">Grace</a>")
  end

  test("a refused profile update shows Shopify's reason and keeps the name") do
    sign_in
    long = "x" * 256
    response = post(
      "/account/profile",
      {"first_name": long, "last_name": "Hopper"}
    )
    assert_eq(res_status(response), 422)
    assert_contains(res_body(response), "First name is too long")
    assert_contains(res_body(response), "value=\"Hopper\"")
    assert_contains(res_body(get("/account")), "Hello, Ada")
  end

  test("POST /account/logout clears the session and ends Shopify's") do
    sid = session_cookie(sign_in)
    assert_not_null(sid)
    assert_eq(res_status(get("/account")), 200)

    response = post("/account/logout", {})
    assert_eq(res_status(response), 302)
    location = res_location(response)
    assert(location.starts_with?(getenv("SHOPIFY_CUSTOMER_ACCOUNT_URL") + "/oauth/logout?"))
    assert_eq(query_param(location, "id_token_hint").split(".").length, 3)
    back = query_param(location, "post_logout_redirect_uri")
    assert(back.ends_with?("/"))

    # Shopify (the stub) sends the browser back to the store
    answer = HTTP.request("GET", location, {"follow_redirects": false})
    assert_eq(answer["status"], 302)
    assert_eq(answer["headers"]["location"], back)

    # The spec client drops its cookies after any ".../logout" path; a
    # browser keeps its session cookie, so the spec sends it again: the
    # session itself must have been cleared on the server
    set_request_cookie("session_id", sid)
    body = res_body(get("/cart"))
    assert_contains(body, "You are signed out.")
    assert_contains(body, "href=\"/account/login\">Sign in</a>")
    assert_eq(res_location(get("/account")), "/account/login")
  end

  test("POST /account/logout when signed out goes home") do
    response = post("/account/logout", {})
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "/")
  end

  test("signing in with a cart keeps the cart") do
    post(
      "/cart/lines",
      {"variant_id": "gid://shopify/ProductVariant/1", "quantity": "2"}
    )
    assert_contains(res_body(get("/cart")), "class=\"badge\">2</span>")
    assert_eq(res_location(sign_in), "/account")
    assert_contains(res_body(get("/account")), "class=\"badge\">2</span>")
  end
end

describe("AddressesController") do
  before_each() do
    clear_cookies()
  end

  after_each() do
    clear_cookies()
  end

  test("lists the addresses, the default one marked") do
    sign_in
    response = get("/account/addresses")
    assert_eq(res_status(response), 200)
    assert_eq(view_path(), "addresses/index.html")
    body = res_body(response)
    assert_contains(body, "12 Rue Sherbrooke")
    assert_contains(body, "<p class=\"eyebrow\">Default</p>")
    assert_contains(body, "name=\"_csrf_token\"")
    assert_contains(body, "<option value=\"FR\">France</option>")
  end

  test("creates, updates, makes default and deletes an address") do
    sign_in
    response = post(
      "/account/addresses",
      {
        "first_name": "Ada",
        "last_name": "Lovelace",
        "address1": "5 Rue de Rivoli",
        "city": "Paris",
        "zip": "75001",
        "territory_code": "fr"
      }
    )
    assert_eq(res_status(response), 302)
    assert_eq(res_location(response), "/account/addresses")
    body = res_body(get("/account/addresses"))
    assert_contains(body, "Address added.")
    assert_contains(body, "5 Rue de Rivoli")
    assert_contains(body, "Paris 75001")
    new_id = "gid://shopify/CustomerAddress/2"
    assert_contains(body, "value=\"#{new_id}\"")
    # the first address stays the default
    assert_contains(res_body(get("/account")), "12 Rue Sherbrooke")

    response = post(
      "/account/addresses/update",
      {
        "address_id": new_id,
        "address1": "8 Rue de Rivoli",
        "city": "Paris",
        "zip": "75004",
        "territory_code": "FR"
      }
    )
    assert_eq(res_location(response), "/account/addresses")
    body = res_body(get("/account/addresses"))
    assert_contains(body, "Address saved.")
    assert_contains(body, "8 Rue de Rivoli")
    assert_not(body.contains("5 Rue de Rivoli"))

    post("/account/addresses/default", {"address_id": new_id})
    body = res_body(get("/account"))
    assert_contains(body, "8 Rue de Rivoli")
    assert_not(body.contains("12 Rue Sherbrooke"))

    response = post("/account/addresses/delete", {"address_id": new_id})
    assert_eq(res_location(response), "/account/addresses")
    body = res_body(get("/account/addresses"))
    assert_contains(body, "Address deleted.")
    assert_not(body.contains("8 Rue de Rivoli"))
    assert_contains(body, "12 Rue Sherbrooke")
    assert_contains(res_body(get("/account")), "No default address yet.")
  end

  test("a refused address shows the form again, filled in, with Shopify's reason") do
    sign_in
    response = post(
      "/account/addresses",
      {
        "first_name": "Ada",
        "city": "Lyon",
        "territory_code": "FR"
      }
    )
    assert_eq(res_status(response), 422)
    body = res_body(response)
    assert_contains(body, "Address line 1 is required")
    assert_contains(body, "value=\"Lyon\"")
    assert_contains(body, "<option value=\"FR\" selected>France</option>")
    # nothing was added
    assert_not(res_body(get("/account/addresses")).contains("Lyon"))
  end

  test("updating or deleting an address that is not theirs is refused") do
    sign_in
    for action in ["update", "delete", "default"]
      response = post(
        "/account/addresses/#{action}",
        {
          "address_id": "gid://shopify/CustomerAddress/999",
          "address1": "1 Main St",
          "city": "Ottawa",
          "territory_code": "CA"
        }
      )
      assert_eq(res_location(response), "/account/addresses")
      assert_contains(res_body(get("/account/addresses")), "Address not found")
    end
    response = post(
      "/account/addresses/update",
      {
        "address_id": "gid://shopify/CustomerAddress/1",
        "address1": "",
        "city": "Ottawa",
        "territory_code": "CA"
      }
    )
    assert_eq(res_location(response), "/account/addresses")
    body = res_body(get("/account/addresses"))
    assert_contains(body, "Address line 1 is required")
    assert_contains(body, "12 Rue Sherbrooke")
  end
end
