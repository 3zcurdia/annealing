# frozen_string_literal: true

# Checks Examples::AcceptanceCounter against ground truth from the gem itself.
#
#   ruby -Ilib examples/test/acceptance_counter_test.rb

require "minitest/autorun"
require "annealing"
require_relative "../support/examples"

# Ground truth for the acceptance counter, from runs of the gem itself
class AcceptanceCounterTest < Minitest::Test
  # A walk on the integers toward 0; each proposal steps by -2..2, so some
  # proposals are worse, some better and some (a step of 0) change nothing
  Walk = Data.define(:x) do
    def energy = x * x
  end

  # Runs the gem and returns [counter, proposals (energy deltas), truth], where
  # truth counts worse accepted moves by object identity: the state the gem
  # passes in is a new object exactly when the proposal was accepted
  def anneal(temperature, steps: 5_000)
    counter = Examples::AcceptanceCounter.new
    proposals = []
    truth = { worse: 0, changed: 0 }
    previous = nil
    Annealing::Simulator.new(
      energy_calculator: ->(step) { step.state.energy },
      state_change: lambda do |step|
        proposed = Walk.new(x: step.state.x + rand(-2..2))
        proposals << (proposed.energy - step.state.energy)
        proposed
      end,
      cool_down: lambda(&:temperature), # a constant temperature
      temperature: temperature,
      termination_condition: lambda do |step|
        counter.observe(step)
        if previous && !step.state.equal?(previous)
          truth[:worse] += 1 if step.energy > previous.energy
          truth[:changed] += 1 if step.energy != previous.energy
        end
        previous = step.state
        step.steps >= steps
      end
    ).run(Walk.new(x: 40))
    [counter, proposals, truth]
  end

  def setup = srand(1234)

  def test_zero_temperature_never_accepts_a_worse_move
    counter, proposals, = anneal(0.0)

    assert_equal 0, counter.worse
    assert_predicate proposals.count(&:positive?), :positive?
  end

  def test_a_huge_temperature_accepts_every_proposal
    counter, proposals, = anneal(1e300)

    assert_equal proposals.count(&:positive?), counter.worse
    assert_equal proposals.count { |delta| !delta.zero? }, counter.changed
  end

  def test_matches_the_accepted_states_at_a_moderate_temperature
    counter, proposals, truth = anneal(30.0)

    assert_equal truth[:worse], counter.worse
    assert_equal truth[:changed], counter.changed
    assert_includes 1...proposals.count(&:positive?), counter.worse # some worse moves accepted, some rejected
  end

  def test_window_share_is_the_share_of_steps_since_the_last_call
    counter = Examples::AcceptanceCounter.new
    energies = [5, 5, 6, 6, 4, 4] # 5 steps, 2 of them changed the energy
    energies.each_with_index { |energy, steps| counter.observe(Data.define(:energy, :steps).new(energy, steps)) }

    assert_in_delta 0.4, counter.window_share
    assert_in_delta 0.0, counter.window_share
  end
end
