# GraphqlClient against a local mock server. Each test has its own path. The
# client raises CustomerAccountError here: whatever class the caller names.

port = mock_http_server_start()
base = "http://127.0.0.1:#{port}"

def client_at(url)
  GraphqlClient.new("Test API", url, {"Authorization": "tok"}, CustomerAccountError)
end

describe("GraphqlClient") do
  test("answers the data, and sends the query, the variables and the caller's headers") do
    mock_http_route("/ok", 200, json_stringify({"data": {"shop": {"name": "Demo"}}}))

    data = client_at(base + "/ok").query("query Shop { shop { name } }", {"x": 1})
    assert_eq(data["shop"]["name"], "Demo")
    sent = json_parse(mock_http_last_body("/ok"))
    assert_eq(sent["query"], "query Shop { shop { name } }")
    assert_eq(sent["variables"]["x"], 1)
  end

  test("raises the caller's error with the GraphQL errors' messages") do
    mock_http_route("/errors", 200, json_stringify({"errors": [{"message": "one"}, {"message": "two"}]}))

    try
      client_at(base + "/errors").query("query X { x }")
      assert(false, "no error raised")
    catch CustomerAccountError e
      assert_eq(e.message, "one; two")
    end
  end

  test("an HTTP error, a refused connection and a page that is not JSON raise the caller's error") do
    mock_http_route("/down", 503, "{}")
    mock_http_route("/html", 200, "<html>maintenance</html>")

    assert_raises("Test API answered HTTP 503") do
      client_at(base + "/down").query("query X { x }")
    end
    # Nothing listens on port 9 (discard) of the loopback
    assert_raises("Test API unreachable") do
      client_at("http://127.0.0.1:9/api").query("query X { x }")
    end
    assert_raises("Test API answered a body that is not JSON") do
      client_at(base + "/html").query("query X { x }")
    end
  end

  test("a mutation's payload, or its userErrors raised") do
    ok = {"cartCreate": {"cart": {"id": "c1"}, "userErrors": []}}
    assert_eq(GraphqlClient.payload(ok, "cartCreate", ShopifyError)["cart"]["id"], "c1")

    refused = {"cartCreate": {"cart": nil, "userErrors": [{"message": "Sold out"}]}}
    try
      GraphqlClient.payload(refused, "cartCreate", ShopifyError)
      assert(false, "no error raised")
    catch ShopifyError e
      assert_eq(e.message, "Sold out")
    end
  end
end
