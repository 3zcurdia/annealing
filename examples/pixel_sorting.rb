# frozen_string_literal: true

# Pixel sorting: start from a grid of random-noise pixels and rearrange them
# (swaps only, so the set of colors never changes) until like colors sit next
# to each other.
#
#   * The state is an immutable Grid. A move returns a NEW Grid and never
#     touches the old one, so a rejected move leaves the current state (and its
#     cached energy) intact.
#   * Energy is the sum of CIELAB distances over neighbor edges on a torus (the
#     same wrap-around the swaps use).
#   * Energy is updated incrementally. A swap only changes the edges touching
#     the two cells, so each candidate costs ~16 edges, not the whole grid. The
#     energy calculator just reads the value the Grid already carries.
#   * The starting temperature is calibrated from sampled swaps, and cooling is
#     geometric (temperature * (1 - cooling_rate)).
#
# Usage, from the repository root:
#
#   ruby -Ilib examples/pixel_sorting.rb           one run, written to examples/output/
#   ruby -Ilib examples/pixel_sorting.rb compare   the 3x3 composite in examples/images/
#
# Tunables: GRID, STEPS, SEED, SCALE, T_RATIO, LOCAL_SWAP, RADIUS, FRAMES and
# CAPTURE_EVERY, plus the shared ones in examples/README.md. Two runs with the
# same SEED, GRID and CAPTURE_EVERY start from the same noise and the same
# calibrated temperature, so only the settings you change differ.

require "annealing"
require_relative "support/examples"
require_relative "support/renderers/pixel_grid"

# --- Tunables ---------------------------------------------------------------

GRID = Examples::Env.int("GRID", 32)
CELLS = GRID * GRID
STEPS = Examples::Env.int("STEPS", 2_000_000)
CAPTURE_EVERY = Examples::Env.capture_every(STEPS)
SEED = Examples::Env.seed
SCALE = Examples::Env.int("SCALE", 16) # pixels per cell in the images
T_RATIO = Examples::Env.float("T_RATIO", 0.001) # final temperature / starting temperature
# Chance a move swaps with a nearby cell rather than any cell on the grid
LOCAL_SWAP = Examples::Env.float("LOCAL_SWAP", 0.5)
RADIUS = Examples::Env.int("RADIUS", 3)

raise ArgumentError, "GRID must be at least 3 so neighbors are distinct" if GRID < 3

srand(SEED)

# --- Colors -----------------------------------------------------------------

# Every cell starts with its own random color; a Grid only stores which color
# id sits in each cell.
RGB = Array.new(CELLS) { Array.new(3) { rand(256) } }.freeze
LAB = RGB.map { |r, g, b| Examples::Lab.from_rgb(r, g, b) }.freeze

# --- Edges ------------------------------------------------------------------

# Each undirected neighbor edge once, with a weight (diagonals count less
# because they are farther apart). Cells wrap around the edges of the grid.
edges = []
edges_of = Array.new(CELLS) { [] }
GRID.times do |y|
  GRID.times do |x|
    i = (y * GRID) + x
    [-1, 0, 1].product([-1, 0, 1]).each do |dx, dy|
      next if dx.zero? && dy.zero?

      j = (((y + dy) % GRID) * GRID) + ((x + dx) % GRID)
      next unless i < j

      edges << [i, j, dx.zero? || dy.zero? ? 1.0 : 1 / Math.sqrt(2)]
      edges_of[i] << (edges.size - 1)
      edges_of[j] << (edges.size - 1)
    end
  end
end
EDGES = edges.freeze
EDGES_OF = edges_of.each(&:freeze).freeze

# --- State ------------------------------------------------------------------

# Which color id sits in each cell, plus the cached energy
class Grid
  attr_reader :cells, :energy

  def self.edge_cost(cells, edge_id)
    i, j, weight = EDGES[edge_id]
    a = LAB[cells[i]]
    b = LAB[cells[j]]
    dl = a[0] - b[0]
    da = a[1] - b[1]
    db = a[2] - b[2]
    weight * Math.sqrt((dl * dl) + (da * da) + (db * db))
  end

  def self.full_energy(cells)
    EDGES.each_index.sum { |edge_id| edge_cost(cells, edge_id) }
  end

  def initialize(cells, energy = self.class.full_energy(cells))
    @cells = cells.freeze
    @energy = energy
  end

  # Returns a new Grid with cells i and j swapped. The receiver is unchanged.
  def swap(i, j)
    return self if i == j

    touched = EDGES_OF[i] | EDGES_OF[j] # union, so a shared edge counts once
    before = touched.sum { |edge_id| self.class.edge_cost(cells, edge_id) }
    swapped = cells.dup
    swapped[i], swapped[j] = swapped[j], swapped[i]
    after = touched.sum { |edge_id| self.class.edge_cost(swapped, edge_id) }
    self.class.new(swapped, energy + after - before)
  end
