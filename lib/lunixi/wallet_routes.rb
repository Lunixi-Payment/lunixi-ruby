# frozen_string_literal: true

module Lunixi # rubocop:disable Metrics/ModuleLength -- one row per catalog route
  wallet_page = %w[limit cursor].freeze
  money_move = %w[endUserId sourceWalletAccountId amount currency].freeze
  iban_move = %w[endUserId sourceWalletAccountId beneficiaryName iban amount currency].freeze
  initiate_extra = %w[scheduleVersionId feeQuoteToken otpDestination otpChannel locale].freeze
  complete_required = %w[endUserId operationId integrityHash nonce].freeze
  complete_optional = %w[otpCode trustedActionToken].freeze
  # Every path below is relative to /api/v1/wallet.
  route = ->(method, path, **fields) { RouteRequest.route(method, "/api/v1/wallet#{path}", **fields) }

  # Every wallet route the SDK calls: method, path template, whether the gateway requires an
  # Idempotency-Key, the body fields it accepts (required / optional; forbidNonWhitelisted, so any other
  # field is a 400) and the query parameters. The same table as the Node SDK's WALLET_ROUTES; the parity
  # test compares it with the shared catalog field by field.
  WALLET_ROUTES = {
    'ping' => route.call('GET', '/ping', idempotency_key: false),

    'listMyPrograms' => route.call('GET', '/programs/me', idempotency_key: false),
    'setCollectionAnchor' => route.call('PUT', '/programs/:programId/collection-anchor',
                                        idempotency_key: false, optional: %w[collectionEndUserId reason expectedVersion]),

    # customerContact: { email } pins the code address of the customer session (requires externalCustomerId
    # and accountType PERSONAL). referralCode: the code the customer signed up with; deviceRef: your device
    # reference for referral abuse checks.
    # phone: required for PERSONAL; a BUSINESS end user without it needs externalCustomerId.
    'createEndUser' => route.call('POST', '/end-users',
                                  idempotency_key: true, required: %w[programId accountType],
                                  optional: %w[phone externalCustomerId kycRef kycLevelCache displayName corporateAccountId defaultCurrency
                                               customerContact referralCode deviceRef]),
    'listEndUsers' => route.call('GET', '/end-users',
                                 idempotency_key: false, query: %w[programId accountType status corporateAccountId merchantCategoryState] + wallet_page),
    'getEndUserByExternalId' => route.call('GET', '/end-users/by-external/:externalCustomerId', idempotency_key: false, query: %w[programId]),
    'getEndUser' => route.call('GET', '/end-users/:endUserId', idempotency_key: false),
    'freezeEndUser' => route.call('POST', '/end-users/:endUserId/freeze', idempotency_key: true, optional: %w[reason]),
    'closeEndUser' => route.call('POST', '/end-users/:endUserId/close', idempotency_key: true, optional: %w[reason]),
    'reopenEndUser' => route.call('POST', '/end-users/:endUserId/reopen', idempotency_key: true, optional: %w[reason externalCustomerId]),
    'getBalances' => route.call('GET', '/end-users/:endUserId/balances', idempotency_key: false),
    'getKycLevel' => route.call('GET', '/end-users/:endUserId/kyc-level', idempotency_key: false),
    'updateKycLevel' => route.call('PUT', '/end-users/:endUserId/kyc-level',
                                   idempotency_key: true, required: %w[kycLevel sourceRef],
                                   optional: %w[externalCustomerId programId reason effectiveAt expectedCurrentLevel]),
    'getLimits' => route.call('GET', '/end-users/:endUserId/limits', idempotency_key: false, query: %w[operationType currency]),
    'createWallet' => route.call('POST', '/end-users/:endUserId/wallets', idempotency_key: true, optional: %w[name currencies]),
    # Saved funding cards of an end user: a hosted card-save page (setup, 30 minutes), its state, the saved cards and
    # removal. buyer and billingAddress as on the card top-up; the result also arrives as wallet.funding_card.added /
    # wallet.funding_card.failed.
    'startFundingCardSetup' => route.call('POST', '/end-users/:endUserId/funding-cards/setup',
                                          idempotency_key: true, required: %w[buyer billingAddress], optional: %w[returnUrl shippingAddress]),
    'getFundingCardSetup' => route.call('GET', '/end-users/:endUserId/funding-cards/setups/:setupId', idempotency_key: false),
    'listFundingCards' => route.call('GET', '/end-users/:endUserId/funding-cards', idempotency_key: false),
    'deleteFundingCard' => route.call('DELETE', '/end-users/:endUserId/funding-cards/:cardId', idempotency_key: false),

    'createWalletAccount' => route.call('POST', '/wallets/:walletId/accounts', idempotency_key: true, required: %w[currency]),
    'lookupWallet' => route.call('POST', '/wallets/lookup', idempotency_key: false, optional: %w[programId phone walletNo]),

    'listDepositInstructions' => route.call('GET', '/end-users/:endUserId/deposit-instructions', idempotency_key: false),
    'createDepositInstruction' => route.call('POST', '/end-users/:endUserId/deposit-instructions',
                                             idempotency_key: false, required: %w[walletAccountId], optional: %w[currency]),
    'simulateInboundCredit' => route.call('POST', '/bank-integrations/inbound-credits',
                                          idempotency_key: false, required: %w[programId railId amount currency rawReference],
                                          optional: %w[senderName senderIban creditedIban receiptNumber]),

    'createCorporateAccount' => route.call('POST', '/corporate-accounts',
                                           idempotency_key: true, required: %w[programId code name ownerEndUserId], optional: %w[fundingCurrency]),
    'listCorporateAccounts' => route.call('GET', '/corporate-accounts', idempotency_key: false, query: %w[programId status] + wallet_page),
    'importCorporateEmployees' => route.call('POST', '/corporate-accounts/:corporateAccountId/employees/import', idempotency_key: true, required: %w[rows]),
    'offboardCorporateEmployees' => route.call('POST', '/corporate-accounts/:corporateAccountId/employees/offboard',
                                               idempotency_key: true, required: %w[rows], optional: %w[reason]),

    # endUserId: fee rules for this customer + a signed feeQuoteToken in the answer. rail, recipientType,
    # merchantEndUserId: context of the fee rules. merchantCode (4 digits), spendRegion, cardEntryMode: card
    # spending (operationType CARD_AUTH) only; the gateway refuses them otherwise.
    'quoteFees' => route.call('POST', '/fees/quote', idempotency_key: false, required: %w[programId operationType currency amount],
                                                     optional: %w[at endUserId rail recipientType merchantEndUserId
                                                                  merchantCode spendRegion cardEntryMode]),

    'quoteW2W' => route.call('POST', '/transfers/w2w/quote',
                             idempotency_key: false, required: money_move, optional: %w[destinationWalletNo destinationPhone paymentPurpose]),
    'initiateW2W' => route.call('POST', '/transfers/w2w',
                                idempotency_key: true, required: money_move,
                                optional: %w[destinationWalletNo destinationPhone paymentPurpose] + initiate_extra),
    'completeW2W' => route.call('POST', '/transfers/w2w/:operationId/complete',
                                idempotency_key: true, required: complete_required, optional: complete_optional),
    # Sends the code again: merchant-API transfers waiting for the code only; no key.
    'resendW2WOtp' => route.call('POST', '/transfers/w2w/:operationId/otp/resend',
                                 idempotency_key: false, required: %w[endUserId], optional: %w[otpDestination locale]),
    # Cancels a merchant-API transfer that is not completed (FAILED, WALLET_TRANSFER_CANCELLED); no key.
    'cancelW2W' => route.call('POST', '/transfers/w2w/:operationId/cancel', idempotency_key: false, required: %w[endUserId]),

    'quoteW2Iban' => route.call('POST', '/transfers/w2iban/quote', idempotency_key: false, required: iban_move, optional: %w[bankCode paymentPurpose]),
    'initiateW2Iban' => route.call('POST', '/transfers/w2iban',
                                   idempotency_key: true, required: iban_move, optional: %w[bankCode paymentPurpose] + initiate_extra),
    'completeW2Iban' => route.call('POST', '/transfers/w2iban/:operationId/complete',
                                   idempotency_key: true, required: complete_required, optional: complete_optional),

    'quoteBankWithdrawal' => route.call('POST', '/withdrawals/bank/quote', idempotency_key: false, required: iban_move, optional: %w[bankCode paymentPurpose]),
    'initiateBankWithdrawal' => route.call('POST', '/withdrawals/bank',
                                           idempotency_key: true, required: iban_move, optional: %w[bankCode paymentPurpose] + initiate_extra),
    'completeBankWithdrawal' => route.call('POST', '/withdrawals/bank/:operationId/complete',
                                           idempotency_key: true, required: complete_required, optional: complete_optional),
    'getWithdrawal' => route.call('GET', '/withdrawals/:operationId', idempotency_key: false),

    'listOperations' => route.call('GET', '/operations',
                                   idempotency_key: false,
                                   query: %w[endUserId walletAccountId status operationType destinationWalletAccountId
                                             participantWalletAccountId createdFrom createdTo orderRefPrefix
                                             idempotencyKey] + wallet_page),
    'getOperation' => route.call('GET', '/operations/:operationId', idempotency_key: false),
    'getOperationReceipt' => route.call('GET', '/operations/:operationId/receipt', idempotency_key: false),

    # The payment provider requires the buyer (buyer.ip: the user's browser IP) and the billing address;
    # a missing field is 400 payment.order.field_required with the paths in details.fields.
    'startCardTopup' => route.call('POST', '/topups/card',
                                   idempotency_key: true, required: %w[creditWalletAccountId amount currency buyer billingAddress],
                                   # paymentMethods: CARD, BANK_TRANSFER, OPEN_BANKING, SHOPPING_LOAN; only narrows the program's form.
                                   # fundingCardId: a saved funding card of the credited account's owner; endUserId: that owner.
                                   # force3D: only true (forces 3-D Secure); false is a 400.
                                   optional: %w[fundingMerchantId savedCardUserKey savedCardToken savedConsumerToken savedPublicCardStorageToken
                                                returnUrl shippingAddress paymentMethods fundingCardId endUserId force3D]),
    'getTopup' => route.call('GET', '/topups/:operationId', idempotency_key: false),
    # The gateway DTO marks approverPrincipal optional, but the wallet service refuses the refund without
    # it (400 WALLET_VALIDATION): it is required in practice.
    'refundTopup' => route.call('POST', '/topups/:operationId/refund', idempotency_key: false, required: %w[reason requesterPrincipal approverPrincipal]),
    'agentTopup' => route.call('POST', '/agent-topups', idempotency_key: true, required: %w[agentId creditWalletAccountId amount currency]),

    'requestPayment' => route.call('POST', '/payments/buy',
                                   idempotency_key: true, required: %w[amount currency paymentPurpose basketItems],
                                   optional: %w[buyerWalletNo buyerPhone orderRef cashierRef otpDestination otpChannel locale orderDescription
                                                couponCode pointsToUse priceQuoteId]),
    # Platform payment (wallet:payment:platform): no cashierRef, no businessAccountId.
    'requestPlatformPayment' => route.call('POST', '/payments/platform/buy',
                                           idempotency_key: true,
                                           required: %w[amount currency paymentPurpose basketItems businessExternalCustomerId],
                                           optional: %w[buyerWalletNo buyerPhone buyerExternalCustomerId orderRef otpDestination
                                                        otpChannel locale orderDescription couponCode pointsToUse priceQuoteId]),
    # Coupon / points preview at payment: reserves nothing; fees and tax are not part of it.
    'quotePaymentDiscount' => route.call('POST', '/payments/quote',
                                         idempotency_key: false, required: %w[amount currency],
                                         optional: %w[buyerWalletNo buyerPhone couponCode pointsToUse]),
    # Instant discount at the till: prices the basket with the INSTANT campaigns; the quoteId (2 minutes, single use,
    # null without a campaign) goes to the payment as priceQuoteId. No businessAccountId; a paymentCode is only read.
    'priceBasket' => route.call('POST', '/baskets/price',
                                idempotency_key: false, required: %w[amount currency basketItems],
                                optional: %w[buyerWalletNo buyerPhone paymentCode orderDescription]),
    'approvePayment' => route.call('POST', '/payments/:operationId/approve',
                                   idempotency_key: true, required: %w[buyerEndUserId integrityHash nonce], optional: complete_optional),
    'collectByCode' => route.call('POST', '/collect',
                                  idempotency_key: true, required: %w[code amount currency basketItems],
                                  # No pointsToUse: the customer attaches points to the payment code in the app
                                  # (400 WALLET_POINTS_NOT_ACCEPTED).
                                  optional: %w[orderRef paymentPurpose locale orderDescription couponCode priceQuoteId]),
    'getPayment' => route.call('GET', '/payments/:operationId', idempotency_key: false),
    'refundPayment' => route.call('POST', '/payments/:operationId/refund',
                                  idempotency_key: true, optional: %w[amount currency orderRef reason items]),
    'getBusinessCommission' => route.call('GET', '/business-accounts/:businessAccountId/commission', idempotency_key: false),

    'createQr' => route.call('POST', '/qr',
                             idempotency_key: true, required: %w[qrType currency],
                             # basketItems / orderDescription: MERCHANT_DYNAMIC only, where basketItems is required.
                             optional: %w[targetEndUserId targetExternalCustomerId programId amount expiresInSeconds metadata basketItems orderDescription]),
    'listQr' => route.call('GET', '/qr', idempotency_key: false, query: %w[programId qrType status targetEndUserId] + wallet_page),
    'getQr' => route.call('GET', '/qr/:qrId', idempotency_key: false),
    'getQrImage' => route.call('GET', '/qr/:qrId/image', idempotency_key: false, binary: true, query: %w[format scale]),
    'revokeQr' => route.call('POST', '/qr/:qrId/revoke', idempotency_key: false),
    'parseQr' => route.call('POST', '/qr/parse', idempotency_key: false, required: %w[payload]),

    'createBulkPayout' => route.call('POST', '/bulk-payouts',
                                     idempotency_key: true, required: %w[programId sourceWalletAccountId currency items], optional: %w[reason]),
    'listBulkPayouts' => route.call('GET', '/bulk-payouts', idempotency_key: false, query: %w[programId status limit]),
    'getBulkPayout' => route.call('GET', '/bulk-payouts/:batchId', idempotency_key: false),
    'listBulkPayoutItems' => route.call('GET', '/bulk-payouts/:batchId/items', idempotency_key: false, query: %w[status limit]),
    'submitBulkPayout' => route.call('POST', '/bulk-payouts/:batchId/submit', idempotency_key: false),
    'approveBulkPayout' => route.call('POST', '/bulk-payouts/:batchId/approve', idempotency_key: false, required: %w[approve], optional: %w[reason]),
    'rejectBulkPayout' => route.call('POST', '/bulk-payouts/:batchId/reject', idempotency_key: false, optional: %w[reason]),
    'processBulkPayout' => route.call('POST', '/bulk-payouts/:batchId/process', idempotency_key: false),
    'retryFailedBulkPayout' => route.call('POST', '/bulk-payouts/:batchId/retry-failed', idempotency_key: false),

    # Event rewards (reads and event reports).
    'listRewardEventTypes' => route.call('GET', '/reward-event-types', idempotency_key: false, query: %w[programId status]),
    'submitRewardEvent' => route.call('POST', '/reward-events',
                                      idempotency_key: false, required: %w[programId eventTypeCode eventId endUserId occurredAt],
                                      optional: %w[attributes triggeringOperationId deviceRef attestation]),
    'dryRunRewardEvent' => route.call('POST', '/reward-events/dry-run',
                                      idempotency_key: false, required: %w[programId eventTypeCode eventId endUserId occurredAt],
                                      optional: %w[attributes triggeringOperationId deviceRef attestation]),
    'attestRewardEvent' => route.call('POST', '/reward-events/:rewardEventId/attestation', idempotency_key: false, required: %w[attestation]),
    'listRewardEvents' => route.call('GET', '/reward-events', idempotency_key: false, query: %w[programId endUserId status eventTypeCode limit]),
    'getRewardEvent' => route.call('GET', '/reward-events/:rewardEventId', idempotency_key: false),
    'cancelRewardEvent' => route.call('POST', '/reward-events/:rewardEventId/cancel', idempotency_key: false, optional: %w[reason]),
    'listRewardAwards' => route.call('GET', '/reward-awards', idempotency_key: false, query: %w[campaignId status endUserId beneficiaryRole limit]),
    'listRewardGrants' => route.call('GET', '/reward-grants', idempotency_key: false, query: %w[campaignId endUserId status sourceKind limit]),
    'exportRewardGrants' => route.call('GET', '/reward-grants/export', idempotency_key: false, query: %w[from to campaignId limit cursor]),
    'getEarnOpportunities' => route.call('GET', '/end-users/:endUserId/earn-opportunities',
                                         idempotency_key: false, query: %w[programId language merchantId], required_query: %w[programId]),
    'listEndUserRewardHistory' => route.call('GET', '/end-users/:endUserId/reward-history',
                                             idempotency_key: false, query: %w[language limit cursor kinds]),

    # Promo credit, granted from a campaign budget.
    'grantPromoCredit' => route.call('POST', '/promo-credits',
                                     idempotency_key: true, required: %w[programId campaignId endUserId amountMinor reasonCode externalRef],
                                     optional: %w[reasonText]),
    'listPromoCredits' => route.call('GET', '/promo-credits', idempotency_key: false, query: %w[campaignId endUserId status limit]),
    'reversePromoCredit' => route.call('POST', '/promo-credits/:promoCreditId/reverse', idempotency_key: false, optional: %w[reason]),

    # Referrals (invite and earn).
    # Unified reward ledger: every reward type in one stream; types comma-separated.
    'exportRewardLedger' => route.call('GET', '/reward-ledger/export',
                                       idempotency_key: false, query: %w[from to campaignId endUserId types limit cursor]),

    # Customer groups (segments): lists, members, bulk add / remove on a manual group.
    'listSegments' => route.call('GET', '/segments', idempotency_key: false, query: %w[programId]),
    'listSegmentMembers' => route.call('GET', '/segments/:segmentId/members', idempotency_key: false, query: wallet_page),
    'addSegmentMembers' => route.call('POST', '/segments/:segmentId/members', idempotency_key: true, required: %w[endUserIds reason]),
    'removeSegmentMembers' => route.call('POST', '/segments/:segmentId/members/remove',
                                         idempotency_key: true, required: %w[endUserIds reason]),

    # Loyalty: summary (points, expiring points, tier, badges), points ledger, redeem.
    'getLoyaltySummary' => route.call('GET', '/end-users/:endUserId/loyalty',
                                      idempotency_key: false, query: %w[loyaltyProgramId expiringWithinDays]),
    'listLoyaltyLedger' => route.call('GET', '/end-users/:endUserId/loyalty/ledger',
                                      idempotency_key: false, query: %w[loyaltyProgramId limit cursor]),
    'redeemLoyaltyPoints' => route.call('POST', '/end-users/:endUserId/loyalty/redeem',
                                        idempotency_key: true, required: %w[loyaltyProgramId walletAccountId points]),

    'getOrCreateReferralCode' => route.call('POST', '/end-users/:endUserId/referral-code', idempotency_key: false),
    'setCustomReferralCode' => route.call('PUT', '/end-users/:endUserId/referral-code',
                                          idempotency_key: false, required: %w[referralCode], optional: %w[campaignId]),
    'getEndUserReferral' => route.call('GET', '/end-users/:endUserId/referral', idempotency_key: false, query: %w[language]),
    'createReferralInvite' => route.call('POST', '/end-users/:endUserId/referral-invites',
                                         idempotency_key: false, required: %w[phone], optional: %w[sendSms language]),
    'listReferralInvites' => route.call('GET', '/end-users/:endUserId/referral-invites', idempotency_key: false, query: %w[limit]),
    'validateReferralCode' => route.call('GET', '/referral-codes/:code',
                                         idempotency_key: false, query: %w[programId language], required_query: %w[programId]),
    'attachReferral' => route.call('POST', '/referrals/attach',
                                   idempotency_key: false, required: %w[refereeEndUserId], optional: %w[referralCode referrerEndUserId deviceRef]),
    'getReferralFunnel' => route.call('GET', '/referrals/funnel', idempotency_key: false, query: %w[programId campaignId from to]),
    'listTopReferrers' => route.call('GET', '/referrals/top-referrers',
                                     idempotency_key: false, query: %w[programId campaignId from to limit], required_query: %w[programId]),
    'listReferrals' => route.call('GET', '/referrals',
                                  idempotency_key: false,
                                  query: %w[programId campaignId status reason referrerEndUserId refereeEndUserId from to cursor limit]),
    'getReferral' => route.call('GET', '/referrals/:referralId', idempotency_key: false),

    # Coupons.
    'redeemCoupon' => route.call('POST', '/coupons/redeem',
                                 idempotency_key: true, required: %w[programId endUserId], optional: %w[couponCode qrPayload channel requestRef]),
    'listEndUserCoupons' => route.call('GET', '/end-users/:endUserId/coupons',
                                       idempotency_key: false, query: %w[programId language], required_query: %w[programId]),
    'createCouponCode' => route.call('POST', '/campaigns/:campaignId/coupon-codes',
                                     idempotency_key: false, required: %w[code], optional: %w[maxRedemptions validFrom validUntil]),
    'generateCouponCodes' => route.call('POST', '/campaigns/:campaignId/coupon-codes/generate',
                                        idempotency_key: true, required: %w[count], optional: %w[length prefix validFrom validUntil]),
    'listCouponCodes' => route.call('GET', '/campaigns/:campaignId/coupon-codes', idempotency_key: false, query: %w[status batchId beforeId limit]),
    'setCouponCodeStatus' => route.call('POST', '/coupon-codes/:couponCodeId/status', idempotency_key: false, required: %w[status]),
    'getCouponCodeQr' => route.call('GET', '/coupon-codes/:couponCodeId/qr', idempotency_key: false),
    'listCouponRedemptions' => route.call('GET', '/coupon-redemptions', idempotency_key: false, query: %w[campaignId endUserId status limit channel]),
    # "Get the code" of a coupon campaign (wallet:reward:event): the same requestRef returns the same code.
    'claimCouponCode' => route.call('POST', '/campaigns/:campaignId/claim-code',
                                    idempotency_key: false, required: %w[programId endUserId], optional: %w[requestRef language]),
    # Partner coupons (wallet:coupon:partner, a key bound to the partner): check and use a code at the partner.
    'verifyPartnerCoupon' => route.call('POST', '/coupons/partner/verify', idempotency_key: false, required: %w[programId couponCode]),
    'redeemPartnerCoupon' => route.call('POST', '/coupons/partner/redeem',
                                        idempotency_key: true, required: %w[programId couponCode], optional: %w[partnerReference]),

    # Quests.
    'listEndUserQuests' => route.call('GET', '/end-users/:endUserId/quests',
                                      idempotency_key: false, query: %w[programId language], required_query: %w[programId]),
    'listQuestProgress' => route.call('GET', '/quest-progress', idempotency_key: false, query: %w[campaignId endUserId status limit]),

    # Leaderboards.
    'getLeaderboard' => route.call('GET', '/leaderboards/:campaignId', idempotency_key: false, query: %w[periodId endUserId]),
    'listLeaderboardPeriods' => route.call('GET', '/campaigns/:campaignId/leaderboard-periods', idempotency_key: false, query: %w[limit]),
    'listLeaderboardStandings' => route.call('GET', '/leaderboard-periods/:periodId/standings', idempotency_key: false, query: %w[afterRank limit]),

    # Campaigns through the API (permission wallet:campaign:api). Approval stays in the panel (four eyes); a
    # business-funded budget is confirmed with the business's one-time code.
    'listCampaignTemplates' => route.call('GET', '/campaign-templates', idempotency_key: false),
    'createCampaignFromTemplate' => route.call('POST', '/campaign-templates/campaigns',
                                               idempotency_key: false, required: %w[templateKey programId name asset rewardQuantity],
                                               optional: %w[eventTypeCode minAmountMinor rewardType rewardOptions payerType payerAccountRef totalBudgetMinor
                                                            startsAt endsAt displayMetadata refereeRewardQuantity bonusQuantity tierEveryN
                                                            basketMatch rewardBasketMatch]),
    'listCampaigns' => route.call('GET', '/campaigns', idempotency_key: false, query: %w[programId kind merchantId]),
    'createCampaign' => route.call('POST', '/campaigns',
                                   idempotency_key: false, required: %w[programId name asset],
                                   optional: %w[payerType payerAccountRef accrualTiming accrualDelayDays startsAt endsAt stackable priority exclusiveGroup
                                                perOperationCapMinor minTransactionAmountMinor totalBudgetMinor perUserCapMinor displayMetadata ruleSet
                                                calculatorType calculatorParams kind rewardForm rewardTransferable rewardExpiryDays rewardConfig rewardLimits
                                                reviewTimeoutHours reviewTimeoutAction budgetAlertPercent paidRewardOnReversal rewardType rewardOptions
                                                variants ownerMerchantId rewardSpendScope applyMode redemptionChannel partnerName]),
    'getCampaign' => route.call('GET', '/campaigns/:campaignId', idempotency_key: false),
    'copyCampaign' => route.call('POST', '/campaigns/:campaignId/copy', idempotency_key: false, optional: %w[name startsAt endsAt]),
    'createCampaignVersion' => route.call('POST', '/campaigns/:campaignId/versions',
                                          idempotency_key: false,
                                          optional: %w[ruleSet calculatorType calculatorParams rewardConfig rewardSpendScope applyMode]),
    'updateCampaignVersion' => route.call('PATCH', '/campaign-versions/:versionId',
                                          idempotency_key: false,
                                          optional: %w[ruleSet calculatorType calculatorParams rewardConfig rewardSpendScope applyMode]),
    'submitCampaignVersion' => route.call('POST', '/campaign-versions/:versionId/submit', idempotency_key: false),
    'setCampaignStatus' => route.call('POST', '/campaigns/:campaignId/status', idempotency_key: false, required: %w[targetStatus]),
    'resumeCampaign' => route.call('POST', '/campaigns/:campaignId/resume', idempotency_key: false),
    'updateCampaignDisplay' => route.call('PUT', '/campaigns/:campaignId/display', idempotency_key: false, required: %w[displayMetadata]),
    'updateCampaignEngagementSettings' => route.call('PUT', '/campaigns/:campaignId/engagement-settings',
                                                     idempotency_key: false, optional: %w[rewardType rewardOptions variants]),
    'updateCampaignCouponPaymentSettings' => route.call('PUT', '/campaigns/:campaignId/coupon-payment',
                                                        idempotency_key: false, required: %w[usableAtPayment],
                                                        optional: %w[minPaymentAmountMinor]),
    'requestSponsorActivation' => route.call('POST', '/campaign-versions/:versionId/sponsor-activation', idempotency_key: false),
    'resendSponsorCode' => route.call('POST', '/sponsor-requests/:requestId/resend', idempotency_key: false),
    'confirmSponsorCode' => route.call('POST', '/sponsor-requests/:requestId/confirm', idempotency_key: false, required: %w[code]),
    'cancelSponsorRequest' => route.call('POST', '/sponsor-requests/:requestId/cancel', idempotency_key: false),
    'getSponsorBudget' => route.call('GET', '/campaigns/:campaignId/sponsor-budget', idempotency_key: false),
    'increaseSponsorBudget' => route.call('POST', '/campaigns/:campaignId/sponsor-budget/increase',
                                          idempotency_key: false, required: %w[newTotalBudgetMinor]),
    'decreaseSponsorBudget' => route.call('POST', '/campaigns/:campaignId/sponsor-budget/decrease',
                                          idempotency_key: false, required: %w[newTotalBudgetMinor]),
    'getCampaignEngagementReport' => route.call('GET', '/campaigns/:campaignId/engagement-report', idempotency_key: false, query: %w[from to]),
    # Budget change of a live campaign you fund yourself (not business-funded); another person approves it in the panel.
    'requestCampaignBudgetChange' => route.call('POST', '/campaigns/:campaignId/budget-changes',
                                                idempotency_key: false, required: %w[newBudgetMinor reason]),
    'listCampaignBudgetChanges' => route.call('GET', '/campaigns/:campaignId/budget-changes', idempotency_key: false, query: %w[status limit]),
    # Campaign announcement: sent once when the campaign first goes live; changeable only before that.
    'getCampaignAnnouncement' => route.call('GET', '/campaigns/:campaignId/announcement', idempotency_key: false),
    'setCampaignAnnouncement' => route.call('PUT', '/campaigns/:campaignId/announcement',
                                            idempotency_key: false, required: %w[channels audience title body], optional: %w[segmentId sendAt]),
    'removeCampaignAnnouncement' => route.call('DELETE', '/campaigns/:campaignId/announcement', idempotency_key: false),
    'previewCampaignAnnouncement' => route.call('POST', '/campaigns/:campaignId/announcement/preview',
                                                idempotency_key: false, required: %w[channels audience title body], optional: %w[segmentId sendAt]),

    # Top-up by open banking / request-to-pay / shopping loan (method); the loan steps follow the operation the
    # method top-up returned.
    'getProgramTopupMethods' => route.call('GET', '/programs/:programId/topup-methods', idempotency_key: false),
    'listMethodTopupBanks' => route.call('GET', '/topups/method/banks',
                                         idempotency_key: false, query: %w[programId method], required_query: %w[programId method]),
    'startMethodTopup' => route.call('POST', '/topups/method',
                                     idempotency_key: true, required: %w[method creditWalletAccountId amount currency],
                                     optional: %w[returnUrl bankCode iban accountHolderName buyer billingAddress shippingAddress]),
    'startLoanTopupVerification' => route.call('POST', '/topups/:operationId/loan/verification',
                                               idempotency_key: false, required: %w[identityNumber birthDate phone]),
    # A new code for the started verification (no body).
    'resendLoanTopupVerification' => route.call('POST', '/topups/:operationId/loan/verification/resend', idempotency_key: false),
    'getLoanTopupOffers' => route.call('POST', '/topups/:operationId/loan/offers', idempotency_key: false, required: %w[verificationId code]),
    # consent: { textId, version, acceptedAt } of the loan consent text the customer accepted.
    'startLoanTopupOffer' => route.call('POST', '/topups/:operationId/loan/start',
                                        idempotency_key: true, required: %w[offerId], optional: %w[consent]),

    # Merchant-vouched customer session (permission wallet:customer-session:create). No end-user id,
    # identity id, tenant, channel or shop name in the body (400). password: required when the customer is
    # ACTIVE (signing in again, or an enrollment answered LINKED_EXISTING); refused (400) while
    # PENDING_ACTIVATION. newPassword: required on first activation (passwordSetupRequired).
    'startCustomerSession' => route.call('POST', '/customer-sessions',
                                         idempotency_key: true, required: %w[programId externalCustomerId clientInstanceId clientLabel locale],
                                         optional: %w[password], rules: WALLET_CUSTOMER_SESSION_RULES),
    'resendCustomerSession' => route.call('POST', '/customer-sessions/resend',
                                          idempotency_key: false, idempotency_key_optional: true,
                                          required: %w[programId externalCustomerId clientInstanceId challengeId], optional: %w[locale],
                                          rules: WALLET_CUSTOMER_SESSION_RULES),
    'completeCustomerSession' => route.call('POST', '/customer-sessions/complete',
                                            idempotency_key: false, idempotency_key_optional: true,
                                            required: %w[programId externalCustomerId clientInstanceId challengeId code],
                                            optional: %w[newPassword locale], rules: WALLET_CUSTOMER_SESSION_RULES),
    'refreshCustomerSession' => route.call('POST', '/customer-sessions/refresh',
                                           idempotency_key: false, required: %w[refreshToken], rules: WALLET_CUSTOMER_SESSION_RULES),
    'revokeCustomerSession' => route.call('DELETE', '/customer-sessions',
                                          idempotency_key: false, query: %w[programId externalCustomerId clientInstanceId reason],
                                          required_query: %w[programId externalCustomerId clientInstanceId],
                                          rules: WALLET_CUSTOMER_SESSION_RULES)
  }.freeze
end
