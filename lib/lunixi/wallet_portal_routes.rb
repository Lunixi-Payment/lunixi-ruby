# frozen_string_literal: true

module Lunixi # rubocop:disable Metrics/ModuleLength -- one row per catalog route
  # The step-up start takes a stable request key: 8–100 of [A-Za-z0-9_-].
  WALLET_PORTAL_ACTION_KEY_PATTERN = /\A[A-Za-z0-9_-]{8,100}\z/
  # The step-up verification code: 6–10 digits.
  WALLET_PORTAL_ACTION_CODE_PATTERN = /\A\d{6,10}\z/
  # Phone verification start takes an optional key: 16–64 of [A-Za-z0-9_-].
  WALLET_PORTAL_PHONE_VERIFICATION_KEY_PATTERN = /\A[A-Za-z0-9_-]{16,64}\z/
  # The e-mail change start takes a required key: 16–64 of [A-Za-z0-9_-].
  WALLET_PORTAL_CONTACT_CHANGE_KEY_PATTERN = /\A[A-Za-z0-9_-]{16,64}\z/
  # An e-mail change code: 6–10 digits.
  WALLET_PORTAL_CONTACT_CODE_PATTERN = /\A\d{6,10}\z/
  # newEmail of the e-mail change (the gateway's IsEmail, at most 160 characters).
  WALLET_PORTAL_EMAIL_PATTERN = /\A[^\s@]+@[^\s@]+\.[^\s@]+\z/
  # Body fields that carry a minor-unit amount string.
  WALLET_PORTAL_AMOUNT_FIELDS = %w[amount].freeze

  portal_uuid = { 'pattern' => WALLET_UUID_PATTERN }.freeze
  portal_currency = { 'pattern' => /\A[A-Za-z]{3,8}\z/ }.freeze
  portal_text = ->(max) { { 'max' => max }.freeze }
  portal_date = { 'pattern' => /\A\d{4}-\d{2}-\d{2}(?:T[\d:.]+(?:Z|[+-]\d{2}:\d{2})?)?\z/ }.freeze
  portal_transfer = {
    'easyAddressResolutionId' => portal_uuid,
    'sourceWalletAccountId' => portal_uuid,
    'destinationWalletNo' => { 'pattern' => /\A\d{10}\z/ }.freeze,
    'destinationPhone' => { 'pattern' => /\A[+0-9 ()-]{8,20}\z/ }.freeze,
    'currency' => portal_currency,
    'paymentPurpose' => portal_text.call(64),
    'scheduleVersionId' => portal_text.call(64),
    'feeQuoteToken' => portal_text.call(2048),
    'locale' => portal_text.call(8)
  }.freeze
  # Every path below is relative to /api/portal/v1/wallet.
  portal_route = ->(method, path, **fields) { RouteRequest.route(method, "/api/portal/v1/wallet#{path}", **fields) }

  # The customer's own routes (/api/portal/v1/wallet/me/* and auth/email-change), called by your server with a merchant-vouched
  # customer session (client.wallet.portal). Same shape as WALLET_ROUTES and the Node SDK's
  # WALLET_PORTAL_ROUTES. idempotencyKey: true means the SDK requires one (the gateway passes it through on
  # these money routes and the step-up start refuses to run without it); idempotencyKeyPattern is the
  # key's format when the gateway checks it. No route takes an end-user id or an OTP channel.
  # passThrough: body objects the gateway validates (sent as given). rules: per-field checks (pattern,
  # min / max length, oneOf, trim, int { min, max }, list { max, pattern }).
  WALLET_PORTAL_ROUTES = {
    'getMe' => portal_route.call('GET', '/me', idempotency_key: false),
    'getBalances' => portal_route.call('GET', '/me/balances', idempotency_key: false),
    'listWallets' => portal_route.call('GET', '/me/wallets', idempotency_key: false),
    'getLimits' => portal_route.call('GET', '/me/limits', idempotency_key: false, query: %w[operationType currency],
                                                          rules: { 'operationType' => { 'pattern' => /\A[A-Za-z0-9_]{1,32}\z/ }.freeze,
                                                                   'currency' => portal_currency }.freeze),
    'getKycLevel' => portal_route.call('GET', '/me/kyc-level', idempotency_key: false),

    'listOperations' => portal_route.call('GET', '/me/operations',
                                          idempotency_key: false,
                                          query: %w[operationType createdFrom createdTo search statuses walletAccountId status limit cursor],
                                          rules: {
                                            'operationType' => { 'pattern' => /\A[A-Z0-9_]{3,64}\z/ }.freeze,
                                            'createdFrom' => portal_date,
                                            'createdTo' => portal_date,
                                            'search' => portal_text.call(140),
                                            'statuses' => { 'list' => { 'max' => 12, 'pattern' => /\A[A-Z_]{3,24}\z/ }.freeze }.freeze,
                                            'walletAccountId' => portal_uuid,
                                            'status' => { 'pattern' => /\A[A-Z_]{3,24}\z/ }.freeze,
                                            'limit' => { 'int' => { 'min' => 1, 'max' => 100 }.freeze }.freeze,
                                            'cursor' => portal_text.call(512)
                                          }.freeze),
    'getOperation' => portal_route.call('GET', '/me/operations/:operationId', idempotency_key: false),
    'getOperationReceipt' => portal_route.call('GET', '/me/operations/:operationId/receipt', idempotency_key: false),

    # Card top-up into my own wallet (3-D Secure).
    'startCardTopup' => portal_route.call('POST', '/me/topups/card',
                                          idempotency_key: true, required: %w[creditWalletAccountId amount currency],
                                          optional: %w[fundingCardId returnUrl buyer billingAddress shippingAddress],
                                          pass_through: %w[buyer billingAddress shippingAddress],
                                          rules: { 'creditWalletAccountId' => portal_uuid, 'currency' => portal_currency,
                                                   'fundingCardId' => portal_uuid, 'returnUrl' => portal_text.call(2048) }.freeze),
    'getTopup' => portal_route.call('GET', '/me/topups/:operationId', idempotency_key: false),

    # Wallet-to-wallet transfer.
    'quoteW2W' => portal_route.call('POST', '/me/transfers/w2w/quote',
                                    idempotency_key: false, required: %w[sourceWalletAccountId amount currency],
                                    optional: %w[easyAddressResolutionId destinationWalletNo destinationPhone paymentPurpose],
                                    rules: portal_transfer),
    'initiateW2W' => portal_route.call('POST', '/me/transfers/w2w',
                                       idempotency_key: true, required: %w[sourceWalletAccountId amount currency],
                                       optional: %w[easyAddressResolutionId destinationWalletNo destinationPhone paymentPurpose scheduleVersionId
                                                    feeQuoteToken locale],
                                       rules: portal_transfer),
    'completeW2W' => portal_route.call('POST', '/me/transfers/w2w/:operationId/complete',
                                       idempotency_key: true, required: %w[integrityHash nonce], optional: %w[otpCode trustedActionToken],
                                       rules: { 'integrityHash' => portal_text.call(128), 'nonce' => portal_text.call(64),
                                                'otpCode' => portal_text.call(16), 'trustedActionToken' => portal_text.call(2048) }.freeze),

    # Step-up of a money operation: wallet password + a code bound to the operation
    # (PASSWORD_AND_ACTION_OTP) -> a single-use trustedActionToken for complete.
    'startOperationStepUp' => portal_route.call('POST', '/me/operations/:operationId/step-up',
                                                idempotency_key: true, idempotency_key_pattern: WALLET_PORTAL_ACTION_KEY_PATTERN,
                                                required: %w[password], optional: %w[locale],
                                                rules: { 'password' => { 'min' => 1, 'max' => 256 }.freeze, 'locale' => portal_text.call(8) }.freeze),
    'verifyOperationStepUp' => portal_route.call('POST', '/me/operations/:operationId/step-up/verify',
                                                 idempotency_key: false, required: %w[challengeId code],
                                                 rules: { 'challengeId' => portal_uuid,
                                                          'code' => { 'pattern' => WALLET_PORTAL_ACTION_CODE_PATTERN }.freeze }.freeze),

    # Instant discount offer of a business's dynamic QR (a static QR is refused); the quoteId goes to payQr.
    'priceQrPay' => portal_route.call('POST', '/me/qr/pay/price',
                                      idempotency_key: false, required: %w[payload sourceWalletAccountId],
                                      rules: { 'payload' => portal_text.call(2048), 'sourceWalletAccountId' => portal_uuid }.freeze),
    # Pay a scanned QR: amount only for a static QR (a dynamic QR carries its own).
    'payQr' => portal_route.call('POST', '/me/qr/pay',
                                 idempotency_key: true, required: %w[payload sourceWalletAccountId], optional: %w[amount locale priceQuoteId],
                                 rules: { 'payload' => portal_text.call(2048), 'sourceWalletAccountId' => portal_uuid,
                                          'locale' => portal_text.call(8), 'priceQuoteId' => portal_text.call(128) }.freeze),
    'completeQrPay' => portal_route.call('POST', '/me/qr/pay/:qrId/complete',
                                         idempotency_key: true, required: %w[operationId integrityHash nonce], optional: %w[otpCode trustedActionToken],
                                         rules: { 'operationId' => portal_uuid, 'integrityHash' => portal_text.call(256),
                                                  'nonce' => portal_text.call(128), 'otpCode' => portal_text.call(16),
                                                  'trustedActionToken' => portal_text.call(2048) }.freeze),

    # Payment code shown at the till (customer-presented).
    'mintPaymentCode' => portal_route.call('POST', '/me/payment-code', idempotency_key: false, required: %w[currency],
                                                                       rules: { 'currency' => portal_currency }.freeze),
    'revokePaymentCode' => portal_route.call('DELETE', '/me/payment-code', idempotency_key: false),

    # Loyalty, cashback, tier.
    'listLoyaltyPrograms' => portal_route.call('GET', '/me/loyalty/programs', idempotency_key: false),
    'getLoyaltyBalance' => portal_route.call('GET', '/me/loyalty/balance',
                                             idempotency_key: false, query: %w[loyaltyProgramId lotLimit], required_query: %w[loyaltyProgramId],
                                             rules: { 'loyaltyProgramId' => portal_uuid,
                                                      'lotLimit' => { 'int' => { 'min' => 1, 'max' => 500 }.freeze }.freeze }.freeze),
    'getLoyaltyHistory' => portal_route.call('GET', '/me/loyalty/history',
                                             idempotency_key: false, query: %w[loyaltyProgramId limit], required_query: %w[loyaltyProgramId],
                                             rules: { 'loyaltyProgramId' => portal_uuid,
                                                      'limit' => { 'int' => { 'min' => 1, 'max' => 200 }.freeze }.freeze }.freeze),
    # The idempotency key travels in the body (idempotencyKey), not as a header.
    'redeemLoyaltyPoints' => portal_route.call('POST', '/me/loyalty/redeem',
                                               idempotency_key: false, required: %w[loyaltyProgramId walletAccountId points idempotencyKey],
                                               rules: { 'loyaltyProgramId' => portal_uuid, 'walletAccountId' => portal_uuid,
                                                        'points' => { 'pattern' => /\A\d{1,19}\z/ }.freeze,
                                                        'idempotencyKey' => { 'min' => 8, 'max' => 128 }.freeze }.freeze),
    'getCashback' => portal_route.call('GET', '/me/cashback', idempotency_key: false, query: %w[limit],
                                                              rules: { 'limit' => { 'int' => { 'min' => 1 }.freeze }.freeze }.freeze),
    'getTier' => portal_route.call('GET', '/me/tier', idempotency_key: false),

    # Phone verification of the session's identity (always by SMS). Needed before the platform moves codes
    # to SMS: an unverified phone cannot receive them.
    'startPhoneVerification' => portal_route.call('POST', '/me/phone-verification/start',
                                                  idempotency_key: false, idempotency_key_optional: true,
                                                  idempotency_key_pattern: WALLET_PORTAL_PHONE_VERIFICATION_KEY_PATTERN,
                                                  optional: %w[locale], rules: { 'locale' => { 'pattern' => WALLET_LOCALE_PATTERN }.freeze }.freeze),
    'completePhoneVerification' => portal_route.call('POST', '/me/phone-verification/complete',
                                                     idempotency_key: false, required: %w[challengeId code],
                                                     rules: { 'challengeId' => portal_uuid,
                                                              'code' => { 'pattern' => WALLET_SESSION_CODE_PATTERN }.freeze }.freeze),

    # Wallet e-mail change: wallet password + a code to the current address + a code to the new address.
    # Completion answers reauthRequired: true (the platform ends the sessions; sign in again).
    'startEmailChange' => portal_route.call('POST', '/auth/email-change',
                                            idempotency_key: true, idempotency_key_pattern: WALLET_PORTAL_CONTACT_CHANGE_KEY_PATTERN,
                                            required: %w[newEmail password], optional: %w[locale],
                                            rules: { 'newEmail' => { 'max' => 160, 'pattern' => WALLET_PORTAL_EMAIL_PATTERN }.freeze,
                                                     'password' => { 'min' => 1, 'max' => 256 }.freeze,
                                                     'locale' => portal_text.call(8) }.freeze),
    'getEmailChange' => portal_route.call('GET', '/auth/email-change/:changeId', idempotency_key: false),
    'resendEmailChange' => portal_route.call('POST', '/auth/email-change/:changeId/resend',
                                             idempotency_key: false, optional: %w[locale], rules: { 'locale' => portal_text.call(8) }.freeze),
    'verifyCurrentEmailChange' => portal_route.call('POST', '/auth/email-change/:changeId/current',
                                                    idempotency_key: false, required: %w[code], optional: %w[locale],
                                                    rules: { 'code' => { 'pattern' => WALLET_PORTAL_CONTACT_CODE_PATTERN }.freeze,
                                                             'locale' => portal_text.call(8) }.freeze),
    'completeEmailChange' => portal_route.call('POST', '/auth/email-change/:changeId/complete',
                                               idempotency_key: false, required: %w[code], optional: %w[locale],
                                               rules: { 'code' => { 'pattern' => WALLET_PORTAL_CONTACT_CODE_PATTERN }.freeze,
                                                        'locale' => portal_text.call(8) }.freeze)
  }.freeze
end
