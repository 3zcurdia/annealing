# Visualization examples

Each example here sets up a problem for the `annealing` gem, runs it, and records the run as an
animation. In every one the annealer makes small random changes to a candidate answer. It keeps
every change that makes the answer better. A change that makes the answer worse is kept only some of
the time: often while the temperature is high, and rarely once it has cooled. That is what lets it
climb out of dead ends early on and settle on a good answer at the end.

New to the gem? Start with [`getting_started.rb`](getting_started.rb), a short program with no
helper code, then read [Reading the gem usage](#reading-the-gem-usage) below. The animated examples
build on the same pattern.

Each composite stitches several runs into one animation, one run per tile, with a legend and a
temperature bar on every tile. Most tiles start from the same state and differ only in how many
iterations the annealer gets, so you can see how much the extra time buys. Each example also has a
page in `pages/` that shows the animation with the problem, its constraints, what varies between
the tiles and what to watch for; open [`pages/index.md`](pages/index.md) to see them
all.

| Example | What it shows | Script | Page | Animation (size) |
| --- | --- | --- | --- | --- |
| Pixel sorting | A 32 x 32 grid of random colors is rearranged, by swapping pixels, until similar colors sit next to each other. | [`pixel_sorting.rb`](pixel_sorting.rb) | [Page](pages/pixel_sorting.md) | [WebP](images/pixel_sorting.webp) 1.02 MB |
| Image unscramble | A 64 x 64 photo shuffled into noise is put back by swapping pixels, shown at eight iteration counts next to the target. | [`image_unscramble.rb`](image_unscramble.rb) | [Page](pages/image_unscramble.md) | [WebP](images/image_unscramble.webp) 2.41 MB |
| Traveling salesman | A closed route through 130 random cities straightens out as the annealer gets more iterations, with a nearest-neighbor tour as the baseline. | [`traveling_salesman.rb`](traveling_salesman.rb) | [Page](pages/traveling_salesman.md) | [WebP](images/traveling_salesman.webp) 4.14 MB |
| Group pairing | Splits 60 people into groups of 4, 5 or 6 so that people grouped together in the past 12 weeks (recent weeks weighted most) are not grouped again. Each line between group members is colored by how recently the pair was last grouped, from white (never) to magenta (last week); every group box is the same size, so the tiles for bigger groups are narrower. | [`group_pairing.rb`](group_pairing.rb) | [Page](pages/group_pairing.md) | [WebP](images/group_pairing.webp) 1.61 MB |
| Knapsack | Packs the most value into a fixed weight limit from 100 items. Each square is an item, shaded by value per weight and dimmed when left out. | [`knapsack.rb`](knapsack.rb) | [Page](pages/knapsack.md) | [WebP](images/knapsack.webp) 0.31 MB |
| Temperature comparison | The 130-city tour from the traveling salesman example, run nine times with the same iterations from the same start, at starting temperatures from 0 (pure hill climbing) to 100 times the calibrated one. Cold runs freeze early, hot runs never settle, and the shortest tour comes from around 1x. The legend counts the worse moves accepted. | [`temperature_comparison.rb`](temperature_comparison.rb) | [Page](pages/temperature_comparison.md) | [WebP](images/temperature_comparison.webp) 2.82 MB |

The animations are lossless WebP, so your viewer needs to support animated WebP. Add `FORMAT=gif` or
`FORMAT=both` to a run to get a GIF as well (GIFs are limited to 256 colors, which visibly posterizes
the image unscramble photo).

## Reading the gem usage

Every script builds one `Annealing::Simulator` and runs it. This is the call from
[`pixel_sorting.rb`](pixel_sorting.rb), simplified (in the script the termination lambda also hands each step to
`recorder.observe`, which captures frames) and annotated. Everything else in the scripts is the problem
itself (state, energy, moves) or the image code in `support/`, which you can ignore when learning
the gem.

```ruby
simulator = Annealing::Simulator.new(
  energy_calculator: ->(step) { step.state.energy },
  state_change: ->(step) { random_swap(step.state) },
  cool_down: ->(step) { step.temperature * (1 - step.cooling_rate) },
  cooling_rate: schedule.cooling_rate,
  temperature: schedule.start_temp,
  termination_condition: ->(step) { step.steps >= STEPS },
  return_best: true
)
best = simulator.run(initial).state
```

Every callable receives one `Annealing::Step` with `state`, `energy`, `temperature`,
`cooling_rate` and `steps` (the number of steps taken so far).

| Argument | What it does | What to watch for |
| --- | --- | --- |
| `energy_calculator` | Returns how bad a state is, as a number. Lower is better, and the annealer is trying to reach the lowest value it can. | Read a cached value when you can (these scripts update the energy incrementally as part of each move), because it runs on every step. Don't call `step.energy` inside it: that calls the calculator and recurses forever. |
| `state_change` | Proposes the next state: a small random tweak of `step.state`. | Return a new object and never modify the one you were given. The annealer keeps the old state when it rejects the new one, so editing it in place corrupts the run. These scripts use frozen state objects to rule that out. |
| `temperature` | The starting temperature, a Float. A hotter annealer accepts worse states more often. | Pick it relative to your energy scale: a good start is about the size of a typical worsening move. The scripts sample some moves and set the start temperature to the mean worsening move. |
| `cooling_rate` | A positive Float handed to `cool_down` through `step.cooling_rate`. | Its meaning is up to your `cool_down`. Here it is the share of the temperature lost per step. |
| `cool_down` | Returns the next temperature. | The built-in coolers (`Annealing::Configuration::Coolers`) subtract. The scripts multiply instead, so the temperature falls quickly at first and slowly at the end. |
| `termination_condition` | Returns true when the run should stop. | A multiplied temperature never reaches 0, so the scripts stop on `step.steps`. The default stops when the temperature reaches 0. |
| `return_best` | Return the best state seen instead of the last one. | On by default. |

`simulator.run(initial)` returns an `Annealing::Metal`, and its `state` is the answer.

The scripts choose the temperatures like this: the start temperature comes from sampled moves, the
end temperature is the start times a ratio (`T_RATIO`, usually 0.001 to 0.01), and the cooling rate
is `1 - (end / start) ** (1.0 / steps)`, which makes the multiplied temperature land on the end
temperature after exactly `steps` steps. `getting_started.rb` shows the same idea with the built-in
linear cooler, and in its comments how to switch to multiplied cooling. For how to pick the
values for your own problem, see [Choosing and tuning the temperature](#choosing-and-tuning-the-temperature).

## Choosing and tuning the temperature

The start temperature and the cooling rate decide how the run balances exploring against settling,
and they are the settings most worth getting right. The numbers below come from
[`temperature_comparison.rb`](temperature_comparison.rb): the same 130-city tour, the same 500,000
iterations and the same cooling shape, with only the start temperature changed (as a multiple of the
calibrated one, `1x`).

| Start temperature | Tour length at 100,000 iterations | Tour length at the end | Worse moves accepted |
| --- | --- | --- | --- |
| 0x (never accepts a worse move) | 9.63 | 9.63 | 0 |
| 0.1x | 9.58 | 9.51 | 571 |
| 0.3x | 11.85 | 9.25 | 3,145 |
| 1x | 26.95 | 9.18 | 20,239 |
| 3x | 48.46 | 9.41 | 59,831 |
| 10x | 62.97 | 11.04 | 117,158 |
| 30x | 67.31 | 20.40 | 171,696 |
| 100x | 69.92 | 39.91 | 218,919 |

Too cold and the run freezes in the first dead end it finds. Too hot and it spends the whole budget
wandering and runs out of time before it settles. In between, the shortest tour comes from a start
temperature around the calibrated one. How much the cold end costs depends on the problem: here the
moves are 2-opt reversals, which remove every crossing even when cold, so the cold tours end only
about 5% longer. On a problem with more local dead ends the gap is usually wider.

**Picking the start temperature.** Scale it to your energy: the right start is about the size of a
typical worsening move. The scripts sample 2,000 moves from the initial state and use the
mean increase in energy of the worsening ones (`Examples::Schedule.calibrate`). At that temperature
the average bad move is accepted about a third of the time (1/e), and a good rule of thumb is that a
start where roughly a third to a half of worsening moves are accepted is a safe place to begin.
The gem's defaults (`temperature: 10_000` and a linear `cooling_rate` of `0.0003`) are not tuned to
any problem, and they add up to about 33 million steps, so set both yourself.

**Picking the end temperature.** It should be cold enough that worse moves have all but stopped
being accepted, so the last stretch only polishes. The scripts end at 0.1% to 1% of the start
(`T_RATIO`, 0.001 to 0.01). Ending much colder wastes steps; ending much hotter leaves the answer
jittery.

**Picking the cooling rate.** With the multiplied cooling the scripts use, derive it from the step
budget instead of guessing: `cooling_rate = 1 - (end / start) ** (1.0 / steps)`. With the built-in
linear cooler, `temperature / cooling_rate` is the number of steps. For a fixed range of
temperatures, more steps means slower cooling, which nearly always gives a better answer: compare
the tiles in the other composites, which differ only in how many iterations they get.

**When to adjust.** Change one thing at a time, and look at the energy and at how many worse moves
are being accepted (the temperature comparison's legend counts them).

| What you see | Likely cause | Try |
| --- | --- | --- |
| The energy never settles; worse moves are still accepted often near the end | The start is too hot, or the end temperature is too high | Lower the start temperature, or lower `T_RATIO` |
| The energy stops improving early and few or no worse moves were accepted | Too cold from the start | Raise the start temperature |
| The energy is still dropping at the last step | Not enough steps for this schedule | Add steps (the rate follows) or accept the answer |
| The energy is flat for the last half of the run | The tail is too cold, or there are more steps than the problem needs | Raise `T_RATIO`, or cut the steps |

## Running them

You need Ruby 3.4 or newer, ImageMagick 7 (the `magick` command) and the WebP tools (`gif2webp`
and `img2webp`; `brew install imagemagick webp` on macOS). The legends use the Menlo font at
`/System/Library/Fonts/Menlo.ttc`, which ships with macOS. Run everything from the repository
root, so `-Ilib` loads this checkout of the gem:

```sh
ruby -Ilib examples/pixel_sorting.rb           # one run, written to examples/output/
ruby -Ilib examples/pixel_sorting.rb compare   # the 3x3 composite, written to examples/images/
PROOF=1 ruby -Ilib examples/pixel_sorting.rb compare   # one tile, in examples/proofs/
```

`examples/output/` and `examples/proofs/` are ignored by git. The files in `images/` come from
`compare` runs with the default settings (seed 7); each run reproduces its files byte for byte.
A `compare` run also rewrites the example's page in `pages/` and `pages/index.md` (unless
`OUTPUT` is set). `PAGE_ONLY=1 ruby -Ilib examples/<name>.rb compare` rewrites just the page from the
script's config and the image already in `images/`, without re-encoding it.

### Environment variables

Each script's header lists the settings of its own problem (for example `GRID`, `T_RATIO` or
`RADIUS`). These work for every example:

| Variable | Mode | What it does |
| --- | --- | --- |
| `SEED` | both | Random seed. Runs with the same seed start from the same state. The composites default to 7. |
| `STEPS` | single run | How many iterations to run. The composite sets it per tile. |
| `FRAMES` | single run | About how many frames to capture (sets `CAPTURE_EVERY`). Default 150. |
| `CAPTURE_EVERY` | both | Capture a frame every N iterations (overrides `FRAMES`). |
| `SCALE` | both | Size of the picture (pixels per cell, or the tile size). |
| `OVERLAY=0` | single run | Leave the legend and temperature bar off the frames. |
| `FORMAT` | both | `webp` (the default), `gif`, `both` or `none`. |
| `OUTPUT` | both | Where to write, with or without an extension; one is added per format. |
| `FRAME_DIR` | single run | Keep the raw frames, the rendered tiles and `meta.json` here. |
| `RENDER_WORKERS` | single run | Parallel `magick` calls while rendering tiles. Default 4. |
| `PROOF_AT` | single run, `PROOF=1` | Render only the frames nearest these iterations (comma-separated); no animation. With `PROOF=1`, the iteration to proof. |
| `WORK_DIR` | composite | Keep each tile's frames and log here instead of a temporary folder. |
| `WORKERS` | composite | How many runs (and `magick` calls) at once. Default 4. |
| `PROOF=1` | composite | Render one tile (under the key, for the examples that have one) instead of the whole composite. |
| `PROOF_OUT` | composite | Where to write the proof tile. |

## Shared code

The example scripts hold only the problem (an immutable state with an incrementally updated energy,
the move, the drift check against a full recompute), the annealing configuration and the call that
runs it, plus the composite's variants, the legend fields and the page text (title, description,
constraints, what to watch for) as plain data. Everything that draws or drives runs lives in
`support/`:

