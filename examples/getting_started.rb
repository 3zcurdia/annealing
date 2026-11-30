# frozen_string_literal: true

# The smallest useful annealing program, with no helper code: shorten a closed
# route through 25 random cities. Read this one first, then the animated
# examples in this folder.
#
#   ruby -Ilib examples/getting_started.rb
#
# Simulated annealing needs four things from you:
#
#   1. a STATE: one candidate answer (here, the order the cities are visited);
#   2. an ENERGY: how bad a state is, lower is better (here, the route length);
#   3. a STATE CHANGE: a small random tweak that returns a NEW state;
#   4. a TEMPERATURE and a COOLING RATE: how willing the annealer is to accept a
#      worse state. It starts hot, so it takes many worse moves and can climb out
#      of dead ends, and cools as it runs, until it only keeps improvements.

require "annealing"

srand(7)
CITIES = Array.new(25) { [rand(100.0), rand(100.0)] }.freeze

# The ENERGY: the length of the closed route that visits the cities in this order.
# The state is just an array of city numbers, so the calculator is a plain lambda.
route_length = lambda do |order|
  order.each_with_index.sum do |city, index|
    next_city = order[(index + 1) % order.size]
    Math.hypot(*CITIES[city].zip(CITIES[next_city]).map { |a, b| a - b })
  end
end

# The STATE CHANGE: swap two cities. It returns a new array and leaves the old
# one alone, because the annealer may still need the old state if it rejects the
# new one.
swap_two_cities = lambda do |step|
  order = step.state.dup
  i, j = Array.new(2) { rand(order.size) }
  order[i], order[j] = order[j], order[i]
  order.freeze
end

simulator = Annealing::Simulator.new(
  # Every callable receives an Annealing::Step: step.state, step.energy,
  # step.temperature, step.cooling_rate and step.steps.
  energy_calculator: ->(step) { route_length.call(step.state) },
  state_change: swap_two_cities,
  # Temperature starts at 10 and drops by 0.001 per step (the default "linear"
  # cool down), so the run ends after 10,000 steps, when it reaches 0 (the
  # default termination condition). A good start is roughly the size of a typical
  # bad move, here a few units of route length. Both must be Floats.
  temperature: 10.0,
  cooling_rate: 0.001,
  # The animated examples cool geometrically instead, multiplying the temperature
  # by a little less than 1 each step so it falls fast at first and slowly at the
  # end. The built-in coolers all subtract, so that is a custom `cool_down`. It
  # never reaches 0, so the run also needs its own `termination_condition`:
  #
  #   cool_down: ->(step) { step.temperature * (1 - step.cooling_rate) },
  #   termination_condition: ->(step) { step.steps >= 20_000 },
  #
  # and `cooling_rate` then means "the share of the temperature lost per step",
  # for example 0.0004 for a drop of 0.04% a step.
  # Hand back the best state seen, not just the last one
  return_best: true
)

initial = (0...CITIES.size).to_a.freeze
best = simulator.run(initial).state

puts format("route length: %.1f at the start, %.1f after annealing", route_length.call(initial),
            route_length.call(best))
puts "best order: #{best.join(" ")}"
