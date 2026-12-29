# frozen_string_literal: true

module Lunixi
  # Wallet values (/api/v1/wallet, product WALLET_SERVICE); the route table is in wallet_routes.rb.
  module WalletAccountType
    PERSONAL = 'PERSONAL'
    BUSINESS = 'BUSINESS'
    ALL = [PERSONAL, BUSINESS].freeze
  end

  module WalletEndUserStatus
    ACTIVE = 'ACTIVE'
    FROZEN = 'FROZEN'
    CLOSED = 'CLOSED'
    ALL = [ACTIVE, FROZEN, CLOSED].freeze
  end

  module WalletKycLevel
    NONE = 'NONE'
    LOW = 'LOW'
    SUBSTANTIAL = 'SUBSTANTIAL'
    HIGH = 'HIGH'
    ALL = [NONE, LOW, SUBSTANTIAL, HIGH].freeze
  end

  module WalletOtpChannel
    EMAIL = 'EMAIL'
    SMS = 'SMS'
    PUSH = 'PUSH'
    ALL = [EMAIL, SMS, PUSH].freeze
  end

  module WalletQrType
    P2P_STATIC = 'P2P_STATIC'
    P2P_DYNAMIC = 'P2P_DYNAMIC'
    MERCHANT_STATIC = 'MERCHANT_STATIC'
    MERCHANT_DYNAMIC = 'MERCHANT_DYNAMIC'
    ALL = [P2P_STATIC, P2P_DYNAMIC, MERCHANT_STATIC, MERCHANT_DYNAMIC].freeze
  end

  module WalletQrImageFormat
    SVG = 'svg'
    PNG = 'png'
    ALL = [SVG, PNG].freeze
  end

  module WalletBulkTargetType
    WALLET = 'WALLET'
    IBAN = 'IBAN'
    ALL = [WALLET, IBAN].freeze
  end

  module WalletCorporateAccountStatus
    ACTIVE = 'ACTIVE'
    ARCHIVED = 'ARCHIVED'
    ALL = [ACTIVE, ARCHIVED].freeze
  end

  # Movements a fee can be defined for (operationType of wallet.fees.quote). Card spending (CARD_AUTH) is charged on the authorisation.
  module WalletFeeOperationType
    W2W_TRANSFER = 'W2W_TRANSFER'
    W2IBAN_WITHDRAW = 'W2IBAN_WITHDRAW'
    WITHDRAW_BANK = 'WITHDRAW_BANK'
    TOPUP_CARD = 'TOPUP_CARD'
    TOPUP_AGENT = 'TOPUP_AGENT'
    PAYMENT_BUY = 'PAYMENT_BUY'
    BILL_PAY = 'BILL_PAY'
    CASHOUT_ATM = 'CASHOUT_ATM'
    CASHOUT_QR = 'CASHOUT_QR'
    TOPUP_TRANSFER = 'TOPUP_TRANSFER'
    BULK_PAYOUT_WALLET = 'BULK_PAYOUT_WALLET'
    BULK_PAYOUT_IBAN = 'BULK_PAYOUT_IBAN'
    CRYPTO_SWAP = 'CRYPTO_SWAP'
    CRYPTO_TRANSFER = 'CRYPTO_TRANSFER'
    CARD_AUTH = 'CARD_AUTH'
    ALL = [
      W2W_TRANSFER,
      W2IBAN_WITHDRAW,
      WITHDRAW_BANK,
      TOPUP_CARD,
      TOPUP_AGENT,
      PAYMENT_BUY,
      BILL_PAY,
      CASHOUT_ATM,
      CASHOUT_QR,
      TOPUP_TRANSFER,
      BULK_PAYOUT_WALLET,
      BULK_PAYOUT_IBAN,
      CRYPTO_SWAP,
      CRYPTO_TRANSFER,
      CARD_AUTH
    ].freeze
  end

  # operationType of an operation.
  module WalletOperationType
    W2W_TRANSFER = 'W2W_TRANSFER'
    W2IBAN_WITHDRAW = 'W2IBAN_WITHDRAW'
    WITHDRAW_BANK = 'WITHDRAW_BANK'
    TOPUP_CARD = 'TOPUP_CARD'
    TOPUP_TRANSFER = 'TOPUP_TRANSFER'
    TOPUP_AGENT = 'TOPUP_AGENT'
    TOPUP_REFUND = 'TOPUP_REFUND'
    PAYMENT_BUY = 'PAYMENT_BUY'
    REFUND_CREDIT = 'REFUND_CREDIT'
    CASHOUT_ATM = 'CASHOUT_ATM'
    CASHOUT_QR = 'CASHOUT_QR'
    BILL_PAY = 'BILL_PAY'
    CRYPTO_SWAP = 'CRYPTO_SWAP'
    CARD_AUTH = 'CARD_AUTH'
    FEE_GOODWILL_CREDIT = 'FEE_GOODWILL_CREDIT'
    ALL = [
      W2W_TRANSFER,
      W2IBAN_WITHDRAW,
      WITHDRAW_BANK,
      TOPUP_CARD,
      TOPUP_TRANSFER,
      TOPUP_AGENT,
      TOPUP_REFUND,
      PAYMENT_BUY,
      REFUND_CREDIT,
      CASHOUT_ATM,
      CASHOUT_QR,
      BILL_PAY,
      CRYPTO_SWAP,
      CARD_AUTH,
      FEE_GOODWILL_CREDIT
    ].freeze
  end

  # resultKind of a fee quote and feeResultKind of an operation.
  module WalletFeeResultKind
    NO_TARIFF = 'NO_TARIFF'
    TARIFF = 'TARIFF'
    OWN_FEE = 'OWN_FEE'
    DISCOUNT = 'DISCOUNT'
    FREE = 'FREE'
    ALLOWANCE = 'ALLOWANCE'
    ALL = [NO_TARIFF, TARIFF, OWN_FEE, DISCOUNT, FREE, ALLOWANCE].freeze
  end

  # feeReason the customer portal returns (no internal rule key).
  module WalletFeeReason
    NO_FEE = 'NO_FEE'
    TARIFF = 'TARIFF'
    OWN_FEE = 'OWN_FEE'
    DISCOUNT = 'DISCOUNT'
    FREE = 'FREE'
    ALLOWANCE = 'ALLOWANCE'
    ALL = [NO_FEE, TARIFF, OWN_FEE, DISCOUNT, FREE, ALLOWANCE].freeze
  end

  # rail of a fee quote (IBAN transfer / bank withdrawal).
  module WalletFeeRail
    FAST = 'FAST'
    EFT = 'EFT'
    HAVALE = 'HAVALE'
    ALL = [FAST, EFT, HAVALE].freeze
  end

  # recipientType of a fee quote (wallet-to-wallet transfer).
  module WalletFeeRecipientType
    PERSONAL = 'PERSONAL'
    BUSINESS = 'BUSINESS'
    ALL = [PERSONAL, BUSINESS].freeze
  end

  # spendRegion of a card spending (CARD_AUTH) fee quote.
  module WalletFeeSpendRegion
    DOMESTIC = 'DOMESTIC'
    INTERNATIONAL = 'INTERNATIONAL'
    ALL = [DOMESTIC, INTERNATIONAL].freeze
  end

  # cardEntryMode of a card spending (CARD_AUTH) fee quote: how the card was used.
  module WalletFeeCardEntryMode
    CONTACTLESS = 'CONTACTLESS'
    CHIP = 'CHIP'
    ECOMMERCE = 'ECOMMERCE'
    OTHER = 'OTHER'
    ALL = [CONTACTLESS, CHIP, ECOMMERCE, OTHER].freeze
  end

  # clamp of a fee quote: raised to the minimum or cut to the maximum.
  module WalletFeeClamp
    MIN = 'MIN'
    MAX = 'MAX'
    ALL = [MIN, MAX].freeze
  end

  # Unit of a free allowance: movements or a minor-unit amount.
  module WalletFeeAllowanceUnit
    COUNT = 'COUNT'
    AMOUNT = 'AMOUNT'
    ALL = [COUNT, AMOUNT].freeze
  end

  # Period of a free allowance.
  module WalletFeeAllowancePeriod
    DAY = 'DAY'
    WEEK = 'WEEK'
    MONTH = 'MONTH'
    YEAR = 'YEAR'
    LIFETIME = 'LIFETIME'
    ALL = [DAY, WEEK, MONTH, YEAR, LIFETIME].freeze
  end

  # initiationChannel of an operation: where it was started (set by the gateway).
  module WalletInitiationChannel
    APP = 'APP'
    API = 'API'
    PANEL = 'PANEL'
    QR_MERCHANT = 'QR_MERCHANT'
    QR_P2P = 'QR_P2P'
    TERMINAL = 'TERMINAL'
    CPM = 'CPM'
    INVOICE = 'INVOICE'
    AGENT = 'AGENT'
    ATM = 'ATM'
    CARD_NETWORK = 'CARD_NETWORK'
    BANK_INBOUND = 'BANK_INBOUND'
    BULK = 'BULK'
    SYSTEM = 'SYSTEM'
    ALL = [APP, API, PANEL, QR_MERCHANT, QR_P2P, TERMINAL, CPM, INVOICE, AGENT, ATM, CARD_NETWORK, BANK_INBOUND, BULK, SYSTEM].freeze
  end

  # feeStatus of a card spend (portal card movements): NONE no fee; RESERVED the authorisation is open, the
  # reserved fee is shown; CHARGED the spend cleared, the fee taken is shown; RETURNED declined, reversed or
  # expired - the reserved fee is shown and totalCharge is "0".
  module WalletCardFeeStatus
    NONE = 'NONE'
    RESERVED = 'RESERVED'
    CHARGED = 'CHARGED'
    RETURNED = 'RETURNED'
    ALL = [NONE, RESERVED, CHARGED, RETURNED].freeze
  end

  # unit of a wallet basket item (how quantity is counted); the gateway default is PIECE.
  module WalletBasketUnit
    PIECE = 'PIECE'
    KG = 'KG'
    G = 'G'
    L = 'L'
    ML = 'ML'
    M = 'M'
    HOUR = 'HOUR'
    DAY = 'DAY'
    MONTH = 'MONTH'
    SERVICE = 'SERVICE'
    ALL = [PIECE, KG, G, L, ML, M, HOUR, DAY, MONTH, SERVICE].freeze
  end

  # 400 basket errors of the wallet payment, collect and QR routes; nothing is booked.
  module WalletBasketErrorCode
    # basketItems is missing (payment request, collect, merchant dynamic QR).
    REQUIRED = 'WALLET_BASKET_REQUIRED'
    # An item or orderDescription is not valid, or a basket was sent where none is taken.
    INVALID = 'WALLET_BASKET_INVALID'
    # The item prices do not add up to amount.
    TOTAL_MISMATCH = 'WALLET_BASKET_TOTAL_MISMATCH'
    # More than 200 items, or a basket larger than 128 KB.
    TOO_LARGE = 'WALLET_BASKET_TOO_LARGE'
  end

  # A wallet basket item: the card basket item fields plus the optional wallet fields. price is the line total in
  # minor units and the prices add up to amount; with unitPrice, price = unitPrice x quantity - discountAmount.
  module WalletBasketItemFields
    REQUIRED = %w[id name price category1 itemType].freeze
    OPTIONAL = %w[category2 productCategory quantity unit unitPrice discountAmount vatRate vatAmount sku barcode description
                  imageUrl productUrl].freeze
    # Item fields that carry a minor-unit amount string ("0" allowed).
    AMOUNT_FIELDS = %w[price unitPrice discountAmount vatAmount].freeze
    # Basket fields of a payment / operation detail (operation); all nil without a basket.
    DETAIL_FIELDS = %w[basketItems orderDescription basketItemCount basketDigest].freeze
    MAX_ITEMS = 200
    ORDER_DESCRIPTION_MAX = 140
    # quantity: a decimal string with at most 3 fraction digits, greater than 0.
    QUANTITY_PATTERN = /\A(0|[1-9][0-9]{0,6})(\.[0-9]{1,3})?\z/
    # vatRate: a percentage string between 0 and 100, at most 2 fraction digits.
    VAT_RATE_PATTERN = /\A(0|[1-9][0-9]?|100)(\.[0-9]{1,2})?\z/
  end

  # 4xx refusals of a payment that carries priceQuoteId (the quoteId of price_basket); nothing is booked.
  module WalletPriceQuoteErrorCode
    # 422: the quote is not valid for this payment.
    INVALID = 'WALLET_PRICE_QUOTE_INVALID'
    # 410: older than 2 minutes; price the basket again.
    EXPIRED = 'WALLET_PRICE_QUOTE_EXPIRED'
    # 409: already used by another payment (a quote is single use).
    USED = 'WALLET_PRICE_QUOTE_USED'
    # 409: another customer, terminal, basket or amount than the quote's.
    MISMATCH = 'WALLET_PRICE_QUOTE_MISMATCH'
    # 404: no such quote.
    NOT_FOUND = 'WALLET_PRICE_QUOTE_NOT_FOUND'
  end

  # Error codes of the shopping-loan top-up steps (loan/verification, loan/verification/resend, loan/offers,
  # loan/start).
  module WalletLoanTopupErrorCode
    # 422: wrong one-time code; details.attemptsRemaining.
    CODE_INVALID = 'WALLET_LOAN_CODE_INVALID'
    # 429: too many wrong codes; start a new verification.
    OTP_MAX_ATTEMPTS = 'WALLET_OTP_MAX_ATTEMPTS'
    # 410: the code expired.
    OTP_EXPIRED = 'WALLET_OTP_EXPIRED'
    # 404: no verification for this top-up.
    OTP_NOT_FOUND = 'WALLET_OTP_NOT_FOUND'
    # 429: a new code is not available yet; details.retryAfterSeconds.
    OTP_COOLDOWN = 'WALLET_OTP_COOLDOWN'
    # 429: the most codes for this top-up were sent.
    OTP_RESEND_LIMIT = 'WALLET_OTP_RESEND_LIMIT'
    # 422: the applicant's details were refused; details.field.
    APPLICANT_INVALID = 'WALLET_LOAN_APPLICANT_INVALID'
    # 422: no loan offer for this customer.
    NOT_ELIGIBLE = 'WALLET_LOAN_NOT_ELIGIBLE'
    # 409: the top-up is not at this step.
    OPERATION_STATE_INVALID = 'WALLET_OPERATION_STATE_INVALID'
    # 503: the payment side is unavailable; retry later.
    PAYMENT_UNAVAILABLE = 'WALLET_PAYMENT_UNAVAILABLE'
    ALL = [CODE_INVALID, OTP_MAX_ATTEMPTS, OTP_EXPIRED, OTP_NOT_FOUND, OTP_COOLDOWN, OTP_RESEND_LIMIT,
           APPLICANT_INVALID, NOT_ELIGIBLE, OPERATION_STATE_INVALID, PAYMENT_UNAVAILABLE].freeze
  end

  # calculatorType of a campaign (and its versions).
  module WalletCampaignCalculatorType
    FIXED_AMOUNT = 'fixed_amount'
    PERCENTAGE = 'percentage'
    TIERED = 'tiered'
    MULTIPLIER = 'multiplier'
    FEE_BASED = 'fee_based'
    PROGRESSIVE = 'progressive'
    # { nth 2-100, bps 1-10000, repeat?, pick? CHEAPEST | MOST_EXPENSIVE, capMinor? }
    NTH_ITEM_DISCOUNT = 'nth_item_discount'
    # { priceMinor, quantity 1-100, repeat?, capMinor? }
    FIXED_PRICE = 'fixed_price'
    # { trigger, reward, rewardPriceMinor, maxPerBasket 1-100, capMinor? }; CASHBACK only.
    BUNDLE = 'bundle'
    ALL = [FIXED_AMOUNT, PERCENTAGE, TIERED, MULTIPLIER, FEE_BASED, PROGRESSIVE, NTH_ITEM_DISCOUNT, FIXED_PRICE, BUNDLE].freeze
  end

  # applyMode of a campaign: CASHBACK after the payment (default) or INSTANT at the till before it (price_basket ->
  # priceQuoteId; cash CASHBACK campaigns with an amount or basket calculator, wallet payments only).
  module WalletCampaignApplyMode
    CASHBACK = 'CASHBACK'
    INSTANT = 'INSTANT'
    ALL = [CASHBACK, INSTANT].freeze
  end

  # redemptionChannel of a coupon campaign, fixed at creation: in the wallet (default) or at a partner (partnerName).
  module WalletCouponRedemptionChannel
    WALLET = 'WALLET'
    PARTNER = 'PARTNER'
    ALL = [WALLET, PARTNER].freeze
  end

  # status of a partner coupon (coupons.verify_partner / redeem_partner).
  module WalletPartnerCouponStatus
    VALID = 'VALID'
    REDEEMED = 'REDEEMED'
    EXPIRED = 'EXPIRED'
    INACTIVE = 'INACTIVE'
    NOT_CLAIMED = 'NOT_CLAIMED'
    ALL = [VALID, REDEEMED, EXPIRED, INACTIVE, NOT_CLAIMED].freeze
  end

  # status of a funding card setup.
  module WalletFundingCardSetupStatus
    PENDING = 'PENDING'
    COMPLETED = 'COMPLETED'
    FAILED = 'FAILED'
    ALL = [PENDING, COMPLETED, FAILED].freeze
  end

  # failureReason of a FAILED funding card setup (and reason of wallet.funding_card.failed).
  module WalletFundingCardFailureReason
    CARD_VERIFICATION_FAILED = 'CARD_VERIFICATION_FAILED'
    EXPIRED = 'EXPIRED'
    CARD_NOT_SAVED = 'CARD_NOT_SAVED'
    CARD_STORAGE_DISABLED = 'CARD_STORAGE_DISABLED'
    ALL = [CARD_VERIFICATION_FAILED, EXPIRED, CARD_NOT_SAVED, CARD_STORAGE_DISABLED].freeze
  end

  # paymentMethods of a card top-up: narrows the program's top-up form.
  module WalletTopupFormMethod
    CARD = 'CARD'
    BANK_TRANSFER = 'BANK_TRANSFER'
    OPEN_BANKING = 'OPEN_BANKING'
    SHOPPING_LOAN = 'SHOPPING_LOAN'
    ALL = [CARD, BANK_TRANSFER, OPEN_BANKING, SHOPPING_LOAN].freeze
  end

  # A fee refund credit (operationType FEE_GOODWILL_CREDIT) carries paymentPurpose FEE_REFUND:<movement> and
  # destinationRef = the record the fee was taken on.
  module WalletFeeRefund
    PURPOSE_PREFIX = 'FEE_REFUND:'
    MOVEMENT = /\A[A-Z0-9_]{1,48}\z/

    # FEE_REFUND:CASHOUT_ATM -> CASHOUT_ATM; nil for any other purpose.
    def self.movement_of(payment_purpose)
      value = payment_purpose.to_s.strip
      return nil unless value.start_with?(PURPOSE_PREFIX)

      movement = value.delete_prefix(PURPOSE_PREFIX)
      MOVEMENT.match?(movement) ? movement : nil
    end
  end

  # Fee related error codes of the wallet routes.
  module WalletFeeErrorCode
    # 400; with a "quote expired: ... re-quote required" message the fee changed since the quote.
    VALIDATION = 'WALLET_VALIDATION'
    # 400: the feeQuoteToken sent back was altered or is not readable. Quote again.
    QUOTE_INVALID = 'WALLET_INTEGRITY_INVALID'
    # 422: a bulk payout with fees whose balance does not cover amounts + fees + taxes.
    BULK_INSUFFICIENT_FUNDS = 'WALLET_BULK_INSUFFICIENT_FUNDS'
    # 422: a card top-up whose fee + tax is not less than the amount, so nothing would reach the wallet. The card
    # is not charged; ask for a higher amount (the fee quote flags it with amountTooLow).
    TOPUP_AMOUNT_TOO_LOW = 'WALLET_TOPUP_AMOUNT_TOO_LOW'
    # The customer's free allowance was used up by another operation.
    ALLOWANCE_EXHAUSTED = 'WALLET_FEE_ALLOWANCE_EXHAUSTED'
    # details of 422 BULK_INSUFFICIENT_FUNDS (ApiError#details): minor-unit amounts in the batch currency.
    BULK_INSUFFICIENT_FUNDS_DETAIL_FIELDS = %w[requiredMinor availableMinor shortfallMinor amountMinor feeTotalMinor
                                               taxTotalMinor currency].freeze
    REQUOTE_MESSAGE = /quote expired:.*re-quote required/i

    # True when an initiate_* call was refused because the fee shown to the customer is no longer the fee
    # that would be charged (the fee changed, the feeQuoteToken expired after 10 minutes, or it belongs to
    # another request). Quote again, show the new fee and ask the customer to confirm again; do not retry
    # silently. Lunixi::ApiError carries no gateway message (by design): use requote_required_error? on a
    # raised error, which reads the safe ApiError#reason the client sets for this refusal.
    def self.requote_required?(code, message = nil)
      return true if code == QUOTE_INVALID

      code == VALIDATION && message.is_a?(String) && REQUOTE_MESSAGE.match?(message)
    end

    # The same check on a raised Lunixi::ApiError.
    def self.requote_required_error?(error)
      return false unless error.is_a?(Lunixi::ApiError)

      error.code == QUOTE_INVALID || (error.code == VALIDATION && error.reason == ApiError::REASON_FEE_REQUOTE_REQUIRED)
    end
  end

  # Merchant-vouched customer session (/api/v1/wallet/customer-sessions). The code goes to the contact
  # pinned when the end user was created (customerContact); the channel is the platform's notification
  # policy and is never sent by the merchant.
  module WalletCustomerSessionRevokeReason
    USER_DELETED = 'USER_DELETED'
    WALLET_DETACHED = 'WALLET_DETACHED'
    CREDENTIALS_CHANGED = 'CREDENTIALS_CHANGED'
    ALL = [USER_DELETED, WALLET_DETACHED, CREDENTIALS_CHANGED].freeze
  end

  # Where the code was sent (information only; the merchant does not choose it).
  module WalletCustomerSessionDeliveryChannel
    EMAIL = 'EMAIL'
    SMS = 'SMS'
    ALL = [EMAIL, SMS].freeze
  end

  # MERCHANT_LOGIN = first activation; LOGIN / DEVICE_VERIFY = an active customer signing in again.
  module WalletCustomerSessionOtpPurpose
    MERCHANT_LOGIN = 'MERCHANT_LOGIN'
    LOGIN = 'LOGIN'
    DEVICE_VERIFY = 'DEVICE_VERIFY'
    ALL = [MERCHANT_LOGIN, LOGIN, DEVICE_VERIFY].freeze
  end

  # enrollment of a create-end-user answer that carried customerContact.
  module WalletCustomerEnrollmentStatus
    CREATED = 'CREATED'
    ALREADY_ENROLLED = 'ALREADY_ENROLLED'
    LINKED_EXISTING = 'LINKED_EXISTING'
    ALL = [CREATED, ALREADY_ENROLLED, LINKED_EXISTING].freeze
  end

  module WalletCustomerIdentityStatus
    PENDING_ACTIVATION = 'PENDING_ACTIVATION'
    ACTIVE = 'ACTIVE'
    ALL = [PENDING_ACTIVATION, ACTIVE].freeze
  end

  module WalletCustomerAttachStatus
    ATTACHED = 'ATTACHED'
    ALREADY_ATTACHED = 'ALREADY_ATTACHED'
    ALL = [ATTACHED, ALREADY_ATTACHED].freeze
  end

  # Error codes of the customer session routes and of the portal calls made with its tokens: only the
  # codes the gateway really returns. A missing key permission is always 403 auth.permission.forbidden
  # (body required, missing) on these routes, never WALLET_INSUFFICIENT_SCOPE.
  module WalletCustomerSessionErrorCode
    PERMISSION_FORBIDDEN = 'auth.permission.forbidden'
    RATE_LIMIT_EXCEEDED = 'RATE_LIMIT_EXCEEDED'
    # Wallet side
    NOT_FOUND = 'WALLET_NOT_FOUND'
    CONTACT_PINNED = 'WALLET_CUSTOMER_CONTACT_PINNED'
    CONTACT_CONFLICT = 'WALLET_CUSTOMER_CONTACT_CONFLICT'
    ENDUSER_ATTACH_MISMATCH = 'WALLET_ENDUSER_ATTACH_MISMATCH'
    ATTACH_UNCONFIRMED = 'WALLET_CUSTOMER_ATTACH_UNCONFIRMED'
    NOT_ENROLLED = 'WALLET_CUSTOMER_NOT_ENROLLED'
    STATE_INVALID = 'WALLET_STATE_INVALID'
    STORE_NAME_UNAVAILABLE = 'WALLET_STORE_NAME_UNAVAILABLE'
    SESSION_NOT_ISSUED = 'WALLET_CUSTOMER_SESSION_NOT_ISSUED'
    REVOKE_INCOMPLETE = 'WALLET_CUSTOMER_REVOKE_INCOMPLETE'
    # Session tokens (refresh and portal)
    SESSION_BINDING_MISMATCH = 'AUTH_SESSION_BINDING_MISMATCH'
    SESSION_BINDING_REQUIRED = 'AUTH_SESSION_BINDING_REQUIRED'
    REFRESH_REUSED = 'AUTH_REFRESH_REUSED'
    REFRESH_INVALID = 'AUTH_REFRESH_INVALID'
    REFRESH_IN_PROGRESS = 'AUTH_REFRESH_IN_PROGRESS'
    SESSION_EXPIRED = 'AUTH_SESSION_EXPIRED'
    CUSTOMER_SESSION_INVALID = 'AUTH_CUSTOMER_SESSION_INVALID'
    CUSTOMER_REAUTH_REQUIRED = 'AUTH_CUSTOMER_REAUTH_REQUIRED'
    DEVICE_REVERIFY_REQUIRED = 'AUTH_DEVICE_REVERIFY_REQUIRED'
    # Customer authentication
    MERCHANT_SESSION_INPUT_INVALID = 'AUTH_MERCHANT_SESSION_INPUT_INVALID'
    MERCHANT_SESSION_UNAVAILABLE = 'AUTH_MERCHANT_SESSION_UNAVAILABLE'
    MERCHANT_SESSION_RATE_LIMITED = 'AUTH_MERCHANT_SESSION_RATE_LIMITED'
    MERCHANT_SESSION_PASSWORD_NOT_EXPECTED = 'AUTH_MERCHANT_SESSION_PASSWORD_NOT_EXPECTED'
    MERCHANT_REVOKE_REASON_INVALID = 'AUTH_MERCHANT_REVOKE_REASON_INVALID'
    CUSTOMER_PHONE_INVALID = 'AUTH_CUSTOMER_PHONE_INVALID'
    CUSTOMER_EMAIL_REQUIRED = 'AUTH_CUSTOMER_EMAIL_REQUIRED'
    CUSTOMER_PASSWORD_REQUIRED = 'AUTH_CUSTOMER_PASSWORD_REQUIRED'
    CUSTOMER_PASSWORD_EXPIRED = 'AUTH_CUSTOMER_PASSWORD_EXPIRED'
    CUSTOMER_OTP_DESTINATION_NOT_VERIFIED = 'AUTH_CUSTOMER_OTP_DESTINATION_NOT_VERIFIED'
    INVALID_CREDENTIALS = 'AUTH_INVALID_CREDENTIALS'
    CREDENTIAL_BINDING_MISMATCH = 'AUTH_CREDENTIAL_BINDING_MISMATCH'
    ACCOUNT_NOT_ACTIVE = 'AUTH_ACCOUNT_NOT_ACTIVE'
    ACCOUNT_LOCKED = 'AUTH_ACCOUNT_LOCKED'
    CONTACT_SYNC_PENDING = 'AUTH_CONTACT_SYNC_PENDING'
    OTP_INVALID = 'AUTH_OTP_INVALID'
    OTP_INVALID_INPUT = 'AUTH_OTP_INVALID_INPUT'
    OTP_VERIFY_FAILED = 'AUTH_OTP_VERIFY_FAILED'
    OTP_EXPIRED = 'AUTH_OTP_EXPIRED'
    OTP_NOT_PENDING = 'AUTH_OTP_NOT_PENDING'
    OTP_FRESH_START_REQUIRED = 'AUTH_OTP_FRESH_START_REQUIRED'
    OTP_RESEND_THROTTLED = 'AUTH_OTP_RESEND_THROTTLED'
    OTP_ACCOUNT_LOCKED = 'AUTH_OTP_ACCOUNT_LOCKED'
    OTP_ACCOUNT_UNAVAILABLE = 'AUTH_OTP_ACCOUNT_UNAVAILABLE'
    OTP_DEVICE_UNAVAILABLE = 'AUTH_OTP_DEVICE_UNAVAILABLE'
    OTP_CHANNEL_UNAVAILABLE = 'AUTH_OTP_CHANNEL_UNAVAILABLE'
    SERVICE_UNAVAILABLE = 'AUTH_SERVICE_UNAVAILABLE'
    INTERNAL_ERROR = 'AUTH_INTERNAL_ERROR'
    # 502, customer-session endpoints only: auth answered with a code the gateway does not map.
    UPSTREAM_ERROR = 'AUTH_UPSTREAM_ERROR'
    # Phone verification (portal me/phone-verification/*)
    CONTACT_CHANGE_IN_PROGRESS = 'AUTH_CONTACT_CHANGE_IN_PROGRESS'
    CUSTOMER_IDENTITY_NOT_FOUND = 'AUTH_CUSTOMER_IDENTITY_NOT_FOUND'
    PHONE_VERIFICATION_BINDING_INVALID = 'AUTH_CUSTOMER_PHONE_VERIFICATION_BINDING_INVALID'
    PHONE_VERIFICATION_REJECTED = 'AUTH_CUSTOMER_PHONE_VERIFICATION_REJECTED'
    PHONE_VERIFICATION_UNAVAILABLE = 'AUTH_CUSTOMER_PHONE_VERIFICATION_UNAVAILABLE'
  end

  # 422 password policy refusals of complete (newPassword). The code is not consumed: ask for another
  # password and complete again with the same code.
  WALLET_CUSTOMER_PASSWORD_POLICY_CODES = %w[
    AUTH_CUSTOMER_PASSWORD_TOO_SHORT AUTH_CUSTOMER_PASSWORD_TOO_LONG AUTH_CUSTOMER_PASSWORD_SEQUENTIAL
    AUTH_CUSTOMER_PASSWORD_REPEATED AUTH_CUSTOMER_PASSWORD_DATE_PATTERN AUTH_CUSTOMER_PASSWORD_CONTAINS_PHONE
    AUTH_CUSTOMER_PASSWORD_TOO_COMMON AUTH_CUSTOMER_PASSWORD_INVALID AUTH_CUSTOMER_PASSWORD_REUSED
  ].freeze

  WALLET_UUID_PATTERN = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
  # The plugin installation id (one per installation, stable): the customer's MERCHANT device is derived
  # from it.
  WALLET_CLIENT_INSTANCE_ID_PATTERN = /\A[A-Za-z0-9][A-Za-z0-9._:-]{7,127}\z/
  # The device name the customer sees ("Mağaza: example.com"): 2–64 characters, starts with a letter or
  # digit, no < > { } " and no line break. It is not a trust source; the shop name in the message comes
  # from your registered organization name.
  WALLET_CLIENT_LABEL_PATTERN = /\A[\p{L}\p{N}][^<>{}"\x00-\x1f\x7f]{1,63}\z/ # \x00-\x1f covers \r and \n
  WALLET_LOCALE_PATTERN = /\A[a-z]{2,3}(?:-[A-Za-z]{2,4})?\z/
  WALLET_SESSION_CODE_PATTERN = /\A\d{4,10}\z/
  WALLET_CUSTOMER_REFRESH_TOKEN_PATTERN = /\Aat_custr_/
  # customerContact of create end user: the code address, pinned for good.
  WALLET_CUSTOMER_CONTACT_FIELDS = %w[email].freeze
  WALLET_CUSTOMER_CONTACT_EMAIL_MAX = 160

  # Per-field checks of the customer session routes, run before sending (the gateway DTO rules). trim:
  # the gateway trims the value, so the SDK sends it trimmed. Strings only; lengths are UTF-16 code
  # units, as the gateway counts.
  WALLET_CUSTOMER_SESSION_RULES = {
    'programId' => { 'pattern' => WALLET_UUID_PATTERN }.freeze,
    'externalCustomerId' => { 'trim' => true, 'min' => 1, 'max' => 128 }.freeze,
    'clientInstanceId' => { 'pattern' => WALLET_CLIENT_INSTANCE_ID_PATTERN }.freeze,
    'clientLabel' => { 'trim' => true, 'pattern' => WALLET_CLIENT_LABEL_PATTERN }.freeze,
    'locale' => { 'pattern' => WALLET_LOCALE_PATTERN }.freeze,
    'password' => { 'min' => 1, 'max' => 256 }.freeze,
    'challengeId' => { 'pattern' => WALLET_UUID_PATTERN }.freeze,
    'code' => { 'pattern' => WALLET_SESSION_CODE_PATTERN }.freeze,
    'newPassword' => { 'min' => 8, 'max' => 256 }.freeze,
    'refreshToken' => { 'pattern' => WALLET_CUSTOMER_REFRESH_TOKEN_PATTERN, 'max' => 200 }.freeze,
    'reason' => { 'oneOf' => WalletCustomerSessionRevokeReason::ALL }.freeze
  }.freeze

  # Minor units as a decimal string: "12550" is 125.50 TRY. Never a number.
  WALLET_AMOUNT_PATTERN = /\A\d{1,18}\z/
  # The gateway trims the Idempotency-Key header and accepts 1–128 characters.
  WALLET_IDEMPOTENCY_KEY_MAX = 128
  # Body fields that carry a minor-unit amount string.
  WALLET_AMOUNT_FIELDS = %w[amount].freeze
  # Fields of the nested rows / items the gateway validates element by element ("route.field").
  WALLET_NESTED_FIELDS = {
    'importCorporateEmployees.rows' => { 'required' => %w[phone].freeze, 'optional' => %w[displayName externalCustomerId kycRef].freeze }.freeze,
    'offboardCorporateEmployees.rows' => { 'required' => [].freeze, 'optional' => %w[endUserId externalCustomerId].freeze }.freeze,
    'createBulkPayout.items' => { 'required' => %w[targetType targetRef amount].freeze, 'optional' => %w[beneficiaryName].freeze }.freeze
  }.freeze
end
