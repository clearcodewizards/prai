# frozen_string_literal: true

module Prai
  class GitLab < Publisher
    def initialize(url, head, token, api, base)
      super(url, head, token)
      @api = api
      @base = base
    end

    def threads
      mr = json(request(:get, @url))
      check_head(mr["sha"])
      @refs = mr["diff_refs"]
      result = []
      page = 1
      loop do
        response = request(:get, "#{@url}/discussions?per_page=100&page=#{page}")
        json(response).each do |discussion|
          notes = discussion.fetch("notes")
          root = notes.first
          next unless root && root["position"] && MARKER.match?(root["body"])

          @user_id ||= json(request(:get, "#{@api}/user")).fetch("id")
          next unless root.dig("author", "id") == @user_id

          position = root["position"]
          result << thread(root["body"], id: discussion.fetch("id"), note: root.fetch("id"),
                           path: position["new_path"], line: position["new_line"] || position["old_line"],
                           resolved: root["resolved"], replies: notes.length > 1)
        end
        break if response.headers["x-next-page"].to_s.empty?

        page += 1
      end
      result
    end

    private

    def auth(token)
      { "PRIVATE-TOKEN" => token }
    end

    # A GitLab note can execute slash commands with the token owner's permissions.
    def escape(body)
      body.gsub(/(^|\r)([[:blank:]]*)\//, '\1\2&#47;')
    end

    def publish(comments, general)
      comments.each do |pos, bodies|
        unless post_inline(pos, bodies)
          general << "`#{pos.path}:#{pos.line}` #{bodies.uniq.join("\n\n")}"
        end
      end
      request(:post, "#{@url}/notes", { body: escape(summary(general)) }) unless general.empty?
    end

    def post_inline(pos, bodies)
      return unless @refs.is_a?(Hash) && @refs["base_sha"] == @base && @refs["head_sha"] == @head
      return unless CI::COMMIT.match?(@refs["start_sha"].to_s)

      position = { position_type: "text", old_path: pos.old_path, new_path: pos.path,
                   base_sha: @base, start_sha: @refs["start_sha"], head_sha: @head }
      position[pos.side == "RIGHT" ? :new_line : :old_line] = pos.line
      payload = { body: escape(comment(pos, bodies)), position: position }
      request(:post, "#{@url}/discussions", payload, allow: [400, 422]).success?
    end

    def close(previous, body)
      url = "#{@url}/discussions/#{previous[:id]}/notes"
      request(:post, url, { body: escape(body) })
      # Some GitLab versions allow a Reporter to reply but not resolve.
      request(:put, "#{url}/#{previous[:note]}", { resolved: true }, allow: [403])
    end
  end
end
