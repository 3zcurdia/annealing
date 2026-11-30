# frozen_string_literal: true

module Examples
  # A calibrated, geometrically cooling temperature schedule
  Schedule = Data.define(:start_temp, :end_temp, :cooling_rate) do
    # Calls the block `samples` times; each call makes one random move from the
    # starting state and returns its energy change. The start temperature is
    # `scale` x the mean worsening change, so at scale 1.0 the average bad move
    # is accepted with probability 1/e at first. The temperature then falls
    # geometrically to `t_ratio` x the start over `steps` steps.
    def self.calibrate(t_ratio:, steps:, samples: 2_000, scale: 1.0, &)
      worsening = Array.new(samples, &).select(&:positive?)
      geometric(start_temp: scale * worsening.sum.fdiv(worsening.size), t_ratio: t_ratio, steps: steps)
    end

    def self.geometric(start_temp:, t_ratio:, steps:)
      end_temp = start_temp * t_ratio
      new(start_temp: start_temp, end_temp: end_temp, cooling_rate: 1 - ((end_temp / start_temp)**(1.0 / steps)))
    end
  end
end
