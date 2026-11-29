# frozen_string_literal: true

class SpintaxService
  def spin(text)
    return text unless text.is_a?(String)

    result = text.dup
    while result.match?(/\{[^{}]*\}/)
      result = result.gsub(/\{([^{}]*)\}/) { Regexp.last_match(1).split('|').sample.to_s }
    end
    result
  rescue StandardError
    text
  end
end
