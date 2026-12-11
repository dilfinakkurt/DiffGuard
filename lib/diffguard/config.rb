# frozen_string_literal: true

require "json"

module DiffGuard
  # Loads application configuration and closed-set risk options.
  class Config
    DEFAULT_OPTIONS_PATH = File.expand_path("../../data/risk_options.json", __dir__)
    DEFAULT_JEV_CONFIG_PATH = File.expand_path("../../config/jev.json", __dir__)

    attr_reader :risk_options, :allowed_codes, :provider, :endpoint_url,
                :model, :api_key_env, :timeout_seconds, :headers

    def initialize(options_path: DEFAULT_OPTIONS_PATH, jev_config_path: DEFAULT_JEV_CONFIG_PATH)
      @risk_options = load_risk_options(options_path)
      @allowed_codes = @risk_options.map { |opt| opt.fetch("code") }.freeze
      load_jev_config(jev_config_path)
    end

    # Reads the API key from environment using ENV.fetch without ever hardcoding secrets.
    def api_key
      ENV.fetch(@api_key_env)
    rescue KeyError
      raise ConfigurationError,
            "Eksik API anahtarı: '#{@api_key_env}' ortam değişkeni tanımlı değil."
    end

    def missing_api_settings
      missing = []
      missing << "endpoint_url (config/jev.json veya DIFFGUARD_JEV_ENDPOINT)" if @endpoint_url.to_s.strip.empty?
      missing << "model (config/jev.json veya DIFFGUARD_JEV_MODEL)" if @model.to_s.strip.empty?
      begin
        api_key
      rescue ConfigurationError
        missing << "API anahtarı (#{@api_key_env} ortam değişkeni)"
      end
      missing
    end

    def api_configured?
      missing_api_settings.empty?
    end

    def option_for(code)
      @risk_options.find { |opt| opt["code"] == code }
    end

    private

    def load_risk_options(path)
      data = JSON.parse(File.read(path, encoding: "UTF-8"))
      options = data.fetch("options")
      unless options.is_a?(Array) && !options.empty?
        raise ConfigurationError, "risk_options.json geçerli bir 'options' dizisi içermelidir."
      end

      options
    end

    def load_jev_config(path)
      raw = File.exist?(path) ? JSON.parse(File.read(path, encoding: "UTF-8")) : {}
      @provider = ENV.fetch("DIFFGUARD_JEV_PROVIDER", raw.fetch("provider", "configurable"))
      @endpoint_url = ENV.fetch("DIFFGUARD_JEV_ENDPOINT", raw.fetch("endpoint_url", ""))
      @model = ENV.fetch("DIFFGUARD_JEV_MODEL", raw.fetch("model", ""))
      @api_key_env = raw.fetch("api_key_env", "DIFFGUARD_JEV_API_KEY")
      @timeout_seconds = Integer(raw.fetch("timeout_seconds", 15))
      @headers = raw.fetch("headers", { "Content-Type" => "application/json" })
    end
  end
end
