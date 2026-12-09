# storefront-demo

A headless Shopify storefront in Soli, on the Storefront API (mock.shop unless
`SHOPIFY_STORE_DOMAIN` is set).

## What it shows

- **A colourway hero.** When the shop sells one product in several colours
  ("Soft Cotton Hoodie in Jam", "… in Ocean"), the home page opens on it: each
  swatch floods its colour over the page from where it was clicked. Radios and
  CSS only (`:has()`, `clip-path`): arrows and clicks need no JavaScript, and
  reduced motion turns the flood off. `Colourways.family` finds the family in
  the best sellers' titles.
- **View components** in `app/views/components/`: `product_card`,
  `product_grid`, `price`, `collection_tile`, `shelf` (a titled section with a
  block), `swatch` and `colourway_hero` (its logic in
  `app/components/colourway_hero_component.sl`). The LiveView filters render
  the same `product_grid` as the server pages.
- **Catalog pages** rendered on the server, Storefront API answers cached in
  SoliKV (`SHOPIFY_CACHE_TTL`, 300 s), the cart never.
- **Live stock.** A product page is one shared LiveView per product (a room,
  named by the mount URL). A signed `products/update` webhook updates every open
  page of that product: `bin/stock <handle> <qty|restock>` sends one.
- **Live cart drawer.** "Add to cart" goes over the socket and opens the drawer;
  its steppers, Remove, Escape and the backdrop work the same way, and every
  tab of the session follows. No JavaScript of the app's own: only
  `/live/client.js`. Without JavaScript, the forms post to the cart pages.
