# frozen_string_literal: true

# 0/1 knapsack: pick a subset of GRID x GRID items, each with an integer weight
# and value, to maximize total value without exceeding a weight capacity (about
# 37% of the total weight).
#
# Problem: weights are 5..50. Value = weight * a random factor (0.8..1.2) +
# noise (-6..6), so value and weight are correlated but value density (value per
# weight) varies a lot and the best choice is not obvious. Everything is seeded,
# so the same SEED always gives the same items.
#
# State: an immutable Selection (frozen boolean array plus cached total weight
# and total value). A move returns a NEW Selection and never touches the old one.
#
# Moves: flip one random item in or out, or (with probability SWAP) swap one item
# in for one item out. A full knapsack rejects almost every plain "add", so swaps
# are what move it along the capacity boundary once it is nearly full.
#
# Capacity constraint: infeasible moves are REJECTED, not penalized. A move that
# would exceed the capacity returns the same state (an energy delta of 0, so the
# annealer simply keeps it). The search therefore never leaves the feasible
# region, every frame is a legal knapsack, and there is no penalty weight to
# tune. The start state is a random feasible partial fill (about 30% of capacity).
#
# Energy: -value (lower is better). Weight and value are updated incrementally on
# each move and checked against a full recompute at startup and at the end.
#
# Ground truth: an exact dynamic-programming optimum and a greedy value-per-weight
# baseline are computed from the same items, shown in the legend (value /
# optimum) and printed in the log.
#
# Temperature: the start temperature is T_START_SCALE (0.3) x the mean worsening
# move sampled from the random start state. A scale of 1.0 (average bad move
# accepted with probability 1/e) is too hot for a capacity-constrained problem:
# the knapsack fills to capacity within ~10% of the run and the rest of the
# high-temperature phase is wasted shuffling. At 0.3 x the useful work is spread
# over the whole schedule and the gap shrinks steadily with the step count.
# Geometric cooling: temperature * (1 - cooling_rate), with T_RATIO (end / start)
# = 0.01. Values are integers, so the smallest worsening move costs about 1; the
# end temperature (~0.05) accepts a 1-point loss ~1e-9 of the time, so the run is
# fully frozen at the end and the best state is a stable local optimum.
#
# Usage, from the repository root:
#
#   ruby -Ilib examples/knapsack.rb           one run, written to examples/output/
#   ruby -Ilib examples/knapsack.rb compare   the 3x3 composite in examples/images/
#
# Tunables: GRID, STEPS, SEED, SCALE, T_RATIO, T_START_SCALE, SWAP, DIM_ALPHA,
# FRAMES and CAPTURE_EVERY, plus the shared ones in examples/README.md.

require "annealing"
require_relative "support/examples"
require_relative "support/renderers/knapsack"

# --- Tunables ---------------------------------------------------------------

GRID = Examples::Env.int("GRID", 10)
ITEMS = GRID * GRID
STEPS = Examples::Env.int("STEPS", 50_000)
CAPTURE_EVERY = Examples::Env.capture_every(STEPS)
SEED = Examples::Env.seed
SCALE = Examples::Env.int("SCALE", 32) # pixels per grid cell
T_RATIO = Examples::Env.float("T_RATIO", 0.01) # final temperature / starting temperature
# Start temperature as a fraction of the mean worsening move (see the header)
T_START_SCALE = Examples::Env.float("T_START_SCALE", 0.3)
SWAP = Examples::Env.float("SWAP", 0.5) # chance a move swaps one item in for one out
CAPACITY_FRACTION = 0.37
START_FILL = 0.3 # the random start holds about this fraction of the capacity

srand(SEED)

# --- Problem ----------------------------------------------------------------

WEIGHTS = Array.new(ITEMS) { rand(5..50) }.freeze
VALUES = WEIGHTS.map { |w| [(w * rand(0.8..1.2)).round + rand(-6..6), 1].max }.freeze
CAPACITY = (WEIGHTS.sum * CAPACITY_FRACTION).round

# Exact optimum by dynamic programming over integer weights
def optimal_value
  best = Array.new(CAPACITY + 1, 0)
  ITEMS.times do |i|
    w = WEIGHTS[i]
    v = VALUES[i]
    CAPACITY.downto(w) { |c| best[c] = [best[c], best[c - w] + v].max }
  end
  best[CAPACITY]
end

