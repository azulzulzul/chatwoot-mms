# frozen_string_literal: true

class SpintaxService
  def spin(text)
    return text unless text.is_a?(String)

    result = text.dup
    result = result.gsub(/\{([^{}]*)\}/) { Regexp.last_match(1).split('|').sample.to_s } while result.match?(/\{[^{}]*\}/)
    result
  rescue StandardError
    text
  end
end
