# frozen_string_literal: true

module Prai
  class GitHub < Publisher
    THREADS = <<~GRAPHQL.freeze
      query($owner: String!, $repo: String!, $number: Int!, $after: String) {
        repository(owner: $owner, name: $repo) {
          pullRequest(number: $number) {
            headRefOid
            reviewThreads(first: 50, after: $after) {
              pageInfo { hasNextPage endCursor }
              nodes {
                id path line originalLine isResolved viewerCanResolve viewerCanReply
                comments(first: 1) { totalCount nodes { viewerDidAuthor body } }
              }
            }
          }
        }
      }
    GRAPHQL

    REPLY = <<~GRAPHQL.freeze
      mutation($id: ID!, $body: String!) {
        addPullRequestReviewThreadReply(input: {pullRequestReviewThreadId: $id, body: $body}) { comment { id } }
      }
    GRAPHQL

    RESOLVE = <<~GRAPHQL.freeze
      mutation($id: ID!) {
        resolveReviewThread(input: {threadId: $id}) { thread { isResolved } }
      }
    GRAPHQL

    def initialize(url, head, token, api, repo, number)
      super(url, head, token)
      @graphql = "#{api.delete_suffix('/v3')}/graphql"
      owner, name = repo.split("/")
      @variables = { owner: owner, repo: name, number: number.to_i }
    end

    def threads
      result = []
      cursor = nil
      loop do
        pull = graphql(THREADS, @variables.merge(after: cursor)).dig("repository", "pullRequest")
        check_head(pull&.fetch("headRefOid", nil))
        page = pull.fetch("reviewThreads")
        page.fetch("nodes").each do |node|
          comments = node.fetch("comments")
          root = comments.fetch("nodes").first
          next unless root && root["viewerDidAuthor"]

          result << thread(root["body"], id: node["id"], path: node["path"], line: node["line"] || node["originalLine"],
                           resolved: node["isResolved"], replies: comments["totalCount"] > 1,
                           can_resolve: node["viewerCanResolve"], can_reply: node["viewerCanReply"])
        end
        break unless page.dig("pageInfo", "hasNextPage")

        cursor = page.dig("pageInfo", "endCursor")
      end
      result.compact
    end

    private

    def auth(token)
      { "Authorization" => "Bearer #{token}", "Accept" => "application/vnd.github+json" }
    end

    def graphql(query, variables)
      data = json(request(:post, @graphql, { query: query, variables: variables }))
      raise Error, "GitHub could not process the review thread request." if data["errors"] || !data["data"]

      data["data"]
    end

    def publish(comments, general)
      return if comments.empty? && general.empty?

      inline = comments.map do |pos, bodies|
        { path: pos.path, line: pos.line, side: pos.side, body: comment(pos, bodies) }
      end
      payload = { body: summary(general), commit_id: @head, event: "COMMENT" }
      payload[:comments] = inline unless inline.empty?
      response = request(:post, @url, payload, allow: [422])
      return if response.success?

      raise Error, "GitHub rejected the review (HTTP 422)." if inline.empty?

      # A diff can be truncated by GitHub. Preserve all findings in one review.
      comments.each { |pos, bodies| general << "`#{pos.path}:#{pos.line}` #{bodies.uniq.join("\n\n")}" }
      request(:post, @url, payload.except(:comments).merge(body: summary(general)))
    end

    def close(previous, body)
      return unless previous[:can_reply]

      graphql(REPLY, { id: previous[:id], body: body })
      graphql(RESOLVE, { id: previous[:id] }) if previous[:can_resolve]
    end
  end
end
