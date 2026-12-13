# frozen_string_literal: true

require_relative 'test_helper'

# Every required operation of the shared SDK catalog (contracts/products at the repository root) is a
# method of the Ruby client. Names that differ on purpose come from contracts/sdk-names.json. The
# catalog is not shipped with the published gem repository; the test is skipped there.
# The catalog-to-constant table grows with every product; its length is data, not logic.
class ParityTest < Minitest::Test # rubocop:disable Metrics/ClassLength
  REPO = File.expand_path('../..', __dir__)
  PRODUCTS = %w[payments fraud payment-links reference physical-pos wallet bank-connect sanction insurance subscriptions kyc identity
                marketplace].freeze
  # Route tables kept field by field identical to the catalog's routes groups (method, path, key rule,
  # body and query lists, anyOf, binary, screening, stepUp, free, optionalBody, anyQuery).
  ROUTE_TABLES = {
    'wallet' => { 'WALLET_ROUTES' => Lunixi::WALLET_ROUTES },
    'bank-connect' => { 'BANK_TRANSFER_ROUTES' => Lunixi::BANK_TRANSFER_ROUTES },
    'sanction' => { 'SANCTION_ROUTES' => Lunixi::SANCTION_ROUTES },
    'subscriptions' => { 'SUBSCRIPTION_ROUTES' => Lunixi::SUBSCRIPTION_ROUTES },
    'kyc' => { 'KYC_ROUTES' => Lunixi::KYC_ROUTES },
    'identity' => { 'IDENTITY_ROUTES' => Lunixi::IDENTITY_ROUTES },
    'marketplace' => { 'MARKETPLACE_ROUTES' => Lunixi::MARKETPLACE_ROUTES }
  }.freeze
  # Catalog list groups and the Ruby list that must equal them.
  LIST_GROUPS = {
    'payments' => { 'ORDER_DETAILS_REQUIRED_FIELDS' => Lunixi::ORDER_DETAILS_REQUIRED_FIELDS, 'BUYER_REQUIRED_FIELDS' => Lunixi::BUYER_REQUIRED_FIELDS,
                    'CHECKOUT_INTENT_BUYER_OPTIONAL_FIELDS' => Lunixi::CHECKOUT_INTENT_BUYER_OPTIONAL_FIELDS,
                    'ADDRESS_REQUIRED_FIELDS' => Lunixi::ADDRESS_REQUIRED_FIELDS, 'BASKET_ITEM_REQUIRED_FIELDS' => Lunixi::BASKET_ITEM_REQUIRED_FIELDS,
                    'SPLIT_PAYMENT_FIELDS' => Lunixi::SPLIT_PAYMENT_FIELDS },
    'wallet' => { 'WALLET_AMOUNT_FIELDS' => Lunixi::WALLET_AMOUNT_FIELDS, 'WalletAccountType.ALL' => Lunixi::WalletAccountType::ALL,
                  'WalletBulkTargetType.ALL' => Lunixi::WalletBulkTargetType::ALL,
                  'WalletCorporateAccountStatus.ALL' => Lunixi::WalletCorporateAccountStatus::ALL,
                  'WalletEndUserStatus.ALL' => Lunixi::WalletEndUserStatus::ALL, 'WalletKycLevel.ALL' => Lunixi::WalletKycLevel::ALL,
                  'WalletOtpChannel.ALL' => Lunixi::WalletOtpChannel::ALL, 'WalletQrImageFormat.ALL' => Lunixi::WalletQrImageFormat::ALL,
                  'WalletQrType.ALL' => Lunixi::WalletQrType::ALL,
                  'WalletFeeOperationType.ALL' => Lunixi::WalletFeeOperationType::ALL,
                  'WalletOperationType.ALL' => Lunixi::WalletOperationType::ALL,
                  'WalletFeeResultKind.ALL' => Lunixi::WalletFeeResultKind::ALL,
                  'WalletFeeReason.ALL' => Lunixi::WalletFeeReason::ALL,
                  'WalletFeeRail.ALL' => Lunixi::WalletFeeRail::ALL,
                  'WalletFeeRecipientType.ALL' => Lunixi::WalletFeeRecipientType::ALL,
                  'WalletFeeSpendRegion.ALL' => Lunixi::WalletFeeSpendRegion::ALL,
                  'WalletFeeCardEntryMode.ALL' => Lunixi::WalletFeeCardEntryMode::ALL,
                  'WalletFeeClamp.ALL' => Lunixi::WalletFeeClamp::ALL,
                  'WalletFeeAllowanceUnit.ALL' => Lunixi::WalletFeeAllowanceUnit::ALL,
                  'WalletFeeAllowancePeriod.ALL' => Lunixi::WalletFeeAllowancePeriod::ALL,
                  'WalletInitiationChannel.ALL' => Lunixi::WalletInitiationChannel::ALL,
                  'WalletCardFeeStatus.ALL' => Lunixi::WalletCardFeeStatus::ALL },
    'bank-connect' => Lunixi::BANK_CONNECT_FILTERS.to_h { |route, filters| ["BANK_CONNECT_FILTERS.#{route}", filters] }.merge(
      Lunixi::BANK_POS_FILTERS.to_h { |route, filters| ["BANK_POS_FILTERS.#{route}", filters] },
      'BANK_CONNECT_EVENT_TYPES' => Lunixi::BankConnectEvents::ALL, 'BANK_TRANSFER_EVENT_TYPES' => Lunixi::BankTransferEvents::ALL,
      'BANK_POS_EVENT_TYPES' => Lunixi::BankPosEvents::ALL, 'BANK_TRANSFER_RECEIVER_FIELDS' => Lunixi::BANK_TRANSFER_RECEIVER_FIELDS,
      'BANK_CONNECTION_EVENT_TYPES' => Lunixi::BankConnectionEvents::ALL, 'BankProviderKind.ALL' => Lunixi::BankProviderKind::ALL,
      'BankOnboardingMode.ALL' => Lunixi::BankOnboardingMode::ALL, 'BankCapabilityStatus.ALL' => Lunixi::BankCapabilityStatus::ALL,
      'BankTransferRoutes.RECEIVER_FIELDS' => Lunixi::BANK_TRANSFER_RECEIVER_FIELDS, 'BankPosEvents.ALL' => Lunixi::BankPosEvents::ALL,
      'BankPosRecordStatus.ALL' => Lunixi::BankPosRecordStatus::ALL, 'BankPosTransactionType.ALL' => Lunixi::BankPosTransactionType::ALL,
      'BankTransferArrival.ALL' => Lunixi::BankTransferArrival::ALL, 'BankFastStatus.ALL' => Lunixi::BankFastStatus::ALL,
      'BankTransferPreviewNote.ALL' => Lunixi::BankTransferPreviewNote::ALL, 'BankCapabilityStatusReason.ALL' => Lunixi::BankCapabilityStatusReason::ALL,
      'BankAccountStatus.ALL' => Lunixi::BankAccountStatus::ALL, 'BankAvailability.ALL' => Lunixi::BankAvailability::ALL,
      'BankCapability.ALL' => Lunixi::BankCapability::ALL, 'BankConnectionStatus.ALL' => Lunixi::BankConnectionStatus::ALL,
      'BankFxOrderStatus.ALL' => Lunixi::BankFxOrderStatus::ALL, 'BankFxRequestedSide.ALL' => Lunixi::BankFxRequestedSide::ALL,
      'BankSyncStatus.ALL' => Lunixi::BankSyncStatus::ALL, 'BankTransactionDirection.ALL' => Lunixi::BankTransactionDirection::ALL,
      'BankTransactionType.ALL' => Lunixi::BankTransactionType::ALL, 'BankTransferInitiatedVia.ALL' => Lunixi::BankTransferInitiatedVia::ALL,
      'BankTransferRail.ALL' => Lunixi::BankTransferRail::ALL, 'BankTransferStatus.ALL' => Lunixi::BankTransferStatus::ALL
    ),
    'sanction' => Lunixi::SANCTION_VALUE_SETS.to_h { |field, values| ["SANCTION_VALUE_SETS.#{field}", values] }.merge(
      'CoverageStatus.ALL' => Lunixi::SanctionCoverageStatus::ALL, 'HitType.ALL' => Lunixi::SanctionHitType::ALL,
      'RiskDomain.ALL' => Lunixi::SanctionRiskDomain::ALL, 'ScreenMode.ALL' => Lunixi::SanctionScreenMode::ALL,
      'SubjectType.ALL' => Lunixi::SanctionSubjectType::ALL, 'WalletScreenMode.ALL' => Lunixi::SanctionWalletScreenMode::ALL
    ),
    'insurance' => Lunixi::INSURANCE_FILTERS.to_h { |route, filters| ["INSURANCE_FILTERS.#{route}", filters] }.merge(
      'INSURANCE_CONSENT_FIELDS' => Lunixi::INSURANCE_CONSENT_FIELDS, 'INSURANCE_EVENT_TYPES' => Lunixi::InsuranceEvents::ALL,
      'INSURANCE_EXTERNAL_PAYMENT_FIELDS' => Lunixi::INSURANCE_EXTERNAL_PAYMENT_FIELDS,
      'INSURANCE_EXTERNAL_REFUND_FIELDS' => Lunixi::INSURANCE_EXTERNAL_REFUND_FIELDS, 'INSURANCE_LEAD_FIELDS' => Lunixi::INSURANCE_LEAD_FIELDS,
      'INSURANCE_ORDER_FIELDS' => Lunixi::INSURANCE_ORDER_FIELDS, 'INSURANCE_PRODUCT_SEARCH_FIELDS' => Lunixi::INSURANCE_PRODUCT_SEARCH_FIELDS,
      'INSURANCE_QUOTE_FIELDS' => Lunixi::INSURANCE_QUOTE_FIELDS, 'InsuranceEvents.LEAD_EVENTS' => Lunixi::InsuranceEvents::LEAD_EVENTS,
      'InsuranceEvents.ORDER_EVENTS' => Lunixi::InsuranceEvents::ORDER_EVENTS,
      'InsuranceCollectionStatus.ALL' => Lunixi::InsuranceCollectionStatus::ALL,
      'InsuranceDocumentStatus.ALL' => Lunixi::InsuranceDocumentStatus::ALL, 'InsuranceLeadStatus.ALL' => Lunixi::InsuranceLeadStatus::ALL,
      'InsuranceOrderStatus.ALL' => Lunixi::InsuranceOrderStatus::ALL, 'InsuranceOrderSurface.ALL' => Lunixi::InsuranceOrderSurface::ALL,
      'InsurancePaymentMode.ALL' => Lunixi::InsurancePaymentMode::ALL, 'InsurancePolicyStatus.ALL' => Lunixi::InsurancePolicyStatus::ALL,
      'InsurancePremiumCollectedBy.ALL' => Lunixi::InsurancePremiumCollectedBy::ALL,
      'InsuranceQuoteStatus.ALL' => Lunixi::InsuranceQuoteStatus::ALL, 'InsuranceReferenceKind.ALL' => Lunixi::InsuranceReferenceKind::ALL,
      'InsuranceRefundStatus.ALL' => Lunixi::InsuranceRefundStatus::ALL
    ),
    'subscriptions' => { 'CollectionMethod.ALL' => Lunixi::SubscriptionCollectionMethod::ALL,
                         'SUBSCRIPTION_ACTIVE_STATES' => Lunixi::SUBSCRIPTION_ACTIVE_STATES,
                         'SUBSCRIPTION_BILLING_RULE_FIELDS' => Lunixi::SUBSCRIPTION_BILLING_RULE_FIELDS,
                         'SUBSCRIPTION_EVENT_TYPES' => Lunixi::SUBSCRIPTION_EVENT_TYPES,
                         'SUBSCRIPTION_ROUTING_FIELDS' => Lunixi::SUBSCRIPTION_ROUTING_FIELDS,
                         'SUBSCRIPTION_ROUTING_BLOCK_FIELDS' => Lunixi::SUBSCRIPTION_ROUTING_BLOCK_FIELDS,
                         'SUBSCRIPTION_ROUTING_PIN_BLOCKED_FIELDS' => Lunixi::SUBSCRIPTION_ROUTING_PIN_BLOCKED_FIELDS,
                         'SUBSCRIPTION_TERMINAL_STATES' => Lunixi::SUBSCRIPTION_TERMINAL_STATES,
                         'SubscriptionStatus.ACTIVE_STATES' => Lunixi::SubscriptionStatus::ACTIVE_STATES,
                         'SubscriptionStatus.TERMINAL_STATES' => Lunixi::SubscriptionStatus::TERMINAL_STATES },
    'kyc' => { 'AchievedAssurance.DOMAINS' => Lunixi::KycAssuranceDomain::ALL, 'EvidencePurpose.ALL' => Lunixi::KycEvidencePurpose::ALL,
               'KYC_EVENT_TYPES' => Lunixi::KYC_EVENT_TYPES, 'KYC_SESSION_TERMINAL_STATES' => Lunixi::KYC_SESSION_TERMINAL_STATES,
               'SessionStatus.TERMINAL_STATES' => Lunixi::KycSessionStatus::TERMINAL_STATES, 'SessionType.ALL' => Lunixi::KycSessionType::ALL },
    'identity' => { 'IDENTITY_ANALYZE_FIELDS' => Lunixi::IDENTITY_ANALYZE_FIELDS,
                    'IDENTITY_AGENT_VERIFY_FIELDS' => Lunixi::IDENTITY_AGENT_VERIFY_FIELDS,
                    'IDENTITY_AGENT_MANDATE_CREATE_FIELDS' => Lunixi::IDENTITY_AGENT_MANDATE_CREATE_FIELDS,
                    'IDENTITY_AGENT_SURFACES' => Lunixi::IDENTITY_AGENT_SURFACES,
                    'IDENTITY_AGENT_PRODUCT_CONTEXTS' => Lunixi::IDENTITY_AGENT_PRODUCT_CONTEXTS,
                    'IDENTITY_AGENT_CLASSIFICATIONS' => Lunixi::IDENTITY_AGENT_CLASSIFICATIONS,
                    'IDENTITY_AGENT_MANDATE_EVIDENCE_STATUSES' => Lunixi::IDENTITY_AGENT_MANDATE_EVIDENCE_STATUSES,
                    'IDENTITY_AGENT_MANDATE_STATUSES' => Lunixi::IDENTITY_AGENT_MANDATE_STATUSES,
                    'IDENTITY_AGENT_MANDATE_REASON_CODES' => Lunixi::IDENTITY_AGENT_MANDATE_REASON_CODES,
                    'IDENTITY_AGENT_CONSUMPTION_SKIP_REASONS' => Lunixi::IDENTITY_AGENT_CONSUMPTION_SKIP_REASONS,
                    'IDENTITY_AGENT_ACTION_FAMILIES' => Lunixi::IDENTITY_AGENT_ACTION_FAMILIES,
                    'IDENTITY_AGENT_ACTIONS' => Lunixi::IDENTITY_AGENT_ACTIONS,
                    'IDENTITY_AGENT_ACTION_NATURES' => Lunixi::IDENTITY_AGENT_ACTION_NATURES,
                    'IDENTITY_AGENT_ACTION_LIMIT_FORMS' => Lunixi::IDENTITY_AGENT_ACTION_LIMIT_FORMS,
                    'IDENTITY_AGENT_ACTION_RISKS' => Lunixi::IDENTITY_AGENT_ACTION_RISKS,
                    'IDENTITY_AGENT_RESERVATION_OUTCOMES' => Lunixi::IDENTITY_AGENT_RESERVATION_OUTCOMES,
                    'IDENTITY_AGENT_RESERVATION_STATUSES' => Lunixi::IDENTITY_AGENT_RESERVATION_STATUSES,
                    'IDENTITY_AGENT_VERIFY_CONTEXT_FIELDS' => Lunixi::IDENTITY_AGENT_VERIFY_CONTEXT_FIELDS,
                    'IDENTITY_AGENT_RESERVATION_COMMIT_FIELDS' => Lunixi::IDENTITY_AGENT_RESERVATION_COMMIT_FIELDS,
                    'IDENTITY_AGENT_RESERVATION_RELEASE_FIELDS' => Lunixi::IDENTITY_AGENT_RESERVATION_RELEASE_FIELDS,
                    'IDENTITY_AGENT_RESERVATION_CONFIRM_FIELDS' => Lunixi::IDENTITY_AGENT_RESERVATION_CONFIRM_FIELDS,
                    'IDENTITY_AGENT_RECOMMENDATION_DECISIONS' => Lunixi::IDENTITY_AGENT_RECOMMENDATION_DECISIONS,
                    'IDENTITY_AGENT_POLICY_PRESETS' => Lunixi::IDENTITY_AGENT_POLICY_PRESETS,
                    'IDENTITY_AGENT_RECOMMENDATION_REASON_CODES' => Lunixi::IDENTITY_AGENT_RECOMMENDATION_REASON_CODES,
                    'IDENTITY_AGENT_SESSION_OPEN_FIELDS' => Lunixi::IDENTITY_AGENT_SESSION_OPEN_FIELDS,
                    'IDENTITY_AGENT_SESSION_OPEN_CONTEXT_FIELDS' => Lunixi::IDENTITY_AGENT_SESSION_OPEN_CONTEXT_FIELDS,
                    'IDENTITY_AGENT_SESSION_INTROSPECT_FIELDS' => Lunixi::IDENTITY_AGENT_SESSION_INTROSPECT_FIELDS,
                    'IDENTITY_AGENT_SESSION_REFRESH_FIELDS' => Lunixi::IDENTITY_AGENT_SESSION_REFRESH_FIELDS,
                    'IDENTITY_AGENT_SESSION_END_FIELDS' => Lunixi::IDENTITY_AGENT_SESSION_END_FIELDS,
                    'IDENTITY_AGENT_SESSION_STATUSES' => Lunixi::IDENTITY_AGENT_SESSION_STATUSES,
                    'IDENTITY_AGENT_SESSION_LOOKUP_STATUSES' => Lunixi::IDENTITY_AGENT_SESSION_LOOKUP_STATUSES,
                    'IDENTITY_AGENT_SESSION_END_REASONS' => Lunixi::IDENTITY_AGENT_SESSION_END_REASONS,
                    'IDENTITY_AGENT_SESSION_REQUESTED_END_REASONS' => Lunixi::IDENTITY_AGENT_SESSION_REQUESTED_END_REASONS,
                    'IDENTITY_AGENT_SESSION_BINDINGS' => Lunixi::IDENTITY_AGENT_SESSION_BINDINGS,
                    'IDENTITY_AGENT_CONFIRMATION_REASON_CODES' => Lunixi::IDENTITY_AGENT_CONFIRMATION_REASON_CODES,
                    'IDENTITY_AGENT_CONFIRMATION_ALGORITHMS' => Lunixi::IDENTITY_AGENT_CONFIRMATION_ALGORITHMS,
                    'IDENTITY_AGENT_CONFIRMATION_KEY_STATUSES' => Lunixi::IDENTITY_AGENT_CONFIRMATION_KEY_STATUSES,
                    'IDENTITY_AGENT_CONTENT_DIGEST_ALGORITHMS' => Lunixi::IDENTITY_AGENT_CONTENT_DIGEST_ALGORITHMS,
                    'IDENTITY_AGENT_CONTENT_DIGEST_REASON_CODES' => Lunixi::IDENTITY_AGENT_CONTENT_DIGEST_REASON_CODES,
                    'IDENTITY_AGENT_HTTP_SIGNATURE_FIELDS' => Lunixi::IDENTITY_AGENT_HTTP_SIGNATURE_FIELDS,
                    'IDENTITY_AGENT_CONFIRMATION_FIELDS' => Lunixi::IDENTITY_AGENT_CONFIRMATION_FIELDS,
                    'IDENTITY_AGENT_CONFIRMATION_KEY_REGISTER_FIELDS' => Lunixi::IDENTITY_AGENT_CONFIRMATION_KEY_REGISTER_FIELDS,
                    'IDENTITY_AGENT_CONFIRMATION_KEY_PUBLIC_KEY_FIELDS' => Lunixi::IDENTITY_AGENT_CONFIRMATION_KEY_PUBLIC_KEY_FIELDS,
                    'IDENTITY_AGENT_MANDATE_ACTION_FIELDS' => Lunixi::IDENTITY_AGENT_MANDATE_ACTION_FIELDS,
                    'IDENTITY_AGENT_MANDATE_INTEGRITY_FIELDS' => Lunixi::IDENTITY_AGENT_MANDATE_INTEGRITY_FIELDS,
                    'IDENTITY_AGENT_RESERVATION_CHALLENGE_FIELDS' => Lunixi::IDENTITY_AGENT_RESERVATION_CHALLENGE_FIELDS,
                    'IDENTITY_AGENT_CONFIRMATION_CONTEXT_FIELDS' => Lunixi::IDENTITY_AGENT_CONFIRMATION_CONTEXT_FIELDS,
                    'IDENTITY_AGENT_CONFIRMATION_STATEMENT_FIELDS' => Lunixi::IDENTITY_AGENT_CONFIRMATION_STATEMENT_FIELDS,
                    'IDENTITY_AGENT_VERIFY_INCLUDE_VALUES' => Lunixi::IDENTITY_AGENT_VERIFY_INCLUDE_VALUES,
                    'IDENTITY_AGENT_TRUST_FIELDS' => Lunixi::IDENTITY_AGENT_TRUST_FIELDS,
                    'IDENTITY_AGENT_TRUST_PUBLISHER_STATES' => Lunixi::IDENTITY_AGENT_TRUST_PUBLISHER_STATES,
                    'IDENTITY_AGENT_TRUST_SESSION_STATUSES' => Lunixi::IDENTITY_AGENT_TRUST_SESSION_STATUSES,
                    'IDENTITY_AGENT_HISTORY_FIELDS' => Lunixi::IDENTITY_AGENT_HISTORY_FIELDS,
                    'IDENTITY_AGENT_ISSUER_HISTORY_FIELDS' => Lunixi::IDENTITY_AGENT_ISSUER_HISTORY_FIELDS,
                    'IDENTITY_AGENT_MANDATE_LIMITS_FIELDS' => Lunixi::IDENTITY_AGENT_MANDATE_LIMITS_FIELDS,
                    'IDENTITY_AGENT_MANDATE_DELEGATION_FIELDS' => Lunixi::IDENTITY_AGENT_MANDATE_DELEGATION_FIELDS,
                    'IDENTITY_AGENT_DELEGATION_CREATE_FIELDS' => Lunixi::IDENTITY_AGENT_DELEGATION_CREATE_FIELDS,
                    'IDENTITY_AGENT_DELEGATION_REFUSAL_REASONS' => Lunixi::IDENTITY_AGENT_DELEGATION_REFUSAL_REASONS,
                    'IDENTITY_AGENT_MANDATE_CHAIN_LINK_FIELDS' => Lunixi::IDENTITY_AGENT_MANDATE_CHAIN_LINK_FIELDS,
                    'IDENTITY_AGENT_REVOKE_ALL_FIELDS' => Lunixi::IDENTITY_AGENT_REVOKE_ALL_FIELDS,
                    'IDENTITY_AGENT_MANDATE_SEARCH_FIELDS' => Lunixi::IDENTITY_AGENT_MANDATE_SEARCH_FIELDS,
                    'IDENTITY_AGENT_REVOKE_ALL_SELECTORS' => Lunixi::IDENTITY_AGENT_REVOKE_ALL_SELECTORS,
                    'IDENTITY_AGENT_REVOKE_ALL_RESULT_FIELDS' => Lunixi::IDENTITY_AGENT_REVOKE_ALL_RESULT_FIELDS,
                    'IDENTITY_AGENT_EMERGENCY_STOP_FIELDS' => Lunixi::IDENTITY_AGENT_EMERGENCY_STOP_FIELDS,
                    'IDENTITY_AGENT_ENDPOINT_DOMAIN_FIELDS' => Lunixi::IDENTITY_AGENT_ENDPOINT_DOMAIN_FIELDS,
                    'IDENTITY_AGENT_ENDPOINT_DOMAIN_REJECTIONS' => Lunixi::IDENTITY_AGENT_ENDPOINT_DOMAIN_REJECTIONS,
                    'IDENTITY_AGENT_PUBLISHER_DIRECTORY_STATUSES' => Lunixi::IDENTITY_AGENT_PUBLISHER_DIRECTORY_STATUSES,
                    'IDENTITY_AGENT_PUBLISHER_DIRECTORY_ENTRY_FIELDS' => Lunixi::IDENTITY_AGENT_PUBLISHER_DIRECTORY_ENTRY_FIELDS,
                    'IDENTITY_AGENT_RESERVATION_RELEASE_REASONS' => Lunixi::IDENTITY_AGENT_RESERVATION_RELEASE_REASONS },
    'fraud' => { 'FRAUD_EVENT_TYPES' => Lunixi::FRAUD_EVENT_TYPES, 'UK_CLAIM_DEADLINE_KINDS' => Lunixi::UK_CLAIM_DEADLINE_KINDS,
                 'UK_CLAIM_FIELDS' => Lunixi::UK_CLAIM_FIELDS, 'UK_CLAIM_PAYER_TYPES' => Lunixi::UK_CLAIM_PAYER_TYPES,
                 'UK_CLAIM_PAYMENT_FIELDS' => Lunixi::UK_CLAIM_PAYMENT_FIELDS, 'UK_CLAIM_REPORTED_BY' => Lunixi::UK_CLAIM_REPORTED_BY,
                 'UK_CLAIM_ROLES' => Lunixi::UK_CLAIM_ROLES, 'UK_CLAIM_SCAM_TYPES' => Lunixi::UK_CLAIM_SCAM_TYPES,
                 'UK_CLAIM_SCHEMES' => Lunixi::UK_CLAIM_SCHEMES },
    'marketplace' => { 'MARKETPLACE_CHARGE_REQUIRED_FIELDS' => Lunixi::MARKETPLACE_CHARGE_REQUIRED_FIELDS,
                       'MARKETPLACE_SELLER_FIELDS' => Lunixi::MARKETPLACE_SELLER_FIELDS }
  }.freeze
  # Catalog enum groups ({ "NAME": "value" }) and the Ruby module whose String constants must equal them.
  ENUM_GROUPS = {
    'fraud' => { 'FraudEvents' => Lunixi::FraudWebhookEvents },
    'payments' => { 'OrderFieldErrorCode' => Lunixi::OrderFieldErrorCode, 'OrderFieldReason' => Lunixi::OrderFieldReason },
    'payment-links' => { 'BuyerFieldRequirement' => Lunixi::BuyerFieldRequirement },
    'subscriptions' => { 'BillingRule' => Lunixi::SubscriptionBillingFrequency, 'ChangePlanRequest' => Lunixi::SubscriptionPlanChangeBehavior,
                         'CollectionMethod' => Lunixi::SubscriptionCollectionMethod, 'InvoiceStatus' => Lunixi::SubscriptionInvoiceStatus,
                         'SubscriptionBillingFrequency' => Lunixi::SubscriptionBillingFrequency,
                         'SubscriptionCardVerificationMode' => Lunixi::SubscriptionCardVerificationMode,
                         'SubscriptionCollectionMethod' => Lunixi::SubscriptionCollectionMethod,
                         'SubscriptionCustomerErrorCode' => Lunixi::SubscriptionCustomerErrorCode, 'SubscriptionEvents' => Lunixi::SubscriptionEvents,
                         'SubscriptionInvoiceStatus' => Lunixi::SubscriptionInvoiceStatus,
                         'SubscriptionPlanChangeBehavior' => Lunixi::SubscriptionPlanChangeBehavior,
                         'SubscriptionPortalSdkMode' => Lunixi::SubscriptionPortalSdkMode, 'SubscriptionStatus' => Lunixi::SubscriptionStatus },
    'kyc' => { 'AchievedAssurance' => Lunixi::KycAssuranceDomain, 'AssuranceLevel' => Lunixi::KycAssuranceLevel,
               'EvidencePurpose' => Lunixi::KycEvidencePurpose, 'KycAssuranceDomain' => Lunixi::KycAssuranceDomain,
               'KycAssuranceLevel' => Lunixi::KycAssuranceLevel, 'KycEvents' => Lunixi::KycEvents, 'KycEvidencePurpose' => Lunixi::KycEvidencePurpose,
               'KycSessionStatus' => Lunixi::KycSessionStatus, 'KycSessionType' => Lunixi::KycSessionType, 'SessionStatus' => Lunixi::KycSessionStatus,
               'SessionType' => Lunixi::KycSessionType },
    'identity' => { 'IdentityAgentErrorCode' => Lunixi::IdentityAgentErrorCode },
    'marketplace' => { 'DealerStatus' => Lunixi::MarketplaceDealerStatus, 'MarketplaceDealerStatus' => Lunixi::MarketplaceDealerStatus,
                       'MarketplaceDealerType' => Lunixi::MarketplaceDealerType,
                       'MarketplaceMultiSellerPolicy' => Lunixi::MarketplaceMultiSellerPolicy }
  }.freeze
  # Catalog single-value groups and the Ruby constant that must equal their one value.
  VALUE_GROUPS = {
    'subscriptions' => { 'PortalLink' => Lunixi::SUBSCRIPTION_PORTAL_HOSTED_BASE },
    'marketplace' => { 'DealerOnboardingLink' => Lunixi::MARKETPLACE_DEALER_ONBOARDING_HOSTED_BASE }
  }.freeze
  # Catalog pattern groups ({ "$pattern": "^…$" }) and the Ruby regexp (\A…\z) that must equal them.
  PATTERN_GROUPS = {
    'bank-connect' => { 'BANK_TRANSFER_IDEMPOTENCY_KEY_PATTERN' => Lunixi::BANK_TRANSFER_IDEMPOTENCY_KEY_PATTERN,
                        'BANK_TRANSFER_PAYMENT_PURPOSE_PATTERN' => Lunixi::BANK_TRANSFER_PAYMENT_PURPOSE_PATTERN,
                        'BANK_POS_CARD_BRAND_PATTERN' => Lunixi::BANK_POS_CARD_BRAND_PATTERN },
    'insurance' => { 'INSURANCE_IDEMPOTENCY_KEY_PATTERN' => Lunixi::INSURANCE_IDEMPOTENCY_KEY_PATTERN }
  }.freeze

  def setup
    @sdk = client(transport: RecordingTransport.new { response })
  end

  def test_required_catalog_operations_are_client_methods
    catalogs = PRODUCTS.map { |product| File.join(REPO, 'contracts', 'products', "#{product}.json") }.select { |path| File.file?(path) }
    skip 'contracts/products is not part of this checkout' if catalogs.empty?

    names = ruby_names
    required = catalogs.flat_map do |path|
      JSON.parse(File.read(path, encoding: 'UTF-8')).fetch('operations').select { |_, meta| meta['status'] == 'required' }.keys
    end
    refute_empty required
    missing = required.reject { |operation| implemented?(operation, names) }
    assert_empty missing, "Required catalog operations missing from the Ruby client: #{missing.join(', ')}"
  end

  def test_route_tables_match_the_catalog
    compared = 0
    ROUTE_TABLES.each do |product, tables|
      groups = catalog_groups(product) or next
      tables.each do |group, table|
        expected = groups.fetch(group).fetch('values')
        assert_equal expected.keys.sort, table.keys.sort, "#{group} route names"
        # rules hold regular expressions (the catalog keeps them as { "$pattern" } objects); the wallet
        # customer session rules are compared in wallet_customer_session_test.rb.
        expected.each { |name, route| assert_equal route.except('rules'), table.fetch(name).except('rules'), "#{group}.#{name}" }
        compared += 1
      end
    end
    skip 'contracts/products is not part of this checkout' if compared.zero?
  end

  def test_value_and_field_lists_match_the_catalog
    compared = 0
    LIST_GROUPS.each do |product, lists|
      groups = catalog_groups(product) or next
      lists.each do |group, list|
        assert_equal groups.fetch(group).fetch('values'), list, "#{product} #{group}"
        compared += 1
      end
    end
    skip 'contracts/products is not part of this checkout' if compared.zero?
  end

  def test_enum_groups_match_the_catalog
    compared = 0
    ENUM_GROUPS.each do |product, enums|
      groups = catalog_groups(product) or next
      enums.each do |group, mod|
        constants = mod.constants.to_h { |name| [name.to_s, mod.const_get(name)] }.select { |_, value| value.is_a?(String) }
        assert_equal groups.fetch(group).fetch('values'), constants, "#{product} #{group}"
        compared += 1
      end
    end
    VALUE_GROUPS.each do |product, values|
      groups = catalog_groups(product) or next
      values.each do |group, value|
        assert_equal [value], groups.fetch(group).fetch('values').values, "#{product} #{group}"
        compared += 1
      end
    end
    skip 'contracts/products is not part of this checkout' if compared.zero?
  end

  def test_patterns_match_the_catalog
    compared = 0
    PATTERN_GROUPS.each do |product, patterns|
      groups = catalog_groups(product) or next
      patterns.each do |group, regexp|
        expected = groups.fetch(group).fetch('values').fetch('$pattern').sub(/\A\^/) { '\A' }.sub(/\$\z/) { '\z' }
        assert_equal expected, regexp.source, "#{product} #{group}"
        compared += 1
      end
    end
    skip 'contracts/products is not part of this checkout' if compared.zero?
  end

  private

  def catalog_groups(product)
    path = File.join(REPO, 'contracts', 'products', "#{product}.json")
    File.file?(path) ? JSON.parse(File.read(path, encoding: 'UTF-8')).fetch('groups') : nil
  end

  def ruby_names
    path = File.join(REPO, 'contracts', 'sdk-names.json')
    File.file?(path) ? JSON.parse(File.read(path, encoding: 'UTF-8')).fetch('ruby', {}) : {}
  end

  # accessor.sub.method resolves through the client's accessors; a renamed operation may be defined on
  # the sub-client or on one of its parents (e.g. fraud.record_event for fraud.events.record).
  def implemented?(operation, names)
    return true if names.key?(operation) && names[operation].nil?

    *accessors, leaf = operation.split('.')
    chain = [@sdk]
    accessors.each do |accessor|
      name = snake(accessor)
      return false unless sdk_method?(chain.last, name)

      chain << chain.last.public_send(name)
    end
    return sdk_method?(chain.last, snake(leaf)) unless names.key?(operation)

    chain.drop(1).reverse.any? { |target| sdk_method?(target, names.fetch(operation)) }
  end

  # Defined by the SDK, not inherited from Object or Kernel (Object#send must not count as send).
  def sdk_method?(target, name)
    target.respond_to?(name) && target.method(name).owner.name.to_s.start_with?('Lunixi::')
  end

  # The catalog rule: "_" between a lowercase and an uppercase letter, and before an uppercase +
  # lowercase pair that follows an uppercase letter or a digit (quoteW2W -> quote_w2w, completeW2Iban ->
  # complete_w2_iban).
  def snake(name)
    name.gsub(/([a-z])([A-Z])/, '\1_\2').gsub(/([A-Z0-9])([A-Z][a-z])/, '\1_\2').downcase
  end
end
