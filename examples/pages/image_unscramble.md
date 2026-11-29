[All examples](index.md)

# Unscramble a picture

The pixels of a 64 x 64 picture were shuffled into noise, and the annealer swaps pixels to put them back. The first tile is the target. The rest start from the same shuffle and differ only in how many iterations they get (fewest first).

## Constraints

- A move swaps two pixels, so every original color is used exactly once
- The only goal is the target's color in each cell; there are no rules about neighbors

![Animation: Unscramble a picture. Each tile is one run of the annealer, with its settings and results in the legend above it and its temperature in the bar below it.](../images/image_unscramble.webp)

## What to watch for

- The rose's shape comes back long before the pixels are right: after 1,000,000 iterations it is easy to recognize, yet only 8.2% of the pixels are exactly correct.
- The long runs stay speckled with noise for longer, because they are still hot while the short runs have already settled.
- More iterations put more pixels exactly in place: 14.9% at 2,000,000 iterations and 66.8% at 20,000,000, with the color error falling from 181,878 to 2,737.
- At 20,000,000 iterations a third of the pixels are still not exactly in place, yet the picture looks right: the misplaced pixels hold colors almost identical to the ones they replaced.

---

Each tile's legend shows the run's settings and progress, and the bar under it shows the temperature falling toward 0. The animation is [image_unscramble.webp](../images/image_unscramble.webp) (2.41 MB).

Make it again from the repository root with `ruby -Ilib examples/image_unscramble.rb compare`, or do a single run with `ruby -Ilib examples/image_unscramble.rb`. Source: [image_unscramble.rb](../image_unscramble.rb).
