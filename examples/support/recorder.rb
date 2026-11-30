# frozen_string_literal: true

module Examples
  # Records an annealing run as frames, without taking part in it. An example
  # drives the gem itself and hands the recorder three things:
  #
  #   recorder = Examples::Recorder.new(name:, renderer:, legend:, steps:, capture_every:)
  #   simulator = Annealing::Simulator.new(
  #     ...,
  #     termination_condition: lambda do |step|
  #       done = step.steps >= STEPS
  #       recorder.observe(step, done: done) # a frame every capture_every steps
  #       done
  #     end
  #   )
  #   recorder.start(settings)               # before the run
  #   result = simulator.run(initial)        # the gem does all the work
  #   recorder.finish(result)                # after: render and encode
  #
  # A frame is captured at step 0 and every `capture_every` steps while the run
  # is not done, plus a final frame of the result (the best state seen, with
  # return_best). Frames are rendered to PNG tiles in parallel, described in
  # meta.json and, unless FORMAT=none, encoded.
  #
  # Environment: FRAME_DIR (keep the frames and meta.json there), OUTPUT,
  # FORMAT (webp, gif, both, none; GIF=0 drops the GIF), OVERLAY=0 (no legend
  # or temperature bar), RENDER_WORKERS (parallel magick calls, default 4) and
  # PROOF_AT (render only the frames nearest these steps; no animation).
  class Recorder
    PROGRESS = "%<steps>8d  T=%<t>.4f  E=%<e>.1f"

    attr_reader :name, :frames, :frame_dir, :settings, :elapsed, :formats

    # OUTPUT, or examples/output/<name>-seed<SEED>, without an extension
    def output_base = Env.output_base(File.join(__dir__, "..", "output", "#{name}-seed#{settings[:seed]}"))

    # measure: state -> Hash of the measurements a frame records (:energy at least)
    # legend: (settings, frame) -> legend sections, each an array of [label, value]
    # progress: format for the log line printed every tenth of `steps`
    def initialize(name:, renderer:, legend:, steps:, capture_every:, default_format: "webp",
                   measure: ->(state) { { energy: state.energy } }, progress: PROGRESS)
      @name = name
      @renderer = renderer
      @legend = legend
      @steps = steps
      @capture_every = capture_every
      @measure = measure
      @progress = progress
      @frames = []
      @overlay = Env.flag?("OVERLAY")
      @formats = Env.formats(default_format)
      @proof_at = Env.int_list("PROOF_AT")
      renderer.attach(self)
    end

    def overlay? = @overlay
    def legend(frame) = @legend.call(settings, frame)

    # Call before simulator.run: makes the frame folder and starts the clock
    def start(settings)
      @settings = settings
      @frame_dir = ENV["FRAME_DIR"] ? FileUtils.mkdir_p(ENV["FRAME_DIR"]).first : Dir.mktmpdir(name)
      @renderer.prepare
      @started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    # Call from the termination condition with the step the gem passes in.
    # Captures a frame every capture_every steps (unless the run is done) and
    # prints a progress line every tenth of the run. It only reads the step.
    def observe(step, done:)
      capture(step.steps, step.temperature, step.state) if (step.steps % @capture_every).zero? && !done
      return unless (step.steps % [@steps / 10, 1].max).zero?

      puts format(@progress, steps: step.steps, t: step.temperature, e: step.energy)
    end

    # Call with simulator.run's result: stops the clock, adds the final frame,
    # then renders and encodes. Returns the result.
    def finish(result)
      @elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - @started
      capture(result.iteration, result.temperature, result.state)
      render_and_encode
      result
    end

    private

    def capture(steps, temperature, state)
      frame = { steps: steps, temperature: temperature, **@measure.call(state) }
      frame.merge!(@renderer.capture(frame, state))
      @frames << frame
    end

    def render_and_encode
      chosen = @proof_at ? @proof_at.map { |at| frames.min_by { |frame| (frame[:steps] - at).abs } }.uniq : frames
      Parallel.each(chosen, workers: Env.int("RENDER_WORKERS", 4)) { |frame| frame[:image] = @renderer.render(frame) }
      @renderer.finish
      File.write(File.join(frame_dir, "meta.json"), JSON.pretty_generate(settings: settings, frames: frames))
      if @proof_at
        chosen.each { |frame| keep_proof(frame) }
      else
        encode
      end
      FileUtils.rm_rf(frame_dir) unless ENV["FRAME_DIR"]
    end

    # Without FRAME_DIR the frames are deleted, so copy the proof tile out
    def keep_proof(frame)
      path = File.join(frame_dir, frame[:image])
      unless ENV["FRAME_DIR"]
        proofs = FileUtils.mkdir_p(File.join(__dir__, "..", "proofs")).first
        kept = File.join(proofs, "#{name}-tile-#{frame[:steps]}.png")
        FileUtils.cp(path, kept)
        path = kept
      end
      puts "proof tile at step #{frame[:steps]}: #{File.expand_path(path)}"
    end

    def encode
      return if formats.empty?

      FileUtils.mkdir_p(File.dirname(output_base))
      images = frames.map { |frame| File.join(frame_dir, frame[:image]) }
      gif = formats.include?("gif") ? "#{output_base}.gif" : File.join(frame_dir, "animation.gif")
      written = []
      if formats.include?("gif") || @renderer.class.webp_source == :gif
        palette = Animation.palette(@renderer.palette_args(frames), File.join(frame_dir, "palette.png"))
        written << Animation.gif(images, palette, gif)
      end
      if formats.include?("webp")
        webp = "#{output_base}.webp"
        if @renderer.class.webp_source == :pngs
          Animation.webp_from_pngs(images, webp)
        else
          Animation.webp_from_gif(gif, webp)
        end
        written << webp
      end
      written.reject { |path| File.dirname(path) == frame_dir }.each do |path|
        puts "wrote #{File.expand_path(path)} (#{Animation.size_text(path)})"
      end
    end
  end
end
