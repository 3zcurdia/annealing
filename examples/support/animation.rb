# frozen_string_literal: true

module Examples
  # Image file helpers: raw PPM frames, the shared GIF palette, and GIF and
  # lossless WebP encoding. Every frame shows for 80 ms and the last for 4 s.
  module Animation
    # 32 grays for antialiased text; add it to every palette
    GRAY_RAMP = ["(", "-size", "32x1", "gradient:black-white", ")"].freeze

    module_function

    def write_ppm(path, width, height, bytes)
      File.binwrite(path, "P6\n#{width} #{height}\n255\n#{bytes}")
    end

    # `args` are the `magick` inputs whose colors make up the palette (for
    # example a frame quantized with +dither -colors N, GRAY_RAMP and xc:
    # swatches). They are appended and reduced to their unique colors.
    def palette(args, path)
      system("magick", *args, "+append", "-unique-colors", path, exception: true)
      path
    end

    def gif(images, palette, path)
      system("magick", "-delay", "8", *images[0..-2], "-delay", "400", images.last,
             "+dither", "-remap", palette, "-layers", "Optimize", "-loop", "0", path, exception: true)
      path
    end

    # Lossless and exact for flat palette colors, and far smaller than the GIF
    def webp_from_gif(gif, path)
      system("gif2webp", "-m", "6", "-quiet", gif, "-o", path, exception: true)
      path
    end

    # Lossless from true-color PNGs, for pictures a 256-color GIF would posterize
    def webp_from_pngs(images, path)
      system("img2webp", "-lossless", "-loop", "0", "-d", "80", *images[0..-2], "-d", "4000", images.last,
             "-o", path, exception: true, out: File::NULL)
      path
    end

    def size_text(path) = format("%.2f MB", File.size(path) / 1_048_576.0)
  end
end
