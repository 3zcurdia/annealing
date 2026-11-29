# frozen_string_literal: true

module Examples
  # The composite driver: runs an example's script once per variant (at most
  # WORKERS at a time), checks the variants started from the same state, and
  # stitches their tiles (under the renderer's key, if it has one) into one
  # animated WebP and/or GIF, then writes the example's Markdown page in pages/.
  # A variant that finishes early is padded with its final frame.
  #
  # Environment: every key of `env` (overrides its default), WORK_DIR (keep the
  # per-variant frames and logs), FORMAT (gif, webp or both; default webp),
  # OUTPUT (when set, no page is written), WORKERS (default 4), PAGE_ONLY=1 (rewrite the
  # page from the config and the existing image, without running anything), and PROOF=1
  # (render one tile to proofs/ instead; PROOF_AT picks the step and PROOF_OUT
  # the path).
  class Composite
    # Settings that legitimately differ between variants of one start
    STEP_DEPENDENT = %i[steps end_temp cooling_rate].freeze
    # Workers write frames only; a PROOF_AT or OUTPUT meant for the driver is not passed on
    WORKER_ENV = { "PROOF_AT" => nil, "FORMAT" => "none", "OUTPUT" => nil }.freeze

    attr_reader :name, :script, :env, :variants, :metas, :mosaics, :work, :title, :constraints, :watch, :columns

    # name:          output basename (images/<name>.webp, pages/<name>.md, proofs/<name>-tile-proof.png)
    # script:        the example script (__FILE__); each variant runs it as a worker
    # renderer:      the Renderer subclass whose class methods customize the composite
    # title:         the page heading
    # description:   what the problem is and what varies between the tiles: a String,
    #                or a Proc called with this Composite (env, metas, settings)
    # constraints:   the rules of the problem, as short strings
    # watch:         what to watch for in the animation, as short strings
    # env:           defaults passed to every variant, each overridable from ENV
    # variants:      one Hash of extra env per tile, in reading order
    # columns:       tiles per row (leading tiles count)
    # same_start_by: settings key whose variants must share a start (nil: all of them)
    # start_check_ignores: more settings keys the variants may differ in (e.g. a varied temperature)
    # proof:         { variant: index (default -1), at: step or steps, env: {} }
    def initialize(name:, script:, renderer:, title:, description:, constraints:, watch:, env:, variants:,
                   columns: 3, same_start_by: nil, start_check_ignores: [], proof: {})
      @name = name
      @script = script
      @renderer = renderer
      @title = title
      @description = description
      @constraints = constraints
      @watch = watch
      @env = env.to_h { |key, value| [key, ENV.fetch(key, value.to_s)] }
      @variant_envs = variants.map { |variant| variant.transform_values(&:to_s) }
      @columns = columns
      @same_start_by = same_start_by
      @start_check_ignores = start_check_ignores
      @proof = proof
    end

    def description = @description.respond_to?(:call) ? @description.call(self) : @description
    def settings = metas.first[:settings]
    def variant_dirs = variants.map { |variant| variant[:dir] }

    # Path of frame `index` (clamped to the last frame) of variant `v`
    def tile(v, index)
      frames = metas[v][:frames]
      File.join(variants[v][:dir], frames[[index, frames.size - 1].min][:image])
    end

    def run
      @work = ENV.fetch("WORK_DIR") { Dir.mktmpdir("#{name}-compare") }
      FileUtils.mkdir_p(work)
      if ENV["PAGE_ONLY"] == "1" then run_page_only
      elsif ENV["PROOF"] == "1" then run_proof
      else run_composite
      end
      FileUtils.rm_rf(work) unless ENV["WORK_DIR"]
    end

    private

    # Rewrites the page from the script's config and the image already in images/.
    # A description that quotes run results (a Proc) needs the runs, but not the stitching.
    def run_page_only
      image = Dir[File.join(__dir__, "..", "images", "#{name}.{webp,gif}")].first or abort "no image for #{name} yet"
      if @description.respond_to?(:call)
        @variants = @variant_envs.each_with_index.map { |extra, index| variant(extra, index) }
        spawn_workers
        @metas = variants.map { |variant| read_meta(variant) }
      end
      page = Page.write(self, animation: image, key_note: @renderer.header_note)
      puts "wrote #{File.expand_path(page)} and the index"
    end

    def run_composite
      @variants = @variant_envs.each_with_index.map { |extra, index| variant(extra, index) }
      spawn_workers
      @metas = variants.map { |variant| read_meta(variant) }
      check_same_start
      stitch
    end

    def run_proof
      index = @proof.fetch(:variant, -1)
      extra = @variant_envs.fetch(index).merge(@proof.fetch(:env, {}).transform_values(&:to_s))
      at = Env.int_list("PROOF_AT") || Array(@proof.fetch(:at))
      @variants = [variant(extra.merge("PROOF_AT" => at.join(",")), 0)]
      spawn_workers
      @metas = [read_meta(variants.first)]
      proofs = FileUtils.mkdir_p(File.join(__dir__, "..", "proofs")).first
      rendered = metas.first[:frames].select { |frame| frame[:image] }
      first = File.join(variants.first[:dir], rendered.first[:image])
      header = @renderer.header(self, image_width(first), File.join(work, "proof-header.png"))
      tiles = rendered.map { |frame| [File.join(variants.first[:dir], frame[:image]), "step #{frame[:steps]}"] } +
              @renderer.leading_tiles(self).map { |path| [path, "leading tile"] }
      tiles.each_with_index do |(path, what), i|
        out = if i.zero?
                ENV.fetch("PROOF_OUT") { File.join(proofs, "#{name}-tile-proof.png") }
              else
                File.join(proofs, "#{name}-tile-proof-#{i + 1}.png")
              end
        system("magick", *header, path, "-append", "+repage", out, exception: true)
        puts "wrote #{File.expand_path(out)} (#{what})"
      end
    end

    def variant(extra, index)
      label = extra.except("PROOF_AT").map { |key, value| "#{key}=#{value}" }.join(" ")
      { env: extra, label: label, dir: File.join(work, format("variant-%02d", index)),
        log: File.join(work, format("variant-%02d.log", index)) }
    end

    # Pass along whichever -I directory holds the gem, or this checkout's lib
    def ruby_args
      lib = $LOAD_PATH.map(&:to_s).find { |path| File.exist?(File.join(path, "annealing.rb")) }
      ["-I", lib || File.expand_path("../../lib", __dir__)]
    end

    def spawn_workers
      workers = Env.int("WORKERS", 4)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      puts "running #{variants.size} variant(s), #{workers} at a time (#{env.map { |k, v| "#{k}=#{v}" }.join(" ")})"
      # Longest first, so the slow ones do not end up running alone at the end
      order = variants.sort_by { |variant| -variant[:env].fetch("STEPS", "0").to_i }
      Parallel.each(order, workers: workers) do |variant|
        child_env = WORKER_ENV
                    .merge(env, variant[:env], @renderer.worker_env(self), "FRAME_DIR" => variant[:dir])
        variant[:ok] = system(child_env, RbConfig.ruby, *ruby_args, @script, %i[out err] => variant[:log])
      end
      failed = variants.reject { |variant| variant[:ok] }
      abort "variants failed: #{failed.map { |v| "#{v[:label]} (see #{v[:log]})" }.join(", ")}" if failed.any?
      puts format("variants finished in %.1fs", Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
      variants.each { |variant| puts "  #{variant[:label]}: #{File.read(variant[:log])[/^done.*$/]}" }
    end

    def read_meta(variant) = JSON.parse(File.read(File.join(variant[:dir], "meta.json")), symbolize_names: true)

    # Variants of one start must agree on every setting that does not depend
    # on the step count (the calibrated start temperature, initial energy, ...)
    def check_same_start
      groups = metas.each_index.group_by { |v| @same_start_by && metas[v][:settings][@same_start_by] }
      groups.each_value do |members|
        starts = members.map { |v| metas[v][:settings].except(*STEP_DEPENDENT, *@start_check_ignores) }
        unless starts.uniq.size == 1
          lines = members.zip(starts).map { |v, start| "  #{variants[v][:label]}: #{start}" }
          abort "variants did not start from the same state:\n#{lines.join("\n")}"
        end
        shown = starts.first.select { |key, _| key == :start_temp || key.to_s.start_with?("initial") }
        puts "#{members.size} variant(s) share the same start: #{shown.map { |k, v| "#{k}=#{v}" }.join(", ")}"
      end
    end

    def image_width(path) = Integer(IO.popen(["magick", "identify", "-format", "%w", path], &:read))

    def stitch
      frame_counts = metas.map { |meta| meta[:frames].size }
      longest = frame_counts.max
      puts "frames per variant: #{frame_counts.join(", ")}; padding shorter ones to #{longest}"
      leading = @renderer.leading_tiles(self)
      # Tiles in a row may differ in width (a column per tile size); every row
      # has the same columns, so the first row's width is the mosaic's
      first_row = [*leading, *variants.each_index.map { |v| tile(v, 0) }].first(columns)
      header = @renderer.header(self, first_row.sum { |path| image_width(path) }, File.join(work, "header.png"))
      mosaic_dir = FileUtils.mkdir_p(File.join(work, "mosaic")).first
      @mosaics = Array.new(longest) { |index| File.join(mosaic_dir, format("%05d.png", index)) }
      Parallel.each(mosaics.each_index.to_a, workers: Env.int("WORKERS", 4)) do |index|
        tiles = [*leading, *variants.each_index.map { |v| tile(v, index) }]
        rows = tiles.each_slice(columns).flat_map { |row| ["(", *row, "+append", ")"] }
        # +repage drops the per-tile canvas offsets, or the GIF is cropped to one tile
        system("magick", *header, *rows, "-append", "+repage", mosaics[index], exception: true)
      end
      encode
    end

    def encode
      formats = Env.formats("webp")
      output = Env.output_base(File.join(__dir__, "..", "images", name))
      FileUtils.mkdir_p(File.dirname(output))
      webp_from_gif = formats.include?("webp") && @renderer.webp_source == :gif
      written = []
      if formats.include?("gif") || webp_from_gif
        gif = formats.include?("gif") ? "#{output}.gif" : File.join(work, "compare.gif")
        palette = Animation.palette(@renderer.composite_palette_args(self), File.join(work, "palette.png"))
        Animation.gif(mosaics, palette, gif)
        written << gif if formats.include?("gif")
      end
      if formats.include?("webp")
        webp = "#{output}.webp"
        webp_from_gif ? Animation.webp_from_gif(gif, webp) : Animation.webp_from_pngs(mosaics, webp)
        written << webp
      end
      written.each { |path| puts "wrote #{File.expand_path(path)} (#{Animation.size_text(path)})" }
      write_page(written.last)
    end

    # The example's Markdown page and the index, only for the default output path
    # (the pages link to ../images/)
    def write_page(animation)
      return puts("no page written (OUTPUT is set)") if ENV["OUTPUT"]

      page = Page.write(self, animation: animation, key_note: @renderer.header_note)
      puts "wrote #{File.expand_path(page)} and the index"
    end
  end
end
