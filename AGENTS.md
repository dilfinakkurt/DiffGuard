# DiffGuard – Agent Instructions

## Project Overview
DiffGuard is a Ruby 3.4 CLI tool that analyzes Git diffs to detect risky code changes and build a prioritized code review queue using TRIZ Segmentation (Principle 1) and Separation upon Condition, backed by the Jev System 1 closed-set decision mechanism.

## Engineering Rules
- **Ruby version**: Ruby 3.4 (`.ruby-version`).
- **Standard library first**: Use `Net::HTTP`, `JSON`, `Open3`, `OptionParser`, and `Minitest`.
- **No monkey patching** and **no `method_missing`**.
- **Secrets**: Read API keys strictly via `ENV.fetch`. Never commit API keys or secrets.
- **Jev System 1 constraints**:
  - Closed option set loaded from `data/risk_options.json`: `HIGH`, `MEDIUM`, `LOW`, `NONE`.
  - Never use `rand`, fixed probabilities, or ask the model to invent percentages.
  - Real probabilities come from the model response if provided; otherwise `nil`.
  - On `NONE` or invalid/unparseable JSON, route safely to manual review (`NONE`).
  - Measure decision latency in real-time milliseconds using monotonic clock.
- **Testing**: Run `ruby -Ilib:test test/test_helper.rb` or individual test files without external network calls (use `DiffGuard::FakeModel`).
