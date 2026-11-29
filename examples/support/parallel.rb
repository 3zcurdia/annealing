# frozen_string_literal: true

module Examples
  # Runs a block over items on a few threads (for blocking `magick` calls and
  # child processes, which release the GVL while they wait)
  module Parallel
    module_function

    def each(items, workers: 4, &block)
      queue = Queue.new
      items.each { |item| queue << item }
      queue.close
      Array.new(workers) do
        Thread.new do
          while (item = queue.pop)
            yield(item)
          end
        end
      end.each(&:join)
    end
  end
end
