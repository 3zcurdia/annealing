[All examples](index.md)

# Traveling salesperson: find the shortest round trip

Find the shortest route that visits 130 cities. Every tile starts from the same cities and the same random tour; they differ only in how many iterations the annealer gets (fewest at top left).

## Constraints

- Every city is visited exactly once
- The route is one closed loop that returns to its start
- A move reverses a stretch of the route (2-opt), so every tour stays valid

![Animation: Traveling salesperson: find the shortest round trip. Each tile is one run of the annealer, with its settings and results in the legend above it and its temperature in the bar below it.](../images/traveling_salesman.webp)

## What to watch for

- Every tile starts as a tangle of long edges crossing the map; edges uncross and shorten as it cools.
- The 10,000-iteration run runs out of time and ends 18% longer than the nearest-neighbor tour.
- The longer runs still look tangled at 30,000 iterations, because they are cooling more slowly.
- From about 350,000 iterations on, extra iterations stop helping: those runs all end 17% to 18% shorter than the nearest-neighbor tour, and a longer run can end slightly worse, since the search is random.

---

Each tile's legend shows the run's settings and progress, and the bar under it shows the temperature falling toward 0. The animation is [traveling_salesman.webp](../images/traveling_salesman.webp) (4.14 MB).

Make it again from the repository root with `ruby -Ilib examples/traveling_salesman.rb compare`, or do a single run with `ruby -Ilib examples/traveling_salesman.rb`. Source: [traveling_salesman.rb](../traveling_salesman.rb).
