[All examples](index.md)

# Pixel sorting: gather similar colors

A 32 x 32 grid of random colors is rearranged so that similar colors end up next to each other. Every tile starts from the same noise and differs only in how many iterations the annealer gets (fewest at top left).

## Constraints

- A move swaps two pixels, so every color is used exactly once
- The grid wraps around its edges
- Each pixel is compared with its 8 neighbors; diagonal neighbors count less

![Animation: Pixel sorting: gather similar colors. Each tile is one run of the annealer, with its settings and results in the legend above it and its temperature in the bar below it.](../images/pixel_sorting.webp)

## What to watch for

- The short runs cool quickly and freeze into small, blotchy patches.
- The long runs stay noisy for a while: their temperature falls slowly, so early on they still accept many swaps that make things worse.
- More iterations give larger, smoother regions of color: 54% of the color difference is removed after 50,000 iterations and 78.6% after 2,000,000.
- The gains shrink: going from 1,000,000 to 2,000,000 iterations only takes the figure from 77.2% to 78.6%.

---

Each tile's legend shows the run's settings and progress, and the bar under it shows the temperature falling toward 0. The animation is [pixel_sorting.webp](../images/pixel_sorting.webp) (1.02 MB).

Make it again from the repository root with `ruby -Ilib examples/pixel_sorting.rb compare`, or do a single run with `ruby -Ilib examples/pixel_sorting.rb`. Source: [pixel_sorting.rb](../pixel_sorting.rb).
