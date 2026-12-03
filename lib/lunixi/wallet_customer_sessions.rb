# frozen_string_literal: true

module Lunixi
  # wallet.customer_sessions: the merchant-vouched customer session (/api/v1/wallet/customer-sessions).
  #
  # The end user must have been created with customerContact (else 409 WALLET_CUSTOMER_NOT_ENROLLED). The
  # code goes to that pinned contact over the channel the platform picks; your signature replaces the
  # password on first activation, never the code. The key needs wallet:customer-session:create and
  # wallet:enduser:read; a missing one is always 403 auth.permission.forbidden.
  #
  # 1. start sends the code and returns { challengeId, destinationMasked, deliveryChannel, expiresAt,
  #    codeLength, resendAvailableAt, passwordSetupRequired, otpPurpose }. An ACTIVE customer sends password
  #    (the wallet password): signing in again, or an end user whose enrollment answered LINKED_EXISTING (an
  #    existing, phone-verified wallet identity; the code then goes to that identity's own address).
  # 2. complete with the code (and newPassword when passwordSetupRequired) returns the tokens. Store them
  #    with wallet.portal(customer_key:, token_store:).save_session(result).
  # 3. refresh rotates them; the portal does it for you, one at a time per customer (a reused refresh token
  #    revokes the session).
  # 4. revoke ends this installation's access (user deleted, wallet detached, credentials changed), not on
  #    logout.
  #
  # end_user_ip: is sent as X-Lunixi-End-User-Ip (a signal only). All five calls are sent once: no automatic
  # retry after a 5xx or a network error (a code must not go out twice, a code or a refresh token must not
  # be burnt), and a 401 is a verdict on the request (wrong password, binding), never answered by re-sending.
  class WalletCustomerSessions
    def initialize(invoker)
      @invoker = invoker
    end

    # Sends the code to the pinned contact. The Idempotency-Key is required.
    def start(request, idempotency_key: nil, end_user_ip: nil)
      send_route('startCustomerSession', body: request, idempotency_key: idempotency_key, end_user_ip: end_user_ip, max_retries: 0)
    end

    # Sends the same challenge's code again (resendAvailableAt tells when). The key is optional.
    def resend(request, idempotency_key: nil, end_user_ip: nil)
      send_route('resendCustomerSession', body: request, idempotency_key: idempotency_key, end_user_ip: end_user_ip, max_retries: 0)
    end

    # Consumes the code. Sent once, never retried by the SDK: the code is consumed on the first answer. 503
    # WALLET_CUSTOMER_SESSION_NOT_ISSUED (WalletCustomerSessionNotIssuedError) = no session was opened;
    # start again.
    def complete(request, idempotency_key: nil, end_user_ip: nil)
      send_route('completeCustomerSession', body: request, idempotency_key: idempotency_key, end_user_ip: end_user_ip, max_retries: 0)
    end

    # Rotates the tokens; signed with the key that opened the session. Sent once: re-sending a refresh
    # token the gateway already rotated revokes the session (WalletCustomerRefreshReusedError). Prefer the
    # portal, which serialises refreshes per customer.
    def refresh(refresh_token, end_user_ip: nil)
      send_route('refreshCustomerSession', body: { 'refreshToken' => refresh_token }, end_user_ip: end_user_ip, max_retries: 0)
    end

    # { revoked: true }. target: programId, externalCustomerId, clientInstanceId and an optional reason
    # (WalletCustomerSessionRevokeReason; the gateway's default is WALLET_DETACHED). Only this installation's
    # device and its sessions are revoked; the wallet link stays. Idempotent: 503
    # WALLET_CUSTOMER_REVOKE_INCOMPLETE (WalletCustomerRevokeIncompleteError) = send the same call again.
    def revoke(target, end_user_ip: nil)
      send_route('revokeCustomerSession', query: target, end_user_ip: end_user_ip, max_retries: 0)
    end

    def inspect
      '#<Lunixi::WalletCustomerSessions>'
    end

    private

    # A customer session route: no 401 re-authentication; typed session errors.
    def send_route(name, **)
      @invoker.data(name, reauth: false, **)
    rescue ApiError => e
      raise WalletCustomerTokens.typed_error(e)
    end
  end
end
