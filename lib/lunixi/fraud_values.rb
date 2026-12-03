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
end