# Greedy baseline: most value per weight first, skipping what no longer fits
def greedy_value
  used = 0
  total = 0
  ITEMS.times.sort_by { |i| -VALUES[i].fdiv(WEIGHTS[i]) }.each do |i|
    next if used + WEIGHTS[i] > CAPACITY

    used += WEIGHTS[i]
    total += VALUES[i]
  end
  total
end

OPTIMUM = optimal_value
GREEDY = greedy_value

# --- State ------------------------------------------------------------------

# Which items are in the knapsack, plus the cached total weight and value
class Selection
  attr_reader :bits, :weight, :value

  def self.full_weight(bits) = bits.each_index.sum { |i| bits[i] ? WEIGHTS[i] : 0 }
  def self.full_value(bits) = bits.each_index.sum { |i| bits[i] ? VALUES[i] : 0 }

  def initialize(bits, weight, value)
    @bits = bits.freeze
    @weight = weight
    @value = value
  end

  def energy = -value

  # Returns a new Selection with item i flipped, or self if it would not fit
  def flip(i)
    dw = bits[i] ? -WEIGHTS[i] : WEIGHTS[i]
    return self if weight + dw > CAPACITY

    changed = bits.dup
    changed[i] = !bits[i]
    self.class.new(changed, weight + dw, value + (bits[i] ? -VALUES[i] : VALUES[i]))
  end

  # Returns a new Selection with item `put_in` added and item `take_out` removed, or self
  def swap(put_in, take_out)
    dw = WEIGHTS[put_in] - WEIGHTS[take_out]
    return self if weight + dw > CAPACITY

    changed = bits.dup
    changed[put_in] = true
    changed[take_out] = false
    self.class.new(changed, weight + dw, value + VALUES[put_in] - VALUES[take_out])
  end
end

def random_move(selection)
  if rand < SWAP
    inside, outside = selection.bits.each_index.partition { |i| selection.bits[i] }
    return selection.flip(rand(ITEMS)) if inside.empty? || outside.empty?

    selection.swap(outside.sample, inside.sample)
  else
    selection.flip(rand(ITEMS))
  end
end

# A random feasible partial fill (START_FILL of the capacity), so there is room to improve
def random_start
  bits = Array.new(ITEMS, false)
  weight = value = 0
  (0...ITEMS).to_a.shuffle.each do |i|
    next if weight + WEIGHTS[i] > CAPACITY * START_FILL

    bits[i] = true
    weight += WEIGHTS[i]
    value += VALUES[i]
  end
  Selection.new(bits, weight, value)
end

# How far the incremental weight and value are from a full recompute
def drift(selection)
  [(selection.weight - Selection.full_weight(selection.bits)).abs,
   (selection.value - Selection.full_value(selection.bits)).abs].max
end

# Sanity check the incremental weight and value, and the capacity, over random moves
def check_incremental_totals(selection)
  probe = selection
  500.times do
    probe = random_move(probe)
    raise "move broke the capacity" if probe.weight > CAPACITY
  end
  raise "incremental weight/value is wrong (off by #{drift(probe)})" if drift(probe).positive?
end

# --- Annealing --------------------------------------------------------------

