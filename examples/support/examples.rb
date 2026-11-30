# frozen_string_literal: true

# Shared code for the examples in this folder. An example script requires this
# file and its renderer, defines its problem and an `anneal` method, then ends
# with Examples.main. See support/DESIGN.md.

require "fileutils"
require "json"
require "rbconfig"
require "tmpdir"

require_relative "env"
require_relative "format"
require_relative "lab"
require_relative "schedule"
require_relative "parallel"
require_relative "overlay"
require_relative "animation"
require_relative "renderer"
require_relative "recorder"
require_relative "acceptance"
require_relative "composite"
require_relative "page"

# The shared example harness
module Examples
  module_function

  # The last line of every example script. `ruby examples/<name>.rb compare`
  # runs the composite driver (which runs this script once per tile, without
  # `compare`); otherwise the block runs: one annealing run. Nothing happens
  # when the script was only required by another one (to reuse its problem).
  def main(script, **composite)
    return unless File.expand_path(script) == File.expand_path($PROGRAM_NAME)

    if ARGV.first == "compare"
      Composite.new(script: script, **composite).run
    else
      yield
    end
  end
end
