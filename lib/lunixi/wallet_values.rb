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
