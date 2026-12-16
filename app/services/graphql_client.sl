# The adapter between the app and a GraphQL API over HTTP: both of Shopify's
# (Storefront, Customer Account) go through it.
#
# It translates the transport's world into the caller's: every way the API
# fails to answer (an HTTP error, a timeout, a refused connection, a body that
# is not JSON), its GraphQL errors and a mutation's userErrors all raise the
# caller's own error class (ShopifyError, CustomerAccountError). Nothing past
# it sees an HTTP status.
class GraphqlClient
  # name: how messages call the API ("Shopify"); error: the class raised
  new(name, endpoint, headers, error)
    @name = name
    @endpoint = endpoint
    @headers = headers
    @error = error
  end

  # The answer's data; GraphQL errors raise
  def query(gql, variables = {})
    reply = @post({"query": gql, "variables": variables})
    errors = reply["errors"] ?? []
    throw @error.new(GraphqlClient.messages(errors)) if errors.any?

    reply["data"]
  end

  # One POST, its JSON answer as a Hash
  def post(body)
    headers = {"Accept": "application/json", "Content-Type": "application/json"}.merge(@headers)
    let response = nil
    try
      response = HTTP.request("POST", @endpoint, {
        "headers": headers,
        "timeout": 10
      }, json_stringify(body))
    catch e
      throw @error.new("#{@name} unreachable: #{e}")
    end
    status = response["status"]
    throw @error.new("#{@name} answered HTTP #{status}") unless status >= 200 && status < 300

    reply = json_parse(response["body"]) rescue nil
    throw @error.new("#{@name} answered a body that is not JSON") unless reply.is_a?("hash")

    reply
  end

  # A mutation's payload out of its data; its userErrors raise `error`
  static def payload(data, name, error)
    payload = data[name]
    errors = payload["userErrors"] ?? []
    throw error.new(GraphqlClient.messages(errors)) if errors.any?

    payload
  end

  # GraphQL errors or userErrors, as one message
  static def messages(errors)
    errors.map { |err| err["message"] }.join("; ")
  end
end
