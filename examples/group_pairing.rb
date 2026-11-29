# frozen_string_literal: true

# Group pairing: split a room of 60 members into groups of GROUP_SIZE (4, 5
# or 6 in the composite) for "next week", so that members who were grouped together in recent
# weeks are not grouped together again. This is the weekly grouping problem
# that a team-rotation or coffee-chat tool faces whenever the group size is
# above 2.
#
# The energy (shown as the "repetition score") is the cost of repeating past
# groupings, weighted by how recent they were:
#
#   E = sum over groups, sum over every pair {a, b} in the group, sum over
#       every history index i where a and b shared a group in week i, of exp(i)
#
# History is an array of past weeks, OLDEST FIRST, so the most recent week has
# the largest index and the largest weight: with 12 weeks, repeating last
# week's pairing costs exp(11) ~ 59,874 and one from 12 weeks ago costs 1.
#
# Kept simple: no forbidden pairings; one room with its own history; the
# prior history is HISTORY seeded weeks, each a shuffle annealed for
# HISTORY_STEPS against the weeks before it; 60 divides by 4, 5 and 6, so
# there are no uneven groups. A move swaps two uniformly chosen members of two
# different groups and returns a new frozen Grouping. Cooling is calibrated
# and geometric, and a run stops early if it reaches zero energy.
#
# The energy is incremental: a matrix W[a][b] holds each pair's history cost,
# and a swap of a (group g) with b (group h) changes the energy by
#   sum over x in g - {a} of (W[b][x] - W[a][x]) + sum over y in h - {b} of (W[a][y] - W[b][y]).
#
# Usage, from the repository root:
#
#   ruby -Ilib examples/group_pairing.rb           one run, written to examples/output/
#   ruby -Ilib examples/group_pairing.rb compare   the 3x3 composite in examples/images/
#
# Tunables: GROUP_SIZE, MEMBERS, HISTORY, HISTORY_MODE (anneal or shuffle),
# HISTORY_STEPS, STEPS, SEED, T_RATIO, FRAMES and CAPTURE_EVERY, plus the
# shared ones in examples/README.md. Two runs with the same SEED, GROUP_SIZE,
# MEMBERS and HISTORY start from the same history, the same grouping and the
# same calibrated temperature.

require "annealing"
require "digest"
require_relative "support/examples"
require_relative "support/renderers/group_pairing"

# --- Tunables ---------------------------------------------------------------

GROUP_SIZE = Examples::Env.int("GROUP_SIZE", 4)
MEMBERS = Examples::Env.int("MEMBERS", 60)
HISTORY = Examples::Env.int("HISTORY", 12)
# How the prior history is built: anneal (each week annealed against the weeks
# before it, HISTORY_STEPS steps) or shuffle (plain random weeks)
HISTORY_MODE = Examples::Env.string("HISTORY_MODE", "anneal")
HISTORY_STEPS = Examples::Env.int("HISTORY_STEPS", 20_000)
STEPS = Examples::Env.int("STEPS", 100_000)
CAPTURE_EVERY = Examples::Env.capture_every(STEPS)
SEED = Examples::Env.seed
T_RATIO = Examples::Env.float("T_RATIO", 1e-5) # final temperature / starting temperature

raise ArgumentError, "HISTORY_MODE must be anneal or shuffle" unless %w[anneal shuffle].include?(HISTORY_MODE)
raise ArgumentError, "GROUP_SIZE must be 3 or more" if GROUP_SIZE < 3
raise ArgumentError, "MEMBERS must divide by GROUP_SIZE" unless (MEMBERS % GROUP_SIZE).zero?

GROUPS = MEMBERS / GROUP_SIZE
PAIRS = GROUPS * GROUP_SIZE * (GROUP_SIZE - 1) / 2 # in-group pairs in any grouping

srand(SEED)

# --- State ------------------------------------------------------------------

