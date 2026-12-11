# frozen_string_literal: true

$LOAD_PATH.unshift("lib") if File.directory?("lib")
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "minitest/autorun"
require "diffguard"
