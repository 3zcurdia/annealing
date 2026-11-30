# frozen_string_literal: true

# Traveling salesperson: visit every city once and return to the start, as
# short a trip as possible. The cities are random points in the unit square;
# the energy is the length of the closed tour.
#
#   * The state is an immutable Tour: a frozen array of city indices plus its
#     cached length. A move returns a NEW Tour and never touches the old one.
#   * The move is 2-opt: pick two positions and reverse the stretch of tour
#     between them. Only two edges change, so the new length is the old length
#     plus a delta computed from those four edge lengths in O(1). (Building the
#     new array is O(n), which is fine at this size.)
#   * The starting temperature is calibrated from sampled worsening moves (the
#     mean one is accepted with probability 1/e at first) and cooling is
#     geometric. The end ratio defaults to T_RATIO = 0.01 rather than 0.001,
#     because tour lengths are small numbers: a final temperature of 0.001 x
#     start (about 0.0003) is far below the length of a typical edge (about
#     0.07), so the last decade of cooling would only sit on a tour that is
#     already frozen.
#   * A nearest-neighbor tour from the same cities is computed as a baseline.
#
# Usage, from the repository root:
#
#   ruby -Ilib examples/traveling_salesman.rb           one run, written to examples/output/
#   ruby -Ilib examples/traveling_salesman.rb compare   the 3x3 composite in examples/images/
#
# Tunables: CITIES, STEPS, SEED, SCALE (map size in pixels), T_RATIO, FRAMES and
# CAPTURE_EVERY, plus the shared ones in examples/README.md.

require "annealing"
require_relative "support/examples"
require_relative "support/renderers/traveling_salesman"

# --- Tunables ---------------------------------------------------------------

CITIES = Examples::Env.int("CITIES", 130)
STEPS = Examples::Env.int("STEPS", 1_000_000)
CAPTURE_EVERY = Examples::Env.capture_every(STEPS)
SEED = Examples::Env.seed
SCALE = Examples::Env.int("SCALE", 320) # map size in pixels
T_RATIO = Examples::Env.float("T_RATIO", 0.01) # final temperature / starting temperature

raise ArgumentError, "CITIES must be at least 5" if CITIES < 5

srand(SEED)

# --- Cities -----------------------------------------------------------------

POINTS = Array.new(CITIES) { [rand, rand] }.freeze
# Flat distance matrix: DIST[(a * CITIES) + b]
DIST = Array.new(CITIES * CITIES) do |k|
  a = POINTS[k / CITIES]
  b = POINTS[k % CITIES]
  Math.hypot(a[0] - b[0], a[1] - b[1])
end.freeze

# --- State ------------------------------------------------------------------

# The order the cities are visited in, plus the cached length of the closed tour
class Tour
  attr_reader :order, :length

  def self.full_length(order)
    order.each_index.sum { |k| DIST[(order[k] * CITIES) + order[(k + 1) % CITIES]] }
  end

  def initialize(order, length = self.class.full_length(order))
    @order = order.freeze
    @length = length
  end

  # Returns a new Tour with the stretch between positions i and j (inclusive)
  # reversed. The receiver is unchanged.
  def two_opt(i, j)
    i, j = j, i if i > j
    return self if i == j || (i.zero? && j == CITIES - 1) # a full reversal is the same tour

    a = order[i - 1] # i - 1 is -1 when i is 0, which Ruby wraps to the last city
    b = order[i]
    c = order[j]
    d = order[(j + 1) % CITIES]
    delta = DIST[(a * CITIES) + c] + DIST[(b * CITIES) + d] - DIST[(a * CITIES) + b] - DIST[(c * CITIES) + d]
    flipped = order.dup
    flipped[i..j] = order[i..j].reverse
    self.class.new(flipped, length + delta)
  end
end

def random_two_opt(tour)
  tour.two_opt(rand(CITIES), rand(CITIES))
end

def nearest_neighbor_order
  left = (1...CITIES).to_a
  order = [0]
  until left.empty?
    here = order.last
    nearest = left.min_by { |city| DIST[(here * CITIES) + city] }
    left.delete(nearest)
    order << nearest
  end
  order
end

# Sanity check the incremental length against a full recompute
def check_incremental_length(tour)
  probe = tour
  200.times { probe = random_two_opt(probe) }
  drift = (probe.length - Tour.full_length(probe.order)).abs
  raise "incremental length is wrong (off by #{drift})" if drift > 1e-9
end

# --- Annealing --------------------------------------------------------------

