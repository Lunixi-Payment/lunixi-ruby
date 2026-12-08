# frozen_string_literal: true

module Lunixi
  # History import (/api/v1/fraud/history-imports): send up to 13 months of past events, outcome labels, block /
  # trusted list entries and declared customer profiles before going live, so customer history, amount rules and
  # outcome-based checks work from the first decision. Imported rows are not billed and raise no alerts.
  #
  # Writes need the fraud:override permission and actor_id (sent as X-Actor-Id: the person in your organization
  # running the import); reads need fraud:view_decisions. A batch is identified by kind + batchSeq; sending the
  # same batch again returns the stored result (replayed: true). A bad row is rejected with a code (rejections),
  # the rest of the batch is kept.
  class FraudHistoryImports
    PATH = '/api/v1/fraud/history-imports'
    ACTOR_ID = /\A[A-Za-z0-9._@+-]{1,64}\z/
    COUNTERS = %w[received inserted deduplicated rejected].freeze

    def initialize(client)
      @client = client
    end

    # Opens a job (rangeFrom, optional cutoverAt, kinds, label). rangeFrom is at most 13 months before cutoverAt
    # (default: now); timestamps need an explicit offset.
    def create(job, actor_id:, idempotency_key: nil)
      actor = actor!(actor_id)
      body = FraudHistoryImportRequest.create!(job)
      write(PATH, body, actor, idempotency_key)
    end

    # Job status, per-kind counters, imported time range and field coverage.
    def get(job_id)
      RouteResponse.unwrap(@client.request('GET', job_path(job_id), signed: false))
    end

    # Your jobs, newest first (a ListPage). limit is 1-100; pass next_cursor back as cursor.
    def list(limit: nil, cursor: nil, status: nil)
      query = FraudHistoryImportRequest.list_query(limit, cursor, status)
      RouteResponse.page(@client.request('GET', PATH, query: query, signed: false))
    end

    # Rejected rows of a job (your eventId / ref and a code; values are not stored), a ListPage.
    def list_rejections(job_id, limit: nil, cursor: nil)
      path = "#{job_path(job_id)}/rejections"
      query = FraudHistoryImportRequest.rejections_query(limit, cursor)
      RouteResponse.page(@client.request('GET', path, query: query, signed: false))
    end

    # Up to 500 past events in the live event format, before the job's cutoverAt and not before rangeFrom.
    def record_events(job_id, batch_seq, events, actor_id:, idempotency_key: nil)
      record_batch('events', job_id, batch_seq, events, actor_id, idempotency_key)
    end

    # Up to 1,000 outcome labels (HISTORY_IMPORT_LABEL_OUTCOMES), each bound to one of your events by eventId
    # (or the paymentId of an imported event). Needs the labels kind on the job.
    def record_labels(job_id, batch_seq, labels, actor_id:, idempotency_key: nil)
      record_batch('labels', job_id, batch_seq, labels, actor_id, idempotency_key)
    end

    # Up to 1,000 block / trusted list entries; they take effect on live decisions as soon as they are written.
    # Needs the list_entries kind.
    def record_list_entries(job_id, batch_seq, entries, actor_id:, idempotency_key: nil)
      record_batch('list_entries', job_id, batch_seq, entries, actor_id, idempotency_key)
    end

    # Up to 1,000 declared customer profiles; monthly income and expected monthly volume are
    # { 'amount' => '2500000', 'currency' => 'TRY' } (minor-unit strings; a number is rejected). For each
    # customer the latest declaredAt wins. Needs the customer_profiles kind.
    def record_customer_profiles(job_id, batch_seq, profiles, actor_id:, idempotency_key: nil)
      record_batch('customer_profiles', job_id, batch_seq, profiles, actor_id, idempotency_key)
    end

    # Splits rows of one kind into batches of the largest allowed size and uploads them one after another,
    # numbering them from start_batch_seq. To resume after an error, call again with the remaining rows and the
    # next batchSeq; an already uploaded batch with the same content is returned as stored, not written twice.
    # Returns batches, lastBatchSeq, the totals and every rejected row with its batchSeq.
    def upload(job_id, kind, rows, actor_id:, start_batch_seq: 1)
      size = FraudHistoryImportRequest.spec(kind)[:max]
      raise ConfigurationError, 'rows must be a non-empty array.' unless rows.is_a?(Array) && !rows.empty?

      actor = actor!(actor_id)
      batch_seq = FraudHistoryImportRequest.batch_seq!(start_batch_seq)
      summary = { 'batches' => 0, 'lastBatchSeq' => nil, 'received' => 0, 'inserted' => 0, 'deduplicated' => 0, 'rejected' => 0, 'rejections' => [] }
      rows.each_slice(size) do |chunk|
        add_to_summary(summary, record_batch(kind, job_id, batch_seq, chunk, actor, nil), batch_seq)
        batch_seq += 1
      end
      summary
    end

    # Marks the upload as finished; counters are built in the background.
    def seal(job_id, actor_id:)
      job_action(job_id, 'seal', actor_id)
    end

    # Stops an open job. Imported rows are kept; use rollback to remove them.
    def cancel(job_id, actor_id:)
      job_action(job_id, 'cancel', actor_id)
    end

    # Removes the rows written by this job (live data is never touched). Allowed before counters are built.
    # Large jobs are removed in parts: call again while the result's completed is false.
    def rollback(job_id, actor_id:)
      job_action(job_id, 'rollback', actor_id)
    end

    # Queues a failed job again; building continues from the last completed step.
    def retry_rebuild(job_id, actor_id:)
      job_action(job_id, 'retry-rebuild', actor_id)
    end

    private

    def record_batch(kind, job_id, batch_seq, rows, actor_id, idempotency_key)
      path = "#{job_path(job_id)}/#{FraudHistoryImportRequest.spec(kind)[:path]}"
      actor = actor!(actor_id)
      body = FraudHistoryImportRequest.batch!(kind, batch_seq, rows)
      write(path, body, actor, idempotency_key)
    end

    def job_action(job_id, action, actor_id)
      path = "#{job_path(job_id)}/#{action}"
      actor = actor!(actor_id)
      RouteResponse.unwrap(@client.request('POST', path, signed: false, actor_id: actor))
    end

    def write(path, body, actor, idempotency_key)
      key = idempotency_key.nil? || idempotency_key == '' ? nil : idempotency_key
      RouteResponse.unwrap(@client.request('POST', path, body: body, signed: false, actor_id: actor, idempotency_key: key))
    end

    def add_to_summary(summary, result, batch_seq)
      result = {} unless result.is_a?(Hash)
      summary['batches'] += 1
      summary['lastBatchSeq'] = batch_seq
      COUNTERS.each { |key| summary[key] += result[key] if result[key].is_a?(Integer) }
      rejections = result['rejections'].is_a?(Array) ? result['rejections'] : []
      rejections.grep(Hash).each { |rejection| summary['rejections'] << rejection.merge('batchSeq' => batch_seq) }
    end

    def job_path(job_id)
      "#{PATH}/#{FraudHistoryImportRequest.job_id!(job_id)}"
    end

    def actor!(actor_id)
      actor = actor_id.is_a?(String) ? actor_id.strip : ''
      return actor if actor.match?(ACTOR_ID)

      raise ConfigurationError, 'actor_id (X-Actor-Id) is required: the person in your organization running the import, ' \
                                '1-64 characters of letters, digits and . _ @ + -'
    end
  end
end
