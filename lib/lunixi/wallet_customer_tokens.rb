# frozen_string_literal: true

module Lunixi
  # In-memory token store of the wallet customer session: one process only, for tests and single-process
  # apps. It hands out copies.
  #
  # Token store contract (token_store: of wallet.portal), one record per customer key:
  #
  #   get(customer_key)              -> record Hash or nil
  #   set(customer_key, record)      -> stores the record
  #   delete(customer_key)           -> removes it
  #   with_lock(customer_key) { … }  optional: runs the block while holding a lock that other processes
  #                                  sharing the store respect, and returns its value
  #
  # record = { 'accessToken', 'refreshToken', 'sessionId', 'expiresAt', 'refreshExpiresAt' } (expiresAt /
  # refreshExpiresAt: epoch seconds, Integer). The tokens are secrets: encrypt them at rest. Each portal call
  # and each refresh must also carry the signature of the key that opened the session, so a leaked token
  # alone does not open the wallet; keep them encrypted all the same.
  #
  # Refresh is single-flight per customer key inside this process. Implement with_lock when several
  # processes or servers share the store (Puma workers, Sidekiq, a cluster): a refresh token sent twice
  # revokes the whole session (401 AUTH_REFRESH_REUSED).
  class InMemoryWalletCustomerTokenStore
    def initialize
      @records = {}
      @mutex = Mutex.new
    end

    def get(customer_key)
      @mutex.synchronize { @records[customer_key]&.dup }
    end

    def set(customer_key, record)
      @mutex.synchronize { @records[customer_key] = record.dup }
      nil
    end

    def delete(customer_key)
      @mutex.synchronize { @records.delete(customer_key) }
      nil
    end

    def inspect
      '#<Lunixi::InMemoryWalletCustomerTokenStore>'
    end
  end

  # Hands out a usable access token per customer and refreshes it, one refresh at a time per customer key
  # (every portal client of one Lunixi::Client shares this lock). Not a public API.
  class WalletCustomerTokens
    Code = WalletCustomerSessionErrorCode
    # Codes after which the session cannot be used any more (start a new one).
    SESSION_ENDED_CODES = [Code::SESSION_EXPIRED, Code::REFRESH_INVALID, Code::CUSTOMER_REAUTH_REQUIRED, Code::DEVICE_REVERIFY_REQUIRED].freeze
    BINDING_CODES = [Code::SESSION_BINDING_MISMATCH, Code::SESSION_BINDING_REQUIRED].freeze
    # How long to wait for another process's refresh, in seconds (gateway lock: 5 s).
    REFRESH_IN_PROGRESS_WAITS = [0.25, 0.5, 1.0, 1.5].freeze
    RECORD_KEYS = %w[accessToken refreshToken sessionId expiresAt refreshExpiresAt].freeze

    # One refresh in flight: the first caller runs it, the others wait for its record or its error.
    class Flight
      def initialize
        @mutex = Mutex.new
        @done = ConditionVariable.new
        @finished = false
      end

      def finish(record: nil, error: nil)
        @mutex.synchronize do
          @record = record
          @error = error
          @finished = true
          @done.broadcast
        end
      end

      def wait
        @mutex.synchronize { @done.wait(@mutex) until @finished }
        raise @error if @error

        @record
      end
    end

    # A gateway error of a customer session route or portal call as the typed session error; other errors
    # are returned unchanged. session_ended: true turns any ApiError into WalletCustomerSessionExpiredError.
    def self.typed_error(error, customer_key: nil, session_ended: nil)
      if error.is_a?(WalletCustomerSessionError)
        return customer_key && error.customer_key.nil? ? error.with_customer_key(customer_key) : error
      end
      return error if !error.is_a?(ApiError) || error.is_a?(WalletCustomerSessionNotIssuedError) || error.is_a?(WalletCustomerRevokeIncompleteError)

      fields = { status: error.status, code: error.code, request_id: error.request_id, retry_after: error.retry_after, details: error.details }
      case error.code
      when Code::SESSION_NOT_ISSUED then WalletCustomerSessionNotIssuedError.new(**fields)
      when Code::REVOKE_INCOMPLETE then WalletCustomerRevokeIncompleteError.new(**fields)
      when *BINDING_CODES then WalletCustomerSessionBindingError.new(**fields, customer_key: customer_key, session_ended: false)
      when Code::REFRESH_REUSED then WalletCustomerRefreshReusedError.new(**fields, customer_key: customer_key, session_ended: true)
      else
        ended = SESSION_ENDED_CODES.include?(error.code) || session_ended == true
        ended ? WalletCustomerSessionExpiredError.new(**fields, customer_key: customer_key, session_ended: true) : error
      end
    end

    # The stored record of a complete / refresh answer.
    def self.session_record(issued, previous, now)
      data = issued.is_a?(Hash) ? issued.transform_keys(&:to_s) : {}
      data = data['data'].transform_keys(&:to_s) if data['data'].is_a?(Hash)
      expires_in = data['expiresIn']
      refresh_expires_at = data['refreshExpiresAt']
      unless data['accessToken'].is_a?(String) && data['accessToken'].start_with?('at_cust_') &&
             data['refreshToken'].is_a?(String) && data['refreshToken'].start_with?('at_custr_') &&
             expires_in.is_a?(Numeric) && expires_in.positive? && refresh_expires_at.is_a?(Numeric)
        raise ApiError.new(status: 0, message: 'The customer session answer did not carry customer tokens.')
      end

      { 'accessToken' => data['accessToken'], 'refreshToken' => data['refreshToken'],
        'sessionId' => data['sessionId'].is_a?(String) ? data['sessionId'] : previous&.fetch('sessionId', nil),
        'expiresAt' => now + expires_in.floor, 'refreshExpiresAt' => refresh_expires_at.floor }
    end

    def self.missing_session(customer_key, message = 'No customer session is stored for this customer; start a new session.')
      WalletCustomerSessionExpiredError.new(status: 0, message: message, customer_key: customer_key, session_ended: true)
    end

    # refresher: answers #refresh(refresh_token) (wallet.customer_sessions). clock: Time; sleeper: seconds.
    def initialize(refresher, clock: -> { Time.now.utc }, sleeper: ->(seconds) { sleep(seconds) })
      @refresher = refresher
      @clock = clock
      @sleeper = sleeper
      @lock = Mutex.new
      @inflight = {}
    end

    def now
      @clock.call.to_i
    end

    # The stored record; a missing session is WalletCustomerSessionExpiredError (status 0).
    def read(customer_key, store)
      record = store.get(customer_key)
      raise self.class.missing_session(customer_key) if record.nil?

      record = record.transform_keys(&:to_s) if record.is_a?(Hash)
      unless record.is_a?(Hash) && record['accessToken'].is_a?(String) && record['refreshToken'].is_a?(String) &&
             record['expiresAt'].is_a?(Integer) && record['refreshExpiresAt'].is_a?(Integer)
        raise ConfigurationError, 'token_store.get returned a record without accessToken, refreshToken, expiresAt and refreshExpiresAt.'
      end

      record
    end

    def save(customer_key, store, issued)
      record = self.class.session_record(issued, nil, now)
      store.set(customer_key, record)
      record
    end

    # An access token valid for at least skew_seconds more; refreshed first otherwise.
    def access_token(customer_key, store, skew_seconds)
      record = read(customer_key, store)
      return record['accessToken'] if record['expiresAt'] - skew_seconds > now

      refresh(customer_key, store, record['accessToken']).fetch('accessToken')
    end

    # Refreshes the customer's session once, however many threads ask at the same time. stale_access_token
    # is the token the caller found unusable: when the store already holds another, unexpired one
    # (refreshed meanwhile, here or by another process), that one is used and no refresh is sent.
    def refresh(customer_key, store, stale_access_token)
      flight, leader = @lock.synchronize do
        running = @inflight[customer_key]
        running ? [running, false] : [(@inflight[customer_key] = Flight.new), true]
      end
      return flight.wait unless leader

      outcome = nil
      begin
        record = locked(customer_key, store) { rotate(customer_key, store, stale_access_token) }
        outcome = [record, nil]
        record
      rescue StandardError => e
        outcome = [nil, e]
        raise
      ensure
        @lock.synchronize { @inflight.delete(customer_key) if @inflight[customer_key].equal?(flight) }
        outcome ||= [nil, ConfigurationError.new('The customer session refresh was interrupted; retry.')]
        flight.finish(record: outcome[0], error: outcome[1])
      end
    end

    def inspect
      '#<Lunixi::WalletCustomerTokens>'
    end

    private

    def locked(customer_key, store, &)
      store.respond_to?(:with_lock) ? store.with_lock(customer_key, &) : yield
    end

    def rotate(customer_key, store, stale_access_token)
      current = read(customer_key, store)
      return current if current['accessToken'] != stale_access_token && current['expiresAt'] > now

      if current['refreshExpiresAt'] <= now
        store.delete(customer_key)
        raise self.class.missing_session(customer_key, 'The customer session has expired; start a new session.')
      end
      begin
        issued = @refresher.refresh(current['refreshToken'])
      rescue ApiError => e
        return await_other_refresh(customer_key, store, current['refreshToken'], e) if e.code == Code::REFRESH_IN_PROGRESS

        typed = self.class.typed_error(e, customer_key: customer_key)
        store.delete(customer_key) if typed.is_a?(WalletCustomerSessionError) && typed.session_ended
        raise typed
      end
      record = self.class.session_record(issued, current, now)
      store.set(customer_key, record)
      record
    end

    # Another process holds the gateway's refresh lock for this session. Never re-send the same refresh
    # token (it may already be rotated, which would revoke the session): wait for the other process to
    # store the new tokens.
    def await_other_refresh(customer_key, store, old_refresh_token, error)
      REFRESH_IN_PROGRESS_WAITS.each do |seconds|
        @sleeper.call(seconds)
        record = store.get(customer_key)
        record = record.transform_keys(&:to_s) if record.is_a?(Hash)
        return record if record.is_a?(Hash) && record['refreshToken'] != old_refresh_token && record['expiresAt'].is_a?(Integer) && record['expiresAt'] > now
      end
      raise WalletCustomerSessionError.new(status: error.status, code: error.code, request_id: error.request_id, details: error.details,
                                           message: 'Another refresh of this customer session is in progress; retry shortly.',
                                           customer_key: customer_key, session_ended: false)
    end
  end
end
