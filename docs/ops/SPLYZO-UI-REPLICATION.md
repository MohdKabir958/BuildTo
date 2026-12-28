# Splyzo UI replication — TechGetSolution vs BuildTo (2026-12-28)

Method: cloned TechGetSolution/Splyzo_user + Splyzo_splier, rendered TGS
customer home and BuildTo customer home / supplier screens at 393×852 with
the existing capture tests, compared layout/spacing/tokens screen by screen.
Skin only: TGS demo claims are never copied (30-minute delivery, coupon
SPLYZO10, no-minimum, store-open hours, demo data/images, Google sign-in).

## Same already

- Fresh Green tokens: primary #1E9E4A, primaryDark #147A38, primaryLight
  #4CC96F, orange #FF7A00, accentSoft #FFEEDD, background #F6FBF3,
  mintSoft #E3F5E5, textDark #1B3320, textGrey #5F7263, logoNavy #062158.
- AppBar white, title 19 w800 green; card radius 18; field radius 14;
  chip radius 20; Roboto; Material 3.
- Customer bottom nav 5 tabs (Home/Categories/Cart/Orders/Profile) and
  supplier 5 tabs with badge counts; section title 17pt with orange bar;
  product card with ADD; banner gradient green with verified/delivery row.

## Not same — fixed in Batch 5 UI

- Section "View all" was danger red → orangeDark (TGS orange family, AA).
- Section title metrics → TGS: bar 4×18 radius 2, gap 8, padding 22/12.
- Search field → TGS: white fill, radius 16, padding 16×15 (was mint pill
  radius 25). Suffix stays a real search button (TGS mic icon is dead).
- Banner → TGS: radius 20, padding 20, title 20 w900 height 1.25, centred
  content with 12 gap (was radius 15, 16pt, space-between empty middle).
  Gradient stays dark-green for AA white text (TGS light end fails AA);
  highlight is accentSoft, not green-on-green.
- Quick-action row added (TGS 4 white cards, radius 16, padding 16×6,
  orange icon 27, label 12 w800, gap 12) wired to real pages only:
  Bulk quote, Your orders, Saved offers, Help & support (TGS Calculator /
  Expert Services / Offers have no BuildTo backend, not faked).
- Location pill: one line with ellipsis, 12.5 w800 (was wrapping 3 lines).

## Not same — intentional (decisions, do not "fix")

- Border #5F8F6E vs TGS #DCEEDC and orangeDark #A84A00 text: AA contrast.
- No 30-min pill/claims, coupon, no-minimum badges, store hours: supplier
  sets delivery timing; admin settings govern offers/minimums.
- Header keeps logo + address pill + notification bell (TGS: Deliver-to +
  30-min pill); bell/badge is Batch 5 requirement.
- Supplier tabs Home/Orders/Products/Stock/More vs TGS Dashboard/Orders/
  Products/Quotes/Services/Profile: BuildTo stock/delivery/finance live
  under More; quotes/services are RFQ/delivery-request flows, not tabs.
- Prices hidden until address chosen; ADD opens nearby-supplier sheet
  (TGS single-store ADD) — marketplace decision.

## Still to compare in Batch 6 (phone screenshots)

- Auth/onboarding, product detail, checkout, order tracking, supplier
  dashboard cards, earnings/finance, shop profile: token-level match
  verified, pixel spacing needs device screenshots with real fonts
  (capture tests render without Roboto, so text metrics differ).
- Category tile images and logo asset render on device; capture fixture
  images are blank placeholders.
