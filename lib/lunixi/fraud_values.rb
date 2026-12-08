# frozen_string_literal: true

module Lunixi
  # Fraud webhook event types your endpoint can subscribe to, delivered in the platform's signed envelope
  # and verified with WebhookVerifier. (Lunixi::FraudEvents is the transaction event client.)
  module FraudWebhookEvents
    # Async flow result is ready; correlate with decisionRequestId. Advisory: the synchronous decision stands.
    FLOW_ASYNC_COMPLETED = 'fraud.flow.async_completed'
    # A "Platform Event" node in your flow fired; label and data are the values you defined in the flow.
    FLOW_ACTION_TRIGGERED = 'fraud.flow.action_triggered'
    # Fraud API quota threshold reached, or a request was rejected with 429. Sent once per day and lane.
    QUOTA_THRESHOLD_REACHED = 'fraud.quota.threshold_reached'
    # One of your fraud alert rules fired.
    ALERT_TRIGGERED = 'fraud.alert.triggered'
    # An outage affecting fraud evaluation was detected or declared.
    SERVICE_DEGRADED = 'fraud.service.degraded'
    # The outage closed; carries the duration and how many decisions could not be checked.
    SERVICE_RECOVERED = 'fraud.service.recovered'
    # A scheduled report finished its period and was produced (no download link; download from the console).
    REPORT_READY = 'fraud.report.ready'
    # A UK APP claim obligation (receiving-firm notice, reimbursement, hard close) is due soon or overdue.
    UK_CLAIM_DEADLINE = 'fraud.uk_claim.deadline'

    ALL = [FLOW_ASYNC_COMPLETED, FLOW_ACTION_TRIGGERED, QUOTA_THRESHOLD_REACHED, ALERT_TRIGGERED, SERVICE_DEGRADED,
           SERVICE_RECOVERED, REPORT_READY, UK_CLAIM_DEADLINE].freeze
  end

  # Every fraud webhook event type, in catalog order.
  FRAUD_EVENT_TYPES = FraudWebhookEvents::ALL

  # UK APP reimbursement claim: wire values of POST /api/v1/fraud/uk-claims. The gateway answers an unknown
  # key with 400; these lists let the SDK fail locally with the offending key name.
  UK_CLAIM_FIELDS = %w[role reportedAt externalClaimRef linkedClaimIds subMerchantRef victimRef payerType payerStaffCount
                       payerTurnoverOrBalanceEurMinor payerAnnualIncomeGbpMinor reportedBy scamType currency
                       counterpartyPspCode payments].freeze
  UK_CLAIM_PAYMENT_FIELDS = %w[paymentRef fraudDecisionLogId traceId scheme executedAt amountMinor receivingPspCode payeeIban
                               payeeSortCode payeeAccountNumber warningRecord delayRecord].freeze
  UK_CLAIM_ROLES = %w[sending receiving].freeze
  UK_CLAIM_PAYER_TYPES = %w[individual micro_enterprise charity business_other].freeze
  UK_CLAIM_REPORTED_BY = %w[victim agent].freeze
  UK_CLAIM_SCAM_TYPES = %w[impersonation_bank_police impersonation_other investment romance purchase advance_fee invoice_mandate
                           ceo_fraud other].freeze
  UK_CLAIM_SCHEMES = %w[faster_payments chaps bacs sepa swift on_us card other].freeze
  # Deadline kinds carried by the fraud.uk_claim.deadline webhook event.
  UK_CLAIM_DEADLINE_KINDS = %w[receiving_notify reimburse hard_close].freeze

  # Named lists: wire values of /api/v1/fraud/named-lists. A list is referenced in a rule value as
  # @list:<slug> and resolved at decision time.
  NAMED_LIST_VALUE_KINDS = %w[country currency mcc bin ip asn customer_id terminal_id text email phone tc_number
                              card_fingerprint].freeze
  # Stored only as a keyed digest plus a mask; returned masked.
  NAMED_LIST_PERSONAL_DATA_KINDS = %w[email phone tc_number card_fingerprint].freeze
  # Per-row result of add_items, and the reason of an invalid row.
  NAMED_LIST_ITEM_VERDICTS = %w[new duplicate_in_request already_listed invalid].freeze
  NAMED_LIST_ITEM_REASONS = %w[invalid_value note_too_long invalid_expires_at].freeze
  NAMED_LIST_SCOPES = %w[platform merchant].freeze
  NAMED_LIST_STATUSES = %w[ACTIVE ARCHIVED].freeze
  NAMED_LIST_CREATE_FIELDS = %w[slug label valueKind description].freeze
  NAMED_LIST_UPDATE_FIELDS = %w[label description].freeze
  NAMED_LIST_ITEM_FIELDS = %w[value note expiresAt].freeze
  NAMED_LIST_REMOVE_FIELDS = %w[values itemIds].freeze
  NAMED_LIST_REFERENCE_PREFIX = '@list:'
  NAMED_LIST_SLUG_PATTERN = /\A[a-z][a-z0-9_]{1,63}\z/
  NAMED_LIST_LIMITS = { 'listsPerMerchant' => 200, 'itemsPerList' => 100_000, 'itemsPerCall' => 5000,
                        'labelLength' => 120, 'descriptionLength' => 500, 'noteLength' => 200, 'valueLength' => 256,
                        'pageSizeMax' => 500 }.freeze

  # History import: wire values of /api/v1/fraud/history-imports. A job imports up to 13 months of past events,
  # outcome labels, block / trusted list entries and declared customer profiles, in batches.
  HISTORY_IMPORT_KINDS = %w[events labels list_entries customer_profiles].freeze
  HISTORY_IMPORT_STATUSES = %w[OPEN SEALED REBUILDING DONE FAILED CANCELLED ROLLED_BACK].freeze
  # label of an outcome label row, and listType of a list entry row.
  HISTORY_IMPORT_LABEL_OUTCOMES = %w[fraud legit loss_non_fraud].freeze
  HISTORY_IMPORT_LIST_TYPES = %w[block trusted].freeze
  HISTORY_IMPORT_CREATE_FIELDS = %w[rangeFrom cutoverAt kinds label].freeze
  HISTORY_IMPORT_LABEL_FIELDS = %w[eventId paymentId label labeledAt reasonCode].freeze
  HISTORY_IMPORT_LIST_ENTRY_FIELDS = %w[ref listType dataType value description expiresAt].freeze
  HISTORY_IMPORT_CUSTOMER_PROFILE_FIELDS = %w[ref customerId declaredMonthlyIncome expectedMonthlyVolume declaredAt].freeze
  # ISO-8601 with an explicit offset (Z or ±hh:mm); a timestamp without one is rejected.
  HISTORY_IMPORT_TIMESTAMP_PATTERN = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2}(?:\.\d{1,9})?)?(?:Z|[+-]\d{2}:?\d{2})\z/i
  HISTORY_IMPORT_LIMITS = { 'eventsPerBatch' => 500, 'labelsPerBatch' => 1000, 'listEntriesPerBatch' => 1000,
                            'customerProfilesPerBatch' => 1000, 'maxDepthMonths' => 13, 'labelLength' => 120,
                            'batchSeqMax' => 2_147_483_647, 'listPageSizeMax' => 100, 'rejectionsPageSizeMax' => 500 }.freeze

  # warnings of a fraud decision (data['warnings'] of evaluate): request fields that were missing and the check
  # family that is weaker without each. Informational only; new codes and families may be added.
  FRAUD_DECISION_WARNING_CODES = %w[field_missing].freeze
  FRAUD_DECISION_WARNING_AFFECTS = %w[customer_history amount_rules outcome_labels device_signals network_signals card_signals
                                      payee_history].freeze

  # Card-present (physical POS): terminal, store, cashier and card-reading details sent with the decision request in
  # pointOfSale (with channel card_present) and flat on an ingested event. Every field is optional. A value outside a
  # dictionary is dropped from a decision request (the decision still runs) and is a 400 at event ingest. There is
  # no field for a card number, track data, PIN or CVV: identify the card with payment.cardFingerprint.
  CARD_PRESENT_CHANNEL = 'card_present'
  POS_OPERATION_KINDS = %w[pos_sale pos_preauth pos_preauth_close pos_void pos_refund pos_unmatched_refund].freeze
  POS_PAYMENT_INSTRUMENTS = %w[card meal_card gift_card city_card qr wallet cash bank_transfer other].freeze
  POS_ENTRY_MODES = %w[chip contactless swipe manual qr other].freeze
  POS_CARDHOLDER_VERIFICATIONS = %w[pin signature consumer_device none].freeze
  POS_CARD_TYPES = %w[credit debit prepaid].freeze
  # Terminal and cashier events at event ingest; not money movements.
  POS_TERMINAL_EVENT_TYPES = %w[terminal_relocated terminal_bank_list_changed terminal_software_changed terminal_went_offline
                                terminal_came_online terminal_paired terminal_pairing_rejected terminal_key_rotated].freeze
  POS_CASHIER_EVENT_TYPES = %w[cashier_login_failed cashier_locked].freeze
  # The bank's end-of-day versus your system; needs settlement.bankCount or settlement.bankAmount.
  POS_SETTLEMENT_EVENT_TYPE = 'settlement_reported'
  POS_CONTEXT_EVENT_TYPES = (POS_TERMINAL_EVENT_TYPES + POS_CASHIER_EVENT_TYPES + [POS_SETTLEMENT_EVENT_TYPE]).freeze
  POINT_OF_SALE_FIELDS = %w[terminalId terminalLocation storeId registerId cashierId timezone paymentInstrument entryMode
                            cardholderVerification offlineApproved fallbackUsed cardType cardDomestic terminalSoftwareVersion
                            original].freeze
  POINT_OF_SALE_LOCATION_FIELDS = %w[country city district].freeze
  # The original transaction of a refund, void or pre-authorization close.
  POINT_OF_SALE_ORIGINAL_FIELDS = %w[paymentId transactionRef occurredAt amount currency terminalId storeId cashierId
                                     cardFingerprint].freeze
  # Card-present fields that sit flat on an ingested event.
  POS_EVENT_FIELDS = %w[terminalCountry terminalCity terminalDistrict terminalTimezone terminalSoftwareVersion storeId registerId
                        cashierId paymentInstrument entryMode cardholderVerification offlineApproved fallbackUsed cardType
                        cardDomestic cardCountry original settlement].freeze
  POS_SETTLEMENT_FIELDS = %w[businessDate bankCount bankAmount systemCount systemAmount currency].freeze
end
