# frozen_string_literal: true

# Image unscramble: take a picture, shuffle its pixels into noise, then let the
# annealer put them back. Swaps are the only move, so the set of colors never
# changes; the annealer has to find which pixel belongs in which cell.
#
#   * The state is an immutable Grid. A move returns a NEW Grid and never
#     touches the old one, so a rejected move leaves the current state (and its
#     cached energy) intact.
#   * Energy is the sum, over every cell, of the CIELAB distance between the
#     pixel currently in that cell and the pixel the target has there. Zero
#     means the picture is restored. Neighbors do not matter at all, so a swap
#     only changes two terms and is very cheap to score.
#   * The starting temperature is calibrated from sampled swaps, and cooling is
#     geometric (temperature * (1 - cooling_rate)).
#
# Usage, from the repository root:
#
#   ruby -Ilib examples/image_unscramble.rb           one run, written to examples/output/
#   ruby -Ilib examples/image_unscramble.rb compare   the 3x3 composite in examples/images/
#
# Tunables: TARGET (a path, or an ImageMagick built-in such as rose: or logo:; it
# is cropped to a square), GRID, STEPS, SEED, SCALE, T_RATIO, FRAMES and
# CAPTURE_EVERY, plus the shared ones in examples/README.md. PANELS=state draws
# only the current picture (the composite does); the default shows it next to
# the target.

require "annealing"
require_relative "support/examples"
require_relative "support/renderers/image_unscramble"

# --- Tunables ---------------------------------------------------------------

GRID = Examples::Env.int("GRID", 64)
CELLS = GRID * GRID
STEPS = Examples::Env.int("STEPS", 10_000_000)
CAPTURE_EVERY = Examples::Env.capture_every(STEPS)
SEED = Examples::Env.seed
SCALE = Examples::Env.int("SCALE", 8) # pixels per cell in the images
T_RATIO = Examples::Env.float("T_RATIO", 0.001) # final temperature / starting temperature
TARGET = Examples::Env.string("TARGET", "rose:")

srand(SEED)

# --- Target image -----------------------------------------------------------

# A pixel is identified by where it sits in the target, so LAB[p] is the color
# of pixel p and also the color the target wants in cell p.
RGB = Examples::Renderers::ImageUnscramble.load_target(TARGET, GRID)
LAB = RGB.map { |r, g, b| Examples::Lab.from_rgb(r, g, b) }.freeze

# --- State ------------------------------------------------------------------

# Which target pixel sits in each cell, plus the cached energy
class Grid
  attr_reader :cells, :energy

  # Distance between the pixel in a cell and the target color for that cell
  def self.cell_cost(cells, cell)
    a = LAB[cells[cell]]
    b = LAB[cell]
    dl = a[0] - b[0]
    da = a[1] - b[1]
    db = a[2] - b[2]
    Math.sqrt((dl * dl) + (da * da) + (db * db))
  end

  def self.full_energy(cells)
    cells.each_index.sum { |cell| cell_cost(cells, cell) }
  end

  def initialize(cells, energy = self.class.full_energy(cells))
    @cells = cells.freeze
    @energy = energy
  end

  # Returns a new Grid with cells i and j swapped. The receiver is unchanged.
  def swap(i, j)
    return self if i == j

    before = self.class.cell_cost(cells, i) + self.class.cell_cost(cells, j)
    swapped = cells.dup
    swapped[i], swapped[j] = swapped[j], swapped[i]
    after = self.class.cell_cost(swapped, i) + self.class.cell_cost(swapped, j)
    self.class.new(swapped, energy + after - before)
  end

  # How many cells already show exactly the target's color
  def matched
    cells.each_index.count { |cell| RGB[cells[cell]] == RGB[cell] }
  end
end

def random_swap(grid)
  grid.swap(rand(CELLS), rand(CELLS))
end

# Sanity check the incremental energy against a full recompute
def check_incremental_energy(grid)
  probe = grid
  200.times { probe = random_swap(probe) }
  drift = (probe.energy - Grid.full_energy(probe.cells)).abs
  raise "incremental energy is wrong (off by #{drift})" if drift > 1e-6
end

# --- Annealing --------------------------------------------------------------