# One run: calibrate the starting temperature, configure the gem's simulator
# and run it. The recorder only watches, turning the run into frames.
def anneal
  initial = Tour.new((0...CITIES).to_a.shuffle)
  check_incremental_length(initial)
  nearest = Tour.new(nearest_neighbor_order)
  schedule = Examples::Schedule.calibrate(t_ratio: T_RATIO, steps: STEPS) do
    random_two_opt(initial).length - initial.length
  end
  puts "seed #{SEED}: #{CITIES} cities, #{STEPS} steps, a frame every #{CAPTURE_EVERY}"
  puts format("temperature %.4f -> %.6f, initial length %.4f, nearest-neighbor length %.4f",
              schedule.start_temp, schedule.end_temp, initial.length, nearest.length)

  recorder = Examples::Recorder.new(
    name: "traveling_salesman", renderer: Examples::Renderers::TravelingSalesman.new(points: POINTS, scale: SCALE),
    legend: method(:legend), steps: STEPS, capture_every: CAPTURE_EVERY,
    measure: ->(tour) { { energy: tour.length } }, progress: "%<steps>8d  T=%<t>.5f  len=%<e>.4f"
  )
  simulator = Annealing::Simulator.new(
    energy_calculator: ->(step) { step.state.length }, # the Tour carries its own length
    state_change: ->(step) { random_two_opt(step.state) },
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
    cities: CITIES, seed: SEED, steps: STEPS, capture_every: CAPTURE_EVERY, scale: SCALE,
    start_temp: schedule.start_temp, end_temp: schedule.end_temp, cooling_rate: schedule.cooling_rate,
    nearest_neighbor: nearest.length, initial_length: initial.length
  )
  result = simulator.run(initial)
  recorder.finish(result)

  best = result.state
  puts format("done in %.1fs: length %.4f -> %.4f (%.1f%% lower; nearest-neighbor %.4f, annealed is %+.1f%% vs NN)",
              recorder.elapsed, initial.length, best.length, 100 * (1 - (best.length / initial.length)),
              nearest.length, 100 * ((best.length / nearest.length) - 1))
  puts format("incremental length drift vs full recompute: %.2e", (best.length - Tour.full_length(best.order)).abs)
end

# --- Pictures ---------------------------------------------------------------

# "15% shorter" or "3% longer" than the baseline
def versus(length, baseline)
  change = ((length / baseline) - 1) * 100
  change.negative? ? format("%.0f%% shorter", -change) : format("%.0f%% longer", change)
end

# The legend on every frame: how the annealer is set up and where it is now,
# then how good the tour is
def legend(settings, frame)
  fmt = Examples::Format
  [
    [["Iteration", "#{fmt.commas(frame[:steps])} of #{fmt.commas(settings[:steps])}"],
     ["Initial temperature", format("%.3f", settings[:start_temp])],
     ["Current temperature", format("%.4f", frame[:temperature])],
     ["Cooling rate", fmt.percent_per_step(settings[:cooling_rate])]],
    [["Cities", settings[:cities].to_s],
     ["Initial tour length", format("%.2f", settings[:initial_length])],
     ["Current tour length", format("%.2f", frame[:energy])],
     ["Nearest-neighbor tour", format("%.2f", settings[:nearest_neighbor])],
     ["Compared to nearest-neighbor", versus(frame[:energy], settings[:nearest_neighbor])]]
  ]
end

# --- Composite --------------------------------------------------------------

# `compare` runs this script once per variant (here 9 iteration counts from the
# same cities and starting tour) and stitches the tiles; without it, this calls
# anneal once.
Examples.main(
  __FILE__,
  name: "traveling_salesman",
  renderer: Examples::Renderers::TravelingSalesman,
  title: "Traveling salesperson: find the shortest round trip",
  description: lambda do |composite|
    "Find the shortest route that visits #{composite.env["CITIES"]} cities. Every tile starts from the same " \
      "cities and the same random tour; they differ only in how many iterations the annealer gets (fewest at top " \
      "left)."
  end,
  constraints: ["Every city is visited exactly once",
                "The route is one closed loop that returns to its start",
                "A move reverses a stretch of the route (2-opt), so every tour stays valid"],
  watch: ["Every tile starts as a tangle of long edges crossing the map; edges uncross and shorten as it cools.",
          "The 10,000-iteration run runs out of time and ends 18% longer than the nearest-neighbor tour.",
          "The longer runs still look tangled at 30,000 iterations, because they are cooling more slowly.",
          "From about 350,000 iterations on, extra iterations stop helping: those runs all end 17% to 18% shorter " \
          "than the nearest-neighbor tour, and a longer run can end slightly worse, since the search is random."],
  env: { "CITIES" => 130, "SEED" => 7, "CAPTURE_EVERY" => 10_000, "SCALE" => 320 },
  variants: [10_000, 25_000, 50_000, 100_000, 200_000, 350_000, 600_000, 1_000_000, 1_500_000]
            .map { |steps| { "STEPS" => steps } },
  columns: 3,
  proof: { variant: 7, at: 300_000 }
) { anneal }
