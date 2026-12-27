# frozen_string_literal: true

module Lunixi
  # Wallet portal for one customer: /api/portal/v1/wallet/me/* and auth/email-change with the merchant-vouched session stored
  # under customer_key (client.wallet.portal(customer_key:, token_store:)).
  #
  # Every call sends Authorization: Bearer <accessToken> and the Ed25519 signature of this client's key.
  # The access token is refreshed when it expires within refresh_skew_seconds (default 30) or when the
  # gateway answers 401 AUTH_CUSTOMER_SESSION_INVALID (the request is then sent once more with the new
  # token: it was refused before any work was done).
  #
  # Errors: WalletCustomerSessionExpiredError / WalletCustomerRefreshReusedError (session_ended: the stored
  # tokens are deleted; start a new session), WalletCustomerSessionBindingError (signed with another key
  # than the one that opened the session), otherwise the gateway's ApiError.
  #
  # Money moves in two steps as on the merchant API: initiate_w2w / pay_qr return { operationId,
  # integrityHash, nonce, otpRequired, stepUpRequired, … }; when a step-up is required,
  # start_operation_step_up(operation_id, { password: }) sends a code bound to the operation and
  # verify_operation_step_up(operation_id, { challengeId:, code: }) returns the single-use trustedActionToken
  # for complete_w2w / complete_qr_pay. Bodies are taken whole and checked against WALLET_PORTAL_ROUTES (an
  # unknown field is a ConfigurationError, never dropped); they take the wire names (String or Symbol;
  # snake_case works too).
  class WalletPortal
    ROUTE = %r{\A/api/portal/v1/wallet/}
    DEFAULT_REFRESH_SKEW_SECONDS = 30
    CUSTOMER_KEY_MAX = 512

    attr_reader :customer_key, :refresh_skew_seconds, :end_user_ip

    # end_user_ip: sent as X-Lunixi-End-User-Ip on every call of this portal (IPv4 or IPv6, a signal only).
    def initialize(client, tokens, customer_key:, token_store:, refresh_skew_seconds: DEFAULT_REFRESH_SKEW_SECONDS, end_user_ip: nil)
      unless customer_key.is_a?(String) && !customer_key.strip.empty? && customer_key.length <= CUSTOMER_KEY_MAX
        raise ConfigurationError, "customer_key must be a non-empty string of at most #{CUSTOMER_KEY_MAX} characters."
      end
      unless %i[get set delete].all? { |name| token_store.respond_to?(name) }
        raise ConfigurationError, 'token_store must implement get(customer_key), set(customer_key, record) and delete(customer_key).'
      end
      unless refresh_skew_seconds.is_a?(Integer) && refresh_skew_seconds.between?(0, 600)
        raise ConfigurationError, 'refresh_skew_seconds must be an integer 0-600.'
      end

      @client = client
      @tokens = tokens
      @token_store = token_store
      @customer_key = customer_key
      @refresh_skew_seconds = refresh_skew_seconds
      @end_user_ip = end_user_ip.nil? ? nil : WalletRules.end_user_ip!(end_user_ip)
    end

    # The same portal sending the end user's IP (X-Lunixi-End-User-Ip) on every call.
    def with_end_user_ip(end_user_ip)
      self.class.new(@client, @tokens, customer_key: @customer_key, token_store: @token_store,
                                       refresh_skew_seconds: @refresh_skew_seconds, end_user_ip: end_user_ip)
    end

    # Session record

    # Stores the answer of customer_sessions.complete (or of a refresh you made yourself) for this customer.
    # Returns { 'sessionId', 'expiresAt', 'refreshExpiresAt' } (epoch seconds).
    def save_session(issued)
      record = @tokens.save(@customer_key, @token_store, issued)
      record.slice('sessionId', 'expiresAt', 'refreshExpiresAt')
    end

    # True when a session is stored whose refresh token has not expired.
    def has_session? # rubocop:disable Naming/PredicatePrefix -- public portal API (hasSession in every SDK)
      record = @token_store.get(@customer_key)
      record = record.transform_keys(&:to_s) if record.is_a?(Hash)
      record.is_a?(Hash) && record['refreshExpiresAt'].is_a?(Integer) && record['refreshExpiresAt'] > @tokens.now
    end

    # Deletes the stored tokens (your logout). It does not revoke anything at the gateway; revoke this
    # installation's access with wallet.customer_sessions.revoke.
    def forget_session
      @token_store.delete(@customer_key)
      nil
    end

    # Account

    # Identity, program and wallet provisioning state.
    def get_me # rubocop:disable Naming/AccessorMethodName -- portal operation (same name in every SDK)
      data('getMe')
    end

    def get_balances # rubocop:disable Naming/AccessorMethodName -- portal operation (same name in every SDK)
      data('getBalances')
    end

    def list_wallets
      data('listWallets')
    end

    def get_limits(operation_type: nil, currency: nil)
      data('getLimits', query: { 'operationType' => operation_type, 'currency' => currency })
    end

    # Current and effective KYC level and what each level unlocks.
    def get_kyc_level # rubocop:disable Naming/AccessorMethodName -- portal operation (same name in every SDK)
      data('getKycLevel')
    end

    # Operations

    # A Lunixi::ListPage; statuses may be an Array (sent comma-separated).
    def list_operations(**filters)
      RouteResponse.page(send_route('listOperations', query: filters))
    end

    def iterate_operations(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_operations(**query) }
    end

    def get_operation(operation_id)
      data('getOperation', params: { 'operationId' => operation_id })
    end

    def get_operation_receipt(operation_id)
      data('getOperationReceipt', params: { 'operationId' => operation_id })
    end

    # Top-up

    # Card top-up into one of the customer's accounts. Render the answer's form or follow its 3-D Secure
    # redirect; the wallet is credited when the card payment completes.
    def start_card_topup(request, idempotency_key: nil)
      data('startCardTopup', body: request, idempotency_key: idempotency_key)
    end

    def get_topup(operation_id)
      data('getTopup', params: { 'operationId' => operation_id })
    end

    # Wallet-to-wallet transfer

    def quote_w2w(request)
      data('quoteW2W', body: request)
    end

    def initiate_w2w(request, idempotency_key: nil)
      data('initiateW2W', body: request, idempotency_key: idempotency_key)
    end

    # { integrityHash, nonce } from initiate_w2w, plus otpCode and/or trustedActionToken.
    def complete_w2w(operation_id, request, idempotency_key: nil)
      data('completeW2W', params: { 'operationId' => operation_id }, body: request, idempotency_key: idempotency_key)
    end

    # Step-up (wallet password + operation code)

    # Checks the wallet password and sends a code bound to this operation (its amount and beneficiary). The
    # key (8–100 of [A-Za-z0-9_-]) is required. Answer: { requiresOtp, otpPurpose, otpChallengeId,
    # otpExpiresAt, otpCodeLength, otpResendAvailableAt, destinationMasked }.
    # request: { password, locale? }.
    def start_operation_step_up(operation_id, request, idempotency_key: nil)
      data('startOperationStepUp', params: { 'operationId' => operation_id }, body: request, idempotency_key: idempotency_key)
    end

    # request: { challengeId, code }. Answer: { operationId, trustedActionToken, expiresAt }: the token is
    # single-use and short-lived. The route takes no Idempotency-Key (one given is refused).
    def verify_operation_step_up(operation_id, request, idempotency_key: nil)
      data('verifyOperationStepUp', params: { 'operationId' => operation_id }, body: request, idempotency_key: idempotency_key)
    end

    # QR payment

    # Instant discount offer of a business's dynamic QR before paying (a printed static QR is refused). request:
    # { payload, sourceWalletAccountId }. Answer as the merchant price_basket: quoteId, currency, amount,
    # discountTotal, payableAmount, expiresAt, discounts. Pass quoteId to pay_qr as priceQuoteId.
    def price_qr_pay(request)
      data('priceQrPay', body: request)
    end

    # Pays a scanned QR: amount only for a static QR. priceQuoteId (at most 128): the quoteId of price_qr_pay.
    def pay_qr(request, idempotency_key: nil)
      data('payQr', body: request, idempotency_key: idempotency_key)
    end

    # { operationId, integrityHash, nonce } from pay_qr, plus otpCode and/or trustedActionToken.
    def complete_qr_pay(qr_id, request, idempotency_key: nil)
      data('completeQrPay', params: { 'qrId' => qr_id }, body: request, idempotency_key: idempotency_key)
    end

    # Payment code (shown at the till)

    # The plain code is only in this answer; a new code revokes the previous one.
    def mint_payment_code(currency)
      data('mintPaymentCode', body: { 'currency' => currency })
    end

    def revoke_payment_code
      data('revokePaymentCode')
    end

    # Loyalty, cashback, tier

    def list_loyalty_programs
      data('listLoyaltyPrograms')
    end

    def get_loyalty_balance(loyalty_program_id, lot_limit: nil)
      data('getLoyaltyBalance', query: { 'loyaltyProgramId' => loyalty_program_id, 'lotLimit' => lot_limit })
    end

    def get_loyalty_history(loyalty_program_id, limit: nil)
      data('getLoyaltyHistory', query: { 'loyaltyProgramId' => loyalty_program_id, 'limit' => limit })
    end

    # Redeems points into a wallet account. request: { loyaltyProgramId, walletAccountId, points }; the key
    # (8–128 characters) is sent in the body as idempotencyKey.
    def redeem_loyalty_points(request, idempotency_key: nil)
      key = WalletInvoker.idempotency_key!(idempotency_key, 'redeemLoyaltyPoints')
      plain = RouteRequest.wire_hash!(request || {}, 'redeemLoyaltyPoints')
      raise ConfigurationError, 'redeemLoyaltyPoints takes the key as idempotency_key:, not in the body.' if plain.key?('idempotencyKey')

      data('redeemLoyaltyPoints', body: plain.merge('idempotencyKey' => key))
    end

    def get_cashback(limit: nil)
      data('getCashback', query: { 'limit' => limit })
    end

    def get_tier # rubocop:disable Naming/AccessorMethodName -- portal operation (same name in every SDK)
      data('getTier')
    end

    # Phone verification (SMS)

    # Sends a code by SMS to the identity's phone. Answer: { phoneVerified: false, challengeId,
    # destinationMasked, deliveryChannel: 'SMS', expiresAt, codeLength, resendAvailableAt }, or
    # { phoneVerified: true, phoneVerifiedAt } when it is already verified (no code is sent). 503
    # AUTH_OTP_CHANNEL_UNAVAILABLE while the SMS channel is off. The optional key is 16–64 of [A-Za-z0-9_-].
    # request: { locale? } (an empty body is sent as {}).
    def start_phone_verification(request = {}, idempotency_key: nil)
      data('startPhoneVerification', body: request, idempotency_key: idempotency_key)
    end

    # request: { challengeId, code }. Answer: { phoneVerified: true, phoneVerifiedAt }. Only the session that
    # started it can complete it. The route takes no Idempotency-Key (one given is refused).
    def complete_phone_verification(request, idempotency_key: nil)
      data('completePhoneVerification', body: request, idempotency_key: idempotency_key)
    end

    # Wallet e-mail change (wallet password + a code to the current address + a code to the new address)

    # request: { newEmail, password, locale? }; the key (16–64 of [A-Za-z0-9_-]) is required. Answer: the
    # change request (changeId, phase, destinationMasked …); a code goes to the current address.
    def start_email_change(request, idempotency_key: nil)
      data('startEmailChange', body: request, idempotency_key: idempotency_key)
    end

    # The change request: changeId, phase (CURRENT | NEW | COMPLETED | EXPIRED …), masks.
    def get_email_change(change_id)
      data('getEmailChange', params: { 'changeId' => change_id })
    end

    # A new code to the address of the current phase. request: { locale? }.
    def resend_email_change(change_id, request = {}, idempotency_key: nil)
      data('resendEmailChange', params: { 'changeId' => change_id }, body: request, idempotency_key: idempotency_key)
    end

    # The code sent to the current address (6–10 digits). request: { code, locale? }; a code then goes to the
    # new address.
    def verify_current_email_change(change_id, request, idempotency_key: nil)
      data('verifyCurrentEmailChange', params: { 'changeId' => change_id }, body: request, idempotency_key: idempotency_key)
    end

    # The code sent to the new address. request: { code, locale? }. On success (phase COMPLETED,
    # reauthRequired: true) the platform ends the customer's sessions: the stored record is deleted and the
    # customer signs in again (codes now go to the new address).
    def complete_email_change(change_id, request, idempotency_key: nil)
      answer = data('completeEmailChange', params: { 'changeId' => change_id }, body: request, idempotency_key: idempotency_key)
      @token_store.delete(@customer_key) if answer.is_a?(Hash) && answer['reauthRequired'] == true
      answer
    end

    def inspect
      "#<Lunixi::WalletPortal customer_key=#{@customer_key.inspect}>"
    end

    private

    def data(name, **)
      RouteResponse.unwrap(send_route(name, **))
    end

    # Sends one route of WALLET_PORTAL_ROUTES with the customer's bearer token and the client's signature,
    # checked before sending like the merchant wallet routes. A 401 AUTH_CUSTOMER_SESSION_INVALID (access
    # token expired or rotated elsewhere) refreshes once and re-sends; if the fresh token is refused too, the
    # session was revoked: the record is deleted.
    def send_route(name, params: {}, body: nil, query: nil, idempotency_key: nil)
      route = WALLET_PORTAL_ROUTES.fetch(name)
      path = RouteRequest.path!(route['path'], params)
      filters = query.nil? ? {} : WalletRules.query!(name, route, query)
      payload = body_for(name, route, body)
      key = key_for(name, route, idempotency_key)
      token = @tokens.access_token(@customer_key, @token_store, @refresh_skew_seconds)
      attempt = 0
      begin
        @client.request(route['method'], path, body: payload, query: filters, idempotency_key: key, bearer: token, end_user_ip: @end_user_ip)
      rescue ApiError => e
        expired = e.status == 401 && e.code == WalletCustomerSessionErrorCode::CUSTOMER_SESSION_INVALID
        if expired && attempt.zero?
          attempt += 1
          token = @tokens.refresh(@customer_key, @token_store, token).fetch('accessToken')
          retry
        end
        typed = WalletCustomerTokens.typed_error(e, customer_key: @customer_key, session_ended: expired ? true : nil)
        @token_store.delete(@customer_key) if typed.is_a?(WalletCustomerSessionError) && typed.session_ended
        raise typed
      end
    end

    def body_for(name, route, body)
      return nil unless route['method'] == 'POST' && (route.key?('required') || route.key?('optional'))

      plain = RouteRequest.fields!(body || {}, route['required'] || [], route['optional'] || [], name)
      plain = WalletRules.apply!(name, route['rules'], plain) if route['rules']
      (route['passThrough'] || []).each do |field|
        raise ConfigurationError, "#{name}.#{field} must be a Hash." if plain.key?(field) && !plain[field].is_a?(Hash)
      end
      WALLET_PORTAL_AMOUNT_FIELDS.each do |field|
        plain[field] = WalletInvoker.amount!(plain[field], "#{name}.#{field}") if plain.key?(field)
      end
      plain
    end

    def key_for(name, route, key)
      pattern = route['idempotencyKeyPattern']
      return portal_key!(name, key, pattern) if route['idempotencyKey']
      return nil if key.nil?
      raise ConfigurationError, "#{name} does not take an Idempotency-Key." unless route['idempotencyKeyOptional']

      portal_key!(name, key, pattern)
    end

    def portal_key!(name, key, pattern)
      return WalletInvoker.idempotency_key!(key, name) unless pattern

      value = key.is_a?(String) ? key.strip : ''
      raise ConfigurationError, "A stable Idempotency-Key is required for #{name}. Reuse the same key when retrying the same operation." if value.empty?
      raise ConfigurationError, "Idempotency-Key for #{name} has an invalid format." unless value.match?(pattern)

      value
    end
  end
end
