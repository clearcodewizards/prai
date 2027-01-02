# frozen_string_literal: true

require "open3"
require_relative "../prai"
require_relative "ci"
require_relative "guidance"
require_relative "provider"
require_relative "repository"

module Prai
  module CLI
    HELP = <<~TEXT.freeze
      Usage: prai review [-]
             prai ci [--post]

        prai review      Review staged changes
        prai review -    Review a diff from standard input
        prai ci          Review a GitHub pull request or GitLab merge request
        prai ci --post   Post inline comments using GITHUB_TOKEN or GITLAB_TOKEN

      Reviews include root AGENTS.md and STYLE.md when present.
      CI and staged reviews can inspect related tracked code. Piped diffs cannot.
      Set one API key to choose where to send the diff and guidance:
        OPENAI_API_KEY (OpenAI), ANTHROPIC_API_KEY (Claude), GEMINI_API_KEY (Gemini)
      With multiple keys, set PRAI_PROVIDER to openai, claude or gemini.
      Override the default model with PRAI_MODEL.
    TEXT

    def self.run(args, input: $stdin, output: $stdout, error: $stderr, env: ENV)
      case args
      when [], ["--help"], ["-h"], ["review", "--help"], ["ci", "--help"]
        output.print HELP
        return 0
      when ["--version"], ["-v"]
        output.puts VERSION
        return 0
      when ["review", "-"]
        diff = input.read
      when ["review"]
        diff = git_diff("--cached")
      when ["ci"], ["ci", "--post"]
        ci = CI.new(env)
        diff = git_diff(ci.range)
      else
        error.print HELP
        return 2
      end

      diff = diff.dup.force_encoding(Encoding::UTF_8)
      raise Error, "The diff must be UTF-8." unless diff.valid_encoding?

      if diff.strip.empty?
        output.puts "No changes to review."
        return 0
      end

      publisher = ci.publisher if args.last == "--post"
      guidance = project_guidance(ci, env)
      repository = Repository.new(ci&.head) unless args == %w[review -]
      chat = Provider.chat(env)
      inline = InlineReview.new(diff, publisher.threads) if publisher
      review = Prai.review(inline ? inline.input : diff, chat: chat, guidance: guidance,
                           repository: repository, inline: !!inline)
      raise Error, "The model returned an empty review." unless review.is_a?(String) && !review.strip.empty?

      if inline
        inline.parse(review)
        review = inline.markdown
      end
      output.puts(env["GITHUB_ACTIONS"] == "true" ? github_log(review) : review)
      publisher.post(inline) if publisher
      0
    rescue Error, RubyLLM::Error, RubyLLM::ToolRoundLimitError, RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError,
           RubyLLM::ModelRegistryError, SystemCallError => e
      error.puts "prai: #{e.message}"
      1
    end

    def self.project_guidance(ci, env)
      # A piped or staged review can also run inside a CI job.
      if !ci && (env["GITHUB_ACTIONS"] == "true" || env["GITLAB_CI"] == "true")
        return "" unless env["GITHUB_EVENT_NAME"] == "pull_request" || env["CI_MERGE_REQUEST_IID"]

        ci = CI.new(env)
      end
      Guidance.read(ref: ci&.guidance_ref)
    end

    def self.github_log(review)
      # Keep untrusted model output from being interpreted as runner commands.
      review.gsub(/(^|\r)([[:blank:]]*)::/, '\1\2&#58;:').gsub("##[", "&#35;#[")
    end

    def self.git_diff(range)
      diff, message, status = Open3.capture3("git", "-c", "core.quotePath=false", "diff", "--src-prefix=a/",
                                            "--dst-prefix=b/", "--no-ext-diff", "--no-textconv", "--no-color", range, "--")
      return diff if status.success?

      raise Error, message.strip if range == "--cached"

      raise Error, "Cannot read the CI diff. Fetch full history (fetch-depth: 0 or GIT_DEPTH: 0)."
    end
  end
end
