# frozen_string_literal: true

module Lunixi # rubocop:disable Metrics/ModuleLength -- one constant group per catalog value set
  # Sanctions screening values and routes (/api/v1/sanction, product SANCTION_SERVICE).

  # Risk domains a screening can be narrowed to (riskDomains). Omitted: every domain.
  module SanctionRiskDomain
    SANCTIONS = 'sanctions'
    PEP = 'pep'
    RCA = 'rca'
    WANTED = 'wanted'
    REGULATORY = 'regulatory'
    DEBARMENT = 'debarment'
    OWNERSHIP = 'ownership'
    VESSEL = 'vessel'
    SECURITIES = 'securities'
    ALL = [SANCTIONS, PEP, RCA, WANTED, REGULATORY, DEBARMENT, OWNERSHIP, VESSEL, SECURITIES].freeze
  end

  # Name-screening presets. Sent with riskDomains, their intersection is screened.
  module SanctionScreenMode
    SANCTIONS_ONLY = 'sanctions_only'
    SANCTIONS_PEP = 'sanctions_pep'
    FULL_RISK = 'full_risk'
    ALL = [SANCTIONS_ONLY, SANCTIONS_PEP, FULL_RISK].freeze
  end

  # Wallet-screening depth; the wider modes add exposure and crypto-intelligence hits.
  module SanctionWalletScreenMode
    WALLET_SANCTIONS = 'wallet_sanctions'
    WALLET_RISK = 'wallet_risk'
    WALLET_FULL_AML = 'wallet_full_aml'
    ALL = [WALLET_SANCTIONS, WALLET_RISK, WALLET_FULL_AML].freeze
  end

  module SanctionSubjectType
    PERSON = 'person'
    ORGANIZATION = 'organization'
    ALL = [PERSON, ORGANIZATION].freeze
  end

  # How much of the requested scope a screening covered. COMPLETE: every requested risk domain was
  # screened. PARTIAL: some requested domain has no list (uncoveredRiskDomains, uncoveredSources); no
  # match is clear only for what was screened. DEGRADED: the candidate search was limited; screen again.
  module SanctionCoverageStatus
    COMPLETE = 'COMPLETE'
    PARTIAL = 'PARTIAL'
    DEGRADED = 'DEGRADED'
    ALL = [COMPLETE, PARTIAL, DEGRADED].freeze
  end

  module SanctionHitType
    EXACT = 'exact'
    PROBABLE = 'probable'
    POSSIBLE = 'possible'
    ALL = [EXACT, PROBABLE, POSSIBLE].freeze
  end

  # Why a screening's coverage is not COMPLETE (coverageReasons). JURISDICTION_LISTS_UNAVAILABLE is
  # informational: the country risk lists could not be read, so the country was not assessed; the name
  # result and coverageStatus are unchanged.
  module SanctionCoverageReason
    NO_APPLICABLE_DOMAIN = 'NO_APPLICABLE_DOMAIN'
    DOMAIN_NOT_PUBLISHED = 'DOMAIN_NOT_PUBLISHED'
    DATASET_NOT_PUBLISHED = 'DATASET_NOT_PUBLISHED'
    JURISDICTION_LISTS_UNAVAILABLE = 'JURISDICTION_LISTS_UNAVAILABLE'
    ALL = [NO_APPLICABLE_DOMAIN, DOMAIN_NOT_PUBLISHED, DATASET_NOT_PUBLISHED, JURISDICTION_LISTS_UNAVAILABLE].freeze
  end

  # Country risk lists of name screening (jurisdictionRisk). The subject's countries (country,
  # nationality, residenceCountry, registrationCountry) are compared with each list one by one.
  # FATF_CALL_FOR_ACTION (effect REVIEW) turns an allow into a review; FATF_INCREASED_MONITORING and
  # EU_HIGH_RISK_THIRD_COUNTRIES (EU Delegated Regulation 2016/1675) are information only (INFO). A
  # country never blocks on its own.
  module SanctionJurisdictionListCode
    FATF_CALL_FOR_ACTION = 'FATF_CALL_FOR_ACTION'
    FATF_INCREASED_MONITORING = 'FATF_INCREASED_MONITORING'
    EU_HIGH_RISK_THIRD_COUNTRIES = 'EU_HIGH_RISK_THIRD_COUNTRIES'
    ALL = [FATF_CALL_FOR_ACTION, FATF_INCREASED_MONITORING, EU_HIGH_RISK_THIRD_COUNTRIES].freeze
  end

  # Effect of a country risk match; jurisdictionRisk.effect is the strongest, NONE without a match.
  module SanctionJurisdictionRiskEffect
    REVIEW = 'REVIEW'
    INFO = 'INFO'
    NONE = 'NONE'
    ALL = [REVIEW, INFO, NONE].freeze
  end

  # ASSESSED: a country was compared; NO_COUNTRY: none was given; UNAVAILABLE: the lists were not read.
  module SanctionJurisdictionRiskStatus
    ASSESSED = 'ASSESSED'
    NO_COUNTRY = 'NO_COUNTRY'
    UNAVAILABLE = 'UNAVAILABLE'
    ALL = [ASSESSED, NO_COUNTRY, UNAVAILABLE].freeze
  end

  # Why a website hit matched: the listed host itself (EXACT_HOST, score 100) or a subdomain of it
  # (PARENT_DOMAIN, score 80).
  module SanctionWebsiteMatchType
    EXACT_HOST = 'EXACT_HOST'
    PARENT_DOMAIN = 'PARENT_DOMAIN'
    ALL = [EXACT_HOST, PARENT_DOMAIN].freeze
  end

  # Bulk screening job states: DRAFT … COMPLETED, or FAILED (failureCode), CANCELLED, ERASED.
  module SanctionBatchStatus
    DRAFT = 'DRAFT'
    UPLOADED = 'UPLOADED'
    VALIDATING = 'VALIDATING'
    VALIDATED = 'VALIDATED'
    QUEUED = 'QUEUED'
    RUNNING = 'RUNNING'
    REPORTING = 'REPORTING'
    COMPLETED = 'COMPLETED'
    FAILED = 'FAILED'
    CANCELLED = 'CANCELLED'
    ERASED = 'ERASED'
    ALL = [
      DRAFT,
      UPLOADED,
      VALIDATING,
      VALIDATED,
      QUEUED,
      RUNNING,
      REPORTING,
      COMPLETED,
      FAILED,
      CANCELLED,
      ERASED
    ].freeze
  end

  # Decision of a bulk screening row or hit.
  module SanctionBatchDecision
    BLOCK = 'block'
    REVIEW = 'review'
    ALLOW = 'allow'
    ALL = [BLOCK, REVIEW, ALLOW].freeze
  end

  # Row status in the bulk screening results.
  module SanctionBatchRowStatus
    SCREENED = 'SCREENED'
    INVALID = 'INVALID'
    ERROR = 'ERROR'
    ALL = [SCREENED, INVALID, ERROR].freeze
  end

  # Result tier: a hit on a headline group, or on any other list in scope.
  module SanctionBatchTier
    HEADLINE = 'HEADLINE'
    OTHER = 'OTHER'
    ALL = [HEADLINE, OTHER].freeze
  end

  # Report formats; PDF takes the language from lang, then Accept-Language, then Turkish.
  module SanctionBatchReportFormat
    PDF = 'pdf'
    PDF_TR = 'pdf_tr'
    PDF_EN = 'pdf_en'
    XLSX = 'xlsx'
    CSV = 'csv'
    ALL = [PDF, PDF_TR, PDF_EN, XLSX, CSV].freeze
  end

  # Fields a file column can be mapped to; also identifier:<type> (at most four).
  module SanctionBatchMappingField
    NAME = 'name'
    SUBJECT_TYPE = 'subjectType'
    DATE_OF_BIRTH = 'dateOfBirth'
    COUNTRY = 'country'
    TCKN = 'tckn'
    VKN = 'vkn'
    PASSPORT = 'passport'
    CUSTOMER_REFERENCE = 'customerReference'
    # Country risk only (ISO code or country name, resolved to the ISO code).
    NATIONALITY = 'nationality'
    RESIDENCE_COUNTRY = 'residenceCountry'
    REGISTRATION_COUNTRY = 'registrationCountry'
    ALL = [
      NAME, SUBJECT_TYPE, DATE_OF_BIRTH, COUNTRY, TCKN, VKN, PASSPORT, CUSTOMER_REFERENCE,
      NATIONALITY, RESIDENCE_COUNTRY, REGISTRATION_COUNTRY
    ].freeze
  end

  # Why a decision was reached for a bulk screening row or hit.
  module SanctionBatchReasonCode
    BLOCK_IDENTIFIER_MATCH = 'BLOCK_IDENTIFIER_MATCH'
    BLOCK_EXACT_NAME_DOB = 'BLOCK_EXACT_NAME_DOB'
    REVIEW_EXACT_NAME_UNCONFIRMED = 'REVIEW_EXACT_NAME_UNCONFIRMED'
    REVIEW_SIMILARITY = 'REVIEW_SIMILARITY'
    # The subject's country is on the FATF call-for-action list.
    REVIEW_HIGH_RISK_JURISDICTION = 'REVIEW_HIGH_RISK_JURISDICTION'
    ALLOW_BELOW_THRESHOLD = 'ALLOW_BELOW_THRESHOLD'
    ALL = [
      BLOCK_IDENTIFIER_MATCH,
      BLOCK_EXACT_NAME_DOB,
      REVIEW_EXACT_NAME_UNCONFIRMED,
      REVIEW_SIMILARITY,
      REVIEW_HIGH_RISK_JURISDICTION,
      ALLOW_BELOW_THRESHOLD
    ].freeze
  end

  # Why a bulk screening job ended FAILED (failureCode).
  module SanctionBatchFailureCode
    INPUT_UNREADABLE = 'INPUT_UNREADABLE'
    INPUT_LIMIT_EXCEEDED = 'INPUT_LIMIT_EXCEEDED'
    NO_VALID_ROWS = 'NO_VALID_ROWS'
    LIST_STALE = 'LIST_STALE'
    PIN_LOST = 'PIN_LOST'
    COVERAGE_PARTIAL = 'COVERAGE_PARTIAL'
    COVERAGE_DEGRADED_RATE = 'COVERAGE_DEGRADED_RATE'
    ERROR_RATE_EXCEEDED = 'ERROR_RATE_EXCEEDED'
    INVARIANT_BROKEN = 'INVARIANT_BROKEN'
    REPORT_LEAK_BLOCKED = 'REPORT_LEAK_BLOCKED'
    INTERNAL = 'INTERNAL'
    ALL = [
      INPUT_UNREADABLE,
      INPUT_LIMIT_EXCEEDED,
      NO_VALID_ROWS,
      LIST_STALE,
      PIN_LOST,
      COVERAGE_PARTIAL,
      COVERAGE_DEGRADED_RATE,
      ERROR_RATE_EXCEEDED,
      INVARIANT_BROKEN,
      REPORT_LEAK_BLOCKED,
      INTERNAL
    ].freeze
  end

  # Why a bulk screening row was not screened (invalidReason).
  module SanctionBatchInvalidReason
    NAME_EMPTY = 'NAME_EMPTY'
    NAME_TOO_LONG = 'NAME_TOO_LONG'
    SUBJECT_TYPE_INVALID = 'SUBJECT_TYPE_INVALID'
    DOB_INVALID = 'DOB_INVALID'
    COUNTRY_INVALID = 'COUNTRY_INVALID'
    TCKN_INVALID = 'TCKN_INVALID'
    VKN_INVALID = 'VKN_INVALID'
    IDENTIFIER_TOO_SHORT = 'IDENTIFIER_TOO_SHORT'
    IDENTIFIER_TYPE_INVALID = 'IDENTIFIER_TYPE_INVALID'
    TOO_MANY_IDENTIFIERS = 'TOO_MANY_IDENTIFIERS'
    CUSTOMER_REFERENCE_TOO_LONG = 'CUSTOMER_REFERENCE_TOO_LONG'
    ROW_UNREADABLE = 'ROW_UNREADABLE'
    ALL = [
      NAME_EMPTY,
      NAME_TOO_LONG,
      SUBJECT_TYPE_INVALID,
      DOB_INVALID,
      COUNTRY_INVALID,
      TCKN_INVALID,
      VKN_INVALID,
      IDENTIFIER_TOO_SHORT,
      IDENTIFIER_TYPE_INVALID,
      TOO_MANY_IDENTIFIERS,
      CUSTOMER_REFERENCE_TOO_LONG,
      ROW_UNREADABLE
    ].freeze
  end

  # How a bulk screening estimate was priced.
  module SanctionBatchPricingSource
    PLAN_UNIT_FEE = 'PLAN_UNIT_FEE'
    UNPRICED = 'UNPRICED'
    UNLIMITED = 'UNLIMITED'
    NO_ACCESS = 'NO_ACCESS'
    ALL = [PLAN_UNIT_FEE, UNPRICED, UNLIMITED, NO_ACCESS].freeze
  end

  # Sanction webhook event types. The bulk screening events carry batchId; their event id is <type>:<batchId>.
  module SanctionEvents
    MATCH_DETECTED = 'screening.match.detected'
    FALSE_POSITIVE_CLEARED = 'screening.false_positive.cleared'
    MONITORING_ALERT_CREATED = 'ongoing_monitoring.alert.created'
    MONITORING_CLEAR = 'ongoing_monitoring.clear'
    BATCH_SCREENING_COMPLETED = 'sanction.batch_screening.completed'
    BATCH_SCREENING_FAILED = 'sanction.batch_screening.failed'
    BATCH_SCREENING_ERASED = 'sanction.batch_screening.erased'
    # A monitored subject's country was added to the FATF call-for-action list (monitoredEntityId,
    # externalCustomerId, subjectName, fields, country, listCode, listName, listDate, listVersionId,
    # screeningRequestId, detectedAt, caseId, severity).
    MONITORING_JURISDICTION_RISK_FOUND = 'sanction.monitoring.jurisdiction_risk_found'
    ALL = [
      MATCH_DETECTED, FALSE_POSITIVE_CLEARED, MONITORING_ALERT_CREATED, MONITORING_CLEAR,
      BATCH_SCREENING_COMPLETED, BATCH_SCREENING_FAILED, BATCH_SCREENING_ERASED,
      MONITORING_JURISDICTION_RISK_FOUND
    ].freeze
  end

  sanction_page = %w[limit cursor].freeze

  # Every sanction route an API key can reach: method, path, whether it is a screening (the answer must
  # be status: "success" to be read), the body fields the gateway forwards (required / optional / anyOf:
  # at least one of them present) and the query parameters. The same table as the Node SDK's
  # SANCTION_ROUTES; the parity test compares it with the shared catalog. The gateway passes the body to
  # the sanction service, which silently drops an unknown field, so the SDK refuses one before sending.
  SANCTION_ROUTES = {
    'screenName' => RouteRequest.route('POST', '/api/v1/sanction/screening/name',
                                       screening: true, required: %w[name],
                                       optional: %w[subjectType country dateOfBirth identifiers riskDomains mode threshold customerReference
                                                    nationality residenceCountry registrationCountry]),
    'screenWallet' => RouteRequest.route('POST', '/api/v1/sanction/screening/wallet',
                                         screening: true, required: %w[walletAddress], optional: %w[chain mode customerReference]),
    'screenWebsite' => RouteRequest.route('POST', '/api/v1/sanction/screening/website',
                                          screening: true, required: %w[website], optional: %w[customerReference]),
    'screenAccount' => RouteRequest.route('POST', '/api/v1/sanction/screening/account',
                                          screening: true, required: %w[accountValue accountScheme],
                                          optional: %w[providerCode productChannel customerReference]),
    # Neither parties nor accounts: the sanction service holds the transaction as not screenable.
    'screenTransaction' => RouteRequest.route('POST', '/api/v1/sanction/screening/transaction',
                                              screening: true, required: [],
                                              optional: %w[transactionType direction amount currency channel occurredAt parties accounts metadataJson],
                                              any_of: %w[parties accounts]),
    'screenPublicProcurementBan' => RouteRequest.route('POST', '/api/v1/sanction/intelligence/public-procurement-ban',
                                                       screening: true, required: [],
                                                       optional: %w[entityName tckn vkn entityType onlyActive limit customerReference productChannel],
                                                       any_of: %w[entityName tckn vkn]),
    'screenAdverseMedia' => RouteRequest.route('POST', '/api/v1/sanction/intelligence/adverse-media',
                                               screening: true, required: [],
                                               optional: %w[entityName entityType tckn vkn countryCode limit onlyActive customerReference productChannel]),
    'evaluateBehavioralAlert' => RouteRequest.route('POST', '/api/v1/sanction/intelligence/behavioral-alert',
                                                    screening: true, required: [],
                                                    optional: %w[subjectReference customerReference productChannel velocityScore unusualPattern
                                                                 countryRiskLevel metadataJson]),
    'listScreeningHistory' => RouteRequest.route('GET', '/api/v1/sanction/screening/history', screening: false, query: sanction_page),

    'registerMonitoring' => RouteRequest.route('POST', '/api/v1/sanction/monitoring/register',
                                               screening: false, required: %w[externalCustomerId],
                                               optional: %w[subjectType profileJson frequency riskDomainScope]),
    'listMonitoringAlerts' => RouteRequest.route('GET', '/api/v1/sanction/monitoring/alerts',
                                                 screening: false, query: %w[status] + sanction_page + %w[includeTotal]),
    'listMonitoredEntities' => RouteRequest.route('GET', '/api/v1/sanction/monitoring/entities',
                                                  screening: false, query: %w[activeOnly] + sanction_page + %w[includeTotal]),
    'listMonitoringMatches' => RouteRequest.route('GET', '/api/v1/sanction/monitoring/matches', screening: false, query: %w[status] + sanction_page),
    'getDatasetFreshness' => RouteRequest.route('GET', '/api/v1/sanction/monitoring/dataset-freshness', screening: false),

    'searchEntities' => RouteRequest.route('GET', '/api/v1/sanction/intelligence/entity-search', screening: false, query: %w[q limit]),
    'getEntityProfile' => RouteRequest.route('GET', '/api/v1/sanction/intelligence/entity-profiles/:entityId', screening: false, query: %w[screeningRequestId]),
    'getEntityGraph' => RouteRequest.route('GET', '/api/v1/sanction/intelligence/entity-graph/:entityId', screening: false, query: %w[depth]),
    'getIndirectExposure' => RouteRequest.route('GET', '/api/v1/sanction/intelligence/indirect-exposure/:entityId',
                                                screening: false, query: %w[maxDepth entityIds]),
    'getOwnershipAggregation' => RouteRequest.route('GET', '/api/v1/sanction/intelligence/ownership-aggregation/:entityId',
                                                    screening: false, query: %w[depth entityIds]),

    'listBlacklistEntries' => RouteRequest.route('GET', '/api/v1/sanction/blacklist', screening: false, query: sanction_page),
    # Bulk screening: writes need sanction:batch_screen and X-Actor-Id (actorId), reads sanction:batch_view.
    'listCatalog' => RouteRequest.route('GET', '/api/v1/sanction/lists',
                                        screening: false, query: %w[riskDomain]),
    'createBatch' => RouteRequest.route('POST', '/api/v1/sanction/batches',
                                        screening: false, actor_id: true, idempotency_key: true, required: %w[name],
                                        optional: %w[retentionDays defaultSubjectType listScope headlineGroups]),
    'createBatchUploadSession' => RouteRequest.route('POST', '/api/v1/sanction/batches/:batchId/upload-session',
                                                     screening: false, actor_id: true, required: %w[fileName contentType bytes sha256], optional: []),
    'completeBatchUpload' => RouteRequest.route('POST', '/api/v1/sanction/batches/:batchId/upload-complete',
                                                screening: false, actor_id: true, required: %w[uploadId parts], optional: []),
    'appendBatchRows' => RouteRequest.route('POST', '/api/v1/sanction/batches/:batchId/rows',
                                            screening: false, actor_id: true, required: %w[chunkNo rows], optional: []),
    'setBatchColumnMapping' => RouteRequest.route('POST', '/api/v1/sanction/batches/:batchId/column-mapping',
                                                  screening: false, actor_id: true, required: %w[mapping], optional: %w[defaultSubjectType]),
    'getBatchValidation' => RouteRequest.route('GET', '/api/v1/sanction/batches/:batchId/validation',
                                               screening: false),
    'getBatchEstimate' => RouteRequest.route('GET', '/api/v1/sanction/batches/:batchId/estimate',
                                             screening: false),
    'submitBatch' => RouteRequest.route('POST', '/api/v1/sanction/batches/:batchId/submit',
                                        screening: false, actor_id: true, required: %w[confirmEstimate estimateAmountMinor], optional: []),
    'cancelBatch' => RouteRequest.route('POST', '/api/v1/sanction/batches/:batchId/cancel',
                                        screening: false, actor_id: true, required: [], optional: %w[reason]),
    'listBatches' => RouteRequest.route('GET', '/api/v1/sanction/batches',
                                        screening: false, query: %w[limit cursor status]),
    'getBatch' => RouteRequest.route('GET', '/api/v1/sanction/batches/:batchId',
                                     screening: false),
    'listBatchResults' => RouteRequest.route('GET', '/api/v1/sanction/batches/:batchId/results',
                                             screening: false, query: %w[limit cursor decision tier group listId basis customerReference status]),
    'getBatchResultRow' => RouteRequest.route('GET', '/api/v1/sanction/batches/:batchId/results/:rowNo',
                                              screening: false),
    'getBatchReportUrl' => RouteRequest.route('GET', '/api/v1/sanction/batches/:batchId/reports/:format',
                                              screening: false, query: %w[lang]),
    'eraseBatch' => RouteRequest.route('DELETE', '/api/v1/sanction/batches/:batchId',
                                       screening: false, actor_id: true, required: [], optional: %w[reason]),
    'getBatchErasureCertificate' => RouteRequest.route('GET', '/api/v1/sanction/batches/:batchId/erasure-certificate',
                                                       screening: false)
  }.freeze

  # Fields of the nested lists, checked element by element ("route.field").
  SANCTION_NESTED_FIELDS = {
    'screenName.identifiers' => { 'required' => %w[type value].freeze, 'optional' => [].freeze }.freeze,
    'screenTransaction.parties' => {
      'required' => %w[name].freeze, 'optional' => %w[role subjectType countryCode customerId dateOfBirth nationalId].freeze
    }.freeze,
    'screenTransaction.accounts' => { 'required' => %w[accountType value].freeze, 'optional' => %w[role providerCode chain].freeze }.freeze,
    'createBatch.headlineGroups' => { 'required' => %w[id listIds].freeze, 'optional' => %w[labelTr labelEn].freeze }.freeze,
    'completeBatchUpload.parts' => { 'required' => %w[partNo etag].freeze, 'optional' => [].freeze }.freeze,
    'appendBatchRows.rows' => {
      'required' => %w[name].freeze,
      'optional' => %w[subjectType dateOfBirth country identifiers customerReference
                       nationality residenceCountry registrationCountry].freeze
    }.freeze
  }.freeze

  # Value sets checked before sending ("route.field"); the sanction service refuses anything else with 400.
  SANCTION_VALUE_SETS = {
    'screenName.riskDomains' => SanctionRiskDomain::ALL,
    'screenName.mode' => SanctionScreenMode::ALL,
    'screenName.subjectType' => SanctionSubjectType::ALL,
    'screenWallet.mode' => SanctionWalletScreenMode::ALL,
    'registerMonitoring.subjectType' => SanctionSubjectType::ALL,
    'registerMonitoring.riskDomainScope' => SanctionRiskDomain::ALL,
    'createBatch.defaultSubjectType' => SanctionSubjectType::ALL,
    # A row's subject type; the gateway checks it (listed for the catalog).
    'appendBatchRows.rows.subjectType' => SanctionSubjectType::ALL,
    'setBatchColumnMapping.defaultSubjectType' => SanctionSubjectType::ALL
  }.freeze
end