end

def random_swap(grid)
  i = rand(CELLS)
  j = if rand < LOCAL_SWAP
        x = ((i % GRID) + rand(-RADIUS..RADIUS)) % GRID
        y = ((i / GRID) + rand(-RADIUS..RADIUS)) % GRID
        (y * GRID) + x
      else
        rand(CELLS)
      end
  grid.swap(i, j)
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
  initial = Grid.new((0...CELLS).to_a)
  check_incremental_energy(initial)
  schedule = Examples::Schedule.calibrate(t_ratio: T_RATIO, steps: STEPS) { random_swap(initial).energy - initial.energy }
  puts "seed #{SEED}: #{GRID}x#{GRID} grid, #{STEPS} steps, a frame every #{CAPTURE_EVERY}"
  puts format("temperature %.3f -> %.5f, initial energy %.1f", schedule.start_temp, schedule.end_temp, initial.energy)

  recorder = Examples::Recorder.new(
    name: "pixel_sorting", renderer: Examples::Renderers::PixelGrid.new(size: GRID, scale: SCALE, colors: RGB),
    legend: method(:legend), steps: STEPS, capture_every: CAPTURE_EVERY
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
    grid: GRID, seed: SEED, steps: STEPS, capture_every: CAPTURE_EVERY, scale: SCALE,
    start_temp: schedule.start_temp, end_temp: schedule.end_temp, cooling_rate: schedule.cooling_rate,
    initial_energy: initial.energy, local_swap: LOCAL_SWAP, radius: RADIUS
  )
  result = simulator.run(initial)
  recorder.finish(result)

  best = result.state
  puts format("done in %.1fs: energy %.1f -> %.1f (%.1f%% lower)", recorder.elapsed, initial.energy, best.energy,
              100 * (1 - (best.energy / initial.energy)))
  puts format("incremental energy drift vs full recompute: %.2e", (best.energy - Grid.full_energy(best.cells)).abs)
end

# --- Pictures ---------------------------------------------------------------

# The legend on every frame: how the annealer is set up and where it is now,
# then how well the problem is going
def legend(settings, frame)
  fmt = Examples::Format
  [
    [["Iteration", "#{fmt.commas(frame[:steps])} of #{fmt.commas(settings[:steps])}"],
     ["Initial temperature", fmt.temperature(settings[:start_temp])],
     ["Current temperature", fmt.temperature(frame[:temperature])],
     ["Cooling rate", fmt.percent_per_step(settings[:cooling_rate])],
     ["Nearby swaps", format("%d%% within %d cells", settings[:local_swap] * 100, settings[:radius])]],
    [["Grid size", "#{GRID} x #{GRID} pixels"],
     ["Initial color difference", fmt.commas(settings[:initial_energy])],
     ["Current color difference", fmt.commas(frame[:energy])],
     ["Difference removed", format("%.1f%%", 100 * (1 - (frame[:energy] / settings[:initial_energy])))]]
  ]
end

# --- Composite --------------------------------------------------------------

# `compare` runs this script once per variant (here 9 iteration counts from the
# same start) and stitches the tiles; without it, this calls anneal once.
Examples.main(
  __FILE__,
  name: "pixel_sorting",
  renderer: Examples::Renderers::PixelGrid,
  title: "Pixel sorting: gather similar colors",
  description: "A 32 x 32 grid of random colors is rearranged so that similar colors end up next to each other. " \
               "Every tile starts from the same noise and differs only in how many iterations the annealer gets " \
               "(fewest at top left).",
  constraints: ["A move swaps two pixels, so every color is used exactly once",
                "The grid wraps around its edges",
                "Each pixel is compared with its 8 neighbors; diagonal neighbors count less"],
  watch: ["The short runs cool quickly and freeze into small, blotchy patches.",
          "The long runs stay noisy for a while: their temperature falls slowly, so early on they still accept " \
          "many swaps that make things worse.",
          "More iterations give larger, smoother regions of color: 54% of the color difference is removed after " \
          "50,000 iterations and 78.6% after 2,000,000.",
          "The gains shrink: going from 1,000,000 to 2,000,000 iterations only takes the figure from 77.2% to 78.6%."],
  env: { "GRID" => 32, "SEED" => 7, "CAPTURE_EVERY" => 10_000, "SCALE" => 10 },
  variants: [50_000, 100_000, 200_000, 400_000, 600_000, 800_000, 1_000_000, 1_500_000, 2_000_000]
            .map { |steps| { "STEPS" => steps } },
  columns: 3,
  proof: { variant: -1, at: 600_000 }
) { anneal }
