# frozen_string_literal: true

module Lunixi
  # wallet.programs
  class WalletPrograms
    def initialize(invoker)
      @invoker = invoker
    end

    # The wallet programs of the signing merchant.
    def list_mine
      @invoker.page('listMyPrograms')
    end

    # Sets the end user whose wallet collects the program's merchant payments; leaving
    # collection_end_user_id out clears the anchor.
    def set_collection_anchor(program_id, collection_end_user_id: nil, reason: nil, expected_version: nil)
      body = { 'collectionEndUserId' => collection_end_user_id, 'reason' => reason, 'expectedVersion' => expected_version }
      @invoker.data('setCollectionAnchor', params: { 'programId' => program_id }, body: RouteRequest.compact(body))
    end
  end

  # wallet.end_users
  class WalletEndUsers
    def initialize(invoker)
      @invoker = invoker
    end

    # Creates an end user and their default wallet (Idempotency-Key required). phone is required for PERSONAL; a
    # BUSINESS end user may be opened without it, then externalCustomerId is required, phoneMasked is nil and the
    # wallet cannot be found by phone.
    def create(request, idempotency_key: nil)
      @invoker.data('createEndUser', body: request, idempotency_key: idempotency_key)
    end

    def list(**filters)
      @invoker.page('listEndUsers', query: filters)
    end

    def iterate(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list(**query) }
    end

    def get(end_user_id)
      @invoker.data('getEndUser', params: { 'endUserId' => end_user_id })
    end

    # Finds an end user by your own customer id.
    def get_by_external_id(external_customer_id, program_id: nil)
      @invoker.data('getEndUserByExternalId', params: { 'externalCustomerId' => external_customer_id },
                                              query: RouteRequest.compact('programId' => program_id))
    end

    # Freezes the end user (POST /end-users/{id}/freeze). Named freeze_end_user so Object#freeze is
    # left alone (the catalog operation is wallet.endUsers.freeze).
    def freeze_end_user(end_user_id, reason: nil, idempotency_key: nil)
      @invoker.data('freezeEndUser', params: { 'endUserId' => end_user_id }, body: RouteRequest.compact('reason' => reason),
                                     idempotency_key: idempotency_key)
    end

    # Closes the end user (POST /end-users/{id}/close). Every balance must be zero (409 WALLET_BALANCE_NOT_ZERO) and
    # nothing may be pending (409 WALLET_ENDUSER_PENDING_OPERATIONS); pending rewards are taken back. The key is required.
    def close(end_user_id, reason: nil, idempotency_key: nil)
      @invoker.data('closeEndUser', params: { 'endUserId' => end_user_id }, body: RouteRequest.compact('reason' => reason),
                                    idempotency_key: idempotency_key)
    end

    # Reopens a CLOSED end user, a returning customer (POST /end-users/{id}/reopen). external_customer_id links the
    # customer's new number at your business (kept when omitted); when another end user has it the gateway answers 409
    # WALLET_ENDUSER_EXISTS; ApiError#details carries {endUserId, status, matchedBy}. The key is required.
    def reopen(end_user_id, reason: nil, external_customer_id: nil, idempotency_key: nil)
      body = RouteRequest.compact('reason' => reason, 'externalCustomerId' => external_customer_id)
      @invoker.data('reopenEndUser', params: { 'endUserId' => end_user_id }, body: body, idempotency_key: idempotency_key)
    end

    # Every balance row carries rewardScopes [{ amountMinor, categories, merchantIds, storeCodes, earliestExpiresAt }]:
    # reward money usable only on matching payments (part of rewardSpendableMinor; empty: usable on every payment).
    def get_balances(end_user_id)
      @invoker.data('getBalances', params: { 'endUserId' => end_user_id })
    end

    def get_kyc_level(end_user_id)
      @invoker.data('getKycLevel', params: { 'endUserId' => end_user_id })
    end

    # Records the KYC level from your own verification (sourceRef: your KYC session id).
    def update_kyc_level(end_user_id, request, idempotency_key: nil)
      @invoker.data('updateKycLevel', params: { 'endUserId' => end_user_id }, body: request, idempotency_key: idempotency_key)
    end

    # Limit usage per operation type; operation_type and currency narrow the answer.
    def get_limits(end_user_id, operation_type: nil, currency: nil)
      @invoker.data('getLimits', params: { 'endUserId' => end_user_id },
                                 query: RouteRequest.compact('operationType' => operation_type, 'currency' => currency))
    end

    def create_wallet(end_user_id, name: nil, currencies: nil, idempotency_key: nil)
      @invoker.data('createWallet', params: { 'endUserId' => end_user_id },
                                    body: RouteRequest.compact('name' => name, 'currencies' => currencies), idempotency_key: idempotency_key)
    end

    # Opens a hosted page where the end user saves a funding card (wallet:enduser:manage, Idempotency-Key required).
    # buyer and billingAddress are required as on the card top-up; returnUrl (https, at most 2048, no fragment) and
    # shippingAddress are optional. Answer: setupId, endUserId, status, url, expiresAt (30 minutes), cardId, card,
    # alreadySaved, failureReason, createdAt, completedAt. The result also arrives as wallet.funding_card.added /
    # wallet.funding_card.failed.
    def start_funding_card_setup(end_user_id, request, idempotency_key: nil)
      route = WALLET_ROUTES.fetch('startFundingCardSetup')
      body = RouteRequest.fields!(request || {}, route['required'], route['optional'], 'startFundingCardSetup')
      OrderDetails.check!(body, 'A wallet funding card setup', basket: false)
      @invoker.data('startFundingCardSetup', params: { 'endUserId' => end_user_id }, body: body, idempotency_key: idempotency_key)
    end

    # The state of a funding card setup (same shape as the start answer).
    def get_funding_card_setup(end_user_id, setup_id)
      @invoker.data('getFundingCardSetup', params: { 'endUserId' => end_user_id, 'setupId' => setup_id })
    end

    # The saved funding cards: { items: [{ id, name, maskedNumber, lastFour, expireMonth, expireYear, brand, bankName,
    # createdAt }], cardStorageEnabled }.
    def list_funding_cards(end_user_id)
      @invoker.data('listFundingCards', params: { 'endUserId' => end_user_id })
    end

    # Removes a saved funding card (wallet:enduser:manage): { deleted: true }.
    def delete_funding_card(end_user_id, card_id)
      @invoker.data('deleteFundingCard', params: { 'endUserId' => end_user_id, 'cardId' => card_id })
    end
  end

  # wallet.wallets
  class WalletAccounts
    def initialize(invoker)
      @invoker = invoker
    end

    # Adds a currency account to a wallet.
    def create_account(wallet_id, currency, idempotency_key: nil)
      @invoker.data('createWalletAccount', params: { 'walletId' => wallet_id }, body: { 'currency' => currency }, idempotency_key: idempotency_key)
    end

    # Resolves a wallet number or phone to { exists, walletNo, maskedName } before a transfer.
    def lookup(request)
      @invoker.data('lookupWallet', body: request)
    end
  end

  # wallet.deposits: bank transfer details an end user pays into to top up.
  class WalletDeposits
    def initialize(invoker)
      @invoker = invoker
    end

    def list_instructions(end_user_id)
      @invoker.data('listDepositInstructions', params: { 'endUserId' => end_user_id })
    end

    def create_instruction(end_user_id, wallet_account_id: nil, currency: nil)
      @invoker.data('createDepositInstruction', params: { 'endUserId' => end_user_id },
                                                body: RouteRequest.compact('walletAccountId' => wallet_account_id, 'currency' => currency))
    end

    # Test only: books an incoming bank transfer as the bank rail would.
    def simulate_inbound_credit(request)
      @invoker.data('simulateInboundCredit', body: request)
    end
  end

  # wallet.corporate
  class WalletCorporate
    def initialize(invoker)
      @invoker = invoker
    end

    def create(request, idempotency_key: nil)
      @invoker.data('createCorporateAccount', body: request, idempotency_key: idempotency_key)
    end

    def list(**filters)
      @invoker.page('listCorporateAccounts', query: filters)
    end

    def iterate(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list(**query) }
    end

    # Imports up to 1000 employees at once; all or nothing (a 422 writes nothing). rows: [{ phone, ... }].
    def import_employees(corporate_account_id, rows, idempotency_key: nil)
      @invoker.data('importCorporateEmployees', params: { 'corporateAccountId' => corporate_account_id }, body: { 'rows' => rows },
                                                idempotency_key: idempotency_key)
    end

    def offboard_employees(corporate_account_id, rows, reason: nil, idempotency_key: nil)
      @invoker.data('offboardCorporateEmployees', params: { 'corporateAccountId' => corporate_account_id },
                                                  body: RouteRequest.compact('rows' => rows, 'reason' => reason), idempotency_key: idempotency_key)
    end
  end

  # wallet.fees
  class WalletFees
    def initialize(invoker)
      @invoker = invoker
    end

    # The fee, tax and total charge an operation would cost, and why. Optional endUserId, rail,
    # recipientType, merchantEndUserId apply the customer's fee rules; the answer adds appliedRuleKey,
    # appliedRuleName, resultKind (WalletFeeResultKind), tariffFee, clamp, allowance and, with endUserId,
    # a signed feeQuoteToken to send back when starting the operation.
    #
    # Card spending (operationType CARD_AUTH): the optional merchantCode (4 digits), spendRegion
    # (WalletFeeSpendRegion) and cardEntryMode (WalletFeeCardEntryMode) give the fee a real card spend
    # would be charged; a field left out counts as not provided with the spend. With another
    # operationType the gateway refuses them (400 WALLET_VALIDATION).
    #
    # Card top-up (TOPUP_CARD): amountTooLow is true when fee + tax is not less than the amount; starting
    # that top-up is refused (422 WalletFeeErrorCode::TOPUP_AMOUNT_TOO_LOW, the card is not charged).
    def quote(request)
      @invoker.data('quoteFees', body: request)
    end
  end

  # wallet.transfers: money moves in two steps. initiate_* reserves the limit and answers
  # { operationId, integrityHash, nonce, otpRequired, ... }; complete_* with the same integrityHash and
  # nonce (and the OTP when otpRequired) commits it. Quote first to show the fee; send its feeQuoteToken
  # back to initiate_* to hold that fee (scheduleVersionId keeps working; a refusal because the fee changed:
  # WalletFeeErrorCode.requote_required?). complete_* puts operationId in the body itself.
  class WalletTransfers
    def initialize(invoker)
      @invoker = invoker
    end

    def quote_w2w(request)
      @invoker.data('quoteW2W', body: request)
    end

    def initiate_w2w(request, idempotency_key: nil)
      @invoker.data('initiateW2W', body: request, idempotency_key: idempotency_key)
    end

    def complete_w2w(operation_id, request, idempotency_key: nil)
      complete('completeW2W', operation_id, request, idempotency_key)
    end

    # Sends the code of a W2W transfer again (endUserId; optional otpDestination, locale; no Idempotency-Key). Only for
    # a transfer started with the merchant API that is still waiting for the code; the channel and the destination stay
    # as on the first send. Refused before resendAvailableAt and after the most sends; the previous code stops working.
    def resend_w2w_otp(operation_id, request)
      @invoker.data('resendW2WOtp', params: { 'operationId' => operation_id }, body: request)
    end

    # Cancels a W2W transfer (endUserId; no Idempotency-Key). Only for a transfer started with the merchant API that is
    # not completed (INITIALIZED, CHALLENGED); a completed or held one is refused (WALLET_OPERATION_STATE_INVALID). The
    # transfer becomes FAILED (failureCode WALLET_TRANSFER_CANCELLED), the reserved limit is released and
    # wallet.transfer.failed is sent; no money moves. A repeat returns the same answer: operationId, status, failureCode.
    def cancel_w2w(operation_id, request)
      @invoker.data('cancelW2W', params: { 'operationId' => operation_id }, body: request)
    end

    def quote_w2_iban(request)
      @invoker.data('quoteW2Iban', body: request)
    end

    def initiate_w2_iban(request, idempotency_key: nil)
      @invoker.data('initiateW2Iban', body: request, idempotency_key: idempotency_key)
    end

    def complete_w2_iban(operation_id, request, idempotency_key: nil)
      complete('completeW2Iban', operation_id, request, idempotency_key)
    end

    private

    def complete(name, operation_id, request, key)
      body = @invoker.with_operation_id(name, operation_id, request)
      @invoker.data(name, params: { 'operationId' => operation_id }, body: body, idempotency_key: key)
    end
  end

  # wallet.withdrawals: to the end user's own bank account, in the same two steps as transfers.
  class WalletWithdrawals
    def initialize(invoker)
      @invoker = invoker
    end

    def quote(request)
      @invoker.data('quoteBankWithdrawal', body: request)
    end

    def initiate(request, idempotency_key: nil)
      @invoker.data('initiateBankWithdrawal', body: request, idempotency_key: idempotency_key)
    end

    def complete(operation_id, request, idempotency_key: nil)
      body = @invoker.with_operation_id('completeBankWithdrawal', operation_id, request)
      @invoker.data('completeBankWithdrawal', params: { 'operationId' => operation_id }, body: body, idempotency_key: idempotency_key)
    end

    # { operation, history }
    def get(operation_id)
      @invoker.data('getWithdrawal', params: { 'operationId' => operation_id })
    end
  end

  # wallet.operations
  class WalletOperations
    def initialize(invoker)
      @invoker = invoker
    end

    # Filters: endUserId, walletAccountId, status, operationType, destinationWalletAccountId,
    # participantWalletAccountId (source OR destination account, one cursor), createdFrom (inclusive) / createdTo
    # (exclusive) ISO 8601, orderRefPrefix (case-sensitive, at most 128), idempotencyKey (the exact key of the request
    # that opened the operation; an empty list: none yet, the request may still be running), limit, cursor.
    def list(**filters)
      @invoker.page('listOperations', query: filters)
    end

    def iterate(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list(**query) }
    end

    # { operation, history }
    def get(operation_id)
      @invoker.data('getOperation', params: { 'operationId' => operation_id })
    end

    def get_receipt(operation_id)
      @invoker.data('getOperationReceipt', params: { 'operationId' => operation_id })
    end
  end

  # wallet.topups
  class WalletTopups
    def initialize(invoker)
      @invoker = invoker
    end

    # Starts a card top-up. Render checkoutFormContent (or follow redirectUrl / threeDsHtml); the wallet is
    # credited when the payment completes (wallet.topup.completed). buyer and billingAddress are required
    # (OrderDetails, no basket), shippingAddress is optional; a missing field raises ConfigurationError
    # naming its path before sending. paymentMethods (CARD, BANK_TRANSFER, OPEN_BANKING, SHOPPING_LOAN; at most 16)
    # only narrows the program's top-up form; a method the form does not offer is a 400. fundingCardId pays with a
    # saved funding card of the credited account's owner (not with the saved* fields: 400; the key also needs
    # wallet:enduser:manage: 403; an unknown or removed card: 404 WALLET_NOT_FOUND); endUserId names the owner
    # (another end user: 400). A new card always goes through 3-D Secure; a saved funding card may be 2D when
    # the POS limits allow it. force3D: true forces 3-D Secure (false: 400). On the form path the answer also
    # carries checkoutToken (the form session), checkoutTokenExpiresAt (ISO-8601; start a new top-up after it),
    # threeDsRequired (true: send the card to payments/form/3d, false: payments/form/2d) and cvcRequired (ask
    # for the CVC unless it is false).
    def start_card(request, idempotency_key: nil)
      route = WALLET_ROUTES.fetch('startCardTopup')
      body = RouteRequest.fields!(request || {}, route['required'], route['optional'], 'startCardTopup')
      OrderDetails.check!(body, 'A wallet card top-up', basket: false)
      @invoker.data('startCardTopup', body: body, idempotency_key: idempotency_key)
    end

    # { operation, history }. A refused top-up carries the bank's reason as operation.declineCode (a normalized key
    # such as INSUFFICIENT_FUNDS; nil otherwise); failureCode stays as it was.
    def get(operation_id)
      @invoker.data('getTopup', params: { 'operationId' => operation_id })
    end

    # Refunds a card top-up to the card. Four eyes: approverPrincipal is required and must differ from
    # requesterPrincipal; binding them to two real people is your approval flow's job.
    def refund(operation_id, request)
      @invoker.data('refundTopup', params: { 'operationId' => operation_id }, body: request)
    end

    # Cash top-up through an agent of the program.
    def agent(request, idempotency_key: nil)
      @invoker.data('agentTopup', body: request, idempotency_key: idempotency_key)
    end

    # The top-up methods of a program: { topupMethods, topupFormMethods }. topupMethods are the methods
    # start_method opens (OPEN_BANKING, REQUEST_TO_PAY, SHOPPING_LOAN; empty when none); topupFormMethods the
    # methods the card top-up form opens (WalletTopupFormMethod; ["CARD"] without a setting).
    # (GET /programs/:programId/topup-methods)
    def get_methods(program_id)
      @invoker.data('getProgramTopupMethods', params: { 'programId' => program_id })
    end

    # Banks the customer can choose for a method top-up: { items: [{ bankCode, bankName }] }, empty when the
    # program does not offer the method. Filters: programId, method (both required). (GET /topups/method/banks)
    def list_method_banks(**filters)
      @invoker.data('listMethodTopupBanks', query: filters)
    end

    # Starts a top-up by open banking, request-to-pay or shopping loan (method). Body: method,
    # creditWalletAccountId, amount, currency; optional returnUrl, bankCode, iban, accountHolderName, buyer,
    # billingAddress, shippingAddress. The idempotency key is required. (POST /topups/method)
    def start_method(request, idempotency_key: nil)
      @invoker.data('startMethodTopup', body: request, idempotency_key: idempotency_key)
    end

    # Shopping-loan top-up: starts the customer's verification (a code is sent). Body: identityNumber, birthDate,
    # phone. (POST /topups/:operationId/loan/verification)
    def start_loan_verification(operation_id, request)
      @invoker.data('startLoanTopupVerification', params: { 'operationId' => operation_id }, body: request)
    end

    # Shopping-loan top-up: sends the started verification's code again (no body): { verificationId, maskedPhone,
    # expiresAt, resendAvailableAt }. Within 60 seconds 429 WALLET_OTP_COOLDOWN (details.retryAfterSeconds); after
    # five codes 429 WALLET_OTP_RESEND_LIMIT. (POST /topups/:operationId/loan/verification/resend)
    def resend_loan_verification(operation_id)
      @invoker.data('resendLoanTopupVerification', params: { 'operationId' => operation_id })
    end

    # Shopping-loan top-up: the loan offers after the code. Body: verificationId, code. (POST
    # /topups/:operationId/loan/offers)
    def get_loan_offers(operation_id, request)
      @invoker.data('getLoanTopupOffers', params: { 'operationId' => operation_id }, body: request)
    end

    # Shopping-loan top-up: starts the chosen offer. Body: offerId; optional consent ({ textId, version,
    # acceptedAt }: the consent text the customer accepted, acceptedAt ISO-8601 with a time zone). The
    # idempotency key is required. Errors of the loan steps: WalletLoanTopupErrorCode.
    # (POST /topups/:operationId/loan/start)
    def start_loan(operation_id, request, idempotency_key: nil)
      @invoker.data('startLoanTopupOffer', params: { 'operationId' => operation_id }, body: request, idempotency_key: idempotency_key)
    end
  end

  # wallet.payments: the end user pays the merchant. The creditor is the wallet terminal bound to the
  # signing key (403 WALLET_TERMINAL_* without one); a businessAccountId in the body is refused.
  class WalletPayments
    def initialize(invoker)
      @invoker = invoker
    end

    # Asks the buyer (by wallet number or phone) to pay; approve it with approve. basketItems is required: what the
    # buyer pays for, line by line (1-200 items, WalletBasketItemFields); the item prices add up to amount.
    # orderDescription (at most 140 characters) is the order title the buyer sees. Optional couponCode and pointsToUse
    # (positive integer string) apply a coupon and loyalty points at payment; the answer adds discountTotal,
    # customerCharge (taken from the buyer's balance) and discounts. The business receives the full amount.
    # priceQuoteId: the quoteId of price_basket (same customer, terminal, basket and amount); the instant discount is
    # taken off what the customer pays.
    def request(request, idempotency_key: nil)
      @invoker.data('requestPayment', body: request, idempotency_key: idempotency_key)
    end

    # Platform payment (POST /payments/platform/buy, key permission wallet:payment:platform): the buyer pays any
    # business wallet of the program, named by the business's own customer id (businessExternalCustomerId, required).
    # The buyer is buyerExternalCustomerId, buyerWalletNo or buyerPhone. Same body as request without cashierRef (400);
    # same answer. Approve with approve; with this permission refund works only on payments started here.
    def platform_buy(request, idempotency_key: nil)
      @invoker.data('requestPlatformPayment', body: request, idempotency_key: idempotency_key)
    end

    # Coupon / points preview at payment: coupon discount, points used and their value, remaining amount and the most
    # points usable. Body: amount, currency; optional buyerWalletNo, buyerPhone, couponCode, pointsToUse (omit it to
    # read only maxUsablePoints). Reserves nothing; fees and tax are not part of it. (POST /payments/quote)
    def quote(request)
      @invoker.data('quotePaymentDiscount', body: request)
    end

    # Instant discount at the till before payment (POST /baskets/price, no Idempotency-Key). Body: amount, currency,
    # basketItems (as for request); optional buyerWalletNo, buyerPhone, paymentCode (read, not consumed),
    # orderDescription. No businessAccountId. Answer: quoteId (2 minutes, single use; nil without an INSTANT
    # campaign), currency, amount, discountTotal, payableAmount, expiresAt, discounts [{ campaignId, amount, lines }].
    # Pass quoteId to request / platform_buy / collect as priceQuoteId.
    def price_basket(request)
      @invoker.data('priceBasket', body: request)
    end

    def approve(operation_id, request, idempotency_key: nil)
      @invoker.data('approvePayment', params: { 'operationId' => operation_id }, body: request, idempotency_key: idempotency_key)
    end

    # Collects with the payment code the buyer shows (customer-presented). basketItems is required, as for request.
    # Optional couponCode applies a coupon at payment; points are chosen by the customer when creating the code
    # (pointsToUse here is refused, 400 WALLET_POINTS_NOT_ACCEPTED). The answer carries discountTotal, customerCharge
    # and discounts. priceQuoteId takes the instant discount of price_basket.
    def collect(request, idempotency_key: nil)
      @invoker.data('collectByCode', body: request, idempotency_key: idempotency_key)
    end

    # { operation, history }; operation carries the basket (WalletBasketItemFields::DETAIL_FIELDS) and the coupon /
    # points discount (discountAmount, discounts).
    def get(operation_id)
      @invoker.data('getPayment', params: { 'operationId' => operation_id })
    end

    # Refunds a completed payment in full or in part. Without amount and items the remaining amount is
    # refunded; items ({ lineNo, amount?, quantity? }) names the returned basket lines. The payment becomes
    # REVERSED with the last refund; currency and orderRef are optional checks. The key is the refund's
    # identity: retry with the same key; a new key is a new refund. The answer adds customerRefundAmount
    # (customerCashAmount to the main balance + customerRewardAmount to the reward balance), discountRefundAmount
    # (the discount's share back to its payer) and totalCustomerRefunded; nil on an older refund.
    def refund(operation_id, request = {}, idempotency_key: nil)
      @invoker.data('refundPayment', params: { 'operationId' => operation_id }, body: request, idempotency_key: idempotency_key)
    end

    def get_commission(business_account_id)
      @invoker.data('getBusinessCommission', params: { 'businessAccountId' => business_account_id })
    end
  end

  # wallet.qr
  class WalletQr
    def initialize(invoker)
      @invoker = invoker
    end

    # Static QR codes carry no amount; dynamic ones require it. A MERCHANT_DYNAMIC code requires basketItems (and
    # takes orderDescription); the other types refuse a basket.
    def create(request, idempotency_key: nil)
      @invoker.data('createQr', body: request, idempotency_key: idempotency_key)
    end

    def list(**filters)
      @invoker.page('listQr', query: filters)
    end

    def iterate(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list(**query) }
    end

    def get(qr_id)
      @invoker.data('getQr', params: { 'qrId' => qr_id })
    end

    # The QR image as frozen bytes: format svg (the default) or png (WalletQrImageFormat), scale 1–20.
    def image(qr_id, format: nil, scale: nil)
      unless format.nil? || WalletQrImageFormat::ALL.include?(format)
        raise ConfigurationError, "QR image format must be one of #{WalletQrImageFormat::ALL.join(', ')}."
      end
      raise ConfigurationError, 'QR image scale must be an integer 1-20.' unless scale.nil? || (scale.is_a?(Integer) && scale.between?(1, 20))

      @invoker.call('getQrImage', params: { 'qrId' => qr_id }, query: RouteRequest.compact('format' => format, 'scale' => scale))
    end

    def revoke(qr_id)
      @invoker.data('revokeQr', params: { 'qrId' => qr_id })
    end

    # Decodes a scanned QR payload.
    def parse(payload)
      @invoker.data('parseQr', body: { 'payload' => payload })
    end
  end

  # wallet.bulk_payouts: maker-checker. The approver must be a different key than the creator (the
  # principal is the signing key id). Creating needs wallet:bulk:create; submit, approve, process and
  # retry_failed need wallet:bulk:approve.
  class WalletBulkPayouts
    def initialize(invoker)
      @invoker = invoker
    end

    def create(request, idempotency_key: nil)
      @invoker.data('createBulkPayout', body: request, idempotency_key: idempotency_key)
    end

    def list(**filters)
      @invoker.page('listBulkPayouts', query: filters)
    end

    def get(batch_id)
      @invoker.data('getBulkPayout', params: { 'batchId' => batch_id })
    end

    def list_items(batch_id, **filters)
      @invoker.page('listBulkPayoutItems', params: { 'batchId' => batch_id }, query: filters)
    end

    def submit(batch_id)
      @invoker.data('submitBulkPayout', params: { 'batchId' => batch_id })
    end

    # approve: false declines the batch with reason.
    def approve(batch_id, approve: true, reason: nil)
      @invoker.data('approveBulkPayout', params: { 'batchId' => batch_id }, body: RouteRequest.compact('approve' => approve, 'reason' => reason))
    end

    def reject(batch_id, reason: nil)
      @invoker.data('rejectBulkPayout', params: { 'batchId' => batch_id }, body: RouteRequest.compact('reason' => reason))
    end

    def process(batch_id)
      @invoker.data('processBulkPayout', params: { 'batchId' => batch_id })
    end

    def retry_failed(batch_id)
      @invoker.data('retryFailedBulkPayout', params: { 'batchId' => batch_id })
    end
  end
end
