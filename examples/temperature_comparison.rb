# frozen_string_literal: true

# Temperature comparison: what the temperature does. The problem is the
# traveling salesperson tour from traveling_salesman.rb (the same cities, the
# same immutable Tour and the same 2-opt move, loaded from that script). Every
# run gets the same number of iterations from the same starting tour; only the
# starting temperature differs, as a multiple of the calibrated one (at which
# the average worse move is accepted with probability 1/e at first).
#
#   * At 0 the annealer never accepts a worse move: it is a pure hill climber
#     and stops at the first tour that no single 2-opt move improves.
#   * Around 1x it accepts many worse moves early, which lets it climb out of
#     such dead ends, and settles as it cools.
#   * Much hotter, it accepts nearly every move for most of the run, so the
#     tour stays tangled and the run ends before it can settle.
#
# Every run cools geometrically to T_RATIO of its own start over its STEPS.
# The legend counts the worse moves accepted so far (see
# support/acceptance.rb for how they are counted from the steps the gem
# reports) and the share of recent proposals that were accepted.
#
# Usage, from the repository root:
#
#   ruby -Ilib examples/temperature_comparison.rb           one run, written to examples/output/
#   ruby -Ilib examples/temperature_comparison.rb compare   the 3x3 composite in examples/images/
#
# Tunables: TEMPERATURE_SCALE (the multiple of the calibrated temperature to
# start at, default 1), plus CITIES, STEPS, SEED, SCALE, T_RATIO, FRAMES and
# CAPTURE_EVERY as in traveling_salesman.rb and the shared ones in
# examples/README.md.

require "annealing"
require_relative "support/examples"
require_relative "traveling_salesman" # the cities, Tour, random_two_opt and nearest_neighbor_order

# --- Tunables ---------------------------------------------------------------

TEMPERATURE_SCALE = Examples::Env.float("TEMPERATURE_SCALE", 1.0)

raise ArgumentError, "TEMPERATURE_SCALE must not be negative" if TEMPERATURE_SCALE.negative?

# --- Annealing --------------------------------------------------------------

# One run at TEMPERATURE_SCALE x the calibrated starting temperature. The
# acceptance counter and the recorder only watch the steps the gem reports.
def anneal_at_scaled_temperature
  initial = Tour.new((0...CITIES).to_a.shuffle)
  check_incremental_length(initial)
  nearest = Tour.new(nearest_neighbor_order)
  calibrated = Examples::Schedule.calibrate(t_ratio: T_RATIO, steps: STEPS) do
    random_two_opt(initial).length - initial.length
  end
  # Only the start differs: every scale cools at the calibrated rate, to T_RATIO of its own start
  start_temp = TEMPERATURE_SCALE * calibrated.start_temp
  schedule = Examples::Schedule.new(start_temp: start_temp, end_temp: start_temp * T_RATIO,
                                    cooling_rate: calibrated.cooling_rate)
  puts "seed #{SEED}: #{CITIES} cities, #{STEPS} steps, a frame every #{CAPTURE_EVERY}"
  puts format("temperature %gx calibrated %.4f = %.4f -> %.6f, initial length %.4f", TEMPERATURE_SCALE,
              calibrated.start_temp, schedule.start_temp, schedule.end_temp, initial.length)

  counter = Examples::AcceptanceCounter.new
  recorder = Examples::Recorder.new(
    name: "temperature_comparison",
    renderer: Examples::Renderers::TravelingSalesman.new(points: POINTS, scale: SCALE),
    legend: method(:temperature_legend), steps: STEPS, capture_every: CAPTURE_EVERY,
    measure: ->(tour) { { energy: tour.length, worse: counter.worse, recent: counter.window_share } },
    progress: "%<steps>8d  T=%<t>.5f  len=%<e>.4f"
  )
  simulator = Annealing::Simulator.new(
    energy_calculator: ->(step) { step.state.length }, # the Tour carries its own length
    state_change: ->(step) { random_two_opt(step.state) },
    cool_down: ->(step) { step.temperature * (1 - step.cooling_rate) },
    cooling_rate: schedule.cooling_rate,
    temperature: schedule.start_temp,
    termination_condition: lambda do |step|
      counter.observe(step)
      done = step.steps >= STEPS
      recorder.observe(step, done: done)
      done
    end,
    return_best: true
  )

  recorder.start(
    cities: CITIES, seed: SEED, steps: STEPS, capture_every: CAPTURE_EVERY, scale: SCALE,
    calibrated_temp: calibrated.start_temp, temperature_scale: TEMPERATURE_SCALE,
    start_temp: schedule.start_temp, end_temp: schedule.end_temp, cooling_rate: schedule.cooling_rate,
    nearest_neighbor: nearest.length, initial_length: initial.length
  )
  result = simulator.run(initial)
  recorder.finish(result)

  best = result.state
  puts format("done in %.1fs at %gx: length %.4f -> %.4f (%+.1f%% vs nearest-neighbor), %d worse moves accepted",
              recorder.elapsed, TEMPERATURE_SCALE, initial.length, best.length,
              100 * ((best.length / nearest.length) - 1), counter.worse)
