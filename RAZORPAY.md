# Razorpay in SMARTAI

Two payments, two payees. They share one gateway and one set of routes.

| Who pays | What for | Which account |
| --- | --- | --- |
| Society | Installation fee ₹1,00,000 plus the first month at ₹200 per resident user | SMARTAI account |
| Resident or owner | Maintenance, housing tax, electricity, water, gas, FASTag, challan, clubhouse slot | The colony's own account when the colony pasted its keys, otherwise the SMARTAI account with the amount tracked as held for that colony |

## Routes

- `POST /api/payments/razorpay/order` - creates the order. `purpose` is `bill`, `amenity` or
  `platform_plan`. The amount is worked out on the server from what is actually owed; the browser
  and the app never send a price.
- `POST /api/payments/razorpay/verify` - the signature is checked with HMAC-SHA256 and the payment
  is then fetched back from Razorpay, so a forged callback cannot mark a bill paid.
- `GET /api/payments/razorpay/order/:ref` - status. This is what settles a payment when the payer
  closed the browser: the server asks Razorpay directly.
- `POST /api/payments/razorpay/webhook` - optional safety net. Set the same secret in the Razorpay
  dashboard and in the panel. The route reads the raw body, so it is mounted before `express.json()`.
- `GET /pay/:ref` - the hosted checkout page. The Flutter app opens this, which is why no native
  Razorpay SDK is needed and the same code works on Android, iOS and the web build.
- `GET /api/payments/razorpay/status`, `POST /api/payments/razorpay/settings`,
  `POST /api/payments/razorpay/society-keys`, `GET /api/payments/razorpay/orders` - the panel.

## Keys

The keys are never in the repository: this repo is public. They come from `RAZORPAY_KEY_ID` and
`RAZORPAY_KEY_SECRET` in the host environment when those are set, otherwise from the row saved in
the panel (Society Admin -> Razorpay & Collections -> SMARTAI account). Secrets are write-only: the
status route returns the key id and whether a secret exists, never the secret itself.

## What a payment closes

- A bill (`bill_xxx`) or one line of it (`inv_xxx:maintenance`): the line is marked paid and a
  numbered receipt is minted, exactly as a desk payment would.
- A whole invoice (`inv_xxx`): every unpaid line is closed and receipted separately, so the ledger
  stays line by line.
- A clubhouse booking: the booking becomes CONFIRMED with an AMN receipt.
- The plan: `platform_subscriptions` is written for the colony and the site unlocks.

## Settlement to a colony

Money taken on the SMARTAI account for a colony's bills belongs to that colony. Each such order is
stored with `held_for_society = 1` and the panel shows the running total, so the transfer to the
colony is a known number rather than a guess. Razorpay Route is the alternative once a colony is
onboarded as a linked account.
