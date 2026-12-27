# frozen_string_literal: true

require_relative 'test_helper'

# Merchant-vouched wallet customer session (wallet.customer_sessions) and the portal BFF client
# (wallet.portal). Ids, tokens and values are synthetic.
class WalletCustomerSessionTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- one test per route contract
  PROGRAM = '10000000-0000-4000-8000-000000000001'
  CHALLENGE = 'b0000000-0000-4000-8000-00000000000b'
  OPERATION = '50000000-0000-4000-8000-000000000005'
  ACCOUNT = '40000000-0000-4000-8000-000000000004'
  QR = '70000000-0000-4000-8000-000000000007'
  LOYALTY = 'c0000000-0000-4000-8000-00000000000c'
  TARGET = { programId: PROGRAM, externalCustomerId: 'cust-1', clientInstanceId: 'wp-7f3c9a1e2b4d' }.freeze
  START = TARGET.merge(clientLabel: 'Mağaza: example.com', locale: 'tr').freeze
  CUSTOMER_KEY = "#{PROGRAM}:cust-1".freeze
  REFRESH_PATH = '/api/v1/wallet/customer-sessions/refresh'

  # A token refresher for WalletCustomerTokens: records the refresh tokens it is sent.
  class FakeRefresher
    attr_reader :sent

    def initialize(&answer)
      @answer = answer
      @sent = []
      @lock = Mutex.new
    end

    def refresh(token)
      @lock.synchronize { @sent << token }
      @answer.call(token)
    end
  end

  # An in-memory store that also implements with_lock.
  class LockingStore < Lunixi::InMemoryWalletCustomerTokenStore
    attr_reader :locks

    def initialize
      super
      @locks = []
    end

    def with_lock(customer_key)
      @locks << customer_key
      yield
    end
  end

  def now
    NOW.to_i
  end

  def issued(rotation, expires_in: 900)
    { 'tokenType' => 'Bearer', 'accessToken' => "at_cust_access_#{rotation}", 'refreshToken' => "at_custr_refresh_#{rotation}",
      'sessionId' => 'cs_session_1', 'expiresIn' => expires_in, 'refreshExpiresAt' => now + (30 * 86_400) }
  end

  def stored(rotation, expires_at: now + 900)
    { 'accessToken' => "at_cust_access_#{rotation}", 'refreshToken' => "at_custr_refresh_#{rotation}", 'sessionId' => 'cs_session_1',
      'expiresAt' => expires_at, 'refreshExpiresAt' => now + (30 * 86_400) }
  end

  def wallet_for(&handler)
    transport = RecordingTransport.new(&handler || ->(_) { response(200, { 'data' => {} }) })
    [client(transport: transport).wallet, transport]
  end

  def refresh?(call)
    call.fetch(:uri).path == REFRESH_PATH
  end

  def bearer(call)
    call.fetch(:headers).fetch('Authorization').delete_prefix('Bearer ')
  end

  # Verifies a request the way the gateway's signature guard does: canonical string = METHOD, request
  # target (path + query), X-Date, X-Nonce and Digest when there is a body.
  def signature_ok?(call)
    headers = call.fetch(:headers)
    body = call.fetch(:body)
    return false if body && headers['Digest'] != Lunixi::Signer.digest(body)

    canonical = Lunixi::Signer.canonical(call.fetch(:method), call.fetch(:uri).request_uri, headers.fetch('X-Date'), headers.fetch('X-Nonce'),
                                         headers['Digest'])
    TEST_KEY.verify(nil, Base64.strict_decode64(headers.fetch('X-Signature')), canonical)
  end

  # Route table

  def test_the_customer_session_routes_match_the_gateway_contract
    routes = Lunixi::WALLET_ROUTES
    start = routes.fetch('startCustomerSession')
    assert_equal ['POST', '/api/v1/wallet/customer-sessions', true], start.values_at('method', 'path', 'idempotencyKey')
    assert_equal %w[programId externalCustomerId clientInstanceId clientLabel locale], start['required']
    assert_equal %w[password], start['optional']
    resend = routes.fetch('resendCustomerSession')
    assert_equal ['/api/v1/wallet/customer-sessions/resend', false, true], resend.values_at('path', 'idempotencyKey', 'idempotencyKeyOptional')
    assert_equal %w[programId externalCustomerId clientInstanceId challengeId], resend['required']
    assert_equal %w[locale], resend['optional']
    complete = routes.fetch('completeCustomerSession')
    assert_equal ['/api/v1/wallet/customer-sessions/complete', true], complete.values_at('path', 'idempotencyKeyOptional')
    assert_equal %w[programId externalCustomerId clientInstanceId challengeId code], complete['required']
    assert_equal %w[newPassword locale], complete['optional']
    refresh = routes.fetch('refreshCustomerSession')
    assert_equal [REFRESH_PATH, false, nil], refresh.values_at('path', 'idempotencyKey', 'idempotencyKeyOptional')
    assert_equal %w[refreshToken], refresh['required']
    revoke = routes.fetch('revokeCustomerSession')
    assert_equal %w[DELETE /api/v1/wallet/customer-sessions], revoke.values_at('method', 'path')
    assert_equal %w[programId externalCustomerId clientInstanceId reason], revoke['query']
    assert_equal %w[programId externalCustomerId clientInstanceId], revoke['requiredQuery']
    assert_nil revoke['required'], 'no body'
    assert_includes routes.fetch('createEndUser')['optional'], 'customerContact'
    assert_equal %w[USER_DELETED WALLET_DETACHED CREDENTIALS_CHANGED], Lunixi::WalletCustomerSessionRevokeReason::ALL
    # K6: no channel parameter anywhere in the customer session surface.
    %w[startCustomerSession resendCustomerSession completeCustomerSession].each do |name|
      fields = routes.fetch(name)['required'] + (routes.fetch(name)['optional'] || [])
      %w[otpChannel channel endUserId customerIdentityId tenantId storeDisplayName].each do |forbidden|
        refute_includes fields, forbidden, "#{name} must not take #{forbidden}"
      end
    end
  end

  def test_the_portal_routes_never_take_an_end_user_id_or_an_otp_channel
    assert_equal 33, Lunixi::WALLET_PORTAL_ROUTES.size
    Lunixi::WALLET_PORTAL_ROUTES.each do |name, route|
      assert route['path'].start_with?('/api/portal/v1/wallet/'), name
      fields = (route['required'] || []) + (route['optional'] || []) + (route['query'] || [])
      %w[endUserId otpChannel otpDestination customerIdentityId].each { |forbidden| refute_includes fields, forbidden, "#{name}: #{forbidden}" }
    end
    routes = Lunixi::WALLET_PORTAL_ROUTES
    assert_equal '/api/portal/v1/wallet/me/operations/:operationId/step-up', routes.fetch('startOperationStepUp')['path']
    assert_equal '/api/portal/v1/wallet/me/operations/:operationId/step-up/verify', routes.fetch('verifyOperationStepUp')['path']
    assert_equal '/api/portal/v1/wallet/me/qr/pay/:qrId/complete', routes.fetch('completeQrPay')['path']
    assert_equal 'DELETE', routes.fetch('revokePaymentCode')['method']
  end

  # Local validation

  def test_customer_session_fields_are_validated_before_anything_is_sent # rubocop:disable Metrics/MethodLength -- one row per refused field
    wallet, transport = wallet_for
    sessions = wallet.customer_sessions
    cases = [
      [-> { sessions.start(START) }, /Idempotency-Key is required/],
      [-> { sessions.start(START.merge(clientLabel: '<script>'), idempotency_key: 'k1') }, /clientLabel has an invalid format/],
      [-> { sessions.start(START.merge(clientLabel: 'a'), idempotency_key: 'k1') }, /clientLabel has an invalid format/],
      [-> { sessions.start(START.merge(clientLabel: '-shop'), idempotency_key: 'k1') }, /clientLabel has an invalid format/],
      [-> { sessions.start(START.merge(clientLabel: "Shop\nexample"), idempotency_key: 'k1') }, /clientLabel has an invalid format/],
      [-> { sessions.start(START.merge(clientLabel: 'Shop "x"'), idempotency_key: 'k1') }, /clientLabel has an invalid format/],
      [-> { sessions.start(START.merge(clientLabel: 'S' * 65), idempotency_key: 'k1') }, /clientLabel has an invalid format/],
      [-> { sessions.start(START.merge(clientInstanceId: 'short'), idempotency_key: 'k1') }, /clientInstanceId has an invalid format/],
      [-> { sessions.start(START.merge(clientInstanceId: '.wp-7f3c9a1e'), idempotency_key: 'k1') }, /clientInstanceId has an invalid format/],
      [-> { sessions.start(START.merge(clientInstanceId: 'wp 7f3c9a1e2b'), idempotency_key: 'k1') }, /clientInstanceId has an invalid format/],
      [-> { sessions.start(START.merge(clientInstanceId: 'w' * 129), idempotency_key: 'k1') }, /clientInstanceId has an invalid format/],
      [-> { sessions.start(START.merge(locale: 'Turkish'), idempotency_key: 'k1') }, /locale has an invalid format/],
      [-> { sessions.start(START.merge(programId: 'not-a-uuid'), idempotency_key: 'k1') }, /programId has an invalid format/],
      [-> { sessions.start(START.merge(externalCustomerId: 'x' * 129), idempotency_key: 'k1') }, /externalCustomerId must be at most 128/],
      [-> { sessions.start(START.merge(password: 'p' * 257), idempotency_key: 'k1') }, /password must be at most 256/],
      [-> { sessions.start(START.merge(otpChannel: 'SMS'), idempotency_key: 'k1') }, /Unknown startCustomerSession field\(s\): otpChannel/],
      [-> { sessions.start(START.merge(endUserId: OPERATION), idempotency_key: 'k1') }, /Unknown startCustomerSession field\(s\): endUserId/],
      [-> { sessions.start(START.merge(storeDisplayName: 'Shop'), idempotency_key: 'k1') }, /field\(s\): storeDisplayName/],
      [-> { sessions.start(START, idempotency_key: 'k1', end_user_ip: 'not-an-ip') }, /end_user_ip/],
      [-> { sessions.resend(TARGET.merge(challengeId: 'abc')) }, /challengeId has an invalid format/],
      [-> { sessions.complete(TARGET.merge(challengeId: CHALLENGE, code: '12a456')) }, /code has an invalid format/],
      [-> { sessions.complete(TARGET.merge(challengeId: CHALLENGE, code: '123')) }, /code has an invalid format/],
      [-> { sessions.complete(TARGET.merge(challengeId: CHALLENGE, code: '12345678901')) }, /code has an invalid format/],
      [-> { sessions.complete(TARGET.merge(challengeId: CHALLENGE, code: 123_456)) }, /code must be a string/],
      [-> { sessions.complete(TARGET.merge(challengeId: CHALLENGE, code: '123456', newPassword: 'short')) }, /newPassword must be at least 8/],
      [-> { sessions.complete(TARGET.merge(challengeId: CHALLENGE)) }, /requires code/],
      [-> { sessions.refresh('at_cust_access_not_refresh') }, /refreshToken has an invalid format/],
      [-> { sessions.refresh('at_custr_x', idempotency_key: 'k1') }, ArgumentError],
      [-> { sessions.revoke({ programId: PROGRAM, externalCustomerId: 'cust-1' }) }, /requires clientInstanceId/],
      [-> { sessions.revoke(TARGET.merge(reason: 'LOGOUT')) }, /reason must be one of USER_DELETED, WALLET_DETACHED, CREDENTIALS_CHANGED/]
    ]
    cases.each do |run, expected|
      if expected.is_a?(Regexp)
        error = assert_raises(Lunixi::ConfigurationError, expected.inspect) { run.call }
        assert_match expected, error.message
      else
        assert_raises(expected) { run.call }
      end
    end
    assert_empty api_calls(transport)
  end

  def test_a_route_without_a_key_refuses_one_and_resend_and_complete_send_one_only_when_given
    wallet, transport = wallet_for
    invoker = Lunixi::WalletInvoker.new(client(transport: transport))
    assert_raises(Lunixi::ConfigurationError) { invoker.call('refreshCustomerSession', body: { refreshToken: 'at_custr_1' }, idempotency_key: 'k1') }
    wallet.customer_sessions.resend(TARGET.merge(challengeId: CHALLENGE), idempotency_key: 'resend-1')
    wallet.customer_sessions.resend(TARGET.merge(challengeId: CHALLENGE))
    wallet.customer_sessions.complete(TARGET.merge(challengeId: CHALLENGE, code: '123456'), idempotency_key: 'complete-1')
    calls = api_calls(transport)
    assert_equal(['resend-1', nil, 'complete-1'], calls.map { |call| call[:headers]['Idempotency-Key'] })
  end

  def test_customer_contact_takes_only_an_email_with_an_external_id_and_a_personal_account
    wallet, transport = wallet_for
    base = { programId: PROGRAM, accountType: 'PERSONAL', phone: '+905301234567', externalCustomerId: 'cust-1' }
    cases = [
      [base.merge(customerContact: { email: 'ayse@example.com', phone: '+90' }), /customerContact field\(s\): phone/],
      [base.merge(customerContact: { email: 'not-an-email' }), /customerContact.email/],
      [base.merge(customerContact: { email: "#{'a' * 150}@example.com" }), /customerContact.email/],
      [base.merge(customerContact: 'ayse@example.com'), /customerContact must be a Hash/],
      [base.merge(externalCustomerId: nil, customerContact: { email: 'ayse@example.com' }), /requires externalCustomerId with customerContact/],
      [base.merge(accountType: 'BUSINESS', customerContact: { email: 'ayse@example.com' }), /only with accountType PERSONAL/]
    ]
    cases.each do |request, expected|
      error = assert_raises(Lunixi::ConfigurationError) { wallet.end_users.create(request, idempotency_key: 'eu-1') }
      assert_match expected, error.message
    end
    assert_empty api_calls(transport)
    wallet.end_users.create(base.merge(customer_contact: { email: '  ayse@example.com ' }), idempotency_key: 'eu-1')
    assert_equal({ 'email' => 'ayse@example.com' }, sent_json(api_calls(transport).fetch(0))['customerContact'])
  end

  def test_trimmed_fields_are_sent_trimmed_the_ip_is_a_header_and_revoke_signs_its_query
    wallet, transport = wallet_for
    wallet.customer_sessions.start(START.merge(externalCustomerId: '  cust-1 ', clientLabel: ' Mağaza: example.com '),
                                   idempotency_key: 'start-1', end_user_ip: '2001:db8::1')
    start = api_calls(transport).fetch(0)
    assert_equal 'cust-1', sent_json(start)['externalCustomerId']
    assert_equal 'Mağaza: example.com', sent_json(start)['clientLabel']
    assert_equal '2001:db8::1', start[:headers]['X-Lunixi-End-User-Ip']
    assert_equal 'start-1', start[:headers]['Idempotency-Key']
    wallet.customer_sessions.revoke(TARGET.merge(reason: Lunixi::WalletCustomerSessionRevokeReason::CREDENTIALS_CHANGED))
    revoke = api_calls(transport).fetch(1)
    assert_equal 'DELETE', revoke[:method]
    assert_nil revoke[:body]
    assert_equal '/api/v1/wallet/customer-sessions', revoke[:uri].path
    assert_equal TARGET.transform_keys(&:to_s).merge('reason' => 'CREDENTIALS_CHANGED'), URI.decode_www_form(revoke[:uri].query).to_h
    api_calls(transport).each { |call| assert signature_ok?(call), "#{call[:method]} #{call[:uri]}" }
  end

  # Typed errors and no re-sending

  def test_complete_is_sent_once_and_not_issued_is_typed
    wallet, transport = wallet_for { response(503, { 'code' => 'WALLET_CUSTOMER_SESSION_NOT_ISSUED' }, 'retry-after' => '1') }
    error = assert_raises(Lunixi::WalletCustomerSessionNotIssuedError) do
      wallet.customer_sessions.complete(TARGET.merge(challengeId: CHALLENGE, code: '123456'), idempotency_key: 'complete-1')
    end
    assert_equal [503, 'WALLET_CUSTOMER_SESSION_NOT_ISSUED'], [error.status, error.code]
    assert_equal 1, api_calls(transport).size, 'a consumed code is never re-sent, even with max_retries and an Idempotency-Key'
  end

  def test_every_customer_session_call_is_sent_once_after_a_5xx
    wallet, transport = wallet_for { response(503, { 'code' => 'AUTH_SERVICE_UNAVAILABLE' }) }
    sessions = wallet.customer_sessions
    [-> { sessions.start(START, idempotency_key: 'start-1') },
     -> { sessions.resend(TARGET.merge(challengeId: CHALLENGE), idempotency_key: 'resend-1') },
     -> { sessions.complete(TARGET.merge(challengeId: CHALLENGE, code: '123456'), idempotency_key: 'complete-1') },
     -> { sessions.refresh('at_custr_refresh_1') },
     -> { sessions.revoke(TARGET) }].each_with_index do |run, index|
      assert_raises(Lunixi::ApiError) { run.call }
      assert_equal index + 1, api_calls(transport).size, 'no automatic retry'
    end
  end

  def test_revoke_incomplete_is_typed
    wallet, transport = wallet_for { response(503, { 'code' => 'WALLET_CUSTOMER_REVOKE_INCOMPLETE' }) }
    error = assert_raises(Lunixi::WalletCustomerRevokeIncompleteError) { wallet.customer_sessions.revoke(TARGET.merge(reason: 'USER_DELETED')) }
    assert_equal 503, error.status
    assert_equal 1, api_calls(transport).size
  end

  def test_the_error_code_table_carries_only_the_codes_the_gateway_returns
    codes = Lunixi::WalletCustomerSessionErrorCode.constants.map { |name| Lunixi::WalletCustomerSessionErrorCode.const_get(name) }
    %w[AUTH_PASSWORD_POLICY_VIOLATION AUTH_PASSWORD_SETUP_REQUIRED AUTH_PASSWORD_REQUIRED AUTH_PASSWORD_NOT_ALLOWED].each do |removed|
      refute_includes codes, removed
      refute_includes Lunixi::WALLET_CUSTOMER_PASSWORD_POLICY_CODES, removed
    end
    assert_equal 'auth.permission.forbidden', Lunixi::WalletCustomerSessionErrorCode::PERMISSION_FORBIDDEN
    refute_includes codes, 'WALLET_INSUFFICIENT_SCOPE'
    %w[AUTH_CREDENTIAL_BINDING_MISMATCH AUTH_INTERNAL_ERROR AUTH_UPSTREAM_ERROR WALLET_CUSTOMER_REVOKE_INCOMPLETE WALLET_STORE_NAME_UNAVAILABLE
       AUTH_MERCHANT_SESSION_RATE_LIMITED AUTH_CUSTOMER_PASSWORD_REQUIRED AUTH_MERCHANT_SESSION_PASSWORD_NOT_EXPECTED].each do |code|
      assert_includes codes, code
    end
    assert(Lunixi::WALLET_CUSTOMER_PASSWORD_POLICY_CODES.all? { |code| code.start_with?('AUTH_CUSTOMER_PASSWORD_') })
  end

  def test_a_401_on_a_customer_session_route_is_not_answered_by_re_sending
    wallet, transport = wallet_for { response(401, { 'code' => 'AUTH_INVALID_CREDENTIALS' }) }
    error = assert_raises(Lunixi::ApiError) { wallet.customer_sessions.start(START.merge(password: 'wrong-pass'), idempotency_key: 'start-1') }
    assert_equal 'AUTH_INVALID_CREDENTIALS', error.code
    assert_equal 1, api_calls(transport).size
    assert_equal 1, transport.calls.count { |call| call[:uri].path == '/api/v1/auth/token' }, 'no second merchant token for a re-send'
  end

  def test_refresh_errors_are_typed_reuse_ends_the_session_binding_does_not
    reused, reused_transport = wallet_for { response(401, { 'code' => 'AUTH_REFRESH_REUSED' }) }
    error = assert_raises(Lunixi::WalletCustomerRefreshReusedError) { reused.customer_sessions.refresh('at_custr_refresh_1') }
    assert error.session_ended?
    assert_equal 1, api_calls(reused_transport).size, 'a refresh token is never sent twice'
    binding, = wallet_for { response(401, { 'code' => 'AUTH_SESSION_BINDING_MISMATCH' }) }
    error = assert_raises(Lunixi::WalletCustomerSessionBindingError) { binding.customer_sessions.refresh('at_custr_refresh_1') }
    refute error.session_ended?
    network, network_transport = wallet_for { raise Lunixi::TransportError, 'socket hang up' }
    assert_raises(Lunixi::TransportError) { network.customer_sessions.refresh('at_custr_refresh_1') }
    assert_equal 1, api_calls(network_transport).size, 'no retry after a network error: the gateway may have rotated it'
  end

  # Portal: Bearer + signature

  def test_portal_calls_carry_the_customer_bearer_and_the_signature_of_the_same_key
    wallet, transport = wallet_for
    portal = wallet.portal(customer_key: CUSTOMER_KEY, token_store: Lunixi::InMemoryWalletCustomerTokenStore.new)
    portal.save_session(issued(1))
    portal.get_me
    portal.quote_w2w(sourceWalletAccountId: ACCOUNT, destinationWalletNo: '5810763412', amount: '12550', currency: 'TRY')
    portal.get_loyalty_balance(LOYALTY, lot_limit: 10)
    calls = api_calls(transport)
    calls.each do |call|
      assert_equal 'Bearer at_cust_access_1', call[:headers]['Authorization']
      assert_equal 'mk_test_sk_synthetic', call[:headers]['X-Key-Id']
      assert signature_ok?(call), "#{call[:method]} #{call[:uri]}"
    end
    assert_equal '/api/portal/v1/wallet/me', calls[0][:uri].path
    assert calls[1][:headers]['Digest'], 'a body is digested and the digest signed'
    assert_equal "loyaltyProgramId=#{LOYALTY}&lotLimit=10", calls[2][:uri].query
    assert_equal 0, transport.calls.count { |call| call[:uri].path == '/api/v1/auth/token' }, 'no merchant access token for portal calls'
  end

  PORTAL_INVOCATIONS = {
    'getMe' => lambda(&:get_me),
    'getBalances' => lambda(&:get_balances),
    'listWallets' => lambda(&:list_wallets),
    'getLimits' => ->(p) { p.get_limits(operation_type: 'W2W', currency: 'TRY') },
    'getKycLevel' => lambda(&:get_kyc_level),
    'listOperations' => ->(p) { p.list_operations(statuses: %w[COMPLETED FAILED], limit: 20) },
    'getOperation' => ->(p) { p.get_operation(OPERATION) },
    'getOperationReceipt' => ->(p) { p.get_operation_receipt(OPERATION) },
    'startCardTopup' => lambda { |p|
      p.start_card_topup({ creditWalletAccountId: ACCOUNT, amount: '25000', currency: 'TRY', returnUrl: 'https://shop.example/return' },
                         idempotency_key: 'topup-1')
    },
    'getTopup' => ->(p) { p.get_topup(OPERATION) },
    'quoteW2W' => ->(p) { p.quote_w2w(sourceWalletAccountId: ACCOUNT, destinationWalletNo: '5810763412', amount: '12550', currency: 'TRY') },
    'initiateW2W' => lambda { |p|
      p.initiate_w2w({ sourceWalletAccountId: ACCOUNT, destinationWalletNo: '5810763412', amount: '12550', currency: 'TRY', locale: 'tr' },
                     idempotency_key: 'w2w-init-1')
    },
    'completeW2W' => lambda { |p|
      p.complete_w2w(OPERATION, { integrityHash: 'a' * 64, nonce: 'b' * 32, trustedActionToken: 'tat_1' }, idempotency_key: 'w2w-complete-1')
    },
    'startOperationStepUp' => lambda { |p|
      p.start_operation_step_up(OPERATION, { password: 'wallet-pass-2026', locale: 'tr' }, idempotency_key: 'stepup_req_0001')
    },
    'verifyOperationStepUp' => ->(p) { p.verify_operation_step_up(OPERATION, { challengeId: CHALLENGE, code: '123456' }) },
    'priceQrPay' => ->(p) { p.price_qr_pay({ payload: 'LNX1|MERCHANT_DYNAMIC|TRY|sig', sourceWalletAccountId: ACCOUNT }) },
    'payQr' => ->(p) { p.pay_qr({ payload: 'LNX1|P2P_STATIC|TRY|sig', sourceWalletAccountId: ACCOUNT, amount: '7500' }, idempotency_key: 'qr-pay-1') },
    'completeQrPay' => lambda { |p|
      p.complete_qr_pay(QR, { operationId: OPERATION, integrityHash: 'a' * 64, nonce: 'b' * 32, otpCode: '123456' }, idempotency_key: 'qr-complete-1')
    },
    'mintPaymentCode' => ->(p) { p.mint_payment_code('TRY') },
    'revokePaymentCode' => lambda(&:revoke_payment_code),
    'listLoyaltyPrograms' => lambda(&:list_loyalty_programs),
    'getLoyaltyBalance' => ->(p) { p.get_loyalty_balance(LOYALTY) },
    'getLoyaltyHistory' => ->(p) { p.get_loyalty_history(LOYALTY, limit: 50) },
    'redeemLoyaltyPoints' => lambda { |p|
      p.redeem_loyalty_points({ loyaltyProgramId: LOYALTY, walletAccountId: ACCOUNT, points: '500' }, idempotency_key: 'redeem-key-0001')
    },
    'getCashback' => ->(p) { p.get_cashback(limit: 10) },
    'getTier' => lambda(&:get_tier),
    'startPhoneVerification' => ->(p) { p.start_phone_verification({ locale: 'tr' }) },
    'completePhoneVerification' => ->(p) { p.complete_phone_verification({ challengeId: CHALLENGE, code: '483920' }) },
    'startEmailChange' => lambda { |p|
      p.start_email_change({ newEmail: 'new@example.com', password: 'wallet-pass', locale: 'tr' }, idempotency_key: 'email-change-000000042')
    },
    'getEmailChange' => ->(p) { p.get_email_change(CHALLENGE) },
    'resendEmailChange' => ->(p) { p.resend_email_change(CHALLENGE, { locale: 'tr' }) },
    'verifyCurrentEmailChange' => ->(p) { p.verify_current_email_change(CHALLENGE, { code: '111111' }) },
    'completeEmailChange' => ->(p) { p.complete_email_change(CHALLENGE, { code: '222222' }) }
  }.freeze

  def test_every_portal_route_is_reachable_signed_and_keyed_as_its_route_says
    wallet, transport = wallet_for
    portal = wallet.portal(customer_key: CUSTOMER_KEY, token_store: Lunixi::InMemoryWalletCustomerTokenStore.new)
    portal.save_session(issued(1))
    assert_equal Lunixi::WALLET_PORTAL_ROUTES.keys.sort, PORTAL_INVOCATIONS.keys.sort
    PORTAL_INVOCATIONS.each do |name, invoke|
      before = api_calls(transport).size
      invoke.call(portal)
      assert_equal before + 1, api_calls(transport).size, name
      call = api_calls(transport).last
      route = Lunixi::WALLET_PORTAL_ROUTES.fetch(name)
      assert_equal route['method'], call[:method], name
      assert_match Regexp.new("\\A#{route['path'].gsub(/:[A-Za-z]+/, '[^/]+')}\\z"), call[:uri].path, name
      assert_equal route['idempotencyKey'], call[:headers].key?('Idempotency-Key'), "#{name}: Idempotency-Key"
      assert signature_ok?(call), name
      next unless call[:body]

      allowed = (route['required'] || []) + (route['optional'] || [])
      sent_json(call).each_key { |key| assert_includes allowed, key, name }
    end
    list = api_calls(transport).find { |call| call[:uri].path.end_with?('/me/operations') }
    assert_equal 'COMPLETED,FAILED', URI.decode_www_form(list[:uri].query).to_h['statuses']
    redeem = api_calls(transport).find { |call| call[:uri].path.end_with?('/me/loyalty/redeem') }
    assert_equal 'redeem-key-0001', sent_json(redeem)['idempotencyKey'], 'the redeem key travels in the body'
    refute redeem[:headers].key?('Idempotency-Key')
  end

  def test_price_qr_pay_offers_the_instant_discount_and_pay_qr_carries_the_quote
    wallet, transport = wallet_for
    portal = wallet.portal(customer_key: CUSTOMER_KEY, token_store: Lunixi::InMemoryWalletCustomerTokenStore.new)
    portal.save_session(issued(1))
    payload = 'LNX1|MERCHANT_DYNAMIC|TRY|sig'
    portal.price_qr_pay({ payload: payload, sourceWalletAccountId: ACCOUNT })
    portal.pay_qr({ payload: payload, sourceWalletAccountId: ACCOUNT, priceQuoteId: 'q-1' }, idempotency_key: 'qr-pay-1')
    price, pay = api_calls(transport)
    assert_equal ['POST', '/api/portal/v1/wallet/me/qr/pay/price'], [price[:method], price[:uri].path]
    assert_nil price[:headers]['Idempotency-Key']
    assert_equal({ 'payload' => payload, 'sourceWalletAccountId' => ACCOUNT }, sent_json(price))
    assert_equal 'q-1', sent_json(pay)['priceQuoteId']
    assert_raises(Lunixi::ConfigurationError) { portal.price_qr_pay({ payload: payload, sourceWalletAccountId: 'not-a-uuid' }) }
    assert_raises(Lunixi::ConfigurationError) do
      portal.pay_qr({ payload: payload, sourceWalletAccountId: ACCOUNT, priceQuoteId: 'q' * 129 }, idempotency_key: 'qr-pay-2')
    end
    assert_equal 2, api_calls(transport).size
  end

  def test_phone_verification_sends_the_optional_key_only_when_given_and_signs_an_empty_body
    wallet, transport = wallet_for
    portal = wallet.portal(customer_key: CUSTOMER_KEY, token_store: Lunixi::InMemoryWalletCustomerTokenStore.new)
    portal.save_session(issued(1))
    portal.start_phone_verification({}, idempotency_key: 'phone-verify-key-0001')
    portal.start_phone_verification
    calls = api_calls(transport)
    assert_equal '/api/portal/v1/wallet/me/phone-verification/start', calls[0][:uri].path
    assert_equal(['phone-verify-key-0001', nil], calls.map { |call| call[:headers]['Idempotency-Key'] })
    assert_equal '{}', calls[1][:body]
    calls.each do |call|
      assert_equal 'Bearer at_cust_access_1', call[:headers]['Authorization']
      assert signature_ok?(call)
    end
  end

  def test_portal_validation_runs_before_anything_is_sent
    wallet, transport = wallet_for
    portal = wallet.portal(customer_key: CUSTOMER_KEY, token_store: Lunixi::InMemoryWalletCustomerTokenStore.new)
    portal.save_session(issued(1))
    cases = [
      [-> { portal.start_operation_step_up(OPERATION, { password: 'p' }, idempotency_key: 'short') }, /invalid format/],
      [-> { portal.start_operation_step_up(OPERATION, { password: 'p' }, idempotency_key: 'has space 123') }, /invalid format/],
      [-> { portal.start_operation_step_up(OPERATION, { password: 'p' }) }, /Idempotency-Key is required/],
      [-> { portal.start_operation_step_up(OPERATION, { password: 'p', channel: 'SMS' }, idempotency_key: 'stepup_req_0001') }, /field\(s\): channel/],
      [-> { portal.verify_operation_step_up(OPERATION, { challengeId: CHALLENGE, code: '1234' }) }, /code has an invalid format/],
      [-> { portal.verify_operation_step_up(OPERATION, { challengeId: CHALLENGE, code: '123456' }, idempotency_key: 'stepup_req_0001') },
       /does not take an Idempotency-Key/],
      [-> { portal.initiate_w2w({ sourceWalletAccountId: ACCOUNT, amount: '100', currency: 'TRY', otpChannel: 'SMS' }, idempotency_key: 'k1') },
       /field\(s\): otpChannel/],
      [-> { portal.quote_w2w(sourceWalletAccountId: ACCOUNT, amount: 125.5, currency: 'TRY') }, /minor units/],
      [-> { portal.quote_w2w(sourceWalletAccountId: ACCOUNT, amount: '100', currency: 'TRY', destinationWalletNo: '123') },
       /destinationWalletNo has an invalid format/],
      [-> { portal.initiate_w2w({ sourceWalletAccountId: ACCOUNT, amount: '100', currency: 'TRY' }) }, /Idempotency-Key is required/],
      [-> { portal.get_loyalty_balance(nil) }, /requires loyaltyProgramId/],
      [-> { portal.get_loyalty_history(LOYALTY, limit: 201) }, /limit must be an integer/],
      [-> { portal.list_operations(endUserId: 'x') }, /filter\(s\): endUserId/],
      [-> { portal.redeem_loyalty_points({ loyaltyProgramId: LOYALTY, walletAccountId: ACCOUNT, points: '5' }, idempotency_key: 'short') },
       /idempotencyKey must be at least 8/],
      [-> { portal.redeem_loyalty_points({ loyaltyProgramId: LOYALTY, walletAccountId: ACCOUNT, points: '5', note: 'x' }, idempotency_key: 'redeem-key-0001') },
       /field\(s\): note/],
      [-> { portal.start_phone_verification({}, idempotency_key: 'too-short-key') }, /invalid format/],
      [-> { portal.start_phone_verification({ locale: 'Turkish' }) }, /locale has an invalid format/],
      [-> { portal.start_phone_verification({ locale: 'tr', channel: 'EMAIL' }) }, /field\(s\): channel/],
      [-> { portal.complete_phone_verification({ challengeId: CHALLENGE, code: '12' }) }, /code has an invalid format/],
      [-> { portal.complete_phone_verification({ challengeId: CHALLENGE, code: '123456' }, idempotency_key: 'phone-verify-key-0001') },
       /does not take an Idempotency-Key/]
    ]
    cases.each do |run, expected|
      error = assert_raises(Lunixi::ConfigurationError, expected.inspect) { run.call }
      assert_match expected, error.message
    end
    assert_empty api_calls(transport)
  end

  def test_email_change_verifies_both_addresses_then_forgets_the_session
    answers = [{ 'changeId' => CHALLENGE, 'phase' => 'CURRENT' }, { 'changeId' => CHALLENGE, 'phase' => 'NEW' },
               { 'changeId' => CHALLENGE, 'phase' => 'COMPLETED', 'reauthRequired' => true }]
    wallet, transport = wallet_for { response(200, { 'data' => answers.shift }) }
    store = Lunixi::InMemoryWalletCustomerTokenStore.new
    portal = wallet.portal(customer_key: CUSTOMER_KEY, token_store: store, end_user_ip: '203.0.113.7')
    portal.save_session(issued(1))
    portal.start_email_change({ newEmail: 'new@example.com', password: 'wallet-pass', locale: 'tr' }, idempotency_key: 'email-change-000000042')
    portal.verify_current_email_change(CHALLENGE, { code: '111111' })
    done = portal.complete_email_change(CHALLENGE, { code: '222222' })
    start, current, complete = api_calls(transport)
    assert_equal '/api/portal/v1/wallet/auth/email-change', start[:uri].path
    assert_equal 'email-change-000000042', start[:headers]['Idempotency-Key']
    assert_equal({ 'newEmail' => 'new@example.com', 'password' => 'wallet-pass', 'locale' => 'tr' }, sent_json(start))
    assert_equal "/api/portal/v1/wallet/auth/email-change/#{CHALLENGE}/current", current[:uri].path
    assert_equal({ 'code' => '222222' }, sent_json(complete))
    [start, current, complete].each do |call|
      assert_equal 'Bearer at_cust_access_1', call[:headers]['Authorization']
      assert_equal '203.0.113.7', call[:headers]['X-Lunixi-End-User-Ip']
      assert signature_ok?(call)
    end
    assert_equal 'COMPLETED', done['phase']
    assert_nil store.get(CUSTOMER_KEY), 'the platform ended the session: sign in again'
  end

  def test_email_change_and_end_user_ip_are_checked_before_sending
    wallet, transport = wallet_for
    store = Lunixi::InMemoryWalletCustomerTokenStore.new
    portal = wallet.portal(customer_key: CUSTOMER_KEY, token_store: store)
    portal.save_session(issued(1))
    assert_raises(Lunixi::ConfigurationError) { wallet.portal(customer_key: CUSTOMER_KEY, token_store: store, end_user_ip: 'nope') }
    assert_raises(Lunixi::ConfigurationError) { portal.with_end_user_ip('10.0.0.0/8') }
    cases = [
      -> { portal.start_email_change({ newEmail: 'new@example.com', password: 'p' }, idempotency_key: 'short-key') },
      -> { portal.start_email_change({ newEmail: 'new@example.com', password: 'p' }) },
      -> { portal.start_email_change({ newEmail: 'not-an-address', password: 'p' }, idempotency_key: 'email-change-000000042') },
      -> { portal.start_email_change({ newEmail: 'new@example.com', password: 'p', otpChannel: 'SMS' }, idempotency_key: 'email-change-000000042') },
      -> { portal.complete_email_change(CHALLENGE, { code: '1234' }) },
      -> { portal.verify_current_email_change(CHALLENGE, { code: '123456' }, idempotency_key: 'email-change-000000042') }
    ]
    cases.each { |run| assert_raises(Lunixi::ConfigurationError) { run.call } }
    assert_empty api_calls(transport)
    portal.with_end_user_ip(' 2001:db8::7 ').get_me
    assert_equal '2001:db8::7', api_calls(transport).fetch(0)[:headers]['X-Lunixi-End-User-Ip']
  end

  # Token store contract

  def test_token_store_contract_records_copies_missing_sessions_and_malformed_stores
    wallet, transport = wallet_for
    store = Lunixi::InMemoryWalletCustomerTokenStore.new
    assert_raises(Lunixi::ConfigurationError) { wallet.portal(customer_key: '', token_store: store) }
    assert_raises(Lunixi::ConfigurationError) { wallet.portal(customer_key: CUSTOMER_KEY, token_store: Object.new) }
    assert_raises(Lunixi::ConfigurationError) { wallet.portal(customer_key: CUSTOMER_KEY, token_store: store, refresh_skew_seconds: -1) }
    portal = wallet.portal(customer_key: CUSTOMER_KEY, token_store: store)

    refute portal.has_session?
    error = assert_raises(Lunixi::WalletCustomerSessionExpiredError) { portal.get_me }
    assert_equal [0, true, CUSTOMER_KEY], [error.status, error.session_ended?, error.customer_key]
    assert_empty api_calls(transport), 'nothing is sent without a session'

    saved = portal.save_session(issued(1, expires_in: 900))
    assert_equal 'cs_session_1', saved['sessionId']
    record = store.get(CUSTOMER_KEY)
    assert_equal %w[accessToken expiresAt refreshExpiresAt refreshToken sessionId], record.keys.sort
    assert_equal now + 900, record['expiresAt']
    record['accessToken'] = 'tampered'
    assert_equal 'at_cust_access_1', store.get(CUSTOMER_KEY)['accessToken'], 'the in-memory store hands out copies'
    assert portal.has_session?

    assert_raises(Lunixi::ApiError) { portal.save_session(issued(2).merge('accessToken' => 'at_live_x')) }
    assert_raises(Lunixi::ApiError) { portal.save_session(issued(2, expires_in: 0)) }

    portal.forget_session
    assert_nil store.get(CUSTOMER_KEY)

    broken_store = Lunixi::InMemoryWalletCustomerTokenStore.new
    broken_store.set(CUSTOMER_KEY, { 'accessToken' => 'x' })
    assert_raises(Lunixi::ConfigurationError) { wallet.portal(customer_key: CUSTOMER_KEY, token_store: broken_store).get_me }
  end

  # Refresh: single flight, reuse, other processes

  def test_an_expiring_access_token_is_refreshed_once_for_many_concurrent_calls
    rotation = 1
    rotation_lock = Mutex.new
    wallet, transport = wallet_for do |call|
      next response(200, { 'data' => { 'ok' => true } }) unless refresh?(call)

      sleep 0.2
      response(200, { 'data' => issued(rotation_lock.synchronize { rotation += 1 }) })
    end
    store = Lunixi::InMemoryWalletCustomerTokenStore.new
    store.set(CUSTOMER_KEY, stored(1, expires_at: now + 5))
    first = wallet.portal(customer_key: CUSTOMER_KEY, token_store: store)
    second = wallet.portal(customer_key: CUSTOMER_KEY, token_store: store)
    [-> { first.get_me }, -> { first.get_balances }, -> { first.get_tier }, -> { second.get_me }, -> { second.list_wallets }]
      .map { |work| Thread.new(&work) }.each(&:join)
    refreshes = api_calls(transport).select { |call| refresh?(call) }
    assert_equal 1, refreshes.size, 'one refresh per customer, shared by every portal client of the Lunixi::Client'
    assert_equal({ 'refreshToken' => 'at_custr_refresh_1' }, sent_json(refreshes[0]))
    assert_equal 'Bearer at_TEST_synthetic', refreshes[0][:headers]['Authorization'], 'the refresh is a signed merchant call'
    api_calls(transport).reject { |call| refresh?(call) }.each { |call| assert_equal 'at_cust_access_2', bearer(call) }
    assert_equal 'at_custr_refresh_2', store.get(CUSTOMER_KEY)['refreshToken']
  end

  def test_a_401_customer_session_invalid_refreshes_once_and_re_sends_with_the_new_token
    rotation = 1
    wallet, transport = wallet_for do |call|
      if refresh?(call)
        rotation += 1
        next response(200, { 'data' => issued(rotation) })
      end
      next response(401, { 'code' => 'AUTH_CUSTOMER_SESSION_INVALID' }) if bearer(call) == 'at_cust_access_1'

      response(200, { 'data' => { 'id' => 'me' } })
    end
    store = Lunixi::InMemoryWalletCustomerTokenStore.new
    store.set(CUSTOMER_KEY, stored(1))
    assert_equal({ 'id' => 'me' }, wallet.portal(customer_key: CUSTOMER_KEY, token_store: store).get_me)
    assert_equal(%w[at_cust_access_1 refresh at_cust_access_2], api_calls(transport).map { |call| refresh?(call) ? 'refresh' : bearer(call) })
  end

  def test_a_token_still_refused_right_after_a_refresh_ends_the_session_and_deletes_the_record
    wallet, transport = wallet_for do |call|
      refresh?(call) ? response(200, { 'data' => issued(2) }) : response(401, { 'code' => 'AUTH_CUSTOMER_SESSION_INVALID' })
    end
    store = Lunixi::InMemoryWalletCustomerTokenStore.new
    store.set(CUSTOMER_KEY, stored(1))
    error = assert_raises(Lunixi::WalletCustomerSessionExpiredError) { wallet.portal(customer_key: CUSTOMER_KEY, token_store: store).get_me }
    assert error.session_ended?
    assert_equal(1, api_calls(transport).count { |call| refresh?(call) })
    assert_nil store.get(CUSTOMER_KEY)
  end

  def test_refresh_reuse_deletes_the_record_and_a_binding_mismatch_keeps_it
    wallet, transport = wallet_for { |call| refresh?(call) ? response(401, { 'code' => 'AUTH_REFRESH_REUSED' }) : response(200, { 'data' => {} }) }
    store = Lunixi::InMemoryWalletCustomerTokenStore.new
    store.set(CUSTOMER_KEY, stored(1, expires_at: now - 1))
    error = assert_raises(Lunixi::WalletCustomerRefreshReusedError) { wallet.portal(customer_key: CUSTOMER_KEY, token_store: store).get_me }
    assert_equal CUSTOMER_KEY, error.customer_key
    assert_nil store.get(CUSTOMER_KEY)
    assert_equal 1, api_calls(transport).size, 'only the refresh was sent'

    binding, = wallet_for { response(401, { 'code' => 'AUTH_SESSION_BINDING_MISMATCH' }) }
    kept = Lunixi::InMemoryWalletCustomerTokenStore.new
    kept.set(CUSTOMER_KEY, stored(1))
    error = assert_raises(Lunixi::WalletCustomerSessionBindingError) { binding.portal(customer_key: CUSTOMER_KEY, token_store: kept).get_me }
    refute error.session_ended?
    assert_equal 'at_cust_access_1', kept.get(CUSTOMER_KEY)['accessToken'], 'a binding error does not burn the stored session'
  end

  def test_an_expired_refresh_token_is_not_sent_and_the_record_is_deleted
    wallet, transport = wallet_for
    store = Lunixi::InMemoryWalletCustomerTokenStore.new
    store.set(CUSTOMER_KEY, stored(1, expires_at: now - 10).merge('refreshExpiresAt' => now - 1))
    assert_raises(Lunixi::WalletCustomerSessionExpiredError) { wallet.portal(customer_key: CUSTOMER_KEY, token_store: store).get_me }
    assert_empty api_calls(transport)
    assert_nil store.get(CUSTOMER_KEY)
  end

  def test_a_refresh_made_by_another_process_is_picked_up_instead_of_refreshing_again
    refresher = FakeRefresher.new { issued(9) }
    tokens = Lunixi::WalletCustomerTokens.new(refresher, clock: -> { NOW })
    store = Lunixi::InMemoryWalletCustomerTokenStore.new
    store.set(CUSTOMER_KEY, stored(2))
    # The caller still holds token 1 (it read the store before the other process refreshed).
    assert_equal 'at_cust_access_2', tokens.refresh(CUSTOMER_KEY, store, 'at_cust_access_1')['accessToken']
    assert_empty refresher.sent
  end

  def test_refresh_in_progress_waits_for_the_other_refresh_and_never_re_sends_the_refresh_token
    store = Lunixi::InMemoryWalletCustomerTokenStore.new
    store.set(CUSTOMER_KEY, stored(1, expires_at: now - 1))
    refresher = FakeRefresher.new { raise Lunixi::WalletCustomerSessionError.new(status: 409, code: 'AUTH_REFRESH_IN_PROGRESS') }
    waits = []
    sleeper = lambda do |seconds|
      waits << seconds
      store.set(CUSTOMER_KEY, stored(2)) if waits.size == 2 # the other process stored its rotation
    end
    tokens = Lunixi::WalletCustomerTokens.new(refresher, clock: -> { NOW }, sleeper: sleeper)
    assert_equal 'at_cust_access_2', tokens.refresh(CUSTOMER_KEY, store, 'at_cust_access_1')['accessToken']
    assert_equal ['at_custr_refresh_1'], refresher.sent, 'sent once'
    assert_equal [0.25, 0.5], waits

    waits.clear
    stuck = Lunixi::WalletCustomerTokens.new(refresher, clock: -> { NOW }, sleeper: ->(seconds) { waits << seconds })
    store.set(CUSTOMER_KEY, stored(3, expires_at: now - 1))
    error = assert_raises(Lunixi::WalletCustomerSessionError) { stuck.refresh(CUSTOMER_KEY, store, 'at_cust_access_3') }
    assert_equal ['AUTH_REFRESH_IN_PROGRESS', false], [error.code, error.session_ended?]
    assert_equal [0.25, 0.5, 1.0, 1.5], waits
    assert_equal 'at_custr_refresh_3', store.get(CUSTOMER_KEY)['refreshToken'], 'the record is kept'
  end

  def test_a_store_with_with_lock_runs_each_refresh_inside_the_lock
    store = LockingStore.new
    store.set(CUSTOMER_KEY, stored(1, expires_at: now - 1))
    refresher = FakeRefresher.new do
      sleep 0.2
      issued(2)
    end
    tokens = Lunixi::WalletCustomerTokens.new(refresher, clock: -> { NOW })
    results = Array.new(3) { Thread.new { tokens.refresh(CUSTOMER_KEY, store, 'at_cust_access_1') } }.map(&:value)
    assert_equal(%w[at_cust_access_2] * 3, results.map { |record| record['accessToken'] })
    assert_equal [CUSTOMER_KEY], store.locks
    assert_equal ['at_custr_refresh_1'], refresher.sent
  end
end
