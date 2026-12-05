require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 900 ] do |options|
    options.add_argument("--no-sandbox")
    options.add_argument("--disable-dev-shm-usage")
  end

  private
    def wait_for_stream
      Timeout.timeout(5) do
        loop do
          connection = ActionCable.server.connections.select { |candidate| candidate.send(:websocket).alive? }.last
          break if connection&.subscriptions&.identifiers&.any?(&:present?)

          sleep 0.05
        end
      end
    end
end
