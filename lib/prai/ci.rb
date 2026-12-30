# frozen_string_literal: true

require "faraday"
require "json"
require "open3"

module Prai
  class CI
    COMMIT = /\A(?:[\da-f]{40}|[\da-f]{64})\z/i
    NUMBER = /\A[1-9]\d*\z/

    attr_reader :range, :guidance_ref

    def initialize(env)
      @env = env
      @github = env["GITHUB_ACTIONS"] == "true"
      if @github
        load_github
      elsif env["GITLAB_CI"] == "true"
        load_gitlab
      else
        raise Error, "Expected a GitHub Actions pull request or GitLab merge request pipeline."
      end
      validate_url
    end

    def token
      required(@token_name)
    end

    def post(review, token:)
      body = "### PRai review · `#{@head[0, 12]}`\n\n#{review}"
      if @github
        headers = { "Authorization" => "Bearer #{token}", "Accept" => "application/vnd.github+json" }
        payload = { body: body, event: "COMMENT", commit_id: @head }
      else
        headers = { "PRIVATE-TOKEN" => token }
        # A GitLab note can execute slash commands with the token owner's permissions.
        payload = { body: body.gsub(/(^|\r)([[:blank:]]*)\//, '\1\2&#47;') }
      end

      client = Faraday.new(request: { open_timeout: 10, timeout: 30 })
      headers.merge!("Content-Type" => "application/json", "User-Agent" => "prai/#{VERSION}")
      response = client.post(@url, JSON.generate(payload), headers)
      return if response.success?

      raise Error, "Comment failed (HTTP #{response.status}). Check #{@token_name} and project permissions."
    rescue Faraday::Error
      raise Error, "Could not confirm posting. Check the request for a comment before retrying."
    end

    private

    def load_github
      unless @env["GITHUB_EVENT_NAME"] == "pull_request"
        raise Error, "Expected a GitHub pull_request event."
      end

      event = JSON.parse(File.read(required("GITHUB_EVENT_PATH")))
      pr = event["pull_request"] if event.is_a?(Hash)
      raise Error, "Missing GitHub pull request payload." unless pr.is_a?(Hash)

      base = pr.dig("base", "sha")
      @head = pr.dig("head", "sha")
      number = event["number"] || pr["number"]
      raise Error, "Invalid pull request commits." unless COMMIT.match?(base) && COMMIT.match?(@head)
      raise Error, "Invalid pull request number." unless NUMBER.match?(number.to_s)

      @range = "#{base}...#{@head}"
      @guidance_ref = base
      repo = required("GITHUB_REPOSITORY", %r{\A[\w-]+/[\w.-]*[\w-]\z})
      api = @env.fetch("GITHUB_API_URL", "https://api.github.com")
      @token_name = "GITHUB_TOKEN"
      @url = "#{api}/repos/#{repo}/pulls/#{number}/reviews"
    rescue JSON::ParserError, TypeError
      raise Error, "Invalid GitHub pull request event payload."
    end

    def load_gitlab
      project = required("CI_MERGE_REQUEST_PROJECT_ID", NUMBER)
      number = required("CI_MERGE_REQUEST_IID", NUMBER)
      base = required("CI_MERGE_REQUEST_DIFF_BASE_SHA", COMMIT)
      # Merged results pipelines put a synthetic merge commit in CI_COMMIT_SHA.
      source = "CI_MERGE_REQUEST_SOURCE_BRANCH_SHA"
      @head = required(@env[source].to_s.empty? ? "CI_COMMIT_SHA" : source, COMMIT)
      @range = "#{base}..#{@head}"
      @guidance_ref = gitlab_target || base
      api = @env.fetch("CI_API_V4_URL", "https://gitlab.com/api/v4")
      @token_name = "GITLAB_TOKEN"
      @url = "#{api}/projects/#{project}/merge_requests/#{number}/notes"
    end

    def gitlab_target
      sha = @env["CI_MERGE_REQUEST_TARGET_BRANCH_SHA"]
      return required("CI_MERGE_REQUEST_TARGET_BRANCH_SHA", COMMIT) unless sha.to_s.empty?

      # Standard MR pipelines may only have the target branch as a remote ref.
      branch = @env["CI_MERGE_REQUEST_TARGET_BRANCH_NAME"]
      return if branch.to_s.empty?

      ref = "refs/remotes/origin/#{branch}"
      sha, _, status = Open3.capture3("git", "show-ref", "--verify", "--hash", ref)
      sha.chomp if status.success?
    end

    def validate_url
      uri = URI.parse(@url)
      return if uri.is_a?(URI::HTTPS) && uri.host && !uri.userinfo && !uri.query && !uri.fragment

      raise Error, "Expected an HTTPS CI API URL."
    rescue URI::InvalidURIError
      raise Error, "Invalid CI API URL."
    end

    def required(name, pattern = nil)
      value = @env[name].to_s.strip
      raise Error, "Set #{name} to a non-empty value." if value.empty?
      raise Error, "Invalid #{name}." if pattern && !pattern.match?(value)

      value
    end
  end
end