- `examples.rb` loads the rest and provides `Examples.main`, the entry point every script ends with
  (`compare` runs the composite, otherwise the script's own run goes ahead).
- `recorder.rb` watches a run: frame capture, progress lines, rendering in parallel, `meta.json`
  and a single run's GIF or WebP. `acceptance.rb` counts the worse moves a run accepts.
- `composite.rb` is the driver: it runs the script once per tile, checks that every tile started
  from the same state, pads short runs with their last frame, stitches the mosaic (under the key,
  for the examples that have one), encodes the WebP or GIF, and writes the page.
- `page.rb` writes each example's Markdown page in `pages/` (GitHub previews it and shows the WebP)
  and rebuilds `pages/index.md` from the pages there.
- `renderer.rb` is the interface a picture renderer implements, and `renderers/` holds one per
  example.
- `overlay.rb` (legend, temperature bar, border), `animation.rb` (palette, GIF and WebP
  encoding), `schedule.rb` (temperature calibration), `env.rb`, `format.rb`, `lab.rb` (CIELAB
  colors) and `parallel.rb` are the shared pieces.

`support/DESIGN.md` describes the interfaces for adding an example. `test/acceptance_counter_test.rb`
checks the worse-move counter against the gem (`ruby -Ilib examples/test/acceptance_counter_test.rb`);
it is not part of `rake test`.
