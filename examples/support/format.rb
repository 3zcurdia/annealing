# frozen_string_literal: true

module Examples
  # Number formatting for legends and logs
  module Format
    module_function

    # 1234567.8 -> "1,234,568"
    def commas(number)
      number.round.to_s.reverse.scan(/\d{1,3}/).join(",").reverse
    end

    # A temperature with more decimals as it gets smaller
    def temperature(value)
      if value >= 100 then format("%.1f", value)
      elsif value >= 1 then format("%.3f", value)
      else format("%.4f", value)
      end
    end

    # A per-step rate as a percentage with `significant` digits, never in
    # scientific notation and never rounded down to 0 (0.0000345% per step)
    def percent_per_step(rate, significant: 2)
      percent = rate * 100
      decimals = [significant - 1 - Math.log10(percent).floor, 0].max
      format("%.#{decimals}f%% per step", percent)
    end
  end
end
