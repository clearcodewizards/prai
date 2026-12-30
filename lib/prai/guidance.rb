# frozen_string_literal: true

require "open3"

module Prai
  module Guidance
    FILES = %w[AGENTS.md STYLE.md].freeze

    def self.read(ref: nil)
      files = ref ? committed_files(ref) : local_files
      files.filter_map do |name, content|
        content.force_encoding(Encoding::UTF_8)
        raise Error, "#{name} must be UTF-8." unless content.valid_encoding?
        next if content.strip.empty?

        "## #{name}\n#{content.strip}"
      end.join("\n\n")
    end

    def self.local_files
      root, _, status = Open3.capture3("git", "rev-parse", "--show-toplevel")
      return {} unless status.success?

      FILES.each_with_object({}) do |name, files|
        path = File.join(root.chomp, name)
        files[name] = File.binread(path) if !File.symlink?(path) && File.file?(path)
      end
    rescue Errno::ENOENT
      {} # A piped diff also works without Git.
    end

    def self.committed_files(ref)
      tree, _, status = Open3.capture3("git", "ls-tree", "--full-tree", ref, "--", *FILES)
      raise Error, "Cannot read project guidance from the base commit." unless status.success?

      tree.each_line.each_with_object({}) do |line, files|
        mode, _, oid, name = line.split
        next unless %w[100644 100755].include?(mode) && FILES.include?(name)

        content, _, status = Open3.capture3("git", "cat-file", "blob", oid)
        raise Error, "Cannot read #{name} from the base commit." unless status.success?

        files[name] = content
      end
    end
  end
end
