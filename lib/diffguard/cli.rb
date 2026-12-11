# frozen_string_literal: true

require "json"
require "optparse"
require "fileutils"

module DiffGuard
  # Command-line interface for DiffGuard: analyze, benchmark, report.
  class CLI
    LAST_ANALYSIS_PATH = File.expand_path("../../reports/latest_analysis.json", __dir__)

    def initialize(stdout: $stdout, stderr: $stderr)
      @stdout = stdout
      @stderr = stderr
    end

    def run(argv)
      command = argv.shift
      case command
      when "analyze"
        run_analyze(argv)
      when "benchmark"
        run_benchmark(argv)
      when "report"
        run_report
      when "-h", "--help", nil
        print_usage
        0
      else
        @stderr.puts "Bilinmeyen komut: #{command}"
        print_usage
        1
      end
    rescue DiffGuard::Error => e
      @stderr.puts "Hata: #{e.message}"
      1
    end

    private

    def run_analyze(argv)
      options = { path: ".", fake: false, diff_file: nil }
      OptionParser.new do |opts|
        opts.on("--path PATH", "Git deposu yolu (varsayılan: .)") { |v| options[:path] = v }
        opts.on("--diff FILE", "Git yerine ham diff dosyasını oku") { |v| options[:diff_file] = v }
        opts.on("--fake", "API bağlantısı olmadan FakeModel ile analiz et") { options[:fake] = true }
      end.parse!(argv)

      config = Config.new
      model = select_model(config, use_fake: options[:fake])

      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      raw_diff = if options[:diff_file]
                   File.read(options[:diff_file], encoding: "UTF-8")
                 else
                   DiffParser.read_from_repo(options[:path])
                 end

      file_diffs = DiffParser.new.parse(raw_diff)
      segments = Segmenter.new.segment(file_diffs)

      if segments.empty?
        @stdout.puts "Analiz edilecek bir Git diff değişikliği bulunamadı."
        return 0
      end

      classifier = RiskClassifier.new
      classified = segments.map do |segment|
        decision = model.decide(segment)
        classifier.classify(segment, decision)
      end

      queue = ReviewQueue.new(classified)
      total_seconds = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at).round(4)
      avg_jev_ms = (classified.sum { |c| c.decision.latency_ms } / classified.length.to_f).round(3)
      card = Gamification.new.evaluate_live(queue)

      print_analysis_result(queue, total_seconds, avg_jev_ms, card)
      save_analysis_report(queue, total_seconds, avg_jev_ms, card)
      0
    end

    def run_benchmark(argv)
      options = { runs: BenchmarkRunner::MIN_RUNS, live: false, pace: 4.2 }
      OptionParser.new do |opts|
        opts.on("--runs N", Integer, "Bağımsız koşu sayısı (en az 5)") { |v| options[:runs] = v }
        opts.on("--live", "FakeModel yerine gerçek Jev API ile çalıştır") { options[:live] = true }
        opts.on("--pace SEC", Float, "Canlı API istekleri arası bekleme süresi (sn)") { |v| options[:pace] = v }
      end.parse!(argv)

      config = Config.new
      model = if options[:live]
                select_model(config, use_fake: false, min_interval_seconds: options[:pace])
              else
                FakeModel.new(allowed_options: config.allowed_codes)
              end
      runner = BenchmarkRunner.new(model: model, config: config)
      report = runner.run(runs: options[:runs], save_report: true)
      print_benchmark_report(report)
      0
    end

    def run_report
      if File.exist?(BenchmarkRunner::DEFAULT_REPORT_PATH)
        report = JSON.parse(File.read(BenchmarkRunner::DEFAULT_REPORT_PATH, encoding: "UTF-8"), symbolize_names: true)
        print_benchmark_report(report)
        return 0
      end

      if File.exist?(LAST_ANALYSIS_PATH)
        @stdout.puts File.read(LAST_ANALYSIS_PATH, encoding: "UTF-8")
        return 0
      end

      @stdout.puts "Henüz kaydedilmiş bir rapor bulunamadı. Önce 'ruby bin/diffguard benchmark' veya 'analyze' çalıştırın."
      0
    end

    def select_model(config, use_fake:, min_interval_seconds: 0.0)
      if use_fake
        return FakeModel.new(allowed_options: config.allowed_codes)
      end

      unless config.api_configured?
        missing = config.missing_api_settings.join(", ")
        raise ConfigurationError,
              "Gerçek Jev API bilgileri eksik (#{missing}). " \
              "API ayarlarını yapılandırın veya çevrimdışı test için '--fake' bayrağını kullanın."
      end

      JevClient.new(config: config, min_interval_seconds: min_interval_seconds)
    end

    def print_analysis_result(queue, total_seconds, avg_jev_ms, card)
      @stdout.puts "=== DiffGuard Analiz Sonucu ==="
      @stdout.puts "Toplam Segment: #{queue.total_count}"
      @stdout.puts "Analiz Süresi: #{total_seconds} s | Ort. Jev Karar Süresi: #{avg_jev_ms} ms | Kuyruk Süresi: #{queue.build_time_ms} ms"
      @stdout.puts "Risk Dağılımı: #{queue.distribution}"
      @stdout.puts "\n--- Öncelikli İnceleme Kuyruğu ---"
      queue.ordered_items.each_with_index do |item, idx|
        @stdout.puts format(
          "%2d. [%s] (%s) %s %s -> %s (%.3f ms)",
          idx + 1,
          item.decision.option,
          item.queue_name,
          item.change.file_path,
          item.change.hunk_header,
          item.decision.reason,
          item.decision.latency_ms
        )
      end
      @stdout.puts "\nOyunlaştırma Puanı: #{card.total_score} (Karne: #{card.grade})"
    end

    def print_benchmark_report(report)
      @stdout.puts "=== DiffGuard Benchmark Raporu (#{report[:runs_count]} Bağımsız Koşu) ==="
      @stdout.puts "Veri Kümesi: #{report[:dataset_name]} (#{report[:total_changes]} değişiklik, Kapasite: #{report[:review_budget_count]})"
      @stdout.puts "\n--- Öncesi vs Sonrası Özet (Ort / Min / Maks) ---"
      b = report[:summary][:before]
      a = report[:summary][:after]
      @stdout.puts format("Öncesi  | Süre: %.4fs (min %.4f, maks %.4f) | Recall: %.2f%% (min %.2f, maks %.2f)",
                          b[:review_duration_s][:avg], b[:review_duration_s][:min], b[:review_duration_s][:max],
                          b[:recall_percent][:avg], b[:recall_percent][:min], b[:recall_percent][:max])
      @stdout.puts format("Sonrası | Süre: %.4fs (min %.4f, maks %.4f) | Recall: %.2f%% (min %.2f, maks %.2f)",
                          a[:review_duration_s][:avg], a[:review_duration_s][:min], a[:review_duration_s][:max],
                          a[:recall_percent][:avg], a[:recall_percent][:min], a[:recall_percent][:max])
      @stdout.puts format("Kuyruk Oluşturma (ms): ort %.3f (min %.3f, maks %.3f)",
                          a[:queue_build_ms][:avg], a[:queue_build_ms][:min], a[:queue_build_ms][:max])
      @stdout.puts format("Jev Karar Süresi (ms): ort %.3f (min %.3f, maks %.3f)",
                          a[:jev_decision_ms][:avg], a[:jev_decision_ms][:min], a[:jev_decision_ms][:max])
      @stdout.puts "Risk Dağılımı: #{report[:last_distribution]}"
      g = report[:gamification]
      @stdout.puts "Oyunlaştırma Karnesi: #{g[:grade]} | Toplam Puan: #{g[:total_score]} " \
                   "(Kritik +10: #{g[:critical_caught]}, Kaçırılan -15: #{g[:risky_missed]}, " \
                   "NONE Manuel +5: #{g[:none_routed_correctly]}, Gereksiz HIGH -5: #{g[:unnecessary_high]})"
    end

    def save_analysis_report(queue, total_seconds, avg_jev_ms, card)
      FileUtils.mkdir_p(File.dirname(LAST_ANALYSIS_PATH))
      payload = {
        generated_at: Time.now.utc.iso8601,
        total_segments: queue.total_count,
        analysis_duration_s: total_seconds,
        avg_jev_decision_ms: avg_jev_ms,
        queue_build_ms: queue.build_time_ms,
        distribution: queue.distribution,
        gamification: { total_score: card.total_score, grade: card.grade }
      }
      File.write(LAST_ANALYSIS_PATH, JSON.pretty_generate(payload), encoding: "UTF-8")
    end

    def print_usage
      @stdout.puts <<~USAGE
        DiffGuard – AI Code Review Risk Analyzer
        Kullanım:
          ruby bin/diffguard analyze [--path ./proje] [--diff dosya.diff] [--fake]
          ruby bin/diffguard benchmark [--runs 5]
          ruby bin/diffguard report
      USAGE
    end
  end
end