# One run: calibrate the starting temperature, configure the gem's simulator
# and run it. The recorder only watches, turning the run into frames.
def anneal
  initial = Grid.new((0...CELLS).to_a.shuffle(random: Random.new(SEED)))
  check_incremental_energy(initial)
  schedule = Examples::Schedule.calibrate(t_ratio: T_RATIO, steps: STEPS) { random_swap(initial).energy - initial.energy }
  puts "seed #{SEED}: unscrambling #{TARGET} on a #{GRID}x#{GRID} grid, #{STEPS} steps"
  puts format("temperature %.3f -> %.5f, initial energy %.1f", schedule.start_temp, schedule.end_temp, initial.energy)

  recorder = Examples::Recorder.new(
    name: "image_unscramble", renderer: Examples::Renderers::ImageUnscramble.new(size: GRID, scale: SCALE, rgb: RGB),
    legend: method(:legend), steps: STEPS, capture_every: CAPTURE_EVERY,
    measure: ->(grid) { { energy: grid.energy, matched: grid.matched } }, progress: "%<steps>9d  T=%<t>.4f  E=%<e>.1f"
  )
  simulator = Annealing::Simulator.new(
    energy_calculator: ->(step) { step.state.energy }, # the Grid carries its own energy
    state_change: ->(step) { random_swap(step.state) },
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
    target: TARGET, grid: GRID, seed: SEED, steps: STEPS, capture_every: CAPTURE_EVERY, scale: SCALE,
    start_temp: schedule.start_temp, end_temp: schedule.end_temp, cooling_rate: schedule.cooling_rate,
    initial_energy: initial.energy
  )
  result = simulator.run(initial)
  recorder.finish(result)

  best = result.state
  puts format("done in %.1fs: energy %.1f -> %.1f; %d of %d cells show the target's exact color",
              recorder.elapsed, initial.energy, best.energy, best.matched, CELLS)
  puts format("incremental energy drift vs full recompute: %.2e", (best.energy - Grid.full_energy(best.cells)).abs)
end

# --- Pictures ---------------------------------------------------------------

# The legend on every frame: how the annealer is set up and where it is now,
# then how well the picture is coming back
def legend(settings, frame)
  fmt = Examples::Format
  [
    [["Iteration", "#{fmt.commas(frame[:steps])} of #{fmt.commas(settings[:steps])}"],
     ["Initial temperature", format("%.1f", settings[:start_temp])],
     ["Current temperature", format("%.4f", frame[:temperature])],
     ["Cooling rate", fmt.percent_per_step(settings[:cooling_rate], significant: 3)]],
    [["Initial color error", fmt.commas(settings[:initial_energy])],
     ["Current color error", fmt.commas(frame[:energy])],
     ["Pixels correct", format("%.1f%%", 100.0 * frame[:matched] / CELLS)]]
  ]
end

# --- Composite --------------------------------------------------------------

# `compare` runs this script once per variant (here 8 iteration counts from the
# same shuffle, after a static target tile) and stitches the tiles; without it,
# this calls anneal once.
Examples.main(
  __FILE__,
  name: "image_unscramble",
  renderer: Examples::Renderers::ImageUnscramble,
  title: "Unscramble a picture",
  description: lambda do |composite|
    grid = composite.env["GRID"]
    "The pixels of a #{grid} x #{grid} picture were shuffled into noise, and the annealer swaps pixels to put " \
      "them back. The first tile is the target. The rest start from the same shuffle and differ only in how many " \
      "iterations they get (fewest first)."
  end,
  constraints: ["A move swaps two pixels, so every original color is used exactly once",
                "The only goal is the target's color in each cell; there are no rules about neighbors"],
  watch: ["The rose's shape comes back long before the pixels are right: after 1,000,000 iterations it is easy " \
          "to recognize, yet only 8.2% of the pixels are exactly correct.",
          "The long runs stay speckled with noise for longer, because they are still hot while the short runs " \
          "have already settled.",
          "More iterations put more pixels exactly in place: 14.9% at 2,000,000 iterations and 66.8% at " \
          "20,000,000, with the color error falling from 181,878 to 2,737.",
          "At 20,000,000 iterations a third of the pixels are still not exactly in place, yet the picture " \
          "looks right: the misplaced pixels hold colors almost identical to the ones they replaced."],
  env: { "GRID" => 64, "SEED" => 7, "CAPTURE_EVERY" => 200_000, "SCALE" => 5, "TARGET" => "rose:" },
  variants: [1_000_000, 2_000_000, 4_000_000, 6_000_000, 8_000_000, 12_000_000, 16_000_000, 20_000_000]
            .map { |steps| { "STEPS" => steps } },
  columns: 3,
  proof: { variant: -1, at: 8_000_000 }
) { anneal }
