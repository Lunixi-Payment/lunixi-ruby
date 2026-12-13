# frozen_string_literal: true

require 'securerandom'
require 'time'

module Lunixi
  # Thread-safe server-side gateway client. Responses retain the gateway envelope.
  class Client # rubocop:disable Metrics/ClassLength -- one entry point for every product client and the one request pipeline
    AUTH_PATH = '/api/v1/auth/token'
    METHODS = %w[GET HEAD POST PUT PATCH DELETE].freeze
    ACCEPT_JSON = 'application/json'
    # The customer-portal link routes of subscriptions live under the panel API.
    PANEL_PORTAL_PATH = %r{\A/api/panel/v1/subscriptions/portal(?:/|\z)}
    # A caller-supplied bearer token (the wallet customer session's access token).
    BEARER_TOKEN = %r{\A[A-Za-z0-9_.:~+/=-]{1,8192}\z}
    attr_reader :payments, :fraud, :reference, :payment_links, :physical_pos, :physical_pos_management, :wallet, :bank_connect, :sanction,
                :insurance, :subscriptions, :kyc, :identity, :marketplace

    def initialize(base_url:, key_id:, private_key:, timeout: 30, max_retries: 2, transport: nil,
                   clock: -> { Time.now.utc }, sleeper: ->(seconds) { sleep(seconds) }, ca_file: nil)
      @origin = validate_origin(base_url)
      raise ConfigurationError, 'Invalid key id' unless key_id.is_a?(String) && key_id.match?(/\A[a-zA-Z0-9_.:-]{1,200}\z/)
      raise ConfigurationError, 'timeout must be between 1 and 120 seconds' unless timeout.is_a?(Numeric) && timeout.between?(1, 120)
      raise ConfigurationError, 'max_retries must be between 0 and 3' unless max_retries.is_a?(Integer) && max_retries.between?(0, 3)

      @key_id = key_id.dup.freeze
      @signer = Signer.new(private_key)
      @transport = transport || NetHttpTransport.new(timeout: timeout, ca_file: ca_file)
      @max_retries = max_retries
      @clock = clock
      @sleeper = sleeper
      @token_mutex = Mutex.new
      @token = nil
      @token_expires_at = Time.at(0)
      @payments = Payments.new(self)
      @fraud = Fraud.new(self)
      @reference = Reference.new(self)
      @payment_links = PaymentLinks.new(self, storage_transport: @transport)
      physical_pos_gateway = PhysicalPosGateway.new(self, max_retries: max_retries, backoff: ->(attempt) { pause(attempt, {}) })
      @physical_pos = PhysicalPos.new(physical_pos_gateway)
      @physical_pos_management = PhysicalPosManagement.new(physical_pos_gateway)
      @wallet = Wallet.new(self, clock: @clock, sleeper: @sleeper)
      @bank_connect = BankConnect.new(self, max_retries: max_retries, backoff: ->(attempt) { pause(attempt, {}) })
      # The transport also carries the bulk screening file part PUTs to storage, outside Client#request.
      @sanction = Sanction.new(self, storage_transport: @transport)
      @insurance = Insurance.new(self)
      @subscriptions = Subscriptions.new(self)
      @kyc = Kyc.new(self)
      @identity = Identity.new(self)
      @marketplace = Marketplace.new(self)
    end

    # Advanced, signed transport for other documented gateway surfaces. It does
    # not invent field schemas, interpret financial results or retry an unsafe POST. With binary: true a
    # 2xx body is returned as frozen bytes; accept: names the media types the endpoint answers with.
    # max_retries: lowers the client's retry budget for this call (0 sends a single attempt).
    # actor_id is sent as X-Actor-Id: the person in your organization acting, on endpoints that record a
    # person's action (validated by the operation that needs it).
    # bearer: sends that token as Authorization: Bearer instead of the merchant access token (the wallet
    # customer session of the portal routes, which are signed as well); with bearer: a 401 is raised, never
    # answered by minting a merchant token. reauth: false turns the 401 re-authentication off (routes where
    # a 401 is a verdict on the request, not on the token). end_user_ip: is sent as X-Lunixi-End-User-Ip (a
    # signal only; not signed).
    def request(method, path, body: nil, query: {}, idempotency_key: nil, signed: true, binary: false, accept: ACCEPT_JSON, # rubocop:disable Metrics/ParameterLists -- transport options are keyword arguments
                max_retries: nil, actor_id: nil, bearer: nil, reauth: true, end_user_ip: nil)
      method = method.to_s.upcase
      raise ConfigurationError, 'Unsupported HTTP method' unless METHODS.include?(method)
      raise ConfigurationError, 'GET and HEAD cannot have a body' if %w[GET HEAD].include?(method) && !body.nil?
      raise ConfigurationError, 'Invalid Accept header' unless accept.is_a?(String) && accept.match?(%r{\A[a-z0-9.+/*-]+(?:, ?[a-z0-9.+/*-]+)*\z})

      retries = retry_budget(max_retries)
      path = safe_path(path, query)
      key = request_idempotency_key(path, idempotency_key) if idempotency_key
      Money.validate_operation_amount(path, body)
      if Money.fiat_route?(path)
        Money.validate_fields(body)
        Money.validate_fields(query)
      end
      bytes = body.nil? ? nil : JsonBody.dump(body)
      raise ConfigurationError, 'Request body exceeds the size limit' if bytes && bytes.bytesize > 1024 * 1024

      perform_request(method, path, bytes, key, signed, binary, accept, retries, request_extra(actor_id, bearer, reauth, end_user_ip))
    end

    # Validates caller-owned durable keys; a generated key on every retry is unsafe.
    def self.idempotency_key!(key)
      unless key.is_a?(String) && key.match?(/\A[\x21-\x7e]{16,128}\z/)
        raise ConfigurationError, 'Idempotency key must be 16–128 printable ASCII characters without spaces'
      end

      key.dup.freeze
    end

    def inspect
      '#<Lunixi::Client credentials=[REDACTED]>'
    end

    private

    # Physical POS, bank-connect and insurance routes take 8–200 printable ASCII characters (sent as
    # given); wallet routes 1–128 characters without control characters; subscription, KYC, identity and
    # marketplace routes any non-empty key without control characters (sent trimmed).
    def request_idempotency_key(path, key)
      return PhysicalPosIdentifiers.idempotency_key!(key) if path.match?(PhysicalPosRequest::ROUTE)
      return RouteRequest.printable_idempotency_key!(key) if path.match?(RouteRequest::PRINTABLE_KEY_ROUTE)
      return WalletInvoker.idempotency_key!(key) if path.match?(WalletInvoker::ROUTE) || path.match?(WalletPortal::ROUTE)
      return RouteTable.idempotency_key!(key) if path.match?(RouteTable::KEY_ROUTE)
      return Sanction.screening_key!(key) if path.match?(Sanction::SCREENING_ROUTE)

      self.class.idempotency_key!(key)
    end

    def request_extra(actor_id, bearer, reauth, end_user_ip)
      raise ConfigurationError, 'Invalid X-Actor-Id' unless actor_id.nil? || actor_id.match?(/\A[A-Za-z0-9._@+-]{1,64}\z/)
      raise ConfigurationError, 'Invalid bearer token' unless bearer.nil? || (bearer.is_a?(String) && bearer.match?(BEARER_TOKEN))

      { actor_id: actor_id, bearer: bearer, reauth: reauth != false, end_user_ip: end_user_ip.nil? ? nil : WalletRules.end_user_ip!(end_user_ip) }
    end

    def retry_budget(max_retries)
      return @max_retries if max_retries.nil?
      raise ConfigurationError, "max_retries must be between 0 and #{@max_retries}" unless max_retries.is_a?(Integer) && max_retries.between?(0, @max_retries)

      max_retries
    end

    # extra: actor_id, bearer, reauth, end_user_ip (see #request).
    def perform_request(method, path, bytes, key, signed, binary, accept, max_retries, extra = {})
      safe_to_retry = %w[GET HEAD].include?(method) || !key.nil?
      bearer = extra[:bearer]
      reauth = extra.fetch(:reauth, true) && bearer.nil?
      retries = 0
      reauthenticated = false
      loop do
        token = bearer || access_token
        response = transmit(method, path, bytes, key, token, signed, accept, extra)
        if response.status == 401 && !reauthenticated && safe_to_retry && reauth
          invalidate_token(token)
          reauthenticated = true
          next
        end
        if retryable_response?(response, safe_to_retry, retries, max_retries)
          pause(retries, response.headers)
          retries += 1
          next
        end
        return decode_response(response, binary: binary, fiat: Money.fiat_route?(path), running_split: method == 'POST' && path == '/api/v1/payments/split')
      rescue TransportError
        raise unless safe_to_retry && retries < max_retries

        pause(retries, {})
        retries += 1
      end
    end

    def retryable_response?(response, safe_to_retry, retries, max_retries)
      [429, 502, 503, 504].include?(response.status) && safe_to_retry && retries < max_retries
    end

    def validate_origin(value)
      uri = URI.parse(value)
      unless uri.is_a?(URI::HTTPS) && uri.host && !uri.userinfo && !uri.query && !uri.fragment && ['', '/'].include?(uri.path)
        raise ConfigurationError, 'base_url must be an HTTPS origin without credentials, path, query or fragment'
      end

      value.delete_suffix('/').freeze
    rescue URI::InvalidURIError, TypeError
      raise ConfigurationError, 'Invalid HTTPS gateway origin', cause: nil
    end

    def safe_path(path, query)
      unless path.is_a?(String) && (path.start_with?('/api/v1/') || path.match?(PANEL_PORTAL_PATH) || path.match?(WalletPortal::ROUTE)) &&
             path.match?(%r{\A/[a-zA-Z0-9_~./%-]+\z})
        raise ConfigurationError, 'Only relative /api/v1/ gateway paths (and the subscription and wallet portal routes) are accepted'
      end

      path.split('/').each do |segment|
        decoded = URI::RFC2396_PARSER.unescape(segment)
        raise ConfigurationError, 'Unsafe gateway path segment' if ['.', '..'].include?(decoded) || decoded.match?(%r{[\\/\x00-\x20\x7f%]})
      end
      encoded = encoded_query(query)
      encoded.empty? ? path : "#{path}?#{encoded}"
    end

    def encoded_query(query)
      raise ConfigurationError, 'Query must be a hash' unless query.is_a?(Hash)

      pairs = query.flat_map do |name, value|
        raise ConfigurationError, 'Invalid query key' unless name.to_s.match?(/\A[a-zA-Z][a-zA-Z0-9_]{0,63}\z/)

        Array(value).map do |entry|
          unless entry.is_a?(String) || entry.is_a?(Integer) || entry == true || entry == false
            raise ConfigurationError, 'Query values must be strings, integers or booleans'
          end
          raise ConfigurationError, 'Query value is too long' if entry.to_s.bytesize > 4096

          [name.to_s, entry.to_s]
        end
      end
      URI.encode_www_form(pairs)
    end

    def signed_headers(method, path, body)
      date = @clock.call.getutc.iso8601
      nonce = SecureRandom.uuid
      digest = Signer.digest(body) unless body.nil?
      headers = { 'X-Key-Id' => @key_id, 'X-Date' => date, 'X-Nonce' => nonce }
      headers['Digest'] = digest if digest
      headers['X-Signature'] = @signer.sign(Signer.canonical(method, path, date, nonce, digest))
      headers
    end

    def transmit(method, path, body, key, token, signed, accept = ACCEPT_JSON, extra = {})
      headers = { 'Accept' => accept, 'User-Agent' => "lunixi-sdk-ruby/#{VERSION}" }
      headers['Authorization'] = "Bearer #{token}" if token
      headers['Content-Type'] = 'application/json' unless body.nil?
      headers['Idempotency-Key'] = key if key
      headers['X-Actor-Id'] = extra[:actor_id] if extra[:actor_id]
      headers['X-Lunixi-End-User-Ip'] = extra[:end_user_ip] if extra[:end_user_ip]
      headers.merge!(signed_headers(method, path, body)) if signed
      response = @transport.call(method: method, uri: URI.parse(@origin + path), headers: headers.freeze, body: body)
      unless response.is_a?(Response) && response.status.is_a?(Integer) && response.headers.is_a?(Hash) && response.body.is_a?(String)
        raise TransportError, 'Transport returned an invalid response'
      end
      raise TransportError, 'Gateway response exceeds the size limit' if response.body.bytesize > NetHttpTransport::MAX_RESPONSE_BYTES
      raise RedirectError, 'Gateway redirects are rejected; credentials were not forwarded' if response.status.between?(300, 399)

      response
    end

    def access_token
      @token_mutex.synchronize do
        return @token if @token && @clock.call < @token_expires_at

        response = transmit('POST', AUTH_PATH, nil, nil, nil, true)
        payload = decode_response(response)
        data = payload['data'].is_a?(Hash) ? payload['data'] : payload
        token = data['access_token'] || data['accessToken']
        ttl = data['expires_in'] || data['expiresIn']
        unless token.is_a?(String) && token.match?(/\A[a-zA-Z0-9_.:-]{1,8192}\z/) && ttl.is_a?(Integer) && ttl.positive? && ttl <= 86_400
          raise AuthenticationError.new(status: 502, code: 'invalid_token_response')
        end

        @token = token.freeze
        @token_expires_at = @clock.call + [ttl - 30, 1].max
        token
      end
    end

    def invalidate_token(previous)
      @token_mutex.synchronize { @token = nil if @token == previous }
    end

    def pause(attempt, headers)
      retry_after = headers['retry-after'] || headers['Retry-After']
      seconds = retry_after.to_s.match?(/\A\d{1,3}\z/) ? [retry_after.to_i, 5].min : [0.1 * (2**attempt), 2].min
      @sleeper.call(seconds)
    end

    def response_payload(response)
      payload = response.body.empty? ? {} : JSON.parse(response.body, max_nesting: 64)
      raise ApiError.new(status: response.status, code: 'invalid_json_response') unless payload.is_a?(Hash)

      payload
    rescue JSON::ParserError
      raise ApiError.new(status: response.status, code: 'invalid_json_response'), cause: nil
    end

    def decode_response(response, binary: false, running_split: false, fiat: false)
      return response.body.b.freeze if binary && response.status.between?(200, 299)

      payload = response_payload(response)
      Money.validate_fields(payload, response: true) if fiat
      return payload if response.status.between?(200, 299)

      error_class = case response.status
                    when 401, 403 then AuthenticationError
                    when 400, 422 then ValidationError
                    when 429 then RateLimitError
                    else ApiError
                    end
      error = error_class.new(status: response.status, code: payload['code'],
                              request_id: response.headers['x-request-id'] || response.headers['X-Request-Id'],
                              retry_after: response.headers['retry-after'], details: payload['details'],
                              reason: fee_requote_reason(payload))
      # Running split sessions are successful protocol responses, not completed payments.
      running = %w[COMPOSING AUTHORIZING AWAITING_3DS AWAITING_ACTION AWAITING_CREDIT_APPROVAL AWAITING_REPLACEMENT_CARD AUTHORIZED CAPTURING]
      return payload if running_split && response.status == 400 && running.include?(payload['code']) && payload.dig('data', 'splitPaymentId').is_a?(String)

      raise error
    end

    # The gateway message is read only to classify this one refusal; it is not kept.
    def fee_requote_reason(payload)
      return nil unless payload['code'] == WalletFeeErrorCode::VALIDATION && payload['message'].is_a?(String)

      WalletFeeErrorCode::REQUOTE_MESSAGE.match?(payload['message']) ? ApiError::REASON_FEE_REQUOTE_REQUIRED : nil
    end
  end
end