- **Search as you type.** The header box is a per-session LiveView: after
  250 ms without a keystroke it shows six products from the cached search;
  Escape or a click elsewhere closes it, Enter opens the full `/search` page
  (also the form's only behaviour without JavaScript).
- **Collection filters.** Size, colour, price and stock checkboxes and a sort
  reload the grid over the socket and write the choice into the address bar
  (`?opt=Size:Small|Color:Green&max=50&sort=price-asc`), so a shared link opens
  the same page. Filters go to Shopify as `ProductFilter` inputs and are applied
  in the app as well: mock.shop ignores them and offers no facets, so the
  facets are counted from the collection's products. Without JavaScript the
  same controls are a GET form with an Apply button.
- **Sessions on SoliKV** (`SOLI_SESSION_DRIVER=solikv`): a LiveView handler
  writes the session (a new cart's id), and a socket cannot rewrite a cookie.
- **Markets and languages.** A country and language selector (a plain POST
  form; `?country=FR&locale=fr` on any URL does the same) keeps the choice in
  the session. Every Storefront query is sent with `@inContext(country:,
  language:)`, cache keys include both, a new cart carries
  `buyerIdentity.countryCode`, and a country change moves the cart with
  `cartBuyerIdentityUpdate`. Prices are formatted in the currency Shopify
  returns, the UI is in English and French (`config/locales/*.yml`), and
  `<html lang>` follows. Live views render in their shopper's language; a
  product's stock room is one per market (`product-sweatpants-CA-fr`).
  mock.shop sells to Canada only (CAD, untranslated content): the stub serves
  FR (EUR) and US (USD) to test the rest.
- **SEO.** `/robots.txt`, `/sitemap.xml` (home, collections and products, with
  `lastmod` and an alternate per language), and per page a title, meta
  description, canonical URL, hreflang alternates, Open Graph and Twitter
  tags. JSON-LD: `Product` (an `Offer` per variant with price, currency,
  availability and SKU) and `BreadcrumbList` on product pages, `Organization`
  and `WebSite` with a `SearchAction` on the home page.
- **Customer accounts** (Shopify Customer Account API, as Hydrogen's
  `createCustomerAccountClient` does it):
  - Sign-in is OAuth 2.0 with PKCE (S256), as a public client: no secret.
    `/account/login` keeps the state, the nonce and the verifier in the session,
    then sends the shopper to Shopify. `ui_locales` asks for the page in the
    shopper's language.
  - `/account/authorize` checks the state and exchanges the code. It checks the
    id_token's nonce (the payload only: the signature is not verified, see
    below) and keeps the access, refresh and id tokens in the session.
  - An access token is refreshed a minute before it expires. A failed refresh
    signs the shopper out with a friendly page.
  - Endpoints come from discovery: `/.well-known/openid-configuration` and
    `/.well-known/customer-account-api`.
  - Pages:
    - `/account`: profile, last five orders, default address.
    - `/account/orders/:id`.
    - `/account/addresses`: add, edit, delete and make default, as plain forms
      with a CSRF token that work without JavaScript.
    - `/account/profile`: edits the name through `customerUpdate`.
  - Sign-out (`POST /account/logout`) clears the session, then ends Shopify's
    session too (`id_token_hint`, `post_logout_redirect_uri`).
  - Signing in hands an existing cart to the customer
    (`cartBuyerIdentityUpdate` with `customerAccessToken`). A cart created or
    moved while signed in carries the token as well.
  - The header shows "Sign in", or the customer's first name.
  - mock.shop has no Customer Account API: `/account/login` says so until the
    variables below are set.

Specs: `bin/test` (starts the Shopify stub in `stubs/shopify`, then `soli test`;
`SOLI=/path/to/soli bin/test` runs another build).

## Getting Started

### Development Server

Start the development server with hot reload:

```bash
soli serve . --dev
```

Your app will be available at [http://localhost:5011](http://localhost:5011)

### Customer accounts

With a real shop:

1. In the Shopify admin, install the **Headless** sales channel and open a
   storefront.
2. Under **Customer Account API**, set the client type to **Public**. Add the
   callback URL `https://<your app>/account/authorize`, the JavaScript origin
   `https://<your app>`, and the logout URL `https://<your app>/`.
3. Copy the client id into `.env`:

   ```bash
   SHOPIFY_CUSTOMER_ACCOUNT_CLIENT_ID=shp_…
   SHOPIFY_SHOP_DOMAIN=your-shop.myshopify.com  # or SHOPIFY_STORE_DOMAIN
   APP_URL=https://<your app>                   # redirect URI and token Origin
   ```

Shopify only redirects to https callback URLs. To try it locally, put the app
behind an https tunnel and set `APP_URL` to the tunnel's address.

Without a shop, sign in against the stub. It approves at once, with no
password: a localhost test fixture. Its customer is Ada Lovelace, with two
orders and one address. Run it in a second terminal:

```bash
(cd stubs/shopify && soli serve . --port 47392)
```

Then add to `.env`:

```bash
SHOPIFY_CUSTOMER_ACCOUNT_CLIENT_ID=stub-client
SHOPIFY_CUSTOMER_ACCOUNT_URL=http://127.0.0.1:47392
# The app refuses loopback addresses by default (SSRF guard): allow the stub only
SOLI_HTTP_ALLOW_HOSTS=127.0.0.1:47392
```

Run `soli serve . --dev` and click **Sign in**. The stub also answers the
Storefront API cart mutation that hands a cart to the customer. Set
`SHOPIFY_API_URL=http://127.0.0.1:47392/graphql` to use its catalog as well.

What the stub does not prove:

- The id_token's signature. The app reads only its payload: it comes straight
  from Shopify's token endpoint over TLS (OIDC Core 3.1.3.7). Checking it
  against the shop's JWKS is not done.
- That Shopify takes these exact GraphQL fields for the current API version.
- That the Storefront API accepts this access token as
  `buyerIdentity.customerAccessToken` for your shop.

### Production Server

Start the production server:

```bash
soli serve . --port 5011
```

Or run as a daemon:

```bash
soli serve . -d
```

## Project Structure

```
storefront-demo/
├── app/
│   ├── assets/
│   │   └── css/
│   │       └── application.css  # Source CSS with Tailwind directives
│   ├── controllers/     # Request handlers
│   ├── models/          # Data models
│   └── views/           # HTML templates
│       ├── home/        # Home page views
│       └── layouts/     # Layout templates
├── config/
│   └── routes.sl      # Route definitions
├── db/
│   ├── migrations/      # Database migrations
│   ├── seeds/           # Additional seed files (soli db:seed generate)
│   └── seeds.sl         # Database seeds (soli db:seed)
├── public/              # Static assets (compiled output)
│   ├── css/
│   │   └── application.css  # Compiled CSS (generated)
│   ├── js/
│   └── images/
├── tests/               # Test files
└── soli.toml            # Project manifest
```

## CSS

Tailwind is compiled by `soli` itself — there is no `package.json` and no
`node_modules`. `soli serve . --dev` rebuilds `public/css/application.css`
from `app/assets/css/application.css` on every change, using a standalone
Tailwind binary cached in `~/.soli/bin/`. Tailwind's configuration is
CSS-first (`@theme` in `application.css`), so there is no `tailwind.config.js`
either.

## Database Migrations

Generate a new migration:

```bash
soli db:migrate generate create_users
```

Run pending migrations:

```bash
soli db:migrate up
```

Rollback last migration:

```bash
soli db:migrate down
```

Check migration status:

```bash
soli db:migrate status
```

## Database Seeds

Populate the database with sample or initial data. Edit `db/seeds.sl` (and add ordered
files under `db/seeds/`), then run:

```bash
soli db:seed
```

Seeds are not tracked and re-run every time, so keep them idempotent (guard inserts with
`first_by` / `find_by`). Generate an additional ordered seed file:

```bash
soli db:seed generate demo_users
```

## Documentation

- [Soli MVC Documentation](https://soli.solisoft.net/docs)
- [Soli Language Reference](https://soli.solisoft.net/docs/soli-language)
- [Authorization & Policies](https://soli.solisoft.test/docs/security/authorization)
- [Tailwind CSS](https://tailwindcss.com/docs)

## License

MIT
