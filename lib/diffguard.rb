# frozen_string_literal: true

require_relative "diffguard/config"
require_relative "diffguard/diff_parser"
require_relative "diffguard/segmenter"
require_relative "diffguard/jev_decision"
require_relative "diffguard/jev_client"
require_relative "diffguard/fake_model"
require_relative "diffguard/risk_classifier"
require_relative "diffguard/review_queue"
require_relative "diffguard/gamification"
require_relative "diffguard/metrics"
require_relative "diffguard/benchmark_runner"
require_relative "diffguard/cli"

module DiffGuard
  class Error < StandardError; end
  class ConfigurationError < Error; end
  class GitError < Error; end
  class ApiError < Error; end

  ROOT_DIR = File.expand_path("..", __dir__)
end
