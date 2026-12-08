# frozen_string_literal: true

require 'json'

module Lunixi
  # Local validation of the history import calls before they are sent, so a mistake fails with the offending
  # key name instead of a 400. Rows are checked to be objects with known fields (event rows follow the live
  # event contract and are only checked to be objects); everything else is checked by the server row by row.
  # Used by FraudHistoryImports; not a public API.
  module FraudHistoryImportRequest
    module_function

    UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
    NONNEGATIVE_MINOR = /\A(0|[1-9][0-9]*)\z/
    REJECTIONS_CURSOR = /\A\d{1,19}\z/
    LIMITS = HISTORY_IMPORT_LIMITS
    # Per kind: batch endpoint path segment, body key, batch size and the checked row fields (nil: events).
    BATCH_KINDS = {
      'events' => { path: 'events', key: 'events', max: LIMITS['eventsPerBatch'], fields: nil },
      'labels' => { path: 'labels', key: 'labels', max: LIMITS['labelsPerBatch'], fields: HISTORY_IMPORT_LABEL_FIELDS },
      'list_entries' => { path: 'list-entries', key: 'entries', max: LIMITS['listEntriesPerBatch'], fields: HISTORY_IMPORT_LIST_ENTRY_FIELDS },
      'customer_profiles' => { path: 'customer-profiles', key: 'profiles', max: LIMITS['customerProfilesPerBatch'],
                               fields: HISTORY_IMPORT_CUSTOMER_PROFILE_FIELDS }
    }.freeze

    # The batch spec of a kind; an unknown kind fails locally.
    def spec(kind)
      BATCH_KINDS.fetch(kind.to_s) { raise ConfigurationError, "kind must be one of: #{HISTORY_IMPORT_KINDS.join(', ')}." }
    end

    # Validates a job id (UUID); it is safe in a path as is.
    def job_id!(job_id)
      raise ConfigurationError, "job_id must be the history import job's UUID." unless job_id.is_a?(String) && job_id.match?(UUID)

      job_id
    end

    # POST /history-imports body.
    def create!(job)
      raise ConfigurationError, 'History import job must be an object' unless job.is_a?(Hash)

      data = JSON.parse(JsonBody.dump(job))
      unknown!(data, HISTORY_IMPORT_CREATE_FIELDS, 'history import job')
      timestamp!(data['rangeFrom'], 'rangeFrom')
      timestamp!(data['cutoverAt'], 'cutoverAt') if data.key?('cutoverAt')
      kinds!(data['kinds']) if data.key?('kinds')
      if data.key?('label') && !(data['label'].is_a?(String) && data['label'].length <= LIMITS['labelLength'])
        raise ConfigurationError, "label must be a string of at most #{LIMITS['labelLength']} characters."
      end

      data
    end

    def batch_seq!(batch_seq)
      max = LIMITS['batchSeqMax']
      raise ConfigurationError, "batch_seq must be an integer from 1 to #{max}." unless batch_seq.is_a?(Integer) && batch_seq.between?(1, max)

      batch_seq
    end

    # Batch body for one kind: { batchSeq, <events|labels|entries|profiles> }.
    def batch!(kind, batch_seq, rows)
      kind_spec = spec(kind)
      max = kind_spec[:max]
      raise ConfigurationError, "A #{kind} batch must hold 1-#{max} rows." unless rows.is_a?(Array) && rows.length.between?(1, max)

      data = rows.each_with_index.map { |row, index| row!(kind.to_s, kind_spec[:fields], row, index) }
      { 'batchSeq' => batch_seq!(batch_seq), kind_spec[:key] => data }
    end

    # GET /history-imports query.
    def list_query(limit, cursor, status)
      query = page_query(limit, LIMITS['listPageSizeMax'])
      unless cursor.nil? || cursor == ''
        raise ConfigurationError, 'cursor must be the next_cursor string.' unless cursor.is_a?(String)

        query['cursor'] = cursor
      end
      unless status.nil?
        raise ConfigurationError, "status must be one of: #{HISTORY_IMPORT_STATUSES.join(', ')}." unless HISTORY_IMPORT_STATUSES.include?(status)

        query['status'] = status
      end
      query
    end

    # GET /history-imports/{id}/rejections query.
    def rejections_query(limit, cursor)
      query = page_query(limit, LIMITS['rejectionsPageSizeMax'])
      unless cursor.nil? || cursor == ''
        raise ConfigurationError, 'cursor must be the next_cursor string of the previous page.' unless cursor.is_a?(String) && cursor.match?(REJECTIONS_CURSOR)

        query['cursor'] = cursor
      end
      query
    end

    def page_query(limit, max)
      return {} if limit.nil?
      raise ConfigurationError, "limit must be an integer from 1 to #{max}." unless limit.is_a?(Integer) && limit.between?(1, max)

      { 'limit' => limit }
    end

    def row!(kind, fields, row, index)
      raise ConfigurationError, "Row #{index} of the #{kind} batch must be an object." unless row.is_a?(Hash)

      data = JSON.parse(JsonBody.dump(row))
      unknown!(data, fields, "#{kind} row #{index}") if fields
      if kind == 'customer_profiles'
        money!(data, 'declaredMonthlyIncome', index)
        money!(data, 'expectedMonthlyVolume', index)
      end
      data
    end

    def money!(row, field, index)
      return unless row.key?(field)

      money = row[field]
      return if money.is_a?(Hash) && money['amount'].is_a?(String) && money['amount'].match?(NONNEGATIVE_MINOR) &&
                money['currency'].is_a?(String) && !money['currency'].empty?

      raise ConfigurationError, "Row #{index}: #{field} must be { amount, currency } with a minor-unit integer string amount " \
                                '(e.g. "2500000"), not a number.'
    end

    def kinds!(kinds)
      return if kinds.is_a?(Array) && kinds.length.between?(1, HISTORY_IMPORT_KINDS.length) && kinds.all? { |kind| HISTORY_IMPORT_KINDS.include?(kind) }

      raise ConfigurationError, "kinds must be a non-empty array of: #{HISTORY_IMPORT_KINDS.join(', ')}."
    end

    def timestamp!(value, field)
      return if value.is_a?(String) && value.match?(HISTORY_IMPORT_TIMESTAMP_PATTERN)

      raise ConfigurationError, "#{field} must be an ISO-8601 timestamp with an explicit offset (Z or ±hh:mm)."
    end

    def unknown!(data, allowed, where)
      key = (data.keys - allowed).first
      raise ConfigurationError, "Unknown #{where} field \"#{key}\"; the gateway rejects it with 400." if key
    end
  end
end
