[All examples](index.md)

# Temperature: from hill climbing to boiling

Find the shortest round trip through 130 cities. Every tile starts from the same cities and the same random tour and gets the same 500,000 iterations; only the starting temperature differs, as a multiple of the calibrated temperature (coldest at top left). At 0 no worse move is ever accepted (pure hill climbing). Every tile cools to 1% of its own start.

## Constraints

- Every city is visited exactly once
- The tour is one closed loop that returns to its start
- A move reverses a stretch of the tour (2-opt), so every tour stays valid

![Animation: Temperature: from hill climbing to boiling. Each tile is one run of the annealer, with its settings and results in the legend above it and its temperature in the bar below it.](../images/temperature_comparison.webp)

## What to watch for

- The cold tiles (0x to 0.3x) freeze early and stay there, ending between 9.25 and 9.63 long.
- The 1x tile ends best, at 9.18.
- The hot tiles (10x, 30x and 100x) never settle: they end at 11.0, 20.4 and 39.9, and their count of worse moves accepted keeps climbing.
- The cold tours have no crossings and are only about 5% longer than the 1x tour, so that difference shows in the legend more than in the picture.
- The share of recent moves accepted falls toward 0 as each tile cools; the 100x tile still accepts about half of its moves at the end.

---

Each tile's legend shows the run's settings and progress, and the bar under it shows the temperature falling toward 0. The animation is [temperature_comparison.webp](../images/temperature_comparison.webp) (2.82 MB).

Make it again from the repository root with `ruby -Ilib examples/temperature_comparison.rb compare`, or do a single run with `ruby -Ilib examples/temperature_comparison.rb`. Source: [temperature_comparison.rb](../temperature_comparison.rb).