end

# --- Pictures ---------------------------------------------------------------

# The legend on every frame: the temperature settings and where the run is,
# then the tour and how many moves the annealer has been accepting
def temperature_legend(settings, frame)
  fmt = Examples::Format
  [
    [["Iteration", "#{fmt.commas(frame[:steps])} of #{fmt.commas(settings[:steps])}"],
     ["Temperature scale", format("%gx calibrated", settings[:temperature_scale])],
     ["Initial temperature", format("%.3f", settings[:start_temp])],
     ["Current temperature", format("%.4f", frame[:temperature])]],
    [["Current tour length", format("%.2f", frame[:energy])],
     ["Compared to nearest-neighbor", versus(frame[:energy], settings[:nearest_neighbor])],
     ["Worse moves accepted", fmt.commas(frame[:worse])],
     ["Recent moves accepted", format("%.1f%% of proposals", 100 * frame[:recent])]]
  ]
end

# --- Composite --------------------------------------------------------------

# `compare` runs this script once per variant (here 9 starting temperatures,
# coldest first, all with the same iterations from the same cities and tour)
# and stitches the tiles; without it, this does one run.
TEMPERATURE_SCALES = [0, 0.03, 0.1, 0.3, 1, 3, 10, 30, 100].freeze

Examples.main(
  __FILE__,
  name: "temperature_comparison",
  renderer: Examples::Renderers::TravelingSalesman,
  title: "Temperature: from hill climbing to boiling",
  description: lambda do |composite|
    "Find the shortest round trip through #{composite.env["CITIES"]} cities. Every tile starts from the same " \
      "cities and the same random tour and gets the same " \
      "#{Examples::Format.commas(composite.env["STEPS"].to_i)} iterations; only the starting temperature " \
      "differs, as a multiple of the calibrated temperature (coldest at top left). At 0 no worse move is ever " \
      "accepted (pure hill climbing). Every tile cools to 1% of its own start."
  end,
  constraints: ["Every city is visited exactly once",
                "The tour is one closed loop that returns to its start",
                "A move reverses a stretch of the tour (2-opt), so every tour stays valid"],
  watch: ["The cold tiles (0x to 0.3x) freeze early and stay there, ending between 9.25 and 9.63 long.",
          "The 1x tile ends best, at 9.18.",
          "The hot tiles (10x, 30x and 100x) never settle: they end at 11.0, 20.4 and 39.9, and their count of " \
          "worse moves accepted keeps climbing.",
          "The cold tours have no crossings and are only about 5% longer than the 1x tour, so that difference " \
          "shows in the legend more than in the picture.",
          "The share of recent moves accepted falls toward 0 as each tile cools; the 100x tile still accepts " \
          "about half of its moves at the end."],
  env: { "CITIES" => 130, "SEED" => 7, "STEPS" => 500_000, "CAPTURE_EVERY" => 20_000, "SCALE" => 320 },
  variants: TEMPERATURE_SCALES.map { |scale| { "TEMPERATURE_SCALE" => scale } },
  columns: 3,
  start_check_ignores: %i[temperature_scale start_temp end_temp],
  proof: { variant: 0, at: 500_000 }
) { anneal_at_scaled_temperature }
