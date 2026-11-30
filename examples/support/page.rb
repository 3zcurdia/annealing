# frozen_string_literal: true

require "fileutils"
require "pathname"

module Examples
  # Writes an example's Markdown page (pages/<name>.md) around its animation:
  # the title, what the problem is, its constraints, the animation itself, what
  # to watch for and how to run it. Then rebuilds pages/index.md from every
  # page in the folder, so running one example never drops the others.
  # Markdown, because GitHub previews it and embeds the WebP; relative links only.
  module Page
    DIR = File.expand_path("../pages", __dir__)

    module_function

    # Backslash-escapes the characters Markdown would treat as formatting
    def md(text) = text.to_s.gsub(/([\\`*_\[\]<>#|])/) { "\\#{Regexp.last_match(1)}" }

    # Writes pages/<name>.md and pages/index.md; returns the page's path.
    # `animation` is the image file.
    def write(composite, animation:, key_note: nil)
      FileUtils.mkdir_p(DIR)
      path = File.join(DIR, "#{composite.name}.md")
      File.write(path, example_page(composite, animation, key_note))
      write_index
      path
    end

    def example_page(composite, animation, key_note)
      script = File.basename(composite.script)
      image = relative(animation)
      alt = "Animation: #{composite.title}. Each tile is one run of the annealer, with its settings and results " \
            "in the legend above it and its temperature in the bar below it."
      sections = [
        "[All examples](index.md)", "# #{md(composite.title)}", md(composite.description),
        "## Constraints", list(composite.constraints), "![#{md(alt)}](#{image})"
      ]
      sections += ["## Reading the legend", md(key_note)] if key_note
      sections += ["## What to watch for", list(composite.watch), footer(animation, image, script)]
      "#{sections.join("\n\n")}\n"
    end

    def footer(animation, image, script)
      "---\n\n" \
        "Each tile's legend shows the run's settings and progress, and the bar under it shows the temperature " \
        "falling toward 0. The animation is [#{File.basename(animation)}](#{image}) " \
        "(#{Animation.size_text(animation)}).\n\n" \
        "Make it again from the repository root with `ruby -Ilib examples/#{script} compare`, or do a single run " \
        "with `ruby -Ilib examples/#{script}`. Source: [#{script}](../#{script})."
    end

    # The index lists every page in the folder, by title, with its description
    def write_index
      pages = Dir[File.join(DIR, "*.md")].reject { |file| File.basename(file) == "index.md" }.map do |file|
        lines = File.readlines(file, chomp: true)
        title = lines.find { |line| line.start_with?("# ") }
        { file: File.basename(file), title: title.to_s.delete_prefix("# "),
          description: lines[(lines.index(title) + 1)..].find { |line| !line.strip.empty? }.to_s }
      end
      items = pages.sort_by { |page| page[:title] }.map do |page|
        "- [#{page[:title]}](#{page[:file]}): #{page[:description]}"
      end
      File.write(File.join(DIR, "index.md"),
                 "# Simulated annealing examples\n\n" \
                 "Each page shows one example from the `annealing` gem's `examples/` folder as an animation, " \
                 "with what the problem is and what to watch for.\n\n#{items.join("\n")}\n")
    end

    def list(items) = items.map { |item| "- #{md(item)}" }.join("\n")

    def relative(path)
      Pathname.new(File.expand_path(path)).relative_path_from(Pathname.new(DIR)).to_s
    end
  end
end
