# Splyzo Batch 5 UI — alerts, contact, timing, ADD, GPS, language

Decisions applied: dynamic admin settings, COD first, supplier timing/contact
after order, simple Hindi / Roman Hinglish / English, 5-second screens, no
demo or hard-coded numbers/areas.

## Supplier app

- Notification bell with unread badge in the shell header; polls
  `GET /me/notifications` every 45s while the app is open and on resume
  (in-app only — no push claim). Inbox lists alerts in the chosen language,
  tap marks read and opens Orders (`/supplier/orders/...`) or delivery
  requests (`/supplier/checkout-requests/...`); unknown deepLinks open
  nothing.
- Order cards show the accept countdown (`acceptBy`), human delivery window
  ("Tomorrow, 10:00 AM – 12:00 PM" IST) or the waiting text, and customer
  Call/WhatsApp only when the backend sends `customerContact` (funded,
  role-gated). Reject uses `canReject`, so funded orders can be rejected
  (backend refunds); the reason is still audited.
- Delivery-request cards show the quote countdown and human window.
- Support Call/WhatsApp comes from admin settings (`/support/contact`);
  buttons stay hidden until an admin adds a number.

## Customer app

- ADD on a product card opens the nearby-eligible supplier sheet
  (`eligibleOffers`: supplier, price, delivery charge, minimum). No address
  means "choose address first" and no price is shown. If the address or
  account changes while the sheet is open, the stale choice is refused.
  Catalog, home feed and product offers reset on address/account change;
  explore materials is address-scoped when an address is selected; the
  supplier filter now reaches the address-scoped catalog too.
- Checkout shows a live price-quote countdown (expiry clears the quote) and
  human delivery windows. Order detail shows the supplier name, human
  delivery window, and supplier Call/WhatsApp only after acceptance
  (`supplierContact`); before that it explains when the number will show.
  Support Call/WhatsApp uses the order's settings snapshot, falling back to
  `/support/contact`. COD is hidden when admin settings disable it.
- Notifications: unread badge bell (polling), localised empty/mark-read
  text, deepLink opens the order/suggestion and marks read. Support page
  shows admin Call/WhatsApp or an honest "number not added yet" note.
- GPS: consent copy before capture, accuracy/capturedAt sent with
  `gpsConsent: true`, weak GPS (>500 m) is not saved, manual/city/PIN/
  locality change drops coordinates, saved location can be removed from the
  address editor (`latitude: null`). Editing an address no longer resends
  old coordinates without consent.
- Language: home sections, search, profile tiles, notifications, support,
  orders, checkout and ADD now use Hindi/Roman/English strings; semantics
  labels on ADD, bell, countdown, contact buttons, language chips and the
  banner. Fresh Green banner highlight is no longer green-on-green
  (`accentOnFresh`, AA on both gradient ends).

## Shared (`packages/splyzo_ui`)

- `SplyzoCountdown`, `SplyzoContactActions` (tel:/wa.me, numbers cleaned,
  WhatsApp never invents a country code), human IST delivery window and
  duration helpers, 59 new trilingual strings (131 total, completeness
  tested), `url_launcher` dependency.

## Screenshots

Visual-review capture tests now include supplier notifications
(`11-notifications`) and customer notifications
(`customer-notifications`) alongside the existing screens; run with
`SPLYZO_CAPTURE_DIR` / `SPLYZO_CUSTOMER_CAPTURE_DIR` set. No golden files:
font rendering differs across machines, so captures stay review artefacts.

## Known gaps

- Push notifications are still not claimed; alerts are in-app + polling.
- Server notification title/body remain English; known event types are
  re-worded locally, unknown ones fall back to server text.
- Product page offers come from the card's `eligibleOffers`; opening a
  product without them (deep link) still uses public offers with hidden
  price until an address-scoped product-offers endpoint exists.
