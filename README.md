<p align="center"><img src=".github/assets/lunixi-logo.svg" width="300" alt="Lunixi"></p>

# Lunixi Ruby SDK

**Version 1.0.1 uses canonical minor-unit strings for money.** This is a breaking change from 0.x; update request and response handling together. See [migration](MIGRATION-1.0.md).

[English](README.md) · [Türkçe](README.tr.md) · [Documentation](https://docs.lunixi.com/sdks/ruby) · [Rails sample](samples/rails)

Server-side Ruby client for Lunixi payments, fraud and signed gateway requests. It signs requests with OpenSSL Ed25519, caches tokens across threads, preserves canonical minor-unit strings, retries safe operations with the same idempotency key, and verifies raw-body v2 webhooks. Private keys and card details stay out of the browser and application logs.

## Requirements and installation

Ruby **3.3+**, OpenSSL with **Ed25519** support, and Bundler. The runnable Rails sample uses **Rails 8.1** and SQLite. The core gem does not depend on Rails.

Add the published [1.0.1 dependency from RubyGems](https://rubygems.org/gems/lunixi-sdk/versions/1.0.1) and run `bundle install`:

```ruby
source 'https://rubygems.org'
gem 'lunixi-sdk', '1.0.1'
```

Keep `Gemfile.lock` to retain the reviewed dependency resolution.

Inside this checkout, `bundle exec ruby …` loads the local gem. An application can use a reviewed checkout with `gem 'lunixi-sdk', path: '/absolute/path/to/lunixi-ruby'`. Pin an audited commit when using a Bundler Git source. Never use an unpinned moving branch for a production deployment.

## Create a client

```ruby
require 'lunixi'

lunixi = Lunixi::Client.new(
  base_url: ENV.fetch('LUNIXI_BASE_URL'), # https://api-gateway.lunixi.com
  key_id: ENV.fetch('LUNIXI_KEY_ID'),
  private_key: File.read(ENV.fetch('LUNIXI_PRIVATE_KEY_PATH')),
  timeout: 30,
  max_retries: 2
)
```

Create one client per merchant connection and reuse it across requests. The key determines TEST/LIVE behavior; there is no fake local sandbox switch. Keep the private key outside the public web root and source control. Register its public key in the Lunixi dashboard. Accepted private-key encodings are Ed25519 PKCS#8 PEM, base64 PKCS#8 DER, or a base64 32-byte seed / 64-byte secret key. OpenSSL performs all curve operations.

Generate a new key pair securely on your own server:

```bash
umask 077
openssl genpkey -algorithm ED25519 -out lunixi-private.pem
openssl pkey -in lunixi-private.pem -pubout -out lunixi-public.pem
```

Only register `lunixi-public.pem` in the dashboard. Keep the private key in your secret store; the SDK never prints it.

## Start checkout

Calculate the total on the server and persist a UUID idempotency key with the payment attempt **before** calling Lunixi. Reuse that key after a timeout or process restart; create a different key only for a genuinely new operation.

```ruby
result = lunixi.payments.create_intent(
  {
    amount: "10050", # 100.50 TRY; integer kuruş, never 100.50
    currency: 'TRY',
    orderId: order.public_id,
    callbackUrl: 'https://merchant.example/payments/return',
    # Order details every payment requires (take them from your checkout, never a placeholder).
    # buyer.ip may be left out on an intent: the Lunixi form takes it from the buyer's browser.
    buyer: { name: 'Ada', surname: 'Yilmaz', identityNumber: '11111111111', email: 'ada@example.com',
             gsmNumber: '+905350000000', city: 'Istanbul', country: 'Turkey', zipCode: '34000' },
    billingAddress: { contactName: 'Ada Yilmaz', address: 'Example Street 1', city: 'Istanbul', country: 'Turkey', zipCode: '34000' },
    shippingAddress: { contactName: 'Ada Yilmaz', address: 'Example Street 1', city: 'Istanbul', country: 'Turkey', zipCode: '34000' },
    basketItems: [{ id: 'item-1', name: 'Product', category1: 'Electronics', itemType: 'PHYSICAL', price: "10050" }],
    enabledInstallments: [1, 2, 3] # optional: at most 3 installments
  },
  idempotency_key: order.persisted_payment_attempt_key
)

intent_id = result.fetch('data').fetch('paymentId')
checkout_token = result.fetch('data').fetch('token')
# Persist the intent id and encrypt the checkout token at rest.
# Optional hosted checkout uses the validated backend paymentPageUrl, never a URL built from this token.
```

Response envelopes are retained as received. An HTTP 2xx response, an intent/token, a return URL or an intermediate split state **does not mean funds were captured**. Confirm a verified payment webhook and reconcile the persisted intent, order reference, currency, amount and final status before fulfillment.

The shared Lunixi form owns enabled payment methods and supports the methods configured for the merchant, including eligible alternative methods and multi-card flows. Availability remains merchant/account dependent. Do not collect PAN/CVV through this SDK. The Rails example demonstrates fixed-total single-intent checkout; adapt accounting and final settlement checks before enabling split settlement, customer-paid insurance or surcharges in that example.

## API coverage

| Operation | Ruby API |
| --- | --- |
| Create intent | `payments.create_intent(body, idempotency_key:)` |
| Get/list payment | `payments.get(id)`, `payments.list(**filters)` |
| Enabled methods | `payments.methods(payment_method: nil)`, alias `payments.list_payment_methods(payment_method: nil)` |
| Pay with any method | `payments.direct_method_payment(body_or_request, idempotency_key:)`, `Lunixi::DirectMethodPaymentRequest` |
| Payment action | `payments.confirm_payment_action(payment_id, action_id, input)`, `payments.resend_payment_action(payment_id, action_id)` |
| Promissory notes | `payments.get_promissory_notes(id)`, `payments.cancel_promissory_notes(id, serial_numbers: nil, idempotency_key: nil)`, `payments.download_promissory_note_document(id, locale: nil)` |
| Bank transfer exceptions | `payments.list_bank_transfer_exceptions(environment: nil, status: nil, limit: nil)`, `payments.accept_bank_transfer_exception(id)`, `payments.mark_bank_transfer_exception_refunded(id)` |
| Address dictionary | `reference.list_provinces`, `reference.list_districts(province_code)`, `reference.list_neighborhoods(district_code)` |
| Capture/preauthorization | `payments.capture(id, idempotency_key:)` |
| Full/partial refund | `payments.refund(id, idempotency_key:, reason: nil)` |
| Refund to wallet | `payments.refund_to_wallet(id, { amount:, reason:, programId:, customerId: }, idempotency_key:)` (POST `/payments/{id}/refund-to-wallet`, signed, permission `payment:refund-to-wallet`; a captured LIVE payment to the buyer's wallet; `customerId` = STRONG match, else the order's phone = WEAK; no wallet user → card; marketplace / split refused; empty request = remaining amount, no body), `payments.refund_to_wallet_eligibility(id, { customerId:, programId: })` (POST `…/refund-to-wallet/eligibility`, signed, read-only, no key) → `eligible`, `matchedBy`, `matchStrength`, `maskedTarget`, `defaultDestination` (`CARD`), `reason` |
| Void authorization | `payments.void(id, idempotency_key:)` |
| Split payment (1–5 legs) | `payments.split(body, idempotency_key:)` |
| Split status/list/refund | `payments.get_split(id)`, `payments.list_splits(**filters)`, `payments.refund_split(id, amount:, idempotency_key:, reason: nil)` |
| Marketplace intent | `payments.create_marketplace_intent(body, idempotency_key:)` |
| BIN and installments | `payments.bin_info(bin_or_pan)`, `payments.installment_options(body_or_request)`, `payments.card_taxonomy`, `Lunixi::InstallmentOptionsRequest` |
| Stored cards | `payments.store_card(body_or_request, idempotency_key:)`, `payments.list_stored_cards(card_user_key)`, `payments.get_stored_card(token)`, `payments.deactivate_stored_card(token, idempotency_key:)`, `Lunixi::StoreCardRequest` |
| Payment analytics | `payments.failover_recovery_analytics(**filters)`, `payments.provider_credential_analytics(credential_id, **filters)` |
| Payment links | `payment_links.create`, `list`, `get`, `update`, `pause`, `resume`, `deactivate`, `action`, `send_link`, `qr`, `list_attempts`, `list_payments` |
| Payment link image | `payment_links.create_image_upload`, `payment_links.confirm_image_upload(asset_id)`, `payment_links.upload_image(file_name:, content_type:, content:)` |
| Fraud decision | `fraud.evaluate(body)` |
| Fraud decision log | `fraud.decisions.list(**filters)`, `fraud.decisions.get(trace_id)`, `fraud.decisions.latest_for_payment(payment_id)` |
| Fraud transaction event | `fraud.record_event(body, idempotency_key:)` (same as `fraud.events.record`), `fraud.events.record_batch(events, idempotency_key:)` |
| Physical POS payments | `physical_pos.create_payment(request, idempotency_key:)`, `create_reversal(payment_id, request, idempotency_key:)`, `cancel_payment`, `get_payment`, `list_payments`, `list_transactions`, `get_transaction`, `list_ambiguous_payments` |
| Physical POS reports and end-of-day | `physical_pos.get_sales_summary`, `get_tax_summary`, `list_settlements`, `start_settlement(device_id, idempotency_key: nil)`, `list_settlement_runs`, `get_settlement_run` |
| Physical POS management | `physical_pos_management` stores, registers, terminals (bank and provider rows, device links), devices and identity keys, end-of-day policies, catalog and overview |
| Wallet | `wallet.ping`, `wallet.end_users`, `wallets`, `deposits`, `corporate`, `fees`, `transfers`, `withdrawals`, `operations`, `topups`, `payments`, `qr`, `bulk_payouts`, `customer_sessions`, `wallet.portal` |
| Bank accounts | `bank_connect.list_banks`, `list_connections`, `get_connection`, `list_accounts`, `get_account`, `request_sync`, `list_balances`, `list_transactions`, `get_transaction` |
| Bank transfers and FX | `bank_connect.transfers.list_purposes`, `preview(request)`, `create(request, idempotency_key: nil)`, `list`, `get`; `bank_connect.transfer_recipients.list`, `iterate`, `create`, `update(recipient_id, changes)`, `delete`; `bank_connect.fx.list_rates`, `create_quote`, `create_order(request, idempotency_key: nil)`, `list_orders`, `get_order` |
| POS accounts (bank records) | `bank_connect.pos_accounts.list_accounts`, `get_account`, `list_terminals`, `list_transactions`, `list_statement`, `get_day_summary(pos_account_id, business_date)`, `request_sync` (and the `iterate_*` forms) |
| Sanctions screening | `sanction.screen_name`, `screen_wallet`, `screen_website`, `screen_account`, `screen_transaction`, `screen_public_procurement_ban`, `screen_adverse_media`, monitoring, entity intelligence, `list_blacklist_entries`, `Lunixi::Sanction.clear_screening?(result)` |
| Insurance | `insurance.list_products`, `search_products`, `create_quote`, `create_order`, `bind_payment`, `confirm_payment`, `issue_policy`, `cancel_order`, `refund_premium`, policy files, reconciliation, leads |
| Subscriptions | `subscriptions.create(request, idempotency_key:)`, `get`, `list`, `cancel`, `pause`, `resume`, `change_plan`, `audit_logs`; sub-clients `plans`, `customers`, `cards`, `invoices`, `portal`, `products`, `features`, `addons`, `usage` |
| KYC / KYB / evidence | `kyc.create_session`, `get_session`, `list_sessions`, `set_jurisdiction`, `set_primary_document`, `upload_document`, `timeline`, `submit`, `manual_review`, `evidence_request`, merchant policy, webhook outbox, erasure requests |
| Identity signals | `identity.analyze_sync`, `analyze`, `account_links`, `get_session`, `related_sessions`, `timeline`, `top_sources`, `list_sessions` |
| Marketplace | `marketplace.create_checkout_intent`, `charge_marketplace_card2d`, `charge_marketplace_card3d`, sub-dealers, commissions, payouts, audit log |
| Other documented endpoints | `request(method, path, body: nil, query: {}, idempotency_key: nil, signed: true, binary: false, accept: 'application/json', max_retries: nil)` |

Every payment body carries the order details (`Lunixi::OrderDetails`): `buyer` (`name`, `surname`, `identityNumber` — Turkish ID or passport number, `email` — ASCII, `gsmNumber`, `city`, `country`, `zipCode`, `ip` — the buyer's browser IP), `billingAddress` (`contactName`, `address`, `city`, `country`, `zipCode`) and at least one `basketItems` entry (`id`, `name`, `category1`, `itemType`, `price`; the prices add up to the amount); a `PHYSICAL` item also needs `shippingAddress`. On `create_intent`, `create_marketplace_intent` and `marketplace.create_checkout_intent` `ip` may be left out (`Lunixi::CHECKOUT_INTENT_BUYER_OPTIONAL_FIELDS`): the Lunixi form takes it from the buyer's browser. `create_intent`, `create_marketplace_intent`, `direct_method_payment`, `split`, the marketplace intents and card charges, `store_card` (buyer and billing address only) and `wallet.topups.start_card` (buyer and billing address, `shippingAddress` optional) raise `ConfigurationError` naming the missing paths before sending; `Lunixi::OrderDetails.missing(body)` returns the same list (`buyer.email`, `basketItems.0.category1`, `shippingAddress`). The field lists are `Lunixi::ORDER_DETAILS_REQUIRED_FIELDS`, `Lunixi::BUYER_REQUIRED_FIELDS`, `Lunixi::ADDRESS_REQUIRED_FIELDS` and `Lunixi::BASKET_ITEM_REQUIRED_FIELDS`. The gateway answers a missing field with 400 `payment.order.field_required` and an invalid one with `payment.order.field_invalid` (`Lunixi::OrderFieldErrorCode`, `Lunixi::OrderFieldReason`).

`amount`, split `totalAmount` and each leg/item price must be positive canonical minor-unit strings within the signed 64-bit fiat range. Root `price`/`paidPrice` are removed fields and rejected even when null. Basket and split totals must agree. Each `basketItems` entry may carry the optional `productCategory`: the Lunixi product category code (for example `'MOBILE_PHONE'`), used by payment methods with legal installment limits (e.g. shopping loan) and other platform features. Leave it out to keep today's behaviour; the gateway rejects an unknown code with 400. The codes are available as `Lunixi::ProductCategory` constants (`Lunixi::ProductCategory::MOBILE_PHONE`, all 40 in `Lunixi::ProductCategory::ALL`); the list only grows by appending, so the value stays a plain string and the SDK does not check it before sending. Intent installments belong to the checkout form; `installment` is rejected on intent creation. The optional `enabledInstallments` list only narrows the installment counts the form offers for one payment (`[1]` = single payment only); the form shows only the counts your panel settings, the card and the platform maximum also allow. Leave it out for no restriction. The list must hold distinct integers 1–36 that include 1; any other list (an empty list included) raises `ConfigurationError` before sending, and the list is sent in ascending order. Set `preauth: true` for authorization, then capture separately with a new durable operation key. Omitting the capture/refund `amount:` keyword asks the gateway to use the remaining amount; explicit nil, numeric, zero, false and noncanonical string amounts are rejected.

```ruby
lunixi.payments.refund('intent_123', amount: "2500",
                      reason: 'Customer request', idempotency_key: refund.persisted_operation_key)

# Advanced transport: a documented existing endpoint, not a second HTTP stack.
banks = lunixi.request('GET', '/api/v1/bank-connect/banks', query: { limit: 20 })
```

Payments, fraud, payment links, physical POS, wallet, bank accounts, sanctions screening, insurance, subscriptions, KYC, identity signals and the marketplace have their own clients; other products use the signed transport with the published gateway schema. JSON is compact UTF-8 with JavaScript integer-index key ordering and compatible numeric formatting, so the signed bytes are exactly the transmitted bytes.

## Payment methods

`payments.list_payment_methods` (signed) returns the methods open for your account. Each method carries its `blockName`, `providerSelection` (`Lunixi::ProviderSelection`), `providerSelectionMode` (`Lunixi::ProviderSelectionMode`) and its providers with the `inputFields` to send in the method block. Always read the provider code from this response; never hard-code it. `payment_method:` narrows the list to one code (`Lunixi::PaymentMethod`); `QR` is sent as `QR_CODE` and a malformed code raises `ConfigurationError` before sending.

`payments.direct_method_payment` starts a payment with any method from your server (`POST /api/v1/payments/direct/payment`, signed). The `idempotency_key:` is required; reuse it when retrying the same payment. Build the body with `Lunixi::DirectMethodPaymentRequest` or pass a raw Hash; both are checked before sending: known fields only (`Lunixi::DIRECT_METHOD_PAYMENT_FIELDS`), exactly the block of the chosen method (`Lunixi::METHOD_BLOCK_FIELDS`, the camelCase method code), card fields (`Lunixi::CARD_ONLY_FIELDS`) only with `CARD`, the block structure (at most 32 fields; strings up to 1024 characters, numbers, booleans, `ADDRESS` objects and `GROUP` lists of up to 10 objects), the promissory-note plan and 1–100 basket items for `SHOPPING_LOAN`.

```ruby
request = Lunixi::DirectMethodPaymentRequest.new('10000', 'TRY', order.reference)
                                            .with_method_fields(Lunixi::PaymentMethod::MOBILE_BILLING, provider_code,
                                                                gsmNumber: '+905321234567')
                                            .with_buyer(buyer).with_billing_address(billing_address) # buyer includes ip here
                                            .with_basket_items(basket_items)
result = lunixi.payments.direct_method_payment(request, idempotency_key: order.payment_operation_key)

action = result.dig('data', 'action')
if action && action['type'] == Lunixi::PaymentActionType::OTP
  lunixi.payments.confirm_payment_action(result.dig('data', 'paymentId'), action['id'], otp: code_from_buyer)
end
```

`confirm_payment_action` sends only `otp` (digits), `consentAccepted` (boolean) and `fields` (the values an `INPUT` action asks for); checkout token fields are rejected. `resend_payment_action` sends a new one-time code; confirm with the new `data.action.id`. A card payment uses `with_card(card_fields)`, `with_installment(count, quote_token)` and `with_force3d(true)`.

### Promissory notes

A `PROMISSORY_NOTE` payment carries its plan: either `with_promissory_note_schedule([{ amount: '5000', dueDate: '2027-01-15' }, …])` (1–24 rows, positive minor-unit amounts adding up to `amount`, `YYYY-MM-DD` dates in order) or `with_promissory_note_count(3)`, never both. `get_promissory_notes(payment_id)` lists the notes (`Lunixi::PromissoryNoteStatus`), `cancel_promissory_notes(payment_id, serial_numbers: nil)` cancels the given notes or every open one (`Lunixi::PromissoryNoteCancelResult`, `Lunixi::PromissoryNoteCancelErrorCode`), and `download_promissory_note_document(payment_id, locale: 'tr-TR')` returns the printable PDF as a frozen binary String. Note changes arrive as `Lunixi::PromissoryNoteEvents` webhooks. `reference.list_provinces`, `list_districts` and `list_neighborhoods` return the address codes of an `ADDRESS` field.

### Bank transfer (Para Transferi)

A `BANK_TRANSFER` payment takes no provider code: send the buyer's bank as `with_method_fields(Lunixi::PaymentMethod::BANK_TRANSFER, nil, bankCode: '0062')`, or `Lunixi::BANK_TRANSFER_OTHER_BANKS_CODE` (`'9999'`) for EFT/FAST from a bank not listed. The response carries a `DISPLAY` action with the transfer instruction to show the buyer:

```ruby
instruction = Lunixi::BankTransferInstruction.from_response(result)
# instruction.iban, instruction.holder_name, instruction.amount_minor, instruction.payment_code, instruction.expires_at
```

`from_response` returns nil when the response has no `DISPLAY` transfer instruction. Late, short and excess transfers become exceptions: `list_bank_transfer_exceptions(environment: 'LIVE', status: 'PENDING_DECISION', limit: 50)`, `accept_bank_transfer_exception(id)` and `mark_bank_transfer_exception_refunded(id)` (`Lunixi::PaymentBankTransferExceptionKind`, `Lunixi::PaymentBankTransferExceptionStatus`, webhook names in `Lunixi::PaymentBankTransferEvents`).

### Split payments

The split body (`Lunixi::SPLIT_PAYMENT_FIELDS`) carries the order details with the legs: `buyer`, `billingAddress`, `basketItems` (adding up to `totalAmount`) and `shippingAddress` for a `PHYSICAL` item. A non-card split leg carries only one of `Lunixi::SPLIT_LEG_BLOCK_FIELDS` (`mobileBilling`, `wallet`, `promissoryNote`); meal card, open banking, shopping loan and bank transfer cannot be legs and are rejected before sending. `list_splits(status: 'COMPLETED', limit: 25)` lists split payments (`Lunixi::LIST_SPLIT_PAYMENTS_FILTERS`). Webhook names are in `Lunixi::SplitPaymentEvents`; add `Lunixi::SPLIT_LEG_EVENTS_SUBSCRIPTION` to an endpoint's event types to also receive leg events.

### BIN, installments and stored cards

`payments.bin_info('45438800')` returns the card and bank details of a BIN or card number prefix (6–19 digits). `payments.installment_options` returns the installment table; with a BIN and `installment` above 1 it also returns the binding `quoteToken` for `DirectMethodPaymentRequest#with_installment`. Its `enabledInstallments` follows the rule of `create_intent`. Card numbers and BINs never appear in error messages or in the `inspect` output of the request builders.

```ruby
options = lunixi.payments.installment_options(
  Lunixi::InstallmentOptionsRequest.new('10000', 'TRY').with_bin_or_pan(bin).with_enabled_installments([1, 2, 3])
)
```

`payments.store_card(Lunixi::StoreCardRequest.new(card, card_user_key, callback_url).with_buyer(buyer).with_billing_address(billing_address), idempotency_key:)` verifies and stores a card (signed; the card holder as the buyer and the billing address are required); `list_stored_cards(card_user_key)` and `get_stored_card(token)` return masked card data, and `deactivate_stored_card(token, idempotency_key:)` removes it (signed). Both writes require the idempotency key.

`payments.create_marketplace_intent` takes the intent body plus `sellers` (`[{ subDealerId:, amountMinor:, scenario: }]`) and `multiSellerPolicy`. Each `amountMinor` is a canonical minor-unit string and the sellers must add up to `amount`; any other total raises `ConfigurationError` before sending.

## Payment links

`client.payment_links` covers `/api/v1/payments/links`. Every call is signed, reads included; the signing key decides the merchant and the TEST/LIVE environment. Responses are the gateway envelope: a list has `data.items` and the top-level `pageInfo` (`hasMore`, `nextCursor`, `totalCount`).

```ruby
link = lunixi.payment_links.create(
  { usage: Lunixi::PaymentLinkUsage::SINGLE_USE, amountMode: Lunixi::PaymentLinkAmountMode::FIXED,
    currency: 'TRY', amountMinor: '150000', title: 'Invoice 42', expiresAt: Time.now + 7 * 86_400 },
  idempotency_key: invoice.link_operation_key
)
link_id = link.dig('data', 'id')
lunixi.payment_links.send_link(link_id, channel: Lunixi::PaymentLinkDeliveryChannel::EMAIL,
                                        recipient_email: 'buyer@example.com', idempotency_key: invoice.send_operation_key)
lunixi.payment_links.update(link_id, link.dig('data', 'rowVersion'), { title: 'Invoice 42 (revised)' })
```

- `create` accepts only `Lunixi::PAYMENT_LINK_SPEC_FIELDS` plus `environment`; `update` takes the link's current `rowVersion` and the changed fields (`nil` clears one) and refuses `Lunixi::PAYMENT_LINK_IMMUTABLE_FIELDS`. A `Time` in `startsAt`, `expiresAt` or `eventAt` is sent as ISO 8601 UTC.
- `create` and `send_link` require the idempotency key; `update`, `pause`, `resume` and `deactivate` take an optional one.
- `list`, `list_attempts` and `list_payments` accept their documented filters only; an Array (for `state`, `usage`, `amountMode`) is sent as a comma list.
- `qr(link_id, format: 'png', size: 512)` returns the image as a frozen binary String.

A link image is uploaded in three steps, or in one call with `upload_image`:

```ruby
image = lunixi.payment_links.upload_image(file_name: 'cover.png', content_type: Lunixi::PaymentLinkImageContentType::PNG,
                                          content: File.binread('cover.png'))
asset_id = image.dig('data', 'assetId') # use as imageAssetId
```

`create_image_upload` returns the upload target (`assetId`, `uploadUrl`, `uploadHeaders`, `expiresAt`); the bytes are then PUT to `uploadUrl`, and `confirm_image_upload(asset_id)` publishes the image. The PUT goes straight to the storage host through the configured transport with only `uploadHeaders`: it never carries the access token, the signature headers or the idempotency key. An upload target that is not HTTPS, not a `PUT` or has malformed headers raises `ApiError` before anything is uploaded. A failed PUT is not retried; it raises `ApiError` with the storage status and code (for example `AccessDenied` once the URL has expired), and `upload_image` can be called again for a new URL. Images are PNG, JPEG or WebP (never SVG), at most 2 MiB.

## Fraud decision log and event batches

`fraud.decisions.list(paymentId:, decision:, integrationMode:, productContext:, limit:, cursor:)` lists persisted decisions (`data` is the page, `pageInfo.nextCursor` the next cursor), `fraud.decisions.get(trace_id)` returns one and `fraud.decisions.latest_for_payment(payment_id)` returns the latest decision Hash of a payment or nil. `fraud.events.record_batch(events, idempotency_key:)` sends up to 500 transaction events as one signed JSON array; the batch can succeed partially, so read the per-event results in `data`.

## Physical POS

`client.physical_pos` starts and follows payments on your card terminals (`/api/v1/physical-pos`); `client.physical_pos_management` manages stores, registers, logical terminals, devices and the end-of-day policy. Every call is signed; a TEST key can only read. Body and filter keys are the wire names (String or Symbol; snake_case works too), amounts are canonical minor-unit strings and counts are numbers.

```ruby
key = Lunixi::PhysicalPos.new_idempotency_key
order.update!(pos_key: key) # store the key before you call
begin
  result = lunixi.physical_pos.create_payment(
    { operation: Lunixi::PhysicalPosPaymentOperation::SALE, target: { deviceId: device_id }, amountMinor: '4500', currency: 'TRY',
      merchantReference: order.reference, allowDuplicateReference: false },
    idempotency_key: key
  )
  result.status_code # 202 accepted (not paid yet), 200 when the same key and body were sent before
rescue Lunixi::PhysicalPosOutcomeUnknownError
  # The payment may exist: call again later with the SAME key, or find it with list_payments(merchantReference:).
end
```

- A payment write means "accepted": follow the outcome with the `physical_pos.payment.*` webhooks or `get_payment`. `create_payment` and `create_reversal` require the idempotency key (8–200 printable ASCII characters, sent exactly as given); `cancel_payment`, `start_settlement` and the keyed management writes create a UUID when you pass `nil` and return it as `idempotency_key`.
- A payment write tries 1 + `max_retries` times with the same key and body. No answer, a 5xx that does not say "not started" or a 2xx without a payment leaves the outcome unknown and ends in `PhysicalPosOutcomeUnknownError`, even when a later attempt got a 4xx. Never retry with a new key: it can charge the card twice.
- Card data is never sent; the card is read on the device. A card-data field (`pan`, `cardNumber`, `cvv`, `expiry`, `track2` …) at any depth, or a card number in `merchantReference`, an item name, a tax group or a free-text filter, raises `PhysicalPosCardDataRejectedError` before anything is sent; the error names the field, never the value. Any other unknown field or filter raises `ConfigurationError`.
- Lists return `Lunixi::PhysicalPosPage` (`items`, `has_more`, `next_cursor`, `total_count`); every list has an `iterate_*` twin that walks all pages. Updates and status changes take the `rowVersion` you last read.
- Typed errors: `PhysicalPosVoidAfterSettlementError` (`allowed_operation`, usually `REFUND`), `PhysicalPosRateLimitError` (`retry_after` in seconds), `PhysicalPosCardDataRejectedError` (`field`).

Physical POS webhooks are read through the signature check, never around it:

```ruby
event = Lunixi::PhysicalPosWebhook.parse(raw_request_bytes, signature_headers, ENV.fetch('LUNIXI_WEBHOOK_SECRET'))
case event.category
when Lunixi::PhysicalPosWebhook::CATEGORY_PAYMENT then apply_payment(event.data, event.history_seq, event.cashier)
when Lunixi::PhysicalPosWebhook::CATEGORY_SETTLEMENT then record_end_of_day(event.data) # no history_seq: deduplicate by event.id
end
```

Delivery order is not guaranteed: deduplicate by `event.id` and ignore a payment event whose `history_seq` is not greater than the last one you applied. `event.original` names a reversal's original payment, `event.cashier` the device cashier session (nil when there was none) and `event.device_sale?` a sale made directly on the device.

## Wallet

`client.wallet` is the server-to-server wallet surface (`/api/v1/wallet`). Every call is signed; the key needs the `WALLET_SERVICE` product and the wallet permission of the route. Bodies and filters are checked against `Lunixi::WALLET_ROUTES` before anything is sent: an unknown field, a missing required field, an amount that is not a minor-unit digit string (`"12550"`, never `125.5` or `12550`) or a missing `Idempotency-Key` raises `ConfigurationError`. Keys are the wire names (String or Symbol; snake_case works too).

```ruby
step = lunixi.wallet.transfers.initiate_w2w(
  { endUserId: end_user_id, sourceWalletAccountId: account_id, destinationWalletNo: wallet_no, amount: '12550', currency: 'TRY' },
  idempotency_key: transfer.initiate_key
)
lunixi.wallet.transfers.complete_w2w(step['operationId'], { endUserId: end_user_id, integrityHash: step['integrityHash'],
                                                            nonce: step['nonce'], otpCode: otp }, idempotency_key: transfer.complete_key)
```

Money moves in two steps: `initiate_*` reserves the limit, `complete_*` commits it with the same `integrityHash` and `nonce` (the SDK puts `operationId` in the body). Lists return `Lunixi::ListPage` (`items`, `next_cursor`, `has_more?`); `iterate` walks every page. `qr.image` returns the image bytes. `end_users.freeze_end_user(end_user_id, ...)` freezes an end user (named so that `Object#freeze` keeps its meaning).

### Basket

`payments.request` and `payments.collect` require `basketItems`: what the buyer pays for, line by line. `qr.create` requires it on a `MERCHANT_DYNAMIC` QR (kept with the QR and copied to the payment) and refuses it on the other QR types. An item carries the card basket item fields (`Lunixi::WalletBasketItemFields::REQUIRED`: `id`, `name`, `price`, `category1`, `itemType`) and the optional ones (`WalletBasketItemFields::OPTIONAL`: `category2`, `productCategory`, `quantity`, `unit` (`Lunixi::WalletBasketUnit`), `unitPrice`, `discountAmount`, `vatRate`, `vatAmount`, `sku`, `barcode`, `description`, `imageUrl`, `productUrl`). `price` is the line total in minor units, and the prices add up to `amount`; shipping is an item too. With `unitPrice`, `price` = `unitPrice` × `quantity` − `discountAmount`. At most 200 items. `orderDescription` (at most 140 characters) is the order title the buyer sees.

```ruby
coffee = { id: 'COFFEE-250', name: 'Filter Coffee 250 g', price: '8900', category1: 'Food', itemType: 'PHYSICAL', quantity: '2', unitPrice: '4450' }
shipping = { id: 'SHIPPING', name: 'Shipping', price: '1000', category1: 'Shipping', itemType: 'VIRTUAL', unit: Lunixi::WalletBasketUnit::SERVICE }
lunixi.wallet.payments.request(
  { buyerWalletNo: buyer_wallet_no, amount: '9900', currency: 'TRY', paymentPurpose: 'ORDER', orderRef: order_ref,
    orderDescription: '2 items — Coffee, Shipping', basketItems: [coffee, shipping] },
  idempotency_key: "wallet-pay-#{order_ref}"
)
```

The gateway answers a basket error with 400 and books nothing (`Lunixi::WalletBasketErrorCode`: `REQUIRED`, `INVALID`, `TOTAL_MISMATCH`, `TOO_LARGE`). `payments.get` and `operations.get` return the basket on `operation`: `basketItems` (each with `lineNo`), `orderDescription`, `basketItemCount`, `basketDigest` (all nil without a basket); lists carry `orderDescription` and `basketItemCount`. The `wallet.payment.*` webhooks carry the basket; above 32 KB only the summary with `basketTruncated: true`.

### Fee rules

Fee rules: quote with the customer (`endUserId`, and `rail` / `recipientType` / `merchantEndUserId` when the rule depends on them) and show the fee with its reason: `appliedRuleName` (the name you gave the rule in the panel, customer-facing), `resultKind` and the remaining free allowance (`allowance`: `unit`, `period`, `limit`, `remaining`). Send the quote's `feeQuoteToken` back when starting the operation: if the fee changed before the customer confirmed (a rule or schedule changed, the allowance was used, or the token is older than 10 minutes), the gateway refuses the start (400 `WALLET_VALIDATION` "… re-quote required", or `WALLET_INTEGRITY_INVALID` for an altered token) and no money moves. Quote again, show the new fee and ask the customer to confirm again with a new key; never retry silently. Operations carry `initiationChannel`, `feeRuleName` and `feeResultKind`. `ApiError` still carries no gateway message: the SDK reads it only to set `reason` to `fee_requote_required` for this refusal, and `Lunixi::WalletFeeErrorCode.requote_required_error?(error)` checks both codes. A 422 `WALLET_BULK_INSUFFICIENT_FUNDS` keeps its amounts in `details`.

Card spending quote (`operationType` `CARD_AUTH`): send the optional `merchantCode` (the merchant's 4-digit category code), `spendRegion` (`DOMESTIC`, `INTERNATIONAL`) and `cardEntryMode` (`CONTACTLESS`, `CHIP`, `ECOMMERCE`, `OTHER`) to get the fee a real card spend would be charged. A field you leave out counts as not provided with the spend: a fee rule that looks at it does not apply. With any other `operationType` the gateway refuses these fields (400 `WALLET_VALIDATION`). Values: `Lunixi::WalletFeeSpendRegion`, `Lunixi::WalletFeeCardEntryMode`.

Card top-up quote (`operationType` `TOPUP_CARD`): the card is charged the amount, and the fee and its tax come out of the money added to the wallet. When fee + tax is not less than the amount the quote carries `amountTooLow: true`, and starting that top-up is refused before the card is charged (422 `WALLET_TOPUP_AMOUNT_TOO_LOW`, `Lunixi::WalletFeeErrorCode::TOPUP_AMOUNT_TOO_LOW`): ask the customer for a higher amount. `amountTooLow` is `false` for every other movement; a gateway that does not send it yet means `false`.

```ruby
quote = lunixi.wallet.fees.quote({ programId: program_id, operationType: Lunixi::WalletFeeOperationType::W2IBAN_WITHDRAW,
                                   currency: 'TRY', amount: '50000', endUserId: end_user_id, rail: Lunixi::WalletFeeRail::FAST })
# show feeAmount + taxTotal, appliedRuleName, allowance
begin
  lunixi.wallet.transfers.initiate_w2_iban(iban_transfer.merge(feeQuoteToken: quote['feeQuoteToken']), idempotency_key: init_key)
rescue Lunixi::ApiError => e
  raise unless Lunixi::WalletFeeErrorCode.requote_required_error?(e)

  # the fee changed: quote again, show the new fee, ask again (new key)
end

# what a card spend would cost (card spending only)
card_quote = lunixi.wallet.fees.quote({ programId: program_id, operationType: Lunixi::WalletFeeOperationType::CARD_AUTH,
                                        currency: 'TRY', amount: '50000', endUserId: end_user_id, merchantCode: '5411',
                                        spendRegion: Lunixi::WalletFeeSpendRegion::INTERNATIONAL,
                                        cardEntryMode: Lunixi::WalletFeeCardEntryMode::CONTACTLESS })
```


### Customer session and portal

An end user created with `customerContact: { email: }` (requires `externalCustomerId` and `accountType: 'PERSONAL'`; the address is pinned for good) can open a merchant-vouched customer session. The key needs `wallet:customer-session:create`; a missing permission is 403 `auth.permission.forbidden`. The code goes to the pinned contact over the channel the platform picks: there is no channel parameter.

```ruby
target = { programId: program_id, externalCustomerId: customer.id, clientInstanceId: installation_id }
started = lunixi.wallet.customer_sessions.start(target.merge(clientLabel: 'Mağaza: example.com', locale: 'tr'),
                                                idempotency_key: login.key, end_user_ip: request.remote_ip)
tokens = lunixi.wallet.customer_sessions.complete(target.merge(challengeId: started['challengeId'], code: params[:code]))
portal = lunixi.wallet.portal(customer_key: "#{program_id}:#{customer.id}", token_store: MyEncryptedTokenStore.new)
portal.save_session(tokens)
portal.get_balances
```

`start` requires an `Idempotency-Key`; `resend` and `complete` send one only when you pass it; `refresh` and `revoke` take none. All five calls are sent once (no automatic retry after a 5xx or a network error) and none answers a 401 by sending again. `revoke(target.merge(reason: Lunixi::WalletCustomerSessionRevokeReason::USER_DELETED))` is a signed `DELETE` with the target in the query. Fields are checked before sending (`Lunixi::WALLET_CUSTOMER_SESSION_RULES`: uuids, `clientInstanceId`, `clientLabel`, `locale`, `code` 4–10 digits, `password` 1–256, `newPassword` 8–256, `refreshToken`, `reason`); an unknown field such as `otpChannel` raises `ConfigurationError`.

`wallet.portal` calls `/api/portal/v1/wallet/me/*` (`/api/portal/v1/wallet/auth/email-change` too, `Lunixi::WALLET_PORTAL_ROUTES`; bodies are taken whole and checked against it: an unknown field, or a key on a route that takes none, raises `ConfigurationError`) with `Authorization: Bearer <accessToken>` and the signature of the same key; the merchant token is never sent. `end_user_ip:` (or `portal.with_end_user_ip(ip)`) sends the end user's IP as `X-Lunixi-End-User-Ip` on every call. The wallet e-mail change runs `start_email_change` (wallet password, a key of 16–64 `[A-Za-z0-9_-]`) → `verify_current_email_change` (code to the current address) → `complete_email_change` (code to the new address); its `reauthRequired: true` answer deletes the stored session (sign in again). The token store implements `get(customer_key)`, `set(customer_key, record)`, `delete(customer_key)` and, when several processes share it, `with_lock(customer_key) { … }`; encrypt the records yourself (`Lunixi::InMemoryWalletCustomerTokenStore` is for tests and single processes). The access token is refreshed `refresh_skew_seconds` (default 30) before it expires or after a 401 `AUTH_CUSTOMER_SESSION_INVALID`, one refresh at a time per customer; a 409 `AUTH_REFRESH_IN_PROGRESS` waits for the other process instead of sending the refresh token again. Errors: `WalletCustomerSessionExpiredError` and `WalletCustomerRefreshReusedError` (`session_ended?`: the record is deleted, start a new session), `WalletCustomerSessionBindingError` (signed with another key; the record is kept), `WalletCustomerSessionNotIssuedError` (503: start again), `WalletCustomerRevokeIncompleteError` (503: send the same revoke again). Codes are in `Lunixi::WalletCustomerSessionErrorCode`.

## Bank accounts, transfers and FX

`client.bank_connect` reads your connected bank accounts, balances and transactions; bank connections are made in the Lunixi dashboard. Every call is signed and the key decides the environment. Filters are checked before sending: values in their sets, `limit` 1–100, at most 100 account ids, minor-unit strings for `minAmountMinor` / `maxAmountMinor`, and `bookedFrom` (inclusive) / `bookedTo` (exclusive) at most 92 days apart, `bookedTo` only with `bookedFrom`.

```ruby
page = lunixi.bank_connect.list_transactions(accountId: [account_id], bookedFrom: Time.now - 7 * 86_400, direction: 'CREDIT')
transfer = lunixi.bank_connect.transfers.create(
  { accountId: account_id, receiverIban: iban, receiverName: 'Receiver Name', amountMinor: '150075', description: 'Invoice 42' },
  idempotency_key: payout.id # 8–200 printable ASCII; a UUID v4 is generated when nil
)
```

`transfers` and `fx` need the `bank-connect:transfer` scope and a key with an IP allowlist. `transfers.create` and `fx.create_order` retry a network error or a 5xx with the same key and body; pass your own key to retry safely across processes (the same key and body answer the existing record with `replayed: true`). An answered error carries the key as `idempotency_key`. `fx.create_quote` takes exactly one of `sourceAmountMinor` / `targetAmountMinor`. A transfer's receiver is exactly one of `receiverIban` (with `receiverName`), `recipientId` (a saved recipient of `transfer_recipients`) or `receiverAccountId` (your own account, internal transfer); `transfers.preview` shows the rail and arrival before sending.

## Sanctions screening

`client.sanction` screens names, wallets, accounts and transactions, runs ongoing monitoring and reads entity intelligence. These calls carry the access token only (no request signature). Bodies and filters are checked against `Lunixi::SANCTION_ROUTES` before sending, including the nested rows and the value sets (`Lunixi::SanctionRiskDomain`, `SanctionScreenMode`, `SanctionWalletScreenMode`).

```ruby
result = lunixi.sanction.screen_name(name: 'Customer Name', riskDomains: [Lunixi::SanctionRiskDomain::SANCTIONS], customerReference: customer.id)
review!(result) unless Lunixi::Sanction.clear_screening?(result)
```

Screening returns matches, not verdicts. A result is clear only when it has no match or hit, no blocking flag or decision and, when it reports coverage, `coverageStatus` is `COMPLETE`; a screening that could not run raises `ApiError` and never looks like an empty result.

Country risk: name screening also takes `nationality`, `residenceCountry` (a person) and `registrationCountry` (an organization), ISO 3166-1 alpha-2, compared only with the country risk lists and never read by name matching. The answer's `jurisdictionRisk` holds `ruleVersion`, `status` (`ASSESSED`, `NO_COUNTRY`, `UNAVAILABLE`), `subjectCountries`, `matches`, `lists`, `effect` (`REVIEW`, `INFO`, `NONE`) and `decisionRaised`. A country on the FATF call-for-action list (`FATF_CALL_FOR_ACTION`) turns an `allow` into a `review` (`REVIEW_HIGH_RISK_JURISDICTION`); the FATF increased-monitoring list (`FATF_INCREASED_MONITORING`) and the EU high-risk third countries (`EU_HIGH_RISK_THIRD_COUNTRIES`) are information only; a country never blocks. A field that does not apply to the subject type, or an invalid code, is refused with 400 `sanction.screen_name.failed` (`details.issues[].code`: `FIELD_NOT_APPLICABLE_FOR_SUBJECT_TYPE`, `NATIONALITY_INVALID`, `RESIDENCE_COUNTRY_INVALID`, `REGISTRATION_COUNTRY_INVALID`). Bulk rows and column mapping take the same three fields.

```ruby
result = lunixi.sanction.screen_name(name: 'Customer Name', subjectType: 'person', nationality: 'TR')
risk = result['jurisdictionRisk'] # nil on older screenings
review!(result) if risk && risk['effect'] == Lunixi::SanctionJurisdictionRiskEffect::REVIEW
site = lunixi.sanction.screen_website(website: 'https://www.example.com/path', customerReference: customer.id,
                                      idempotency_key: "site-check-#{customer.id}")
# site['domain'], site['hits'][i]['matchType'] (Lunixi::SanctionWebsiteMatchType), site['decision']
```

Website screening compares the host in canonical form with the websites on the lists: the listed host itself (`EXACT_HOST`) or a subdomain of it (`PARENT_DOMAIN`). The decision is `review` or `allow`, never a block. Webhook `sanction.monitoring.jurisdiction_risk_found`: a monitored subject's country entered the FATF call-for-action list.

The name, wallet, website, account, transaction and public procurement ban screenings take an optional idempotency key, sent as the `Idempotency-Key` header (8–120 printable ASCII characters without spaces; otherwise 400 `sanction.idempotency_key.invalid`); without one no header is sent. A bulk result row read one by one may carry `jurisdictionRisk[]` (`field`, `country`, `listCode`, `listName`, `effect`, `listDate`); the row list does not.

## Insurance

`client.insurance` offers, sells and services insurance for your basket items (I1–I22). Every call is signed. `create_order`, `confirm_payment`, `issue_policy`, `cancel_order`, `refund_premium` and `create_lead` require an `Idempotency-Key` (8–200 printable ASCII); `create_quote` and `bind_payment` take one optionally. The basket of a quote is either `paymentIntentId` or `context.items`, never both; the fields of an insurance type's own object are validated by the gateway (422 `insurance.validation.invalid` with every field at once).

```ruby
quote = lunixi.insurance.create_quote({ insuranceType: product['insuranceType'], currency: 'TRY', context: { items: basket_items } })
option = quote['options'].first
order = lunixi.insurance.create_order(
  { quoteId: option['quoteId'], consent: Lunixi::Insurance.consent_from_quote(option, accepted_at) }, idempotency_key: order_key
)
basket_items << Lunixi::Insurance.premium_basket_item(order, name: 'Insurance premium', category1: 'Insurance')
```

Policy documents, receipts and certificates come back as PDF bytes; `export_reconciliation` returns a `Lunixi::InsuranceReconciliationExport` (`data`, `truncated?`, `next_cursor`, `aborted?`).

Bank-account, bank-transfer and insurance webhooks are read through the signature check:

```ruby
event = Lunixi::InsuranceWebhook.parse(raw_request_bytes, signature_headers, ENV.fetch('LUNIXI_WEBHOOK_SECRET'))
record_policy(event['insuranceOrderId'], event['policies']) if event.type == Lunixi::InsuranceEvents::POLICY_ISSUED
```

`Lunixi::BankConnectWebhook` reads `bank_account.transaction.received`, `Lunixi::BankTransferWebhook` reads Bank Connect `bank_transfer.*` (not the payment method's `payment.bank_transfer.*`) and `Lunixi::InsuranceWebhook` the order events and `insurance.lead.submitted`. `event.data` holds the documented fields only; deduplicate by `event.id`.

## Subscriptions

`client.subscriptions` runs recurring billing: plans, customers (upserted by your own `externalId`), saved cards (added from the checkout SDK's `paymentMethodToken`, never a card number), subscriptions, invoices, the customer portal, catalog products, features, add-ons and metered usage. These calls carry the access token only. Creating a subscription requires an `Idempotency-Key`, which is sent in the body as well; plan, customer, card, plan-change and charge-retry writes accept one. Bodies and filters are checked against `Lunixi::SUBSCRIPTION_ROUTES` before sending, and the money members of bodies, filters and answers must be canonical minor-unit strings (`"0"` for a free plan).

```ruby
plan = lunixi.subscriptions.plans.create({ productId: product_id, code: 'pro', name: 'Pro', price: '9900', currency: 'TRY',
                                           billing: { frequency: 'MONTHLY' } }, idempotency_key: plan_key)
# Renewals take the buyer from the customer record: identity and billing details are required.
customer = lunixi.subscriptions.customers.upsert({ externalId: user.id, name: user.first_name, surname: user.last_name, email: user.email,
                                                   gsmNumber: user.phone, identityNumber: user.identity_number,
                                                   billingAddress: user.address, billingCity: user.city, billingCountry: user.country,
                                                   billingZipCode: user.zip_code })
subscription = lunixi.subscriptions.create({ customerId: customer['id'], planId: plan['id'] }, idempotency_key: signup.key)
grant_access! if Lunixi::Subscriptions.active?(subscription)
```

The subscription, plan, customer, card, invoice and audit-log lists return a `Lunixi::ListPage` whose `next_cursor` goes back as `page_token:` (`page_size` is the envelope's `pageSize`); `iterate` walks every page. `portal.create_sdk_session` returns the embedded-portal proof (`portalToken`, `sessionProof`, `proofNonce`, `proofExpiresAt`); `portal.create_portal_link` returns a hosted link, opened with `Lunixi::Subscriptions.portal_url(link)`. Event names are in `Lunixi::SubscriptionEvents`. A missing or invalid customer field is 400 `subscription.customer.field_required` / `subscription.customer.field_invalid` (`Lunixi::SubscriptionCustomerErrorCode`).

## KYC and identity signals

`client.kyc` creates and drives KYC, KYB and evidence sessions; the browser SDK runs the capture with the publishable key and the `kyc.*` webhook (`Lunixi::KycEvents`) is the authority for the result. `person:` / `company:` are sent as `customer` with its `customerType`, and `metadata:` as `evidenceContextJson`. `list_sessions` takes only `limit` and `cursor` (`pageSize` / `pageToken` are read as the same). A document image never appears in an error message.

```ruby
session = lunixi.kyc.create_session({ subjectId: user.id, sessionType: Lunixi::KycSessionType::KYC, externalCustomerId: user.id,
                                      person: { firstName: user.first_name } }, idempotency_key: kyc_key)
approved = Lunixi::Kyc.assurance_meets?(achieved_level, Lunixi::KycAssuranceLevel::SUBSTANTIAL)
```

`client.identity` reads device and account-linking signals for a browser `traceId` (risk flags and reason codes, not a verdict). `Lunixi::Identity.device_shared?(links)` tells whether another account uses the device; `Lunixi::Identity.link_reasons(links)` lists why. Both clients carry the access token only.

`identity.analyze_sync` / `analyze` send a replay-protection `requestNonce` (1-200 characters); the SDK generates one per call when you give none (the server refuses a synchronous analysis without it, `identity.analysis.nonce_required`). A repeated attempt of the same call carries the same nonce and gets the stored result; a nonce reused with a different body is refused (`identity.analysis.nonce_reuse`).

### Agents calling your API or MCP tools

When an AI agent calls your API or a tool of your own MCP server there is no browser. `client.identity.agents.verify` checks the agent's HTTP message signature that reached your server and, optionally, an agent mandate: what the customer allowed the agent to do. The answer is evidence; your own rule decides. Both surfaces take an API key only.

```ruby
# Once: the customer allows an agent to pay up to TRY 500 per payment, TRY 2,000 in total.
mandate = lunixi.identity.agent_mandates.create(
  subject: { type: 'account', id: 'customer-42' },  # your customer id, stored as a keyed hash
  agent: { issuerId: 'agent.example' },           # the publisher's agent the mandate is granted to
  limits: { perTransactionMax: '50000', totalMax: '200000', currency: 'TRY' },
  valid_until: '2027-01-08T00:00:00Z'
)

# Per call: forward the signature headers exactly as received.
evidence = lunixi.identity.agents.verify(
  agent_proof: { httpSignature: { signature: signature, signatureInput: signature_input, signatureAgent: signature_agent,
                                  method: 'POST', authority: 'shop.example.com', path: '/mcp' } },
  surface: 'mcp', idempotency_key: 'order-42-attempt-1',
  mandate_id: mandate['id'], amount: '12500', currency: 'TRY', subject_ref: 'customer-42', consume: true
)
# evidence.dig('agent', 'classification'): verified_agent, verification_failed, none, ...
```

- Only an HTTP message signature is accepted as proof; `agentProof.botTrust` is refused before sending. An agent that cannot be verified is an answer (`verification_failed` or `none`), not an exception.
- The idempotency key is a body field (`idempotencyKey`, 8-128 characters), not a header. The same key returns the first answer (`replayed: true`) and never debits a mandate twice; the same key with another request is 409 `identity.agent_verify.idempotency_conflict`.
- Amounts and limits are minor-unit strings (`'12500'`); `mandateId` needs `amount`, and `amount` goes with `currency`.
- `proof.token` and the mandate's `documentJws` are returned only when `proof.verifiable` / `documentVerifiable` is true.
- Mandates: `agent_mandates.get(mandate_id)`, `list(status:, limit:, cursor:)` (a `Lunixi::ListPage`), `iterate`, `revoke(mandate_id, reason:)`. A mandate that is not found (or not yours) raises `Lunixi::ApiError` with `status` 404 and code `Lunixi::IdentityAgentErrorCode::MANDATE_NOT_FOUND`.

#### Action scope and two-step reservation

A mandate can list the actions an agent may take (`actions`, each with its own limits and a "user confirmation required" flag), the tools (`tools`), the host (`audience`), limits per time window (`velocity`) and a confirmation threshold (`confirmationAbove`, a minor-unit string; `'0'` is valid). Action codes of catalog version 2 are in `Lunixi::IDENTITY_AGENT_ACTIONS` (`transfer.fast`, `account.transactions_read`, ...); an unknown `<family>.<type>` code or `custom:<name>` is accepted too. Mandates without these fields behave as before.

With `reserve: true`, `verify` holds the amount (or count) instead of debiting it. Confirm the hold once your tool succeeded, give it back when it failed:

```ruby
args = { amount: '12500', currency: 'TRY', iban: 'TR000000000000000000000001' }
digest = Lunixi::IdentityAgents.arguments_digest(args) # "sha256:..."; integers only, pass amounts and decimals as strings

evidence = lunixi.identity.agents.verify(
  agent_proof: { httpSignature: forwarded_signature }, surface: 'mcp', idempotency_key: 'transfer-42-verify',
  mandate_id: mandate['id'], amount: '12500', currency: 'TRY', subject_ref: 'customer-42',
  action: 'transfer.fast', arguments_digest: digest, reserve: true, reserve_ttl_seconds: 120
)
reservation = evidence['mandateReservation']
# 'performed' only says the mandate was asked: the amount is held when 'outcome' is 'allowed'.
return unless reservation && reservation['performed'] == true && reservation['outcome'] == 'allowed' # not held: outcome / skippedReason say why

begin
  run_transfer(args)
rescue StandardError
  lunixi.identity.agents.release_reservation(reservation['reservationId'], idempotency_key: 'transfer-42-release')
  raise
end
lunixi.identity.agents.commit_reservation(reservation['reservationId'], amount: '12500', arguments_digest: digest,
                                                                        idempotency_key: 'transfer-42-commit')
```

- `reserve` and `consume` cannot both be true; `reserveTtlSeconds` (10-900, default 300) only with `reserve`. A hold that is neither committed nor released is given back when it expires.
- `amount` is not needed with `mandateId` when `action` is given (actions that move no money). `context` also takes `accountRef`, `lookbackDays`, `instrumentRef` and `institutionRef` for actions limited by data scope or an allow-list.
- Commit needs the same amount and digest as the hold. A hold that was not committed or released is an answer with `applied: false` and an `outcome` (`Lunixi::IDENTITY_AGENT_RESERVATION_OUTCOMES`), not an exception. A reservation that is not found raises `Lunixi::ApiError` with `status` 404 and code `Lunixi::IdentityAgentErrorCode::RESERVATION_NOT_FOUND`.
- The mandate is evidence: it does not start or stop a payment. Your own rule decides.

#### User confirmation with a passkey

A mandate (or an action of it, or an amount above `confirmationAbove`) can ask for the user's own confirmation. The user confirms with a passkey on your domain; Lunixi verifies the assertion against the public key you registered.

```ruby
# Once per passkey: after your own registration ceremony, register its public key (JWK).
lunixi.identity.agent_confirmation_keys.register(
  subject: { type: 'account', id: 'customer-42' }, credential_id: credential_id_base64url,
  public_key: public_jwk, algorithm: 'ES256', rp_id: 'shop.example.com'
)

agents = lunixi.identity.agents
id = reservation['reservationId'] # 1. verify with reserve: true held the amount

# 2. The user confirms the held amount: get a single-use challenge (5 minutes). recipient_display is optional:
#    the recipient as you show it, masked by you (at most 6 digits).
challenge = agents.create_reservation_confirmation_challenge(id, recipient_display: 'TR** **** **** **** **** **26')
raise 'unexpected challenge' unless Lunixi::ConfirmationChallenge.verify(challenge) && challenge.dig('context', 'reservationId') == id
# ... your page FIRST shows challenge['statement'] exactly as returned (action, amount, currency, recipient,
# agentPublisher), THEN runs the passkey prompt with challenge['challenge'] (navigator.credentials.get) and posts
# the assertion back, base64url as the browser returned it.
confirmed = agents.confirm_reservation(id, idempotency_key: 'transfer-42-confirm',
                                           confirmation: { type: 'webauthn', challengeId: challenge['challengeId'],
                                                           credentialId: assertion[:credential_id],
                                                           clientDataJSON: assertion[:client_data_json],
                                                           authenticatorData: assertion[:authenticator_data],
                                                           signature: assertion[:signature] })
return unless confirmed['userConfirmed'] # confirmation_invalid: confirmationReason says why; the hold stays open

# 3. Your tool runs; 4. commit without an assertion, or release on failure (the amount comes back).
begin
  run_transfer(args)
rescue StandardError
  agents.release_reservation(id, idempotency_key: 'transfer-42-release')
  raise
end
agents.commit_reservation(id, amount: '12500', arguments_digest: digest, idempotency_key: 'transfer-42-commit')
```

- `confirm_reservation(reservation_id, confirmation:, idempotency_key:)` verifies the assertion and records it on the hold; the hold stays `reserved` until you commit or release it (or it expires). Outcomes: `confirmed`, `confirmation_invalid` (with `confirmationReason`), `reservation_expired`, `reservation_committed`, `reservation_released`; a hold that is already confirmed answers `confirmed` with `applied: false`. Every step answer (commit, confirm, release) carries `userConfirmed`. `commit_reservation` also takes `confirmation:` directly, for a one-call commit.

- A mandate is confirmed the same way: `agent_mandates.create_confirmation_challenge(request)` with the create request you are about to send, then `agent_mandates.create(request.merge(confirmation: ...))` with exactly the same request. An assertion that is not accepted creates no mandate (`Lunixi::ApiError`, 400, `IdentityAgentErrorCode::MANDATE_CONFIRMATION_INVALID`, `details.reason`).
- Without `confirmation`, a commit of a hold that needs it answers `outcome: 'confirmation_required'` and the hold stays open; a one-step debit (`consume: true`) is refused with `confirmation_required`. `confirmationReason` of `confirmation_invalid` is one of `Lunixi::IDENTITY_AGENT_CONFIRMATION_REASON_CODES`.
- The SDK checks the shape and sizes of the assertion only. `agent_confirmation_keys.list(subject:, status:, limit:, cursor:)` (the customer id travels in the body) and `revoke(key_id)` manage the keys; a key view never carries the public key or the raw credential id.
- `agent_mandates.list_reservations(mandate_id, status:, limit:, cursor:)` lists the holds of a mandate with their state. A mandate view carries `userConfirmation` (`method`, `confirmed`, `confirmedAt`, `credentialIdHash`); after the customer's data was erased `subject.hash` is nil and `subjectErasedAt` is set.
- A mandate is granted to the publisher's agent (`agent.issuerId`); `agent.actorId` is not accepted on create (raises `Lunixi::ConfigurationError`; the server refuses it). Mandates created earlier with an actor still show `agent.actorId` and refuse a call that does not present that actor (`agent_mismatch`).

- The challenge is derived from the hold: `challenge = base64url(SHA-256(serverNonce bytes || contextDigest bytes))`, `contextDigest` = SHA-256 of the canonical JSON of `context` (mandate, hold, action, amount, currency, recipient hash, arguments digest, agent publisher, agent key, expiry). `Lunixi::ConfirmationChallenge.verify(answer)` (also `Lunixi::IdentityAgents.verify_confirmation_challenge`) recomputes both and compares them in constant time; compare `context` with your own call as well. `statement` carries `recipient` only when you sent `recipient_display` (not stored by Lunixi); a display with more than 6 digits raises `Lunixi::ConfigurationError` before sending.

#### Integrity, binding on commit and transaction receipts

A mandate can ask that the agent's signature covers the request body: the mandate is then neither debited nor held for an agent call whose body is not bound to the signature (mandate reason `body_not_bound`). `requireBodyBound` on an action overrides the mandate's value.

```ruby
identity = client.identity
identity.agent_mandates.create(
  subject: { type: 'account', id: 'customer-001' }, agent: { issuerId: 'agent.example' },
  limits: { perTransactionMax: '50000', totalMax: '200000', currency: 'TRY' }, validUntil: '2027-01-08T00:00:00Z',
  integrity: { requireBodyBound: true },
  actions: [{ code: 'transfer.fast' }, { code: 'account.balance_read', requireBodyBound: false }]
)

# Commit: what you send is compared with the hold the user confirmed.
step = identity.agents.commit_reservation(id, amount: '12500', arguments_digest: digest, idempotency_key: 'transfer-42-commit',
                                              currency: 'TRY', action: 'transfer.fast', recipient_ref: 'beneficiary-42',
                                              agent_key_id: 'agent-key-2026-01')
# step['outcome']: committed, or currency_mismatch | action_mismatch | recipient_mismatch | agent_key_mismatch (hold stays open)

receipt = identity.agents.get_reservation_receipt(id)
# reservationId, mandateId, receipt, receiptDigest, signingAlg, verifiable, receiptJws?, signingKid?, createdAt
```

- Commit binding fields are optional and checked only when sent; `recipientRef` is hashed by the server and never stored.
- The `strict` agent policy denies a money movement or commitment by a verified agent whose signature does not cover the body (`body_not_bound`).
- The receipt holds the agent verification, the hold, the user's confirmation and the commit time, never a raw signature, recipient or credential; `receiptJws` only when `verifiable` is true. A hold that is not found raises `Lunixi::ApiError` 404 `RESERVATION_NOT_FOUND`; one without a receipt `IdentityAgentErrorCode::RECEIPT_NOT_FOUND`.

#### Request body, policy recommendation and verification records

When the agent's signature covers its request body, send the agent's `Content-Digest` header and your own digest of the body you received; the answer's `bodyBound` tells whether the body is the one the agent signed.

```ruby
raw_body = request.body.read # exactly as received, before parsing
evidence = lunixi.identity.agents.verify(
  agent_proof: { httpSignature: forwarded_signature.merge(contentDigest: request.get_header('HTTP_CONTENT_DIGEST'),
                                                          bodyDigest: Lunixi::IdentityAgents.content_digest(raw_body)) },
  surface: 'api', idempotency_key: 'order-42-verify'
)
evidence['bodyBound'] # true: signature verified, covers content-digest, and the digests match
case evidence.dig('recommendation', 'decision') # only when you chose an agent policy in the panel
when 'deny' then refuse_call
when 'require_confirmation' then ask_the_user
end
```

- `content_digest(body)` returns `sha-256=:<base64>:` over the body bytes (a String is hashed as UTF-8). The raw body is never sent.
- `recommendation` (`decision`: `allow`, `deny`, `require_confirmation`; `reasonCodes`; `policy`; `policyVersion`; with the `observe` policy also `wouldDecide`) is advice about the agent's call: it never starts or stops a payment and is not a fraud decision; your own rule still decides. A hold made by the same call stays held even when the decision is `deny`: release it yourself. `agents.get_policy` returns the policy you chose (`policy` is nil when none).
- `agents.list_verifications(classification:, mandate_id:, action:, recommendation:, session_id:, created_from:, created_to:, limit:, cursor:)` and `agents.get_verification(verification_id)` read the durable record of every verification. A record that is not found raises `Lunixi::ApiError` with `status` 404 and code `IdentityAgentErrorCode::VERIFICATION_NOT_FOUND`.

#### Agent sessions

An agent can log in to your site with the customer's mandate instead of the customer's password. `agents.open_session` verifies the agent's signature of its login request, debits one `auth.login` from the mandate and opens a short-lived session bound to the mandate, the customer and the agent (publisher and signing key). The mandate must be of action catalog version 2 and allow `auth.login` (`auth.token_refresh` for refresh); mandates created before version 2 answer `catalog_version_unsupported`. At most 10 sessions are open per mandate (`session_limit`). Whether to let the agent in is your decision: the answer is evidence.

```ruby
agents = lunixi.identity.agents

# 1. Login: the agent signed its request to your login endpoint.
opening = agents.open_session(
  agent_proof: { httpSignature: { signature: signature, signatureInput: signature_input, signatureAgent: signature_agent,
                                  method: 'POST', authority: 'shop.example.com', path: '/agent/login' } },
  surface: 'api',
  mandate_id: '3b2e8f4a-1c5d-4e7f-9a0b-c1d2e3f4a5b6', # a mandate that allows auth.login
  subject_ref: 'customer-42',
  idempotency_key: 'login-customer-42-0001',
  ttl_seconds: 900,         # 60-86400, never past the mandate's validity
  idle_timeout_seconds: 300 # 60-3600
)
session = opening['session']
return refuse_login(session['reason']) unless session['opened'] == true # session_limit, catalog_version_unsupported, ...

# The token (ags_...) is returned ONCE. It stays on the server side: keep the session in your server-side store and
# hand the token to the agent only in the body of your login response. Never log it, never put it in a URL.
session_store.save('customer-42', session_id: session['id'], expires_at: session['expiresAt'])
respond_to_agent(sessionToken: session['token'], expiresAt: session['expiresAt'])

# 2. Every agent call: the agent presents the token; verify it with the call's signature.
evidence = agents.verify(
  agent_proof: { httpSignature: call_signature }, surface: 'api', idempotency_key: 'balance-customer-42-0007',
  mandate_id: '3b2e8f4a-1c5d-4e7f-9a0b-c1d2e3f4a5b6', subject_ref: 'customer-42',
  action: 'account.balance_read', consume: true, session_token: presented_token
)
checked = evidence['session'] || {}
return refuse_call unless checked['status'] == 'active' && checked['binding'] == 'matched' # ended, expired, not_found, another agent
# (Without a mandate check: agents.introspect_session(session_token: ..., agent_proof: ...) answers the same session state.)

# 3. Logout.
agents.end_session(session['id'], end_reason: 'logout')
```

- `introspect_session(session_token:, agent_proof:)` answers `session` (`status` `active` | `ended` | `expired` | `not_found`, `id`, `mandateId`, `expiresAt`, `idleExpiresAt`, `endReason`?, `binding`?). `binding` (`matched`, `issuer_mismatch`, `key_mismatch`, `proof_failed`, `proof_missing`) is present only with `agent_proof`. An unknown token and another merchant's token both answer `not_found`. A valid use renews the idle timeout.
- `verify` with `session_token` neither debits nor holds the mandate unless the session is active and was opened by the agent that signed the call (`skippedReason` `session_not_active` / `session_binding_mismatch`).
- `refresh_session(session_id, idempotency_key:, ttl_seconds:)` extends an active session (the token does not change); `refreshed: false` with `reason` is an answer, not an exception. `end_session(session_id, end_reason:)` is idempotent (`ended: false` when already over); `end_reason` is `logout` (default) or `ended_by_merchant`. Revoking the mandate ends its sessions.
- `agent_mandates.list_sessions(mandate_id, status:, limit:, cursor:)` lists the sessions of a mandate, newest first (a `Lunixi::ListPage`); a session view never carries the token. A session that is not found raises `Lunixi::ApiError` with `status` 404 and code `Lunixi::IdentityAgentErrorCode::SESSION_NOT_FOUND`.
- A malformed `session_token` raises `Lunixi::ConfigurationError` before sending, naming the field, never the value.
- Constants: `Lunixi::IDENTITY_AGENT_SESSION_STATUSES`, `IDENTITY_AGENT_SESSION_LOOKUP_STATUSES`, `IDENTITY_AGENT_SESSION_END_REASONS`, `IDENTITY_AGENT_SESSION_REQUESTED_END_REASONS`, `IDENTITY_AGENT_SESSION_BINDINGS`; the `auth` family (`auth.login`, `auth.token_refresh`, `auth.logout`, `auth.signup`, `auth.password_reset`, `auth.session_list`) and the nature `access` are in action catalog version 2 (`IDENTITY_AGENT_ACTION_CATALOG_VERSION`).

#### One customer's mandates (`agent_mandates.search`)

`agent_mandates.search(subject_ref: ..., status: ..., issuer_id: ..., limit: ..., cursor: ...)`
lists every mandate one customer granted (delegated mandates of the same customer
included), newest first, as a `Lunixi::ListPage` like `list`. The customer id travels in
the request body, never in a URL, and Lunixi does not store it.

```ruby
page = client.identity.agent_mandates.search(subject_ref: 'customer-001', status: 'active', limit: 50)
page.items.each { |mandate| puts mandate['id'], mandate['agent']['issuerId'] }
# next page: the same request with cursor: page.next_cursor while page.has_more?
```

#### Revoking all mandates and the emergency stop

`agent_mandates.revoke_all` revokes every mandate of one customer (`subjectRef`,
your customer id, hashed by the server and never stored) or of one agent
publisher (`issuerId`); send exactly one (refused with `Lunixi::ConfigurationError` before sending
otherwise). Each mandate is revoked like a single revoke: its open holds are
released (`releaseReason` `mandate_revoked`), its agent sessions end and its
delegated mandates are revoked too. One call handles at most 500 mandates:
repeat the same request while `hasMore` is true.

```ruby
loop do
  result = client.identity.agent_mandates.revoke_all('issuerId' => 'agent.example', 'reason' => 'publisher_incident')
  break unless result['hasMore']
end
# selector, mandatesRevoked, alreadyRevoked, reservationsReleased, sessionsEnded, processed, hasMore, batchLimit
```

The emergency stop suspends every agent operation of your account at once:

```ruby
client.identity.agents.set_emergency_stop('suspended' => true, 'reason' => 'suspected agent abuse')
stop = client.identity.agents.get_emergency_stop   # suspended, version, changedBy, changedAt, reason, history
client.identity.agents.set_emergency_stop('suspended' => false)
```

- While it is on, no agent debit, hold, confirmation, commit, session open or
  session refresh happens: the reason is `agent_operations_suspended` (mandate
  reason, hold step outcome, `skippedReason` of verify). If you chose an agent
  policy, every preset recommends `deny` with that code alone.
- What keeps working: verify still returns evidence about who the agent is;
  ending sessions, revoking mandates and releasing holds.
- `reason` (at most 256 characters) is required when turning the stop on.
  Setting the current state again changes nothing (`changed` false).

#### Delegation chain

A mandate created with `delegation` (`allowed` true, `maxDepth`) lets its
agent hand part of it to another publisher's agent. You call
`agent_mandates.create_delegation` on behalf of the delegating agent:

```ruby
parent = client.identity.agent_mandates.create(
  'subject' => { 'type' => 'account', 'id' => 'customer-001' },
  'agent' => { 'issuerId' => 'agent.example' },
  'limits' => { 'perTransactionMax' => '50000', 'totalMax' => '200000', 'currency' => 'TRY' },
  'validUntil' => '2027-01-08T00:00:00Z',
  'delegation' => { 'allowed' => true, 'maxDepth' => 1 }
)

child = client.identity.agent_mandates.create_delegation(parent['id'], {
  'subject' => { 'type' => 'account', 'id' => 'customer-001' },
  'agent' => { 'issuerId' => 'booking-helper.example' },
  'limits' => { 'perTransactionMax' => '10000', 'totalMax' => '30000', 'currency' => 'TRY' },
  'validUntil' => '2026-12-31T00:00:00Z',
  'agentProof' => { 'httpSignature' => http_signature },   # the DELEGATING agent's signature, as for verify
  'idempotencyKey' => 'delegate-0001'
})
chain = client.identity.agent_mandates.get_chain(child['id'])   # mandateId, depth, ancestors, children, childrenHasMore
children = client.identity.agent_mandates.list(parent_mandate_id: parent['id'])
```

Rules (checked by the server; `delegation` and the required fields also before sending):

- `maxDepth` is 1-3 and required with `allowed` true (not sent with false);
  it is the deepest the chain may go, the root being depth 0.
- The delegating agent's proof is verified like verify (replay-protected) and
  must be the parent's publisher; the child's publisher (`agent.issuerId`) must
  be another publisher, registered and active at your account.
- The child fits inside the parent: same customer and currency, a subset of
  the scope, every limit at most the parent's, validity inside the parent's.
  What you leave out is inherited; `confirmation` is not accepted.
- Every use of the child also counts against every ancestor; revoking a
  mandate revokes its delegated mandates.
- A broken rule raises `Lunixi::ApiError` 400 `identity.agent_mandate.delegation_refused`
  with `details.field` and `details.reason`
  (`IDENTITY_AGENT_DELEGATION_REFUSAL_REASONS`). The same `idempotencyKey` and
  body return the first child (`replayed` true).

A refusal by an ancestor names it in `refusedByMandateId`; new reasons are
`parent_not_active` (an ancestor is revoked, expired, exhausted or not yet
valid) and `issuer_inactive` (the publisher of the mandate or of an ancestor is
inactive at your account).

#### No-money mandates

A mandate for actions that carry no amount (data reads, access, settings) can
leave out the money limits:

```ruby
client.identity.agent_mandates.create(
  'subject' => { 'type' => 'account', 'id' => 'customer-001' },
  'agent' => { 'issuerId' => 'agent.example' },
  'limits' => { 'maxCount' => 100 },                 # or no limits at all
  'actions' => [{ 'code' => 'account.balance_read' }, { 'code' => 'account.transactions_read' }],
  'validUntil' => '2027-01-08T00:00:00Z'
)
```

`actions` must then list catalog actions only (no `custom:` code) and
`confirmationAbove` / `velocity[].maxAmount` cannot be given; the server
decides whether each action carries no amount. Such a mandate refuses every
use with an amount (`amount_not_allowed`) and reads back
`limits.perTransactionMax`, `totalMax` and `currency` as nil.

#### Agent history and trust layers

Verify can add two answer blocks with `include`:

```ruby
evidence = client.identity.agents.verify(request.merge('include' => %w[trust agentHistory]))
# evidence['trust']: publisher (verified | unverified | failed), session, bodyBound, userConfirmed, history
# evidence['agentHistory']: issuerId, firstSeenAt, lastSeenAt, last24h, last30d, windowCapped (or nil)
detail = client.identity.agents.get_issuer_history('agent.example', key_id: 'agent-key-2026-01')
# + mandateRefusals, invalidConfirmations, sessionsEnded (by reason, 24 hours and 30 days), computedAt
```

- Verified is not the same as trusted: `publisher` `verified` says the
  publisher's signature checked out, nothing more. Each layer is a separate
  fact and they are never combined into a score or a verdict.
- History is facts, not a score: counts and timestamps at your account (the
  current call excluded), at most the newest 10,000 verifications of 30 days
  (`windowCapped`). No customer data. A publisher not registered for your
  account raises `Lunixi::ApiError` 404 `identity.agent_history.issuer_not_found`.
- Without `include` the answer is unchanged.

#### Agent endpoint domains and the publisher directory

The host names of your MCP / API servers are accepted as the `@authority` of an
agent signature, besides the origins of your identity SDK keys:

```ruby
client.identity.agents.add_endpoint_domain('domain' => 'mcp.shop.example')   # added, domain
domains = client.identity.agents.list_endpoint_domains                     # items, maxItems
client.identity.agents.remove_endpoint_domain(domains['items'][0]['id'])
```

A domain is a host name with an optional port; no scheme, path, wildcard or IP
address (refused before sending). At most 50 per account (409
`identity.agent_endpoint_domain.limit_reached`); adding a registered domain
answers `added` false. Passkey origins are not affected.

Lunixi keeps a shared directory of known agent publishers. Enabling an entry
registers that publisher for your account without manual setup:

```ruby
directory = client.identity.agents.list_publisher_directory          # items: directoryId, displayName, issuerId, status, enabled, …
client.identity.agents.enable_publisher_directory_entry('example-agent')   # changed, entry
client.identity.agents.disable_publisher_directory_entry('example-agent')  # changed, directoryId
```

Enabling a suspended entry raises 409
`identity.agent_publisher_directory.entry_suspended`; a publisher you
registered manually 409 `identity.agent_publisher_directory.issuer_conflict`.
A suspended entry makes the publisher inactive for every account that enabled
it (mandates then refuse with `issuer_inactive`).

## Marketplace

`client.marketplace` splits a charge across sub-dealers and manages them. Split charges (`create_checkout_intent`, `charge_marketplace_card2d`, `charge_marketplace_card3d`) are signed and take an optional idempotency key (16–128 printable ASCII); pass one leg per sub-dealer, `{ subDealerId, amountMinor, scenario? }`, and the legs must add up to `amount` (checked before sending). A checkout intent answered without a token or a form raises `ApiError`. Card data is sent as given and never put in an error message; prefer the hosted form (`create_checkout_intent`) over a direct card charge.

```ruby
intent = lunixi.marketplace.create_checkout_intent(
  { amount: '100000', currency: 'TRY', orderId: order.id, callbackUrl: return_url,
    buyer: buyer, billingAddress: billing_address, basketItems: basket_items }, # order details as in Start checkout
  [{ subDealerId: 'd_alice', amountMinor: '60000' }, { subDealerId: 'd_bob', amountMinor: '40000' }],
  multi_seller_policy: Lunixi::MarketplaceMultiSellerPolicy::ALL_OR_NOTHING, idempotency_key: order.payment_key
)
```

Dealer, commission, payout and audit-log routes carry the access token only: `create_dealer`, `bulk_create_dealers`, `list_dealers`, `get_dealer`, `update_dealer_status`, `onboarding_token` (`Lunixi::Marketplace.onboarding_url(link)`), `dealer_application`, `submit_dealer_application`, `set_dealer_terms`, `sign_dealer_contract`, `activate_dealer`, `record_dealer_kyc_result`, `payout_ledger`, `transactions`, `commission_rules`, `upsert_commission_rule`, `preview_commission_rule`, `resolve_commission`, `create_payout`, `mark_payout_paid`, `bulk_mark_payouts_paid`, `audit_log` and `verify_audit_log`.

## Raw-body webhooks and durable deduplication

```ruby
verifier = Lunixi::WebhookVerifier.new(
  secret: ENV.fetch('LUNIXI_WEBHOOK_SECRET'),
  previous_secrets: [] # Up to two retained secrets during rotation.
)

verifier.process(raw_request_bytes, signature_headers, store: durable_transactional_store) do |event|
  # Correlate event.data with your persisted intent and order.
  # Query payment status, check amount/currency/final status, update atomically.
end
```

The verifier accepts only v2 HMAC-SHA256 over `eventId.timestamp.rawBody`, compares signatures in constant time, binds signed ids/types to the body, rejects malformed/duplicate JSON keys, checks both future and stale timestamps (default **300 seconds**), and supports rotated secrets/signatures. Supply the exact raw request bytes before JSON parsing. Header names are case-insensitive; duplicate headers are rejected. Verification alone never consumes an event id.

The durable store implements `process_once(id:, digest:) { … }`: insert a unique event receipt and apply business changes in **one database transaction**, return `:processed` or `:duplicate`, and raise `Lunixi::ReplayConflict` if an id arrives with different bytes. Roll back the receipt on any handler failure so redelivery can recover. An in-memory set is insufficient across processes/restarts. The [Rails sample](samples/rails/app/services/rails_replay_store.rb) provides a real database implementation with a unique `(connection_id, event_id)` index.

## Errors, retries and transport

`Lunixi::Error` is the base error. `ConfigurationError`, `SignatureError`, `TransportError`, `RedirectError`, `WebhookError`/`ReplayConflict`, and `ApiError` subclasses distinguish local, network and gateway failures. Gateway errors expose safe `status`, `code`, `request_id`, optional `retry_after` and `details` (only the `field`, `allowedOperation` and `retryAfterSeconds` identifiers); they omit bodies, credentials and remote error text. Treat timeouts as uncertain outcomes: query/reconcile the original operation, never retry using a new key.

GET/HEAD and keyed mutations may retry network failures or HTTP 429/502/503/504, at most `max_retries` (default 2, maximum 3). Each retry keeps the same body/key and creates a fresh nonce/signature. A safe 401 refreshes credentials once. Unkeyed mutations are never automatically retried. HTTP redirects are rejected, certificate verification cannot be disabled, and URL traversal/credential injection is blocked. Requests are bounded to 1 MiB and responses to 8 MiB. Net::HTTP does not inherit ambient proxy credentials; a custom enterprise transport is injectable.

For deterministic tests, inject `transport:`, `clock:` and `sleeper:`. A transport implements `call(method:, uri:, headers:, body:)` and returns `Lunixi::Response.new(status:, headers:, body:)`. `ca_file:` permits an explicit trusted CA bundle without disabling TLS verification. Reusing the SDK is thread-safe; your custom transport must also be thread-safe.

## Rails and validation

Follow [samples/rails/README.md](samples/rails/README.md) for the executable Rails integration, environment setup, migration and tests. It protects buyer routes with CSRF and demo authentication, encrypts checkout tokens, persists operation keys, and applies verified webhooks atomically. It is a reference integration, not a complete storefront or multitenant authorization system.

The informational return POST is handled by a separate bounded middleware: it discards at most 1 MiB, ignores all form fields and performs no order/session lookup, gateway call or financial write. It returns an empty fixed same-origin 303 to the authenticated GET; checkout CSRF stays enabled.

```bash
bundle exec rake test
bundle exec rubocop
bundle exec bundle-audit check --update
bundle exec brakeman --force --rails8 --path samples/rails --no-pager
bundle exec rake rails:test
gem build lunixi-sdk.gemspec
```

The SDK suite includes RFC 8032 Ed25519 and shared webhook vectors, tampering, replay/rotation, money validation, concurrent token caching, exact transmitted signatures, safe retries, and real local TLS certificate/hostname/redirect/size checks. JSON compatibility tests use Node.js as an independent implementation. Rails tests use synthetic transport fixtures and a real SQLite database; they move no funds. CI runs these checks on Ruby 3.3 and 3.4. Brakeman has one narrowly documented fixed-origin redirect false positive in `samples/rails/config/brakeman.ignore`, covered by redirect-injection tests; no broad rule is disabled.

Security: [SECURITY.md](SECURITY.md) · Contributions: [CONTRIBUTING.md](CONTRIBUTING.md) · Changes: [CHANGELOG.md](CHANGELOG.md) · MIT [license](LICENSE). Support: developer@lunixi.com.

## On-site form and optional hosted checkout

The Rails example defaults to `LUNIXI_CHECKOUT_MODE=embedded`. It renders the existing Lunixi form on the merchant page using the fixed official CDN, HTML-escaped JSON data attributes and a per-response CSP nonce. `Lunixi::Checkout.browser_config(token)` provides only the official object/mount configuration. No gateway HTML or merchant secrets are rendered.

Set `LUNIXI_CHECKOUT_MODE=hosted` explicitly for optional redirect. `Lunixi::Checkout.payment_page_url(data.fetch('paymentPageUrl'))` and the Rails redirect wrapper validate the exact backend URL: HTTPS `pay.lunixi.com/payment/` followed by a 16–4096-character ASCII opaque value, with no userinfo, port, query, fragment or controls. It can differ from the embedded token. Do not construct a URL from that token. Both modes expose the same merchant-enabled form methods, multi-card, installments and insurance; these features do not require redirecting. The existing fixed-total single-intent settlement limitation still applies.

Run `rails db:migrate` before deploying 1.0.1. New request/mode/callback and start time are persisted before network I/O; request/token/backend URL use Active Record Encryption. Retries reuse the saved body and key and stop financial dispatch after 23 hours. Existing rows are marked legacy hosted; unknown legacy requests or missing backend URLs remain reconciliation-only, without rewriting origin, resetting a key or inventing a URL. Global mode changes affect new reservations; existing requests retain their saved presentation. CSRF/demo authorization, raw webhooks, native receipt transactions and the bounded 3DS/split return adapter remain unchanged.

Historical focused 0.1.2 verification: 24 Rails form/return/URL/CSP security tests with 225 assertions, 2 SDK helper tests with 5 assertions, RuboCop and Brakeman (one exact documented strict-URL redirect false positive). Prior full 0.1.1 results remain the baseline; live/merchant acceptance is deferred.

The checkout page’s CSP permits form POSTs only to `'self'` and the configured gateway origin (default `https://api-gateway.lunixi.com`). This preserves wallet/provider and legacy POST handoffs supported by the browser SDK. For another reviewed provider, set server-only `LUNIXI_FORM_ACTION_ORIGINS` to a comma-separated list of exact HTTPS origins, without spaces, paths, trailing slashes, credentials, query, fragment or wildcards. Invalid configuration fails closed; gateway responses and browser fields never expand this list. Script nonces, frame/connect restrictions and informational return handling remain in force.

Before upgrading from 0.x, follow [the money-string migration](MIGRATION-1.0.md).

### Card rewards

See [Card rewards](docs/card-rewards.md) for signed balance queries, approved reward selections on direct or split payments, and allocation reporting.
