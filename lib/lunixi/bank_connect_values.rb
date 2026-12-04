# frozen_string_literal: true

module Lunixi
  # Bank accounts (/api/v1/bank-connect, product BANK_CONNECT): value sets, filters, the transfer and FX
  # routes and the webhook events.

  # Status of a bank connection. Data is read only while a connection is ACTIVE or DEGRADED (DEGRADED:
  # the last reads from the bank failed, so the data may be older; see the account's freshness).
  module BankConnectionStatus
    PENDING_DOCUMENTS = 'PENDING_DOCUMENTS'
    UNDER_REVIEW = 'UNDER_REVIEW'
    PENDING_SETUP = 'PENDING_SETUP'
    ACTIVE = 'ACTIVE'
    DEGRADED = 'DEGRADED'
    SUSPENDED = 'SUSPENDED'
    DISCONNECTED = 'DISCONNECTED'
    ALL = [PENDING_DOCUMENTS, UNDER_REVIEW, PENDING_SETUP, ACTIVE, DEGRADED, SUSPENDED, DISCONNECTED].freeze
  end

  module BankAccountStatus
    ACTIVE = 'ACTIVE'
    INACTIVE = 'INACTIVE'
    ALL = [ACTIVE, INACTIVE].freeze
  end

  # Money in (CREDIT) or out (DEBIT). amountMinor is always positive.
  module BankTransactionDirection
    CREDIT = 'CREDIT'
    DEBIT = 'DEBIT'
    ALL = [CREDIT, DEBIT].freeze
  end

  # The bank-independent transaction type (canonicalType).
  module BankTransactionType
    TRANSFER_IN = 'TRANSFER_IN'
    TRANSFER_OUT = 'TRANSFER_OUT'
    INTERNAL_IN = 'INTERNAL_IN'
    INTERNAL_OUT = 'INTERNAL_OUT'
    POS_SETTLEMENT = 'POS_SETTLEMENT'
    POS_SETTLEMENT_REFUND = 'POS_SETTLEMENT_REFUND'
    FEE = 'FEE'
    TAX = 'TAX'
    CASH_IN = 'CASH_IN'
    CASH_OUT = 'CASH_OUT'
    CARD = 'CARD'
    LOAN = 'LOAN'
    FX = 'FX'
    INTEREST = 'INTEREST'
    OTHER = 'OTHER'
    ALL = [TRANSFER_IN, TRANSFER_OUT, INTERNAL_IN, INTERNAL_OUT, POS_SETTLEMENT, POS_SETTLEMENT_REFUND, FEE, TAX, CASH_IN, CASH_OUT,
           CARD, LOAN, FX, INTEREST, OTHER].freeze
  end

  # AVAILABLE: the bank can be connected (connections are started in the Lunixi dashboard).
  module BankAvailability
    AVAILABLE = 'AVAILABLE'
    COMING_SOON = 'COMING_SOON'
    ALL = [AVAILABLE, COMING_SOON].freeze
  end

  # What a bank, a provider or a connection offers. A bank's capabilities are those of its recommended
  # provider; a connection's capabilities list only the ENABLED features (see capabilityStatus and
  # BankCapabilityStatus). OUTGOING_TRANSFER and FX_EXCHANGE open bank_connect.transfers and
  # bank_connect.fx. POS_ACQUIRING: the bank's merchant (POS) records are read (bank_connect.pos_accounts).
  # Every feature but ACCOUNT_LIST, POS_ACQUIRING included, can be turned on and off in the Lunixi
  # dashboard; a call that needs a feature turned off is 409 bank_connect.capability.disabled
  # (details.capability).
  module BankCapability
    ACCOUNT_LIST = 'ACCOUNT_LIST'
    BALANCE = 'BALANCE'
    TRANSACTIONS = 'TRANSACTIONS'
    OUTGOING_TRANSFER = 'OUTGOING_TRANSFER'
    FX_EXCHANGE = 'FX_EXCHANGE'
    POS_ACQUIRING = 'POS_ACQUIRING'
    ALL = [ACCOUNT_LIST, BALANCE, TRANSACTIONS, OUTGOING_TRANSFER, FX_EXCHANGE, POS_ACQUIRING].freeze
  end

  # QUEUED: the read starts now or is already waiting. SCHEDULED: it runs at scheduledAt.
  module BankSyncStatus
    QUEUED = 'QUEUED'
    SCHEDULED = 'SCHEDULED'
    ALL = [QUEUED, SCHEDULED].freeze
  end

  # Kind of a bank's provider (providers[].kind of list_banks); unknown values are kept. BANK_DIRECT: the
  # bank's own channel. AGGREGATOR: a service that connects several banks. SIMULATOR: the test bank.
  module BankProviderKind
    BANK_DIRECT = 'BANK_DIRECT'
    AGGREGATOR = 'AGGREGATOR'
    SIMULATOR = 'SIMULATOR'
    ALL = [BANK_DIRECT, AGGREGATOR, SIMULATOR].freeze
  end

  # How a provider is set up (providers[].onboardingMode); unknown values are kept. MANUAL: through the
  # bank's own process (branch or bank application). API: set up online.
  module BankOnboardingMode
    MANUAL = 'MANUAL'
    API = 'API'
    ALL = [MANUAL, API].freeze
  end

  # Status of one feature of a connection (capabilityStatus[].status); unknown values are kept.
  # ENABLED: in use (only these are in capabilities). DISABLED: turned off in the dashboard.
  # SETUP_REQUIRED: credentials or a signing certificate for it are missing. BANK_DENIED: the bank did not
  # authorise it; the other features keep working. UNAVAILABLE: the connection's provider does not offer it.
  module BankCapabilityStatus
    ENABLED = 'ENABLED'
    DISABLED = 'DISABLED'
    SETUP_REQUIRED = 'SETUP_REQUIRED'
    BANK_DENIED = 'BANK_DENIED'
    UNAVAILABLE = 'UNAVAILABLE'
    ALL = [ENABLED, DISABLED, SETUP_REQUIRED, BANK_DENIED, UNAVAILABLE].freeze
  end

  # Why a feature is not ENABLED (capabilityStatus[].reason); unknown values are kept.
  module BankCapabilityStatusReason
    MERCHANT_DISABLED = 'merchant_disabled'
    CREDENTIAL_FIELDS = 'credential_fields'
    SIGNING_CERTIFICATE = 'signing_certificate'
    PROVIDER_DENIED = 'provider_denied'
    NOT_SUPPORTED_BY_PROVIDER = 'not_supported_by_provider'
    ALL = [MERCHANT_DISABLED, CREDENTIAL_FIELDS, SIGNING_CERTIFICATE, PROVIDER_DENIED, NOT_SUPPORTED_BY_PROVIDER].freeze
  end

  # Codes of a connection's statusReasonCode; other codes may appear and are kept. PROVIDER_MIGRATED: the
  # connection was moved to another provider and is DISCONNECTED; the new connection is announced by the
  # bank_connection.provider_changed webhook.
  module BankConnectionStatusReason
    PROVIDER_MIGRATED = 'provider_migrated'
  end

  # How an account of the previous connection was matched to the new one after a provider change
  # (accountLinks[].matchedBy of bank_connection.provider_changed); unknown values are kept.
  module BankAccountLinkMatchedBy
    IBAN = 'IBAN'
    ACCOUNT_NUMBER = 'ACCOUNT_NUMBER'
    ALL = [IBAN, ACCOUNT_NUMBER].freeze
  end

  # Bank connection webhook events (subscription bank_connection.*). PROVIDER_CHANGED: a connection was
  # moved to another provider (chosen in the dashboard); the previous connection is DISCONNECTED
  # (provider_migrated) and its accounts are matched to the new connection's accounts. Once per move.
  # Read it with Lunixi::BankConnectionWebhook.parse; data holds BANK_CONNECTION_PROVIDER_CHANGED_FIELDS.
  module BankConnectionEvents
    PROVIDER_CHANGED = 'bank_connection.provider_changed'
    PATTERN = 'bank_connection.*'
    ALL = [PROVIDER_CHANGED].freeze
  end

  # Bank-account webhook events (subscription bank_account.*). TRANSACTION_RECEIVED: a new transaction
  # (CREDIT or DEBIT) was read from a connected account by a regular read after the connection became
  # active; the history loaded when an account is first connected sends none. Read it with
  # Lunixi::BankConnectWebhook.parse; the event id is the same on every redelivery.
  module BankConnectEvents
    TRANSACTION_RECEIVED = 'bank_account.transaction.received'
    PATTERN = 'bank_account.*'
    ALL = [TRANSACTION_RECEIVED].freeze
  end

  # Status of an outgoing transfer. PENDING_OTP: started in the dashboard, waiting for the user's code (an
  # API-key transfer never has it). SUBMITTED: queued or sent to the bank. COMPLETED can still become
  # RETURNED. FAILED, RETURNED and CANCELED are final.
  module BankTransferStatus
    PENDING_OTP = 'PENDING_OTP'
    SUBMITTED = 'SUBMITTED'
    PROCESSING = 'PROCESSING'
    COMPLETED = 'COMPLETED'
    FAILED = 'FAILED'
    RETURNED = 'RETURNED'
    CANCELED = 'CANCELED'
    ALL = [PENDING_OTP, SUBMITTED, PROCESSING, COMPLETED, FAILED, RETURNED, CANCELED].freeze
  end

  # The rail the bank chose; UNKNOWN until it says.
  module BankTransferRail
    INTERNAL = 'INTERNAL'
    INTRABANK = 'INTRABANK'
    FAST = 'FAST'
    EFT = 'EFT'
    UNKNOWN = 'UNKNOWN'
    ALL = [INTERNAL, INTRABANK, FAST, EFT, UNKNOWN].freeze
  end

  # When a previewed transfer arrives: INSTANT (internal, same bank, FAST) or BANK_HOURS (EFT).
  module BankTransferArrival
    INSTANT = 'INSTANT'
    BANK_HOURS = 'BANK_HOURS'
    UNKNOWN = 'UNKNOWN'
    ALL = [INSTANT, BANK_HOURS, UNKNOWN].freeze
  end

  # The receiving bank's FAST status in a route preview; UNKNOWN means EFT is used (safe default).
  module BankFastStatus
    ACTIVE = 'ACTIVE'
    NOT_PARTICIPANT = 'NOT_PARTICIPANT'
    OUT_OF_SERVICE = 'OUT_OF_SERVICE'
    UNKNOWN = 'UNKNOWN'
    ALL = [ACTIVE, NOT_PARTICIPANT, OUT_OF_SERVICE, UNKNOWN].freeze
  end

  # Machine codes in transfers.preview's notes; they explain why a route was chosen.
  module BankTransferPreviewNote
    OWN_ACCOUNT_INTERNAL = 'own_account_internal'
    OWN_ACCOUNT_OTHER_CONNECTION = 'own_account_other_connection'
    OWN_ACCOUNT_CURRENCY_MISMATCH = 'own_account_currency_mismatch'
    FAST_LIMIT_EXCEEDED = 'fast_limit_exceeded'
    FAST_RECEIVER_NOT_PARTICIPANT = 'fast_receiver_not_participant'
    FAST_RECEIVER_OUT_OF_SERVICE = 'fast_receiver_out_of_service'
    FAST_PARTICIPANTS_UNKNOWN = 'fast_participants_unknown'
    FAST_SENDER_IDENTITY_MISSING = 'fast_sender_identity_missing'
    EFT_LARGE_AMOUNT_DESCRIPTION_REQUIRED = 'eft_large_amount_description_required'
    ALL = [OWN_ACCOUNT_INTERNAL, OWN_ACCOUNT_OTHER_CONNECTION, OWN_ACCOUNT_CURRENCY_MISMATCH, FAST_LIMIT_EXCEEDED, FAST_RECEIVER_NOT_PARTICIPANT,
           FAST_RECEIVER_OUT_OF_SERVICE, FAST_PARTICIPANTS_UNKNOWN, FAST_SENDER_IDENTITY_MISSING, EFT_LARGE_AMOUNT_DESCRIPTION_REQUIRED].freeze
  end

  module BankTransferInitiatedVia
    PANEL = 'PANEL'
    API = 'API'
    ALL = [PANEL, API].freeze
  end

  # Status of a currency exchange order; an order is created SUBMITTED.
  module BankFxOrderStatus
    SUBMITTED = 'SUBMITTED'
    COMPLETED = 'COMPLETED'
    FAILED = 'FAILED'
    ALL = [SUBMITTED, COMPLETED, FAILED].freeze
  end

  # Which amount of a quote you fixed: SOURCE (sell amount) or TARGET (buy amount).
  module BankFxRequestedSide
    SOURCE = 'SOURCE'
    TARGET = 'TARGET'
    ALL = [SOURCE, TARGET].freeze
  end

  # Bank Connect transfer webhook events (subscription bank_transfer.*), one per transfer and type. Not
  # the payment method's bank transfer events (payment.bank_transfer.*, Lunixi::PaymentBankTransferEvents).
  # Exchange orders have no webhook.
  module BankTransferEvents
    CREATED = 'bank_transfer.created'
    COMPLETED = 'bank_transfer.completed'
    FAILED = 'bank_transfer.failed'
    RETURNED = 'bank_transfer.returned'
    PATTERN = 'bank_transfer.*'
    ALL = [CREATED, COMPLETED, FAILED, RETURNED].freeze
  end

  # Type of a POS transaction in the bank's records; the amount is positive, the direction comes from the
  # type.
  module BankPosTransactionType
    SALE = 'SALE'
    INSTALLMENT_SALE = 'INSTALLMENT_SALE'
    REFUND = 'REFUND'
    VOID = 'VOID'
    PREAUTH_CLOSE = 'PREAUTH_CLOSE'
    BONUS_SALE = 'BONUS_SALE'
    OTHER = 'OTHER'
    ALL = [SALE, INSTALLMENT_SALE, REFUND, VOID, PREAUTH_CLOSE, BONUS_SALE, OTHER].freeze
  end

  # CARD_PRESENT, ECOMMERCE, MOTO (mail/telephone order) or UNKNOWN.
  module BankPosChannel
    CARD_PRESENT = 'CARD_PRESENT'
    ECOMMERCE = 'ECOMMERCE'
    MOTO = 'MOTO'
    UNKNOWN = 'UNKNOWN'
    ALL = [CARD_PRESENT, ECOMMERCE, MOTO, UNKNOWN].freeze
  end

  # DAILY: intraday (provisional). END_OF_DAY: the bank's final record. FORWARD: forward value date list.
  module BankPosTransactionSource
    DAILY = 'DAILY'
    END_OF_DAY = 'END_OF_DAY'
    FORWARD = 'FORWARD'
    ALL = [DAILY, END_OF_DAY, FORWARD].freeze
  end

  # POS account and terminal status. MISSING: not in the bank's latest list; the record is kept.
  module BankPosRecordStatus
    ACTIVE = 'ACTIVE'
    MISSING = 'MISSING'
    ALL = [ACTIVE, MISSING].freeze
  end

  # End-of-day read status of one POS account day.
  module BankPosDayStatus
    PENDING = 'PENDING'
    COMPLETE = 'COMPLETE'
    FAILED = 'FAILED'
    ALL = [PENDING, COMPLETE, FAILED].freeze
  end

  # POS account webhook events (subscription bank_pos.*). DAY_CLOSED: a POS account's day closed, the
  # bank's end of day was read for the first time (once per account and day, usually after 01:30 the next
  # day). Read it with Lunixi::BankPosWebhook.parse; data holds BANK_POS_DAY_CLOSED_FIELDS.
  module BankPosEvents
    DAY_CLOSED = 'bank_pos.day_closed'
    PATTERN = 'bank_pos.*'
    ALL = [DAY_CLOSED].freeze
  end

  # Query filters each read route accepts (the gateway rejects any other with 400).
  BANK_CONNECT_FILTERS = {
    'listBanks' => %w[limit cursor].freeze,
    'listConnections' => %w[limit cursor status bankId].freeze,
    'listAccounts' => %w[limit cursor connectionId bankId currency status].freeze,
    'listBalances' => %w[limit cursor accountId currency].freeze,
    'listTransactions' => %w[limit cursor accountId bookedFrom bookedTo direction minAmountMinor maxAmountMinor canonicalType].freeze
  }.freeze
  # Largest page (limit 1–100; the gateway's default is 25).
  BANK_CONNECT_MAX_LIMIT = 100
  # Most account ids one accountId filter may carry.
  BANK_CONNECT_MAX_ACCOUNT_FILTER = 100
  # Widest bookedFrom … bookedTo window of one transaction request, in days.
  BANK_CONNECT_BOOKED_RANGE_MAX_DAYS = 92
  BANK_CONNECT_CURSOR_MAX_LENGTH = 2048

  # Query fields each POS account list accepts (the gateway rejects any other with 400).
  BANK_POS_FILTERS = {
    'listPosAccounts' => %w[limit cursor connectionId].freeze,
    'listPosTerminals' => %w[limit cursor].freeze,
    'listPosTransactions' => %w[limit cursor terminalId from to type cardBrand minAmountMinor maxAmountMinor provisional].freeze,
    'listPosStatement' => %w[limit cursor terminalId from to].freeze
  }.freeze
  # Widest from … to window of one POS transaction request, in days.
  BANK_POS_TRANSACTION_RANGE_MAX_DAYS = 92
  # Card brands the POS transaction filter takes (the gateway accepts 1–16 letters).
  BANK_POS_CARD_BRAND_PATTERN = /\A[A-Za-z]{1,16}\z/

  # Transfer and exchange routes: method, path, body fields, query fields and the Idempotency-Key rule.
  # The same table as the Node SDK's BANK_TRANSFER_ROUTES (forbidNonWhitelisted: any other field is a
  # 400); the parity test compares it with the shared catalog. Every route is signed and needs
  # bank-connect:transfer plus a key with an IP allowlist.
  BANK_TRANSFER_ROUTES = {
    'listTransferPurposes' => RouteRequest.route('GET', '/api/v1/bank-connect/transfer-purposes', idempotency_key: false, query: %w[connectionId]),
    'previewTransfer' => RouteRequest.route('POST', '/api/v1/bank-connect/transfers/preview',
                                            idempotency_key: false, required: %w[accountId amountMinor],
                                            optional: %w[receiverIban recipientId receiverAccountId currency]),
    'createTransfer' => RouteRequest.route('POST', '/api/v1/bank-connect/transfers',
                                           idempotency_key: true, required: %w[accountId amountMinor],
                                           optional: %w[receiverIban recipientId receiverAccountId receiverName currency paymentPurpose description
                                                        saveRecipient]),
    'listTransfers' => RouteRequest.route('GET', '/api/v1/bank-connect/transfers',
                                          idempotency_key: false, query: %w[limit cursor accountId status createdFrom createdTo]),
    'getTransfer' => RouteRequest.route('GET', '/api/v1/bank-connect/transfers/:transferId', idempotency_key: false),
    'listFxRates' => RouteRequest.route('GET', '/api/v1/bank-connect/fx/rates', idempotency_key: false, query: %w[connectionId]),
    'createFxQuote' => RouteRequest.route('POST', '/api/v1/bank-connect/fx/quotes',
                                          idempotency_key: false, required: %w[sourceAccountId targetAccountId],
                                          optional: %w[sourceAmountMinor targetAmountMinor]),
    'createFxOrder' => RouteRequest.route('POST', '/api/v1/bank-connect/fx/orders', idempotency_key: true, required: %w[quoteId], optional: %w[description]),
    'listFxOrders' => RouteRequest.route('GET', '/api/v1/bank-connect/fx/orders', idempotency_key: false, query: %w[limit cursor status]),
    'getFxOrder' => RouteRequest.route('GET', '/api/v1/bank-connect/fx/orders/:orderId', idempotency_key: false),
    'listTransferRecipients' => RouteRequest.route('GET', '/api/v1/bank-connect/transfer-recipients', idempotency_key: false, query: %w[limit cursor q]),
    'createTransferRecipient' => RouteRequest.route('POST', '/api/v1/bank-connect/transfer-recipients',
                                                    idempotency_key: false, required: %w[iban name], optional: %w[nickname]),
    'updateTransferRecipient' => RouteRequest.route('PATCH', '/api/v1/bank-connect/transfer-recipients/:recipientId',
                                                    idempotency_key: false, required: [], optional: %w[name nickname]),
    'deleteTransferRecipient' => RouteRequest.route('DELETE', '/api/v1/bank-connect/transfer-recipients/:recipientId', idempotency_key: false)
  }.freeze

  # The receiver of a transfer or a preview: exactly one of these fields.
  BANK_TRANSFER_RECEIVER_FIELDS = %w[receiverIban recipientId receiverAccountId].freeze
  # Longest saved recipient nickname.
  BANK_TRANSFER_RECIPIENT_NICKNAME_MAX = 64
  # Longest q of transfer_recipients.list.
  BANK_TRANSFER_RECIPIENT_SEARCH_MAX = 64

  # Idempotency-Key of create_transfer / create_order: 8–200 printable ASCII characters.
  BANK_TRANSFER_IDEMPOTENCY_KEY_PATTERN = RouteRequest::PRINTABLE_IDEMPOTENCY_KEY
  # paymentPurpose: a code from transfers.list_purposes.
  BANK_TRANSFER_PAYMENT_PURPOSE_PATTERN = /\A[A-Za-z0-9_]{1,64}\z/
  BANK_TRANSFER_DESCRIPTION_MAX = 140
  BANK_TRANSFER_RECEIVER_NAME_MIN = 2
  BANK_TRANSFER_RECEIVER_NAME_MAX = 140
  # Longest receiverIban the gateway accepts (spaces included); the service checks the TR IBAN checksum.
  BANK_TRANSFER_IBAN_MAX = 42
  # Body fields that carry a minor-unit amount string.
  BANK_TRANSFER_AMOUNT_FIELDS = %w[amountMinor sourceAmountMinor targetAmountMinor].freeze

  # data fields of the bank_account.transaction.received webhook (values the bank did not send are nil).
  BANK_ACCOUNT_TRANSACTION_RECEIVED_FIELDS = %w[
    transactionId accountId connectionId bankEftCode bankName direction amountMinor currency bookedAt valueAt receivedAt
    canonicalType description counterpartyNameMasked counterpartyIbanMasked receiptNo
  ].freeze
  # data fields of a bank_transfer.* webhook (values without a value are nil).
  BANK_TRANSFER_WEBHOOK_FIELDS = %w[
    transferId connectionId accountId bankEftCode bankName status rail amountMinor currency receiverIbanMasked receiverNameMasked
    paymentPurpose description failureCode idempotencyKey createdAt completedAt failedAt returnedAt
  ].freeze
  # data fields of the bank_connection.provider_changed webhook (a field without a value is nil).
  # accountLinks: [{ fromAccountId, toAccountId, matchedBy }], matchedBy BankAccountLinkMatchedBy.
  BANK_CONNECTION_PROVIDER_CHANGED_FIELDS = %w[previousConnectionId connectionId bankEftCode bankName previousProviderCode providerCode
                                               providerDisplayName status accountLinks changedAt].freeze
  # data fields of the bank_pos.day_closed webhook (amounts are minor-unit strings, counts integers).
  BANK_POS_DAY_CLOSED_FIELDS = %w[
    acquiringAccountId connectionId bankEftCode bankName merchantNumber businessDate saleCount saleAmountMinor refundCount
    refundAmountMinor netAmountMinor commissionAmountMinor currency
  ].freeze
end
