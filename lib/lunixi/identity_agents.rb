# frozen_string_literal: true

module Lunixi
  # Answer reading of the agent routes. They can answer HTTP 200 with success: false (a mandate that is not
  # found: code identity.agent_mandate.not_found, meta.statusCode 404); that is raised as an ApiError with
  # that status and code instead of returning an empty value (Node rejectFailure). Not a public API.
  module IdentityAgentResponse
    module_function

    def reject_failure!(response)
      return response unless response.is_a?(Hash) && response['success'] == false

      meta = response['meta'].is_a?(Hash) ? response['meta'] : {}
      status = meta['statusCode'].is_a?(Integer) ? meta['statusCode'] : 0
      message = response['message'].is_a?(String) && !response['message'].empty? ? response['message'] : 'Identity request failed.'
      raise ApiError.new(status: status, code: response['code'], request_id: response['requestId'], message: message)
    end

    def data!(response)
      RouteResponse.unwrap(reject_failure!(response))
    end
  end

  # Agent verification without a browser (POST /api/v1/identity/agents/verify, client.identity.agents). Call
  # it from your server with your API key.
  #
  # The answer is evidence, not an allow / deny decision, and it never starts a payment: your own rule
  # decides. An agent that could not be verified is an answer (agent.classification verification_failed or
  # none), not an error.
  class IdentityAgents
    def initialize(routes)
      @routes = routes
    end

    # Verifies the agent proof that reached your server and checks (optionally debits) an agent mandate.
    # request: { agentProof: { httpSignature: { signature, signatureInput, signatureAgent, method, authority,
    # path, query? } } (or none), surface: 'api' | 'mcp', idempotencyKey, mandateId?, amount?, currency?,
    # subjectRef?, context?: { toolName?, productContext?, recipientRef? }, consume? } (snake_case keys work
    # too). Only an HTTP message signature is accepted as proof; agentProof.botTrust is refused before
    # sending. The idempotency key travels in the body: the same key for a retry of the same request returns
    # the first answer (replayed: true) and the mandate is not debited twice; the same key with another
    # request is 409 identity.agent_verify.idempotency_conflict.
    #
    # Returns { verificationId, snapshotId, surface, agent, mandateConsumption, proof, computedAt, expiresAt,
    # replayed }. proof.token (the signed evidence) is present only when proof.verifiable is true.
    def verify(request)
      body = IdentityAgentRequest.verify_body(request)
      IdentityAgentResponse.data!(@routes.call('verifyAgent', body: body))
    end

    def inspect
      '#<Lunixi::IdentityAgents>'
    end
  end

  # Agent mandates (/api/v1/identity/agent-mandates, client.identity.agent_mandates).
  #
  # A mandate records what a user allowed an agent to do: for which customer (subject.id, stored only as a
  # keyed hash), which agent, the amount limits (minor-unit strings) and the validity window. It is evidence;
  # it does not start or stop a payment. Debiting happens through agents.verify with consume: true. Another
  # merchant's mandate answers as not found (ApiError, status 404, code identity.agent_mandate.not_found).
  class IdentityAgentMandates
    def initialize(routes)
      @routes = routes
    end

    # { subject: { type: 'account', id }, agent: { issuerId, actorId? }, limits: { perTransactionMax,
    # totalMax, currency, maxCount? }, scope?: { productContexts?, recipientRefs? }, validFrom?, validUntil }
    # (a Time or an ISO 8601 String). Returns the mandate; documentJws is present only when
    # documentVerifiable is true.
    def create(request)
      body = IdentityAgentRequest.create_mandate_body(request)
      IdentityAgentResponse.data!(@routes.call('createAgentMandate', body: body))
    end

    # One mandate. Not found (or another merchant's) raises ApiError with status 404 and code
    # identity.agent_mandate.not_found.
    def get(mandate_id)
      params = { 'mandateId' => IdentityAgentRequest.mandate_id!(mandate_id) }
      IdentityAgentResponse.data!(@routes.call('getAgentMandate', params: params))
    end

    # One page, newest first (a Lunixi::ListPage). Filters: limit (1-100), cursor (send next_cursor back
    # unchanged), status (active, revoked, exhausted, expired).
    def list(**filters)
      query = IdentityAgentRequest.mandate_list_query(filters)
      response = IdentityAgentResponse.reject_failure!(@routes.call('listAgentMandates', query: query))
      RouteResponse.cursor_page(response)
    end

    # Every mandate matching the filters, page by page. Without a block it returns an Enumerator.
    def iterate(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list(**query) }
    end

    # Revokes a mandate; revoking a revoked mandate returns it unchanged. reason: at most 256 characters.
    def revoke(mandate_id, reason: nil)
      params = { 'mandateId' => IdentityAgentRequest.mandate_id!(mandate_id) }
      IdentityAgentResponse.data!(@routes.call('revokeAgentMandate', params: params, body: IdentityAgentRequest.revoke_body(reason)))
    end

    def inspect
      '#<Lunixi::IdentityAgentMandates>'
    end
  end
end