# One run: calibrate the starting temperature, configure the gem's simulator
# and run it. The recorder only watches, turning the run into frames.
def anneal
  initial = random_start
  check_incremental_totals(initial)
  schedule = Examples::Schedule.calibrate(t_ratio: T_RATIO, steps: STEPS, scale: T_START_SCALE) do
    random_move(initial).energy - initial.energy
  end
  puts "seed #{SEED}: #{ITEMS} items, #{STEPS} steps, a frame every #{CAPTURE_EVERY}"
  puts format("problem: capacity %d of total weight %d, optimum %d, greedy %d (%.1f%%)",
              CAPACITY, WEIGHTS.sum, OPTIMUM, GREEDY, 100.0 * GREEDY / OPTIMUM)
  puts format("start: value %d, weight %d, temperature %.3f -> %.5f", initial.value, initial.weight,
              schedule.start_temp, schedule.end_temp)

  densities = VALUES.each_index.map { |i| VALUES[i].fdiv(WEIGHTS[i]) }
  recorder = Examples::Recorder.new(
    name: "knapsack", renderer: Examples::Renderers::Knapsack.new(size: GRID, scale: SCALE, densities: densities),
    legend: method(:legend), steps: STEPS, capture_every: CAPTURE_EVERY,
    measure: ->(selection) { { energy: selection.energy, value: selection.value, weight: selection.weight } },
    progress: "%<steps>8d  T=%<t>.4f  E=%<e>d"
  )
  simulator = Annealing::Simulator.new(
    energy_calculator: ->(step) { step.state.energy }, # -value: the Selection carries its own totals
    state_change: ->(step) { random_move(step.state) },
    cool_down: ->(step) { step.temperature * (1 - step.cooling_rate) },
    cooling_rate: schedule.cooling_rate,
    temperature: schedule.start_temp,
    termination_condition: lambda do |step|
      done = step.steps >= STEPS
      recorder.observe(step, done: done)
      done
    end,
    return_best: true
  )

  recorder.start(
    grid: GRID, seed: SEED, steps: STEPS, capture_every: CAPTURE_EVERY, scale: SCALE,
    start_temp: schedule.start_temp, end_temp: schedule.end_temp, cooling_rate: schedule.cooling_rate, swap: SWAP,
    initial_value: initial.value, capacity: CAPACITY, total_weight: WEIGHTS.sum, optimum: OPTIMUM, greedy: GREEDY
  )
  result = simulator.run(initial)
  recorder.finish(result)

  best = result.state
  puts format("done in %.1fs: value %d -> %d of optimum %d", recorder.elapsed, initial.value, best.value, OPTIMUM)
  puts format("result: gap %d (%.2f%% of optimum), greedy gap %d", OPTIMUM - best.value,
              100.0 * (OPTIMUM - best.value) / OPTIMUM, OPTIMUM - GREEDY)
  puts "incremental weight/value drift vs full recompute: #{drift(best)}"
end

# --- Pictures ---------------------------------------------------------------

# The legend on every frame: how the annealer is set up and where it is now,
# then how well the packing is going. The value is the negative of the energy.
def legend(settings, frame)
  fmt = Examples::Format
  [
    [["Iteration", "#{fmt.commas(frame[:steps])} of #{fmt.commas(settings[:steps])}"],
     ["Initial temperature", format("%.1f", settings[:start_temp])],
     ["Current temperature", format("%.3f", frame[:temperature])],
     ["Cooling rate", format("%.5f%% per step", settings[:cooling_rate] * 100)]],
    [["Items", ITEMS.to_s],
     ["Initial value", fmt.commas(settings[:initial_value])],
     ["Current value", fmt.commas(frame[:value])],
     ["Best possible value", format("%s (%.1f%% reached)", fmt.commas(OPTIMUM), 100.0 * frame[:value] / OPTIMUM)],
     ["Weight used", "#{frame[:weight]} of #{CAPACITY}"]]
  ]
end

# --- Composite --------------------------------------------------------------

# `compare` runs this script once per variant (here 9 iteration counts from the
# same items and starting pack) and stitches the tiles; without it, this calls
# anneal once.
Examples.main(
  __FILE__,
  name: "knapsack",
  renderer: Examples::Renderers::Knapsack,
  title: "0/1 knapsack: pack the most value",
  description: lambda do |composite|
    format("Pick which of %d items to put in a knapsack to get the highest total value. Every tile starts from " \
           "the same items and the same random starting pack; the tiles differ only in how many iterations the " \
           "annealer gets (fewest at top left).", composite.settings[:grid]**2)
  end,
  constraints: ["Each item is taken whole or left out: no partial or repeated items",
                "The total weight can never exceed the capacity (about 37% of all the weight)",
                "A move that would go over the capacity is rejected"],
  watch: ["The knapsack fills up almost at once: even the 500-iteration run ends at a weight of 940 of 942.",
          "After that, progress means trading items: packed (bright) squares move toward the bottom rows, where " \
          "the items with the most value per weight are.",
          "The value reached climbs with the iterations, from 90.4% of the best possible at 500 iterations to " \
          "99.6% at 200,000."],
  env: { "GRID" => 10, "SEED" => 7, "CAPTURE_EVERY" => 1000, "SCALE" => 32 },
  variants: [500, 1_000, 2_000, 5_000, 10_000, 20_000, 50_000, 100_000, 200_000].map { |steps| { "STEPS" => steps } },
  columns: 3,
  proof: { variant: 6, at: [20_000, 2_000] }
) { anneal }
