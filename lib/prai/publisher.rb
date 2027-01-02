# frozen_string_literal: true

require "faraday"
require "json"
require "open3"

module Prai
  class Publisher
    MARKER = /\A<!-- prai:v1:([a-f0-9]{40}|[a-f0-9]{64}):([a-f0-9]{64}) -->\n/

    def initialize(url, head, token)
      @url = url
      @head = head
      @client = Faraday.new(request: { open_timeout: 10, timeout: 30 }) do |client|
        client.headers.update(auth(token))
        client.headers["Content-Type"] = "application/json"
        client.headers["User-Agent"] = "prai/#{VERSION}"
      end
    end

    def post(review)
      # Recheck after the model runs. Another push or a manual resolution may have intervened.
      current = threads
      comments = review.comments.reject do |pos, _|
        current.any? { |thread| thread[:fingerprint] == pos.fingerprint }
      end
      general = review.general.dup
      general << "No new actionable findings." if review.comments.empty? && general.empty? && current.empty?
      publish(comments, general)
      review.fixes.each do |previous, evidence|
        next unless current.include?(previous) && changed?(previous)

        close(previous, "Fixed in `#{@head[0, 12]}` — #{evidence}")
      end
    end

    private

    def changed?(thread)
      return false if thread[:head] == @head || thread[:path].to_s.empty?

      # A missing commit after a force-push is not evidence of a fix.
      _, _, status = Open3.capture3("git", "--literal-pathspecs", "diff", "--quiet", "--no-ext-diff",
                                   "--no-textconv", thread[:head], @head, "--", thread[:path])
      status.exitstatus == 1
    end

    def comment(position, bodies)
      "<!-- prai:v1:#{@head}:#{position.fingerprint} -->\n#{bodies.uniq.join("\n\n")}"
    end

    def summary(lines)
      (["### PRai review · `#{@head[0, 12]}`"] + lines).join("\n\n")
    end

    def thread(body, **fields)
      match = MARKER.match(body)
      return unless match

      fields.merge(head: match[1], fingerprint: match[2], body: match.post_match)
    end

    def check_head(sha)
      raise Error, "The review is stale. Run PRai on the latest commit." unless sha == @head
    end

    def request(method, url, payload = nil, allow: [])
      response = @client.run_request(method, url, payload && JSON.generate(payload), nil)
      return response if response.success? || allow.include?(response.status)

      raise Error, "Review API failed (HTTP #{response.status}). Check the token and project permissions."
    rescue Faraday::Error
      raise Error, "Could not confirm the review API request. Check the review before retrying."
    end

    def json(response)
      JSON.parse(response.body)
    rescue JSON::ParserError, TypeError
      raise Error, "Invalid review API response."
    end
  end
end

require_relative "github"
require_relative "gitlab"
