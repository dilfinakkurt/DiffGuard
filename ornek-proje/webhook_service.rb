# frozen_string_literal: true

class WebhookService
  def send_event(url)
    http.read_timeout = 5
    url
  end
end