# The groups (frozen arrays of member ids) plus the cached energy
class Grouping
  # The cost table for a history (an array of weeks, oldest first): w[a][b] =
  # sum of exp(i) over the weeks i in which a and b shared a group, and
  # last[a][b] = the most recent such i (nil if they never met), for drawing
  class Weights
    attr_reader :w, :last

    def initialize(sessions, members)
      w = Array.new(members) { Array.new(members, 0.0) }
      last = Array.new(members) { Array.new(members) }
      sessions.each_with_index do |session, i|
        session.each do |group|
          group.combination(2) do |a, b|
            w[a][b] += Math.exp(i)
            w[b][a] += Math.exp(i)
            last[a][b] = last[b][a] = i
          end
        end
      end
      @w = w.each(&:freeze).freeze
      @last = last.each(&:freeze).freeze
    end
  end

  attr_reader :groups, :energy, :weights

  def self.full_energy(groups, weights)
    w = weights.w
    groups.sum { |group| group.combination(2).sum { |a, b| w[a][b] } }
  end

  def initialize(groups, weights, energy = self.class.full_energy(groups, weights))
    @groups = groups.each(&:freeze).freeze
    @weights = weights
    # A conflict-free grouping can come out as +-1e-10 from the running sum;
    # snap it to exactly zero so the zero-energy stop sees it. (The smallest
    # real cost is exp(0) = 1, so nothing real is lost.)
    @energy = energy.abs < 1e-6 ? 0.0 : energy
  end

  def full_energy
    self.class.full_energy(groups, weights)
  end

  # Returns a new Grouping with member slot i of group g and slot j of group h
  # swapped. The receiver is unchanged.
  def swap(g, i, h, j)
    return self if g == h

    from = groups[g]
    to = groups[h]
    a = from[i]
    b = to[j]
    wa = weights.w[a]
    wb = weights.w[b]
    delta = 0.0
    from.each_with_index { |x, k| delta += wb[x] - wa[x] unless k == i }
    to.each_with_index { |y, k| delta += wa[y] - wb[y] unless k == j }

    new_from = from.dup
    new_from[i] = b
    new_to = to.dup
    new_to[j] = a
    new_groups = groups.dup
    new_groups[g] = new_from
    new_groups[h] = new_to
    self.class.new(new_groups, weights, energy + delta)
  end

  # Pairs in the same group that met before: [a, b, most recent week index]
  def conflicts
    last = weights.last
    groups.flat_map do |group|
      group.combination(2).filter_map { |a, b| [a, b, last[a][b]] if last[a][b] }
    end
  end
end

def random_swap(grouping)
  g = rand(GROUPS)
  h = rand(GROUPS - 1)
  h += 1 if h >= g
  grouping.swap(g, rand(GROUP_SIZE), h, rand(GROUP_SIZE))
end

# The mean worsening swap, or 1.0 when no swap makes things worse (the first
# history week, which has nothing to repeat)
def calibrated_temperature(grouping)
  worsening = Array.new(2_000) { random_swap(grouping).energy - grouping.energy }.select(&:positive?)
  worsening.empty? ? 1.0 : worsening.sum / worsening.size
end

# A plain annealing run (no frames), used to build the prior history
def quick_anneal(grouping, steps)
  start_temp = calibrated_temperature(grouping)
  Annealing::Simulator.new(
    energy_calculator: ->(step) { step.state.energy },
    state_change: ->(step) { random_swap(step.state) },
    cool_down: ->(step) { step.temperature * (1 - step.cooling_rate) },
    cooling_rate: 1 - (T_RATIO**(1.0 / steps)),
    temperature: start_temp,
    termination_condition: ->(step) { step.steps >= steps || step.energy.zero? },
    return_best: true
  ).run(grouping).state
end

# --- History ----------------------------------------------------------------

# Oldest first. Each week is a shuffle annealed against the weeks before it
# (HISTORY_MODE=shuffle skips the annealing). Everything random that the start
# depends on is drawn here, before anything that depends on STEPS.
MEMBER_IDS = (0...MEMBERS).to_a.freeze
sessions = []
HISTORY.times do
  shuffled = MEMBER_IDS.shuffle.each_slice(GROUP_SIZE).to_a
  week = Grouping.new(shuffled, Grouping::Weights.new(sessions, MEMBERS))
  week = quick_anneal(week, HISTORY_STEPS) if HISTORY_MODE == "anneal"
  sessions << week.groups
