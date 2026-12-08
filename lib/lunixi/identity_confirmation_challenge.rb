# frozen_string_literal: true

require 'base64'
require 'digest'
require 'openssl'

module Lunixi
  # The derived challenge of a reservation confirmation (IdentityAgents#create_reservation_confirmation_challenge),
  # checked on your side. Same rules as the Node SDK verifyConfirmationChallenge.
  #
  #   contextDigest = lowercase hex of SHA-256 over the UTF-8 canonical JSON of context (keys sorted, no whitespace:
  #                   the canonical JSON of argumentsDigest; the context holds only strings, nil and the integer v)
  #   challenge     = base64url (no padding) of SHA-256(serverNonce bytes (32) || contextDigest bytes (32))
  #
  # ConfirmationChallenge.verify(answer) recomputes both from the answer's serverNonce and context and compares them
  # with its contextDigest and challenge in constant time. true means the challenge your user signs with the passkey is
  # bound to exactly this context. It does not say the context is the one you expected: compare context with your own
  # call as well (reservation id, amount, currency, action, arguments digest).
  module ConfirmationChallenge
    SERVER_NONCE = /\A[A-Za-z0-9_-]{43}\z/
    CONTEXT_DIGEST = /\A[0-9a-f]{64}\z/
    CHALLENGE = /\A[A-Za-z0-9_-]{43}\z/
    NONCE_BYTES = 32

    module_function

    # contextDigest of a confirmation context (a Hash with String or Symbol keys). Raises ConfigurationError for a
    # value that is not a Hash or that canonical JSON cannot encode.
    def context_digest(context)
      raise ConfigurationError, 'ConfirmationChallenge.context_digest takes the context Hash of the challenge answer.' unless context.is_a?(Hash)

      Digest::SHA256.hexdigest(IdentityArgumentsDigest.canonical(context))
    end

    # challenge derived from a server nonce (base64url of 32 bytes) and a context digest (64 lowercase hex). Raises
    # ConfigurationError for a malformed input (the message never contains the value).
    def derive(server_nonce, context_digest)
      nonce = nonce_bytes(server_nonce)
      raise ConfigurationError, 'serverNonce must be the base64url of 32 bytes.' if nonce.nil?
      unless context_digest.is_a?(String) && context_digest.match?(CONTEXT_DIGEST)
        raise ConfigurationError, 'contextDigest must be 64 lowercase hex characters.'
      end

      challenge_of(nonce, context_digest)
    end

    # true when challenge is derived from serverNonce and the digest of context, and contextDigest (when present) is
    # that digest. answer: the answer of create_reservation_confirmation_challenge as returned (String or Symbol
    # keys). Malformed members, a context whose typ is not agent_confirmation_context or whose v is not 1, or an
    # answer without serverNonce / context (a challenge that is not derived) answer false. Raises ConfigurationError
    # only when answer is not a Hash.
    def verify(answer)
      raise ConfigurationError, 'ConfirmationChallenge.verify takes the challenge answer Hash.' unless answer.is_a?(Hash)

      verify_answer(answer)
    end

    # verify for an answer Hash: a malformed member (including one canonical JSON cannot encode) answers false.
    def verify_answer(answer)
      nonce = nonce_bytes(member(answer, 'serverNonce'))
      context = member(answer, 'context')
      return false if nonce.nil? || !verifiable?(context)

      challenge = member(answer, 'challenge')
      return false unless challenge.is_a?(String) && challenge.match?(CHALLENGE)

      given = member(answer, 'contextDigest')
      return false unless given.nil? || (given.is_a?(String) && given.match?(CONTEXT_DIGEST))

      digest = Digest::SHA256.hexdigest(IdentityArgumentsDigest.canonical(context))
      digest_matches = given.nil? || OpenSSL.fixed_length_secure_compare(digest, given)
      challenge_matches = OpenSSL.fixed_length_secure_compare(challenge_of(nonce, digest), challenge)
      digest_matches && challenge_matches
    rescue ConfigurationError, EncodingError, ArgumentError
      false
    end

    def member(hash, key)
      hash.key?(key) ? hash[key] : hash[key.to_sym]
    end

    def verifiable?(context)
      return false unless context.is_a?(Hash) && context.keys.all? { |key| key.is_a?(String) || key.is_a?(Symbol) }

      version = member(context, 'v')
      return false unless member(context, 'typ') == IDENTITY_AGENT_CONFIRMATION_CONTEXT_TYPE
      return false unless version.is_a?(Integer) && version == IDENTITY_AGENT_CONFIRMATION_CONTEXT_VERSION

      context.all? { |key, value| key.to_s == 'v' || value.nil? || value.is_a?(String) }
    end

    def nonce_bytes(server_nonce)
      return nil unless server_nonce.is_a?(String) && server_nonce.match?(SERVER_NONCE)

      bytes = Base64.urlsafe_decode64(server_nonce)
      return nil unless bytes.bytesize == NONCE_BYTES && Base64.urlsafe_encode64(bytes, padding: false) == server_nonce

      bytes
    rescue ArgumentError
      nil
    end

    def challenge_of(nonce, context_digest)
      Base64.urlsafe_encode64(Digest::SHA256.digest(nonce + [context_digest].pack('H*')), padding: false)
    end
  end
end
