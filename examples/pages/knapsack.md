[All examples](index.md)

# 0/1 knapsack: pack the most value

Pick which of 100 items to put in a knapsack to get the highest total value. Every tile starts from the same items and the same random starting pack; the tiles differ only in how many iterations the annealer gets (fewest at top left).

## Constraints

- Each item is taken whole or left out: no partial or repeated items
- The total weight can never exceed the capacity (about 37% of all the weight)
- A move that would go over the capacity is rejected

![Animation: 0/1 knapsack: pack the most value. Each tile is one run of the annealer, with its settings and results in the legend above it and its temperature in the bar below it.](../images/knapsack.webp)

## Reading the legend

The key above the tiles: each square is an item, colored by its value per weight from pale yellow (low) to dark red (high), and dimmed when it is left out of the knapsack. Squares are ordered from the least value per weight (top left) to the most (bottom right).

## What to watch for

- The knapsack fills up almost at once: even the 500-iteration run ends at a weight of 940 of 942.
- After that, progress means trading items: packed (bright) squares move toward the bottom rows, where the items with the most value per weight are.
- The value reached climbs with the iterations, from 90.4% of the best possible at 500 iterations to 99.6% at 200,000.

---

Each tile's legend shows the run's settings and progress, and the bar under it shows the temperature falling toward 0. The animation is [knapsack.webp](../images/knapsack.webp) (0.31 MB).

Make it again from the repository root with `ruby -Ilib examples/knapsack.rb compare`, or do a single run with `ruby -Ilib examples/knapsack.rb`. Source: [knapsack.rb](../knapsack.rb).
