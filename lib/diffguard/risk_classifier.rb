# frozen_string_literal: true

module DiffGuard
  # Classified item pairing a CodeChange segment with its JevDecision and target queue.
  ClassifiedChange = Data.define(:change, :decision, :queue_name, :priority_rank)

  # TRIZ Separation upon Condition: routes code changes into separate review queues
  # based on Jev's risk level decision.
  class RiskClassifier
    QUEUE_MAPPING = {
      "HIGH" => { name: "Öncelikli inceleme", rank: 1 },
      "MEDIUM" => { name: "Normal inceleme", rank: 2 },
      "LOW" => { name: "Hızlı inceleme", rank: 3 },
      "NONE" => { name: "Manuel inceleme", rank: 4 }
    }.freeze

    def classify(code_change, decision)
      level = QUEUE_MAPPING.key?(decision.option) ? decision.option : "NONE"
      mapping = QUEUE_MAPPING.fetch(level)

      ClassifiedChange.new(
        change: code_change,
        decision: decision,
        queue_name: mapping[:name],
        priority_rank: mapping[:rank]
      )
    end
  end
end