end
HISTORY_SESSIONS = sessions.freeze
WEIGHTS = Grouping::Weights.new(HISTORY_SESSIONS, MEMBERS)

# Sanity check the incremental energy against a full recompute
def check_incremental_energy(grouping)
  probe = grouping
  500.times { probe = random_swap(probe) }
  drift = (probe.energy - probe.full_energy).abs
  raise "incremental energy is wrong (off by #{drift})" if drift > 1e-6 * [probe.energy, 1].max
end

# --- Annealing --------------------------------------------------------------

# One run: calibrate the starting temperature, configure the gem's simulator
# and run it. The recorder only watches, turning the run into frames.
def anneal
  initial = Grouping.new(MEMBER_IDS.shuffle.each_slice(GROUP_SIZE).to_a, WEIGHTS)
  check_incremental_energy(initial)
  schedule = Examples::Schedule.calibrate(t_ratio: T_RATIO, steps: STEPS) { random_swap(initial).energy - initial.energy }
  digest = Digest::SHA256.hexdigest(JSON.generate([HISTORY_SESSIONS, initial.groups]))[0, 12]
  puts "seed #{SEED}: #{MEMBERS} members in groups of #{GROUP_SIZE}, #{HISTORY} weeks of history, " \
       "#{STEPS} steps, a frame every #{CAPTURE_EVERY}"
  puts format("start: group_size=%<g>d seed=%<s>d digest=%<d>s temperature=%<t>.6f energy=%<e>.6f",
              g: GROUP_SIZE, s: SEED, d: digest, t: schedule.start_temp, e: initial.energy)

  recorder = Examples::Recorder.new(
    name: "group_pairing",
    renderer: Examples::Renderers::GroupPairing.new(group_size: GROUP_SIZE, members: MEMBERS, history: HISTORY,
                                                    last: WEIGHTS.last),
    legend: method(:legend), steps: STEPS, capture_every: CAPTURE_EVERY,
    measure: lambda do |grouping|
      conflicts = grouping.conflicts
      { energy: grouping.energy, repeats: conflicts.size, unique: PAIRS - conflicts.size,
        last_week: conflicts.count { |_, _, last| last == HISTORY - 1 },
        # How many weeks ago the most recent repeated pair last shared a group (nil: no repeats)
        latest_repeat: conflicts.map { |_, _, last| HISTORY - last }.min }
    end
  )
  simulator = Annealing::Simulator.new(
    energy_calculator: ->(step) { step.state.energy }, # the Grouping carries its own energy
    state_change: ->(step) { random_swap(step.state) },
    cool_down: ->(step) { step.temperature * (1 - step.cooling_rate) },
    cooling_rate: schedule.cooling_rate,
    temperature: schedule.start_temp,
    termination_condition: lambda do |step|
      done = step.steps >= STEPS || step.energy.zero? # no repeats left: nothing can improve on zero
      recorder.observe(step, done: done)
      done
    end,
    return_best: true
  )

  recorder.start(
    group_size: GROUP_SIZE, members: MEMBERS, history: HISTORY, seed: SEED, steps: STEPS,
    capture_every: CAPTURE_EVERY, start_temp: schedule.start_temp, end_temp: schedule.end_temp,
    initial_energy: initial.energy, cooling_rate: schedule.cooling_rate, digest: digest
  )
  result = simulator.run(initial)
  recorder.finish(result)

  best = result.state
  conflicts = best.conflicts
  puts format("done in %.1fs (%d steps, %.0f steps/s; %d frames): energy %.1f -> %.1f",
              recorder.elapsed, result.iteration, result.iteration / recorder.elapsed, recorder.frames.size,
              initial.energy, best.energy)
  puts format("repeats %d -> %d (last week %d -> %d)", recorder.frames.first[:repeats], conflicts.size,
              recorder.frames.first[:last_week], conflicts.count { |_, _, last| last == HISTORY - 1 })
  puts format("incremental energy drift vs full recompute: %.2e (relative %.2e)", (best.energy - best.full_energy).abs,
              (best.energy - best.full_energy).abs / [initial.energy, 1].max)
end

# --- Pictures ---------------------------------------------------------------

