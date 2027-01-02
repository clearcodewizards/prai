# frozen_string_literal: true

require "open3"
require "ruby_llm"

module Prai
  # Read only regular Git blobs from the reviewed commit or the local index.
  class Repository
    MAX_FILE = 256 * 1024
    MAX_RESULT = 8 * 1024
    SENSITIVE = %r{
      (?:\A|/)(?:\.env|\.aws|\.ssh|\.netrc|\.npmrc|\.pypirc|\.docker|\.kube|\.git-credentials|id_rsa|id_ed25519)(?:[./_-]|\z)
      |(?:\A|[./_-])(?:credentials?|secrets?|passwords?|private[_-]?key|tokens?)(?:[./_-]|\z)
      |\.(?:pem|key|p12|pfx|jks|keystore|enc)\z
    }ix

    def initialize(head)
      @head = head
    end

    def tools
      [ListFiles.new(self), SearchCode.new(self), ReadFile.new(self)]
    end

    def list(fragment)
      return "Enter a path fragment." unless fragment.is_a?(String)

      paths = files.keys.select { |path| path.include?(fragment) }
      limit(paths.join("\n"))
    end

    def search(text)
      unless text.is_a?(String) && text.bytesize.between?(1, 200) && !text.match?(/[\r\n\0]/)
        return "Enter a short, single-line search string."
      end

      # Only use grep to select candidates. Apply the same file checks as read.
      args = ["grep", "-Ilz", "--full-name", "--no-textconv", "--no-color", "-F", "-e", text]
      paths = git(*args, @head || "--cached", "--", ":/").split("\0")
      paths.map! { |name| name.delete_prefix("#{@head}:") } if @head
      matches = paths.select { |path| files.key?(path) }.first(25).filter_map do |path|
        content = blob(path)
        next unless content

        lines = content.each_line.with_index(1).lazy.filter_map { |line, index| index if line.include?(text) }
        "#{path}: #{lines.first(10).join(', ')}"
      end
      limit(matches.join("\n"))
    end

    def read(path, first_line = 1)
      return "Use a positive line number." unless first_line.is_a?(Integer) && first_line.positive?

      content = blob(path)
      return "File unavailable." unless content

      result = +""
      content.each_line.with_index(1) do |line, number|
        next if number < first_line

        result << "#{number}: #{line}"
        break if result.bytesize > MAX_RESULT
      end
      limit(result)
    end

    private

    def blob(path)
      oid = files[path]
      return unless oid

      content = IO.popen(["git", "cat-file", "blob", oid], "rb") { |io| io.read(MAX_FILE + 1) }
      return unless content && $?.success? && content.bytesize <= MAX_FILE

      content.force_encoding(Encoding::UTF_8)
      content if content.valid_encoding? && !content.include?("\0")
    end

    def files
      @files ||= begin
        entries = if @head
                    git("ls-tree", "-rz", "--full-tree", @head)
                  else
                    git("ls-files", "--stage", "-z", "--full-name", "--", ":/")
                  end
        entries.split("\0").each_with_object({}) do |entry, result|
          metadata, path = entry.split("\t", 2)
          # ls-tree emits mode/type/object, ls-files emits mode/object/stage.
          mode, second, third = metadata.split
          next unless %w[100644 100755].include?(mode)
          next unless @head || third == "0"
          next unless path.valid_encoding? && !path.match?(/[[:cntrl:]]/) && !SENSITIVE.match?(path)

          result[path] = @head ? third : second
        end
      end
    end

    def git(*args)
      output, _, status = Open3.capture3("git", *args)
      return "" if args.first == "grep" && status.exitstatus == 1
      raise Error, "Could not read the Git snapshot for review." unless status.success?

      output
    end

    def limit(text)
      return "No results." if text.empty?
      return text if text.bytesize <= MAX_RESULT

      text.byteslice(0, MAX_RESULT).scrub("") + "\n[truncated]"
    end

    class Tool < RubyLLM::Tool
      def initialize(repository)
        @repository = repository
      end
    end

    class ListFiles < Tool
      def self.tool_name = "list_files"
      description "List tracked paths containing a literal fragment. Use an empty string for all paths."

      def execute(fragment:)
        @repository.list(fragment)
      end
    end

    class SearchCode < Tool
      def self.tool_name = "search_code"
      description "Find literal text in up to 25 files. Returns paths and up to 10 line numbers per file."

      def execute(text:)
        @repository.search(text)
      end
    end

    class ReadFile < Tool
      def self.tool_name = "read_file"
      description "Read numbered lines of a tracked text file by repository-relative path, starting at line 1 by default."
      parameter :path
      parameter :first_line, type: :integer, required: false

      def execute(path:, first_line: 1)
        @repository.read(path, first_line)
      end
    end
  end
end
