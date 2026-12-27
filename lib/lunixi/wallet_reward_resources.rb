# frozen_string_literal: true

module Lunixi
  # Event rewards, promo credit, referrals, coupons, quests, leaderboards and campaigns of the wallet
  # (/api/v1/wallet/*), reached from Lunixi::Wallet. Bodies and filters are checked against WALLET_ROUTES.

  # wallet.rewards — Event rewards: report customer events, read the rewards they earned, export grants.
  class WalletRewards
    def initialize(invoker)
      @invoker = invoker
    end

    # Reward event types defined for your program. Filters: programId, status (ACTIVE, DISABLED, ARCHIVED; all when
    # omitted). (GET /reward-event-types)
    def list_event_types(**filters)
      @invoker.page('listRewardEventTypes', query: filters)
    end

    # Reports a customer event that may earn a reward. The same eventId again earns nothing new (replayed: true).
    # Body: programId, eventTypeCode, eventId, endUserId, occurredAt; optional attributes, triggeringOperationId,
    # deviceRef, attestation. (POST /reward-events)
    def submit_event(request)
      @invoker.data('submitRewardEvent', body: request)
    end

    # Previews which rewards an event would earn; nothing is written. Body: programId, eventTypeCode, eventId,
    # endUserId, occurredAt; optional attributes, triggeringOperationId, deviceRef, attestation. (POST
    # /reward-events/dry-run)
    def dry_run_event(request)
      @invoker.data('dryRunRewardEvent', body: request)
    end

    # Sends the verifier attestation of an event whose type is verified by a signed attestation (written once).
    # Body: attestation. (POST /reward-events/:rewardEventId/attestation)
    def attest_event(reward_event_id, request)
      @invoker.data('attestRewardEvent', params: { 'rewardEventId' => reward_event_id }, body: request)
    end

    # Reported reward events. Filters: programId, endUserId, status, eventTypeCode, limit. (GET /reward-events)
    def list_events(**filters)
      @invoker.page('listRewardEvents', query: filters)
    end

    # One reward event. (GET /reward-events/:rewardEventId)
    def get_event(reward_event_id)
      @invoker.data('getRewardEvent', params: { 'rewardEventId' => reward_event_id })
    end

    # Cancels a reward event (its pending rewards are not paid). Optional: reason. (POST
    # /reward-events/:rewardEventId/cancel)
    def cancel_event(reward_event_id, request = {})
      @invoker.data('cancelRewardEvent', params: { 'rewardEventId' => reward_event_id }, body: request)
    end

    # Rewards earned from events. Filters: campaignId, status, endUserId, beneficiaryRole, limit. (GET
    # /reward-awards)
    def list_awards(**filters)
      @invoker.page('listRewardAwards', query: filters)
    end

    # Rewards granted to end users (every source). Filters: campaignId, endUserId, status, sourceKind, limit. (GET
    # /reward-grants)
    def list_grants(**filters)
      @invoker.page('listRewardGrants', query: filters)
    end

    # Granted rewards as export rows (rows, nextCursor). Filters: from, to, campaignId, limit, cursor. (GET
    # /reward-grants/export)
    def export_grants(**filters)
      @invoker.data('exportRewardGrants', query: filters)
    end

    # The unified reward ledger: every reward type (cashback, event, referral, promo credit, coupon, quest,
    # leaderboard, badge) in one stream, oldest first, as rows and nextCursor; amounts are minor-unit strings.
    # Filters: from, to (window at most 366 days), campaignId, endUserId, types (comma-separated, e.g.
    # "CASHBACK,BADGE"), limit (1-1000), cursor. Permission wallet:report:read. (GET /reward-ledger/export)
    def export_ledger(**filters)
      @invoker.data('exportRewardLedger', query: filters)
    end

    # What the end user can earn now (campaigns open to them). Filters: programId, language (programId required).
    # (GET /end-users/:endUserId/earn-opportunities)
    def get_earn_opportunities(end_user_id, **filters)
      @invoker.data('getEarnOpportunities', params: { 'endUserId' => end_user_id }, query: filters)
    end

    # The end user's reward movements (cashback, event reward, referral, promo credit, coupon, quest, leaderboard),
    # newest first. Filters: language, limit (1-100), cursor, kinds (comma-separated, e.g. CASHBACK,EVENT,REFERRAL; at
    # most 10). Permission wallet:enduser:read. (GET /end-users/:endUserId/reward-history)
    def list_history(end_user_id, **filters)
      @invoker.page('listEndUserRewardHistory', params: { 'endUserId' => end_user_id }, query: filters)
    end
  end

  # wallet.promo_credits — Promo credit: grant a campaign credit to an end user, list and reverse it.
  class WalletPromoCredits
    def initialize(invoker)
      @invoker = invoker
    end

    # Grants promo credit to an end user from a campaign budget. The same externalRef never grants twice. Body:
    # programId, campaignId, endUserId, amountMinor, reasonCode, externalRef; optional reasonText. The idempotency
    # key is required. (POST /promo-credits)
    def grant(request, idempotency_key: nil)
      @invoker.data('grantPromoCredit', body: request, idempotency_key: idempotency_key)
    end

    # Promo credits. Filters: campaignId, endUserId, status, limit. (GET /promo-credits)
    def list(**filters)
      @invoker.page('listPromoCredits', query: filters)
    end

    # Reverses a promo credit. Optional: reason. (POST /promo-credits/:promoCreditId/reverse)
    def reverse(promo_credit_id, request = {})
      @invoker.data('reversePromoCredit', params: { 'promoCreditId' => promo_credit_id }, body: request)
    end
  end

  # wallet.segments — Customer groups (segments): list groups and members, add or remove up to 1000 customers per
  # request on a manually managed group. Permissions wallet:segment:read / wallet:segment:write.
  class WalletSegments
    def initialize(invoker)
      @invoker = invoker
    end

    # Customer groups. Filter: programId. (GET /segments)
    def list(**filters)
      @invoker.page('listSegments', query: filters)
    end

    # Members of a group, cursor paged. Filters: limit (1-200), cursor. (GET /segments/:segmentId/members)
    def list_members(segment_id, **filters)
      @invoker.page('listSegmentMembers', params: { 'segmentId' => segment_id }, query: filters)
    end

    # Adds customers to a manually managed group. Body: endUserIds (1-1000), reason (3-400 characters). Row results
    # ADDED, ALREADY_MEMBER, NOT_FOUND. The idempotency key is required. (POST /segments/:segmentId/members)
    def add_members(segment_id, request, idempotency_key: nil)
      @invoker.data('addSegmentMembers', params: { 'segmentId' => segment_id }, body: request, idempotency_key: idempotency_key)
    end

    # Removes customers from a manually managed group. Body: endUserIds (1-1000), reason. Row results REMOVED,
    # NOT_MEMBER. The idempotency key is required. (POST /segments/:segmentId/members/remove)
    def remove_members(segment_id, request, idempotency_key: nil)
      @invoker.data('removeSegmentMembers', params: { 'segmentId' => segment_id }, body: request, idempotency_key: idempotency_key)
    end
  end

  # wallet.loyalty — Loyalty of an end user: points, points about to expire, tier and distance to the next tier,
  # badges, the points ledger, and converting points into balance on the customer's own wallet account.
  # Permissions wallet:loyalty:read / wallet:loyalty:redeem.
  class WalletLoyalty
    def initialize(invoker)
      @invoker = invoker
    end

    # Points balance per loyalty program with the points expiring soon, tier with nextTier, and badges. Filters:
    # loyaltyProgramId, expiringWithinDays (1-366, default 30). (GET /end-users/:endUserId/loyalty)
    def get_summary(end_user_id, **filters)
      @invoker.data('getLoyaltySummary', params: { 'endUserId' => end_user_id }, query: filters)
    end

    # Points movements, newest first. Filters: loyaltyProgramId (required when there are several loyalty
    # programs), limit (1-200), cursor. (GET /end-users/:endUserId/loyalty/ledger)
    def list_ledger(end_user_id, **filters)
      @invoker.page('listLoyaltyLedger', params: { 'endUserId' => end_user_id }, query: filters)
    end

    # Converts points into balance on the customer's own wallet account, at the program's rate. Body:
    # loyaltyProgramId, walletAccountId, points (positive integer string). The idempotency key is required.
    # (POST /end-users/:endUserId/loyalty/redeem)
    def redeem(end_user_id, request, idempotency_key: nil)
      @invoker.data('redeemLoyaltyPoints', params: { 'endUserId' => end_user_id }, body: request, idempotency_key: idempotency_key)
    end
  end

  # wallet.referrals — Referrals (invite and earn): referral codes, invites, attaching a referee, funnel and
  # lists.
  class WalletReferrals
    def initialize(invoker)
      @invoker = invoker
    end

    # The end user's referral code; created on first call. (POST /end-users/:endUserId/referral-code)
    def get_or_create_code(end_user_id)
      @invoker.data('getOrCreateReferralCode', params: { 'endUserId' => end_user_id })
    end

    # Sets a custom referral code for the end user. Body: referralCode; optional campaignId. (PUT
    # /end-users/:endUserId/referral-code)
    def set_custom_code(end_user_id, request)
      @invoker.data('setCustomReferralCode', params: { 'endUserId' => end_user_id }, body: request)
    end

    # The end user's referral summary (code, invites, rewards). rewardAvailable: the referral campaign is live and its
    # budget is not used up. Filters: language. (GET /end-users/:endUserId/referral)
    def get_summary(end_user_id, **filters)
      @invoker.data('getEndUserReferral', params: { 'endUserId' => end_user_id }, query: filters)
    end

    # Invites a phone number on behalf of the end user. Body: phone; optional sendSms (true: Lunixi sends the invite SMS
    # with the SMS provider your business set up in the panel; without one, 422 and no invite is recorded) and language.
    # The answer carries invite and smsStatus (nil without sendSms, else QUEUED). (POST /end-users/:endUserId/referral-invites)
    def create_invite(end_user_id, request)
      @invoker.data('createReferralInvite', params: { 'endUserId' => end_user_id }, body: request)
    end

    # The end user's invites. Filters: limit. (GET /end-users/:endUserId/referral-invites)
    def list_invites(end_user_id, **filters)
      @invoker.page('listReferralInvites', params: { 'endUserId' => end_user_id }, query: filters)
    end

    # Checks a referral code before sign-up (an invalid code says only valid: false). Filters: programId, language
    # (programId required). (GET /referral-codes/:code)
    def validate_code(code, **filters)
      @invoker.data('validateReferralCode', params: { 'code' => code }, query: filters)
    end

    # Attaches a new end user (referee) to the referrer, by code or by referrer id. Body: refereeEndUserId; optional
    # referralCode, referrerEndUserId, deviceRef. (POST /referrals/attach)
    def attach(request)
      @invoker.data('attachReferral', body: request)
    end

    # Referral funnel counts. Filters: programId, campaignId, from, to. (GET /referrals/funnel)
    def get_funnel(**filters)
      @invoker.data('getReferralFunnel', query: filters)
    end

    # Referrers ranked by referral count. Filters: programId, campaignId, from, to, limit (programId required). (GET
    # /referrals/top-referrers)
    def list_top_referrers(**filters)
      @invoker.page('listTopReferrers', query: filters)
    end

    # Referrals. Filters: programId, campaignId, status, reason, referrerEndUserId, refereeEndUserId, from, to,
    # cursor, limit. (GET /referrals)
    def list(**filters)
      @invoker.page('listReferrals', query: filters)
    end

    # One referral. (GET /referrals/:referralId)
    def get(referral_id)
      @invoker.data('getReferral', params: { 'referralId' => referral_id })
    end
  end

  # wallet.coupons — Coupons: redeem, the end user's coupons, campaign coupon codes and redemptions.
  class WalletCoupons
    def initialize(invoker)
      @invoker = invoker
    end

    # Redeems a coupon code (or coupon QR) for an end user. Body: programId, endUserId; optional couponCode,
    # qrPayload, channel, requestRef. The idempotency key is required. (POST /coupons/redeem)
    def redeem(request, idempotency_key: nil)
      @invoker.data('redeemCoupon', body: request, idempotency_key: idempotency_key)
    end

    # The end user's coupons (each with redemptionChannel, partnerName). Filters: programId, language (programId
    # required). (GET /end-users/:endUserId/coupons)
    def list_for_end_user(end_user_id, **filters)
      @invoker.page('listEndUserCoupons', params: { 'endUserId' => end_user_id }, query: filters)
    end

    # Adds a coupon code to a coupon campaign. Body: code; optional maxRedemptions, validFrom, validUntil. (POST
    # /campaigns/:campaignId/coupon-codes)
    def create_code(campaign_id, request)
      @invoker.data('createCouponCode', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Generates a batch of coupon codes. The same key never generates a second batch. Body: count; optional length,
    # prefix, validFrom, validUntil. The idempotency key is required. (POST
    # /campaigns/:campaignId/coupon-codes/generate)
    def generate_codes(campaign_id, request, idempotency_key: nil)
      @invoker.data('generateCouponCodes', params: { 'campaignId' => campaign_id }, body: request, idempotency_key: idempotency_key)
    end

    # The coupon codes of a campaign. Filters: status, batchId, beforeId, limit. (GET
    # /campaigns/:campaignId/coupon-codes)
    def list_codes(campaign_id, **filters)
      @invoker.page('listCouponCodes', params: { 'campaignId' => campaign_id }, query: filters)
    end

    # Activates or deactivates a coupon code. Body: status. (POST /coupon-codes/:couponCodeId/status)
    def set_code_status(coupon_code_id, request)
      @invoker.data('setCouponCodeStatus', params: { 'couponCodeId' => coupon_code_id }, body: request)
    end

    # The QR payload of a coupon code. (GET /coupon-codes/:couponCodeId/qr)
    def get_code_qr(coupon_code_id)
      @invoker.data('getCouponCodeQr', params: { 'couponCodeId' => coupon_code_id })
    end

    # Coupon redemptions. Filters: campaignId, endUserId, status, limit, channel (APP, QR, API, PANEL, PAYMENT,
    # PARTNER). (GET /coupon-redemptions)
    def list_redemptions(**filters)
      @invoker.page('listCouponRedemptions', query: filters)
    end

    # "Get the code" of a coupon campaign for an end user (wallet:reward:event). Body: programId, endUserId; optional
    # requestRef (at most 128 printable ASCII, no spaces; the same requestRef returns the same code), language (at most
    # 16). Answer: { coupon: { code, campaignId, title, description, imageUrl, validUntil, redemptionChannel,
    # partnerName } | nil, alreadyClaimed }; 409 WALLET_COUPON_OUT_OF_STOCK when no code is left. Sends
    # wallet.coupon.claimed. (POST /campaigns/:campaignId/claim-code)
    def claim_code(campaign_id, request)
      @invoker.data('claimCouponCode', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Checks a partner coupon (a key bound to the partner, wallet:coupon:partner). Body: programId, couponCode (4-40
    # of letters, digits, spaces and dashes; spaces and dashes are dropped). Answer: { coupon: { couponCode,
    # campaignId, campaignName, partnerName, status, validUntil, claimedAt, redemptionId, redeemedAt, partnerReference
    # } | nil }; status VALID, REDEEMED, EXPIRED, INACTIVE or NOT_CLAIMED. (POST /coupons/partner/verify)
    def verify_partner(request)
      @invoker.data('verifyPartnerCoupon', body: request)
    end

    # Uses a partner coupon (wallet:coupon:partner, Idempotency-Key required). Body: programId, couponCode; optional
    # partnerReference (at most 128). The same partnerReference returns the same use with replayed: true; another one
    # is 409 WALLET_COUPON_ALREADY_REDEEMED. (POST /coupons/partner/redeem)
    def redeem_partner(request, idempotency_key: nil)
      @invoker.data('redeemPartnerCoupon', body: request, idempotency_key: idempotency_key)
    end
  end

  # wallet.quests — Quests: an end user's quests and quest progress.
  class WalletQuests
    def initialize(invoker)
      @invoker = invoker
    end

    # The end user's quests and their progress. Filters: programId, language (programId required). (GET
    # /end-users/:endUserId/quests)
    def list_for_end_user(end_user_id, **filters)
      @invoker.page('listEndUserQuests', params: { 'endUserId' => end_user_id }, query: filters)
    end

    # Quest progress across end users. Filters: campaignId, endUserId, status, limit. (GET /quest-progress)
    def list_progress(**filters)
      @invoker.page('listQuestProgress', query: filters)
    end
  end

  # wallet.leaderboards — Leaderboards: standings, periods and period standings of a campaign.
  class WalletLeaderboards
    def initialize(invoker)
      @invoker = invoker
    end

    # The leaderboard of a campaign (current period unless periodId). Filters: periodId, endUserId. (GET
    # /leaderboards/:campaignId)
    def get(campaign_id, **filters)
      @invoker.data('getLeaderboard', params: { 'campaignId' => campaign_id }, query: filters)
    end

    # The leaderboard periods of a campaign. Filters: limit. (GET /campaigns/:campaignId/leaderboard-periods)
    def list_periods(campaign_id, **filters)
      @invoker.page('listLeaderboardPeriods', params: { 'campaignId' => campaign_id }, query: filters)
    end

    # The standings of a leaderboard period (afterRank pages). Filters: afterRank, limit. (GET
    # /leaderboard-periods/:periodId/standings)
    def list_standings(period_id, **filters)
      @invoker.page('listLeaderboardStandings', params: { 'periodId' => period_id }, query: filters)
    end
  end

  # wallet.campaigns — Campaigns (wallet:campaign:api): templates, versions, status, display, business-funded
  # budget and reports.
  class WalletCampaigns
    def initialize(invoker)
      @invoker = invoker
    end

    # Ready campaign templates. (GET /campaign-templates)
    def list_templates
      @invoker.page('listCampaignTemplates')
    end

    # Creates a campaign (and its first DRAFT version) from a template. Body: templateKey, programId, name, asset,
    # rewardQuantity; optional eventTypeCode, minAmountMinor, rewardType, rewardOptions, payerType, payerAccountRef,
    # totalBudgetMinor, startsAt, endsAt, displayMetadata, refereeRewardQuantity, bonusQuantity, tierEveryN,
    # basketMatch (NTH_ITEM_DISCOUNT, FIXED_PRICE, BUNDLE), rewardBasketMatch (the BUNDLE reward item). rewardQuantity
    # "0" is accepted for BUNDLE only (the reward item is free). (POST /campaign-templates/campaigns)
    def create_from_template(request)
      @invoker.data('createCampaignFromTemplate', body: request)
    end

    # Campaigns. Filters: programId, kind. (GET /campaigns)
    def list(**filters)
      @invoker.page('listCampaigns', query: filters)
    end

    # Creates a campaign with its first DRAFT version. Body: programId, name, asset; optional payerType,
    # payerAccountRef, accrualTiming, accrualDelayDays, startsAt, endsAt, stackable, priority, exclusiveGroup,
    # perOperationCapMinor, minTransactionAmountMinor, totalBudgetMinor, perUserCapMinor, displayMetadata, ruleSet,
    # calculatorType, calculatorParams, kind, rewardForm, rewardTransferable, rewardExpiryDays, rewardConfig,
    # rewardLimits, reviewTimeoutHours, reviewTimeoutAction, budgetAlertPercent, paidRewardOnReversal, rewardType,
    # rewardOptions, variants, ownerMerchantId, rewardSpendScope ({ categories, merchants, storeCodes }, SPENDABLE
    # rewards only), applyMode (WalletCampaignApplyMode; INSTANT discounts at the till through price_basket),
    # redemptionChannel (WalletCouponRedemptionChannel, COUPON only, fixed at creation), partnerName (required with
    # PARTNER, at most 80). calculatorType: WalletCampaignCalculatorType. Campaign reads carry redemptionChannel and
    # partnerName. (POST /campaigns)
    def create(request)
      @invoker.data('createCampaign', body: request)
    end

    # One campaign with its versions. (GET /campaigns/:campaignId)
    def get(campaign_id)
      @invoker.data('getCampaign', params: { 'campaignId' => campaign_id })
    end

    # Copies a campaign as a new DRAFT. Optional: name, startsAt, endsAt. (POST /campaigns/:campaignId/copy)
    def copy(campaign_id, request = {})
      @invoker.data('copyCampaign', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Adds a DRAFT version to a campaign. Optional: ruleSet, calculatorType, calculatorParams, rewardConfig,
    # rewardSpendScope, applyMode (nothing is taken over from the previous version). (POST
    # /campaigns/:campaignId/versions)
    def create_version(campaign_id, request = {})
      @invoker.data('createCampaignVersion', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Changes a DRAFT version. Optional: ruleSet, calculatorType, calculatorParams, rewardConfig, rewardSpendScope
    # (left out: kept; {}: removed), applyMode. (PATCH /campaign-versions/:versionId)
    def update_version(version_id, request = {})
      @invoker.data('updateCampaignVersion', params: { 'versionId' => version_id }, body: request)
    end

    # Submits a DRAFT version for approval (a different person approves it in the panel). (POST
    # /campaign-versions/:versionId/submit)
    def submit_version(version_id)
      @invoker.data('submitCampaignVersion', params: { 'versionId' => version_id })
    end

    # Pauses or ends a campaign (targetStatus PAUSED or ENDED). Body: targetStatus. (POST
    # /campaigns/:campaignId/status)
    def set_status(campaign_id, request)
      @invoker.data('setCampaignStatus', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Resumes a paused campaign on its approved version (not a new go-live). 409 WALLET_CAMPAIGN_ENDS_AT_PASSED /
    # WALLET_CAMPAIGN_BUDGET_EXHAUSTED. (POST /campaigns/:campaignId/resume)
    def resume(campaign_id)
      @invoker.data('resumeCampaign', params: { 'campaignId' => campaign_id })
    end

    # Replaces what the customer sees (displayMetadata: i18n.<language>.terms, banner, actions, locations; at most
    # 16 KB). Body: displayMetadata. (PUT /campaigns/:campaignId/display)
    def update_display(campaign_id, request)
      @invoker.data('updateCampaignDisplay', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Changes the reward type, reward options and variants. Optional: rewardType, rewardOptions, variants. (PUT
    # /campaigns/:campaignId/engagement-settings)
    def update_engagement_settings(campaign_id, request = {})
      @invoker.data('updateCampaignEngagementSettings', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Payment-time use of a coupon campaign's coupons, also on a live campaign. Body: usableAtPayment (boolean);
    # optional minPaymentAmountMinor (positive integer string, only when on). (PUT /campaigns/:campaignId/coupon-payment)
    def update_coupon_payment_settings(campaign_id, request)
      @invoker.data('updateCampaignCouponPaymentSettings', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Asks the funding business to approve a business-funded campaign with a one-time code (answer: masked target).
    # (POST /campaign-versions/:versionId/sponsor-activation)
    def request_sponsor_activation(version_id)
      @invoker.data('requestSponsorActivation', params: { 'versionId' => version_id })
    end

    # Resends the business approval code. (POST /sponsor-requests/:requestId/resend)
    def resend_sponsor_code(request_id)
      @invoker.data('resendSponsorCode', params: { 'requestId' => request_id })
    end

    # Confirms with the code the business received; the budget is held and the campaign goes live. Body: code. (POST
    # /sponsor-requests/:requestId/confirm)
    def confirm_sponsor_code(request_id, request)
      @invoker.data('confirmSponsorCode', params: { 'requestId' => request_id }, body: request)
    end

    # Cancels a pending business approval. (POST /sponsor-requests/:requestId/cancel)
    def cancel_sponsor_request(request_id)
      @invoker.data('cancelSponsorRequest', params: { 'requestId' => request_id })
    end

    # The budget held from the business wallet and its usage. (GET /campaigns/:campaignId/sponsor-budget)
    def get_sponsor_budget(campaign_id)
      @invoker.data('getSponsorBudget', params: { 'campaignId' => campaign_id })
    end

    # Raises the business-funded budget to newTotalBudgetMinor. Body: newTotalBudgetMinor. (POST
    # /campaigns/:campaignId/sponsor-budget/increase)
    def increase_sponsor_budget(campaign_id, request)
      @invoker.data('increaseSponsorBudget', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Lowers the business-funded budget to newTotalBudgetMinor. Body: newTotalBudgetMinor. (POST
    # /campaigns/:campaignId/sponsor-budget/decrease)
    def decrease_sponsor_budget(campaign_id, request)
      @invoker.data('decreaseSponsorBudget', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Engagement report of a campaign. Filters: from, to. (GET /campaigns/:campaignId/engagement-report)
    def get_engagement_report(campaign_id, **filters)
      @invoker.data('getCampaignEngagementReport', params: { 'campaignId' => campaign_id }, query: filters)
    end

    # Requests a new total budget for a live campaign you fund yourself (not business-funded); another authorised
    # person approves it in the panel. Body: newBudgetMinor (positive integer string, not below spent + reserved),
    # reason (3-400 characters). Returns change. (POST /campaigns/:campaignId/budget-changes)
    def request_budget_change(campaign_id, request)
      @invoker.data('requestCampaignBudgetChange', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Budget change requests of a campaign and their decisions, newest first, as changes. Filters: status (PENDING,
    # APPLIED, REJECTED, CANCELLED), limit (1-100, default 20). (GET /campaigns/:campaignId/budget-changes)
    def list_budget_changes(campaign_id, **filters)
      @invoker.data('listCampaignBudgetChanges', params: { 'campaignId' => campaign_id }, query: filters)
    end

    # The campaign announcement: announcement (nil without one) and editable. (GET /campaigns/:campaignId/announcement)
    def get_announcement(campaign_id)
      @invoker.data('getCampaignAnnouncement', params: { 'campaignId' => campaign_id })
    end

    # Saves the announcement sent once when the campaign first goes live (only before that). Body: channels (1-3 of
    # IN_APP, EMAIL, SMS), audience (CAMPAIGN_ELIGIBLE or SEGMENT), segmentId (required with SEGMENT), title (1-160,
    # one line), body (1-4000; at most 320 with SMS), optional sendAt (ISO 8601 with a time zone; sent at the later
    # of first go-live and sendAt). (PUT /campaigns/:campaignId/announcement)
    def set_announcement(campaign_id, request)
      @invoker.data('setCampaignAnnouncement', params: { 'campaignId' => campaign_id }, body: request)
    end

    # Removes the announcement (only before the campaign first goes live). (DELETE /campaigns/:campaignId/announcement)
    def remove_announcement(campaign_id)
      @invoker.data('removeCampaignAnnouncement', params: { 'campaignId' => campaign_id })
    end

    # How many consenting customers the announcement would reach now: recipients, byChannel, scanned, capped. Same
    # body as set_announcement; saves nothing. (POST /campaigns/:campaignId/announcement/preview)
    def preview_announcement(campaign_id, request)
      @invoker.data('previewCampaignAnnouncement', params: { 'campaignId' => campaign_id }, body: request)
    end
  end
end
