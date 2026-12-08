# frozen_string_literal: true

require 'json'
require 'time'

module Lunixi
  # Named lists (/api/v1/fraud/named-lists), referenced in rule values as @list:<slug>. Needs the
  # fraud:manage_lists permission. Writes need actor_id (sent as X-Actor-Id, written to the audit log).
  # Changes reach decisions within seconds; flows do not need to be republished. Ready-made lists
  # (scope "platform", readOnly true) can be read but not changed.
  class FraudNamedLists
    PATH = '/api/v1/fraud/named-lists'
    ACTOR_ID = /\A[A-Za-z0-9._@+-]{1,64}\z/
    UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

    def initialize(client)
      @client = client
    end

    # Your lists and the platform's ready-made lists (an Array of list views).
    def list(include_archived: false)
      query = include_archived == true ? { 'includeArchived' => 'true' } : {}
      data = RouteResponse.unwrap(@client.request('GET', PATH, query: query, signed: false))
      lists = data.is_a?(Hash) ? data['lists'] : nil
      lists.is_a?(Array) ? lists : []
    end

    # Creates a list (slug, label, valueKind, optional description). The slug and value kind cannot be
    # changed later.
    def create(named_list, actor_id:)
      actor = actor!(actor_id)
      body = create!(named_list)
      RouteResponse.unwrap(@client.request('POST', PATH, body: body, signed: false, actor_id: actor))
    end

    # Changes the label and/or description.
    def update(list_id, changes, actor_id:)
      path = list_path(list_id)
      actor = actor!(actor_id)
      body = update!(changes)
      RouteResponse.unwrap(@client.request('PATCH', path, body: body, signed: false, actor_id: actor))
    end

    # Archives a list. A list used by a flow or rule group that is not archived is refused with 409
    # fraud.named_list.in_use (details.usage).
    def archive(list_id, actor_id:)
      path = list_path(list_id)
      actor = actor!(actor_id)
      RouteResponse.unwrap(@client.request('DELETE', path, signed: false, actor_id: actor))
    end

    # One page of a list's values: list, items, total, limit, offset. Personal data kinds are returned
    # masked; search matches an exact value.
    def list_items(list_id, limit: nil, offset: nil, search: nil)
      path = "#{list_path(list_id)}/items"
      RouteResponse.unwrap(@client.request('GET', path, query: items_query(limit, offset, search), signed: false))
    end

    # Adds up to 5,000 values (value, optional note and expiresAt). Values already on the list are
    # reported, not rewritten. Every row comes back with a verdict (NAMED_LIST_ITEM_VERDICTS) and, when
    # invalid, a reason (NAMED_LIST_ITEM_REASONS). With dry_run: true nothing is written.
    def add_items(list_id, items, actor_id:, dry_run: nil)
      path = "#{list_path(list_id)}/items"
      actor = actor!(actor_id)
      body = add!(items, dry_run)
      RouteResponse.unwrap(@client.request('POST', path, body: body, signed: false, actor_id: actor))
    end

    # Removes values by value and/or by item id (up to 5,000 together). Returns removed, notFound,
    # invalid, listVersion, itemCount.
    def remove_items(list_id, actor_id:, values: nil, item_ids: nil)
      path = "#{list_path(list_id)}/items/remove"
      actor = actor!(actor_id)
      body = remove!(values, item_ids)
      RouteResponse.unwrap(@client.request('POST', path, body: body, signed: false, actor_id: actor))
    end

    private

    def limits
      NAMED_LIST_LIMITS
    end

    def actor!(actor_id)
      actor = actor_id.is_a?(String) ? actor_id.strip : ''
      return actor if actor.match?(ACTOR_ID)

      raise ConfigurationError, 'actor_id (X-Actor-Id) is required: the person in your organization making the change, ' \
                                '1-64 characters of letters, digits and . _ @ + -'
    end

    def list_path(list_id)
      raise ConfigurationError, "list_id must be the list's UUID" unless list_id.is_a?(String) && list_id.match?(UUID)

      "#{PATH}/#{list_id}"
    end

    def object!(value, name)
      raise ConfigurationError, "#{name} must be an object" unless value.is_a?(Hash)

      JSON.parse(JsonBody.dump(value))
    end

    def create!(named_list)
      data = object!(named_list, 'Named list')
      unknown!(data, NAMED_LIST_CREATE_FIELDS, 'named list')
      unless data['slug'].is_a?(String) && data['slug'].match?(NAMED_LIST_SLUG_PATTERN)
        raise ConfigurationError, 'slug must start with a lowercase letter and hold 2-64 lowercase letters, digits or underscores.'
      end
      raise ConfigurationError, 'label is required.' unless data['label'].is_a?(String) && !data['label'].strip.empty?

      text!(data, 'label', limits['labelLength'])
      raise ConfigurationError, "valueKind must be one of: #{NAMED_LIST_VALUE_KINDS.join(', ')}." unless NAMED_LIST_VALUE_KINDS.include?(data['valueKind'])

      text!(data, 'description', limits['descriptionLength'])
      data
    end

    def update!(changes)
      data = object!(changes, 'Named list changes')
      unknown!(data, NAMED_LIST_UPDATE_FIELDS, 'named list update')
      raise ConfigurationError, 'Pass label and/or description to change.' if data.empty?

      text!(data, 'label', limits['labelLength'])
      text!(data, 'description', limits['descriptionLength'])
      data
    end

    def add!(items, dry_run)
      raise ConfigurationError, 'items must be an array' unless items.is_a?(Array)

      call_size!(items.length, 'items')
      rows = items.each_with_index.map { |item, index| item!(item, index) }
      raise ConfigurationError, 'dry_run must be a boolean.' unless [nil, true, false].include?(dry_run)

      dry_run.nil? ? { 'items' => rows } : { 'items' => rows, 'dryRun' => dry_run }
    end

    def item!(item, index)
      where = "items[#{index}]"
      data = object!(item, where)
      unknown!(data, NAMED_LIST_ITEM_FIELDS, where)
      value = data['value']
      unless value.is_a?(String) && !value.empty? && value.length <= limits['valueLength']
        raise ConfigurationError, "#{where}.value must be a non-empty string of at most #{limits['valueLength']} characters."
      end

      text!(data, 'note', limits['noteLength'], "#{where}.note")
      iso!(data['expiresAt'], "#{where}.expiresAt") if data.key?('expiresAt')
      data
    end

    def remove!(values, item_ids)
      body = {}
      { 'values' => values, 'itemIds' => item_ids }.each do |key, entries|
        next if entries.nil?
        unless entries.is_a?(Array) && entries.all? { |entry| entry.is_a?(String) && !entry.empty? }
          raise ConfigurationError, "#{key} must be an array of non-empty strings."
        end
        raise ConfigurationError, 'itemIds must hold item UUIDs.' if key == 'itemIds' && !entries.all? { |id| id.match?(UUID) }

        body[key] = entries
      end
      call_size!(body.values.sum(&:length), 'values and item_ids together')
      body
    end

    def items_query(limit, offset, search)
      query = {}
      unless limit.nil?
        unless limit.is_a?(Integer) && limit.between?(1, limits['pageSizeMax'])
          raise ConfigurationError, "limit must be an integer from 1 to #{limits['pageSizeMax']}."
        end

        query['limit'] = limit
      end
      unless offset.nil?
        raise ConfigurationError, 'offset must be a non-negative integer.' unless offset.is_a?(Integer) && offset >= 0

        query['offset'] = offset
      end
      unless search.nil? || search == ''
        unless search.is_a?(String) && search.length <= limits['valueLength']
          raise ConfigurationError, "search must be a string of at most #{limits['valueLength']} characters."
        end

        query['search'] = search
      end
      query
    end

    def call_size!(count, what)
      return if count.between?(1, limits['itemsPerCall'])

      raise ConfigurationError, "#{what} must hold 1 to #{limits['itemsPerCall']} entries per call."
    end

    def unknown!(data, allowed, where)
      key = (data.keys - allowed).first
      raise ConfigurationError, "Unknown #{where} field \"#{key}\"; the gateway rejects it with 400." if key
    end

    def text!(data, key, max, field = key)
      return unless data.key?(key)
      return if data[key].is_a?(String) && data[key].length <= max

      raise ConfigurationError, "#{field} must be a string of at most #{max} characters."
    end

    def iso!(value, field)
      Time.iso8601(value.to_s)
    rescue ArgumentError
      raise ConfigurationError, "#{field} must be an ISO 8601 date-time string."
    end
  end
end
