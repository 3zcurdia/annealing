# frozen_string_literal: true

module Examples
  # Environment variable parsing shared by every example. Nothing here touches
  # Kernel#rand, so reading settings never shifts a seeded random sequence.
  module Env
    module_function

    def int(name, default) = Integer(ENV.fetch(name, default))
    def float(name, default) = Float(ENV.fetch(name, default))
    def string(name, default = nil) = ENV.fetch(name, default)

    # True unless the variable is set to "0" (OVERLAY=0, GIF=0 and so on)
    def flag?(name, default: true) = ENV.fetch(name, default ? "1" : "0") != "0"

    # SEED, or a fresh one (Random.new_seed does not touch Kernel#rand)
    def seed = Integer(ENV.fetch("SEED") { Random.new_seed % 1_000_000 })

    # CAPTURE_EVERY, or enough steps between frames to get about FRAMES frames
    def capture_every(steps, frames: 150)
      frames = int("FRAMES", frames)
      Integer(ENV.fetch("CAPTURE_EVERY") { [steps / frames, 1].max })
    end

    # A comma-separated list of integers, or nil when the variable is unset
    def int_list(name)
      ENV.fetch(name, nil)&.split(",")&.map { |item| Integer(item) }
    end

    # FORMAT: gif, webp, both or none. GIF=0 (the older switch) drops the GIF.
    def formats(default = "webp")
      formats = case ENV.fetch("FORMAT", default).downcase
                when "gif" then %w[gif]
                when "webp" then %w[webp]
                when "both" then %w[gif webp]
                when "none" then []
                else abort "FORMAT must be gif, webp, both or none"
                end
      flag?("GIF") ? formats : formats - %w[gif]
    end

    # OUTPUT without a .gif or .webp extension (one is added per format)
    def output_base(default) = ENV.fetch("OUTPUT", default).sub(/\.(gif|webp)\z/i, "")
  end
end
