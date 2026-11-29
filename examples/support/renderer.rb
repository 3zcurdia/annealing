# frozen_string_literal: true

module Examples
  # Base class for the per-example picture renderers in support/renderers/.
  # See support/DESIGN.md for the contract. Instance methods run in the worker
  # (the process that anneals); class methods run in the composite driver,
  # which never builds the problem and only sees what the workers wrote.
  class Renderer
    # The Recorder this renderer draws for: frame_dir, settings, frames, overlay?, legend(frame)
    attr_reader :recorder

    def attach(recorder)
      @recorder = recorder
    end

    # --- Worker side ---------------------------------------------------------

    # Before the simulation starts (recorder.frame_dir and recorder.settings are set)
    def prepare; end

    # Record one captured state. `frame` holds :steps, :temperature and the
    # example's measurements; return extra fields to merge into it (usually
    # file: the raw frame just written). Keep in-memory data out of the frame:
    # frames are written to meta.json.
    def capture(frame, state)
      raise NotImplementedError, "#{self.class} must implement capture"
    end

    # Draw `frame` as a finished tile PNG in recorder.frame_dir; return its basename
    def render(frame)
      raise NotImplementedError, "#{self.class} must implement render"
    end

    # After the frames are rendered, before meta.json (for example a palette swatch)
    def finish; end

    # `magick` inputs for a single run's GIF palette (see Animation.palette)
    def palette_args(frames)
      raise NotImplementedError, "#{self.class} must implement palette_args"
    end

    # --- Driver side (class methods) -----------------------------------------

    class << self
      # Extra environment for every worker the composite driver spawns
      def worker_env(_composite) = {}

      # `magick` inputs for the composite GIF palette
      def composite_palette_args(_composite)
        raise NotImplementedError, "#{self} must implement composite_palette_args"
      end

      # Static tile paths placed before the variant tiles (built in composite.work)
      def leading_tiles(_composite) = []

      # Write a key image `width` px wide to `path` (what the tiles' colors or
      # lines mean, the same for every tile) and return the path, or return nil
      # for no key
      def header_key(_composite, _width, _path) = nil

      # One or two sentences for the page, saying what the header key means (nil: no key)
      def header_note = nil

      # The strip above the mosaic (or a proof tile): the key inside 8 px of black
      # and the tiles' slate border, `width` px wide in all. Returns its path, or
      # nil when there is no key (then the mosaic has no header at all).
      def header(composite, width, path)
        key = header_key(composite, width - (2 * Overlay::TILE_BORDER) - 16, "#{path}.key.png")
        return unless key

        system("magick", key, "-bordercolor", "black", "-border", "8", *Overlay.border, "+repage", path,
               exception: true)
        path
      ensure
        FileUtils.rm_f("#{path}.key.png")
      end

      # :gif (gif2webp from the composite GIF) or :pngs (img2webp from the
      # true-color mosaics, for photos)
      def webp_source = :gif
    end
  end
end
