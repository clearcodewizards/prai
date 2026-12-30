# frozen_string_literal: true

require "ruby_llm"

module Prai
  module Provider
    API_KEYS = {
      "openai" => "OPENAI_API_KEY",
      "anthropic" => "ANTHROPIC_API_KEY",
      "gemini" => "GEMINI_API_KEY"
    }.freeze

    DEFAULT_MODELS = {
      "anthropic" => "claude-haiku-5-5",
      "gemini" => "gemini-3.8-flash"
    }.freeze

    def self.chat(env)
      provider = select_provider(env)
      variable = API_KEYS.fetch(provider)
      key = env[variable].to_s.strip
      raise Error, "Set #{variable} to run a review." if key.empty?

      context = RubyLLM.context do |config|
        config.public_send("#{provider}_api_key=", key)
        config.redact_error_messages = true
        config.log_bodies = false
      end
      model = env["PRAI_MODEL"].to_s.strip
      model = DEFAULT_MODELS.fetch(provider, context.config.default_model) if model.empty?
      context.chat(provider: provider.to_sym, model: model, assume_model_exists: true)
    end

    def self.select_provider(env)
      name = env["PRAI_PROVIDER"].to_s.strip.downcase
      return "anthropic" if name == "claude"
      return name if API_KEYS.key?(name)
      raise Error, "Set PRAI_PROVIDER to openai, claude or gemini." unless name.empty?

      configured = API_KEYS.select { |_, variable| !env[variable].to_s.strip.empty? }
      if configured.empty?
        raise Error, "Set OPENAI_API_KEY, ANTHROPIC_API_KEY or GEMINI_API_KEY to run a review."
      end
      if configured.size > 1
        raise Error, "Multiple API keys found. Set PRAI_PROVIDER to openai, claude or gemini."
      end

      configured.keys.first
    end
  end
end
