# examples/support design

An example is `examples/<name>.rb` (problem, annealing, composite config) plus one renderer in
`support/renderers/` (all drawing). `bundle exec rubocop examples` must pass
(`examples/.rubocop.yml` relaxes Metrics, FormatStringToken and MethodParameterName only).

## The example script, top to bottom
1. Header comment; `require "annealing"`, `support/examples` and the renderer.
2. Tunables via `Examples::Env` (`int`, `float`, `seed`, `capture_every(STEPS)`), then `srand(SEED)`.
3. The problem: data, the immutable state class with its incremental energy, the move, a drift
   check. Keep the `rand` order: data, drift probe, calibration, run. This top-level code also runs
   in the composite driver, so keep it cheap and free of side effects.
4. `def anneal`: build the initial state, check it, calibrate with
   `Examples::Schedule.calibrate(t_ratio:, steps:, scale: 1.0) { delta_of_one_move }`, then
   - `recorder = Examples::Recorder.new(name:, renderer:, legend: method(:legend), steps:,
     capture_every:, measure: ->(state) { { energy: state.energy } }, progress: Recorder::PROGRESS)`
   - `simulator = Annealing::Simulator.new(...)` written out in full; its termination condition
     computes `done`, calls `recorder.observe(step, done: done)` (frames and progress lines; it only
     reads the step) and returns `done`.
   - `recorder.start(settings)`, `result = simulator.run(initial)`, `recorder.finish(result)`, then
     `puts` the `done ...` lines (`recorder.elapsed`). The driver echoes each worker's `done` line.
   `settings` holds `:seed`, `:steps`, `:start_temp`, `:end_temp`, `:cooling_rate`. Frames: step 0,
   every CAPTURE_EVERY while not done, then the result's (best) state at `result.iteration`.
5. `def legend(settings, frame)` returns sections, each `[[label, value], ...]`; one row must be
   "Initial temperature" (`Overlay.initial_temperature` reads it for the bar).
6. Last: `Examples.main(__FILE__, name:, renderer:, title:, description:, constraints:, watch:, env:,
   variants:, columns: 3, same_start_by: nil, start_check_ignores: [], proof: { variant: -1, at: steps,
   env: {} }) { anneal }`. Title, description (the problem and what varies; String or
   Proc(composite)), constraints and watch (arrays of short strings, true of the real frames) go on
   the page `page.rb` writes to pages/<name>.md after a `compare` run, with pages/index.md.
   It does nothing unless the script is the program being run (so another example may
   `require_relative` it to reuse its problem). With `compare` as ARGV[0] it runs the driver, which
   runs the script once per variant; otherwise it yields. `env`: driver defaults, each overridable
   from ENV. `variants`: extra env per tile, in reading order. Variants must agree on every setting except steps, end_temp, cooling_rate and
   `start_check_ignores`, within each `same_start_by` group.

## Renderer (subclass of `Examples::Renderer`)
Worker side, with `recorder` (`frame_dir`, `settings`, `frames`, `overlay?`, `legend(frame)`):
- `prepare` before the run (e.g. write target.ppm); `finish` after rendering (e.g. swatches).
- `capture(frame, state)` returns fields to merge, usually `{ file: }` for a raw file in
  `recorder.frame_dir`. Keep data that must not go to meta.json in the renderer.
- `render(frame)` writes the PNG tile, returns its basename (4 threads); `palette_args(frames)`.

Driver side, class methods given the Composite (`env`, `variants[i][:dir]`, `metas`, `settings`,
`mosaics`, `work`, `tile(v, i)`): `composite_palette_args` (required), `worker_env`, `leading_tiles`
(paths, placed before the variants), `header_key(c, width, path)` (write a key image, the only
header above the mosaic, and return its path, or nil for no header), `header_note` (what the key
means, for the page) and
`webp_source` (`:gif`: gif2webp; `:pngs`: img2webp from the true-color mosaics). Palette args are
`magick` inputs; `Animation.palette` adds `+append -unique-colors`; add `*Animation::GRAY_RAMP`.
`Overlay.legend_strip` and `temperature_strip` are pixel_sorting's look; other
renderers build their own arguments. ImageMagick 7 does not scope `-fill`, `-stroke` or `-gravity`
to parentheses, so argument order matters. Check a refactor with `cmp` on the composite output.

## Minimal renderer (renderers/pixel_grid.rb is a full one)
```ruby
class Dots < Examples::Renderer # support/renderers/dots.rb, in module Examples::Renderers
  def capture(_frame, state) = { points: state.points } # small data may live in the frame
  def render(frame) = "#{frame[:steps]}.png".tap { |png| system("magick", ..., File.join(recorder.frame_dir, png)) }
  def palette_args(_frames) = [*Examples::Animation::GRAY_RAMP, "xc:#64748b"] # composite_palette_args too
end
```