# Temperatures as the legend shows them: whole numbers with commas from 100 up
def temp_text(temperature)
  if temperature >= 100 then Examples::Format.commas(temperature)
  elsif temperature >= 10 then format("%.1f", temperature)
  else format("%.3f", temperature)
  end
end

# The legend on every frame: how the annealer is set up and where it is now,
# then how well the grouping is going
def legend(settings, frame)
  fmt = Examples::Format
  [
    [["Iteration", "#{fmt.commas(frame[:steps])} of #{fmt.commas(settings[:steps])}"],
     ["Initial temperature", temp_text(settings[:start_temp])],
     ["Current temperature", temp_text(frame[:temperature])],
     ["Cooling rate", fmt.percent_per_step(settings[:cooling_rate], significant: 3)]],
    [["Group size", "#{GROUP_SIZE} people"],
     ["Initial repetition score", fmt.commas(settings[:initial_energy])],
     ["Current repetition score", fmt.commas(frame[:energy])],
     ["Unique pairs", "#{fmt.commas(frame[:unique])} of #{fmt.commas(PAIRS)}"],
     ["Repeated from last week", fmt.commas(frame[:last_week])],
     ["Most recent repeat", latest_repeat_text(frame[:latest_repeat])]]
  ]
end

# "none", "last week" or "10 weeks ago"
def latest_repeat_text(weeks)
  case weeks
  when nil then "none"
  when 1 then "last week"
  else "#{weeks} weeks ago"
  end
end

# --- Composite --------------------------------------------------------------

# `compare` runs this script once per variant and stitches the tiles; without
# it, this calls anneal once. Rows are iteration counts and columns are group
# sizes, so variants go iterations first, then group size (reading order);
# each group size checks its own same start.
GROUP_PAIRING_SIZES = [4, 5, 6].freeze
GROUP_PAIRING_ITERATIONS = [500, 5_000, 100_000].freeze

Examples.main(
  __FILE__,
  name: "group_pairing",
  renderer: Examples::Renderers::GroupPairing,
  title: "Weekly grouping: avoid repeat pairings",
  description: "Split 60 people into groups for next week without putting together people who were " \
               "grouped in the past 12 weeks (the more recent the repeat, the higher the repetition score). " \
               "Each box is one group, each dot a person, and a line joins two people in the same group. " \
               "Rows are the number of iterations the annealer gets (fewest at the top); columns are " \
               "the group size (4, 5, 6). Every group box is the same size, so the tiles for bigger groups " \
               "(fewer groups) are narrower.",
  constraints: ["Everyone is in exactly one group",
                "All groups are the same size",
                "A move swaps two people between groups, so group sizes never change"],
  watch: ["The first frame is full of red and magenta lines: 6, 9 and 12 pairs (groups of 4, 5 and 6) were " \
          "grouped together last week.",
          "Last week costs the most, so even the 500-iteration tiles end with 0 pairs repeated from last week.",
          "With more iterations the repeats that remain get older and their lines cooler: after 100,000 " \
          "iterations the most recent repeat is 11 weeks ago for groups of 4, 7 for groups of 5 and 5 for " \
          "groups of 6, drawn in green, yellow and orange.",
          "Bigger groups make more pairs and leave more repeats: after 100,000 iterations groups of 4 have 81 of " \
          "90 pairs new, groups of 5 have 69 of 120 and groups of 6 have 50 of 150.",
          "Short runs are visibly worse: with 500 iterations groups of 6 still score 113,234 (19,850 after " \
          "100,000) and groups of 4 score 1,029 (14 after 100,000)."],
  env: { "SEED" => 7, "CAPTURE_EVERY" => 500 },
  variants: GROUP_PAIRING_ITERATIONS.product(GROUP_PAIRING_SIZES)
                                    .map { |steps, size| { "STEPS" => steps, "GROUP_SIZE" => size } },
  columns: GROUP_PAIRING_SIZES.size,
  same_start_by: :group_size,
  proof: { variant: GROUP_PAIRING_ITERATIONS.product(GROUP_PAIRING_SIZES).index([100_000, 4]), at: 2_500 }
) { anneal }
