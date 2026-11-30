# frozen_string_literal: true

module Examples
  # Counts the moves the annealer accepted, by watching the steps the gem
  # passes to the termination condition. The gem calls the termination
  # condition once per step with the current state, which is the proposed
  # state if it was accepted and the old one if it was rejected. So between two
  # calls the energy goes up exactly when a worse move was accepted, goes down
  # when a better one was, and stays put when the move was rejected (or made
  # no difference).
  #
  #   counter = Examples::AcceptanceCounter.new
  #   termination_condition: ->(step) { counter.observe(step); step.steps >= STEPS }
  class AcceptanceCounter
    # worse: worse moves accepted so far; changed: moves accepted that changed
    # the energy (better or worse) so far
    attr_reader :worse, :changed

    def initialize
      @worse = 0
      @changed = 0
      @observed = 0
      @previous = nil
      @window_start = [0, 0] # [observed, changed] when the current window began
    end

    def observe(step)
      energy = step.energy
      if @previous
        @observed += 1
        @worse += 1 if energy > @previous
        @changed += 1 if energy != @previous
      end
      @previous = energy
    end

    # The share of the steps taken since the last call (or the start) whose
    # move was accepted and changed the energy, as a fraction; starts a new window
    def window_share
      start_observed, start_changed = @window_start
      @window_start = [@observed, changed]
      return 0.0 if @observed == start_observed

      (changed - start_changed).fdiv(@observed - start_observed)
    end
  end
end
