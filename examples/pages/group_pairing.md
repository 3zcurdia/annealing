[All examples](index.md)

# Weekly grouping: avoid repeat pairings

Split 60 people into groups for next week without putting together people who were grouped in the past 12 weeks (the more recent the repeat, the higher the repetition score). Each box is one group, each dot a person, and a line joins two people in the same group. Rows are the number of iterations the annealer gets (fewest at the top); columns are the group size (4, 5, 6). Every group box is the same size, so the tiles for bigger groups (fewer groups) are narrower.

## Constraints

- Everyone is in exactly one group
- All groups are the same size
- A move swaps two people between groups, so group sizes never change

![Animation: Weekly grouping: avoid repeat pairings. Each tile is one run of the annealer, with its settings and results in the legend above it and its temperature in the bar below it.](../images/group_pairing.webp)

## Reading the legend

The key above the tiles gives the line styles: a thin white line joins two people who have never been grouped together; a repeated pair is colored by the most recent week it was grouped, from thin green (10 or more weeks ago) through yellow, orange and red to thick magenta (last week).

## What to watch for

- The first frame is full of red and magenta lines: 6, 9 and 12 pairs (groups of 4, 5 and 6) were grouped together last week.
- Last week costs the most, so even the 500-iteration tiles end with 0 pairs repeated from last week.
- With more iterations the repeats that remain get older and their lines cooler: after 100,000 iterations the most recent repeat is 11 weeks ago for groups of 4, 7 for groups of 5 and 5 for groups of 6, drawn in green, yellow and orange.
- Bigger groups make more pairs and leave more repeats: after 100,000 iterations groups of 4 have 81 of 90 pairs new, groups of 5 have 69 of 120 and groups of 6 have 50 of 150.
- Short runs are visibly worse: with 500 iterations groups of 6 still score 113,234 (19,850 after 100,000) and groups of 4 score 1,029 (14 after 100,000).

---

Each tile's legend shows the run's settings and progress, and the bar under it shows the temperature falling toward 0. The animation is [group_pairing.webp](../images/group_pairing.webp) (1.61 MB).

Make it again from the repository root with `ruby -Ilib examples/group_pairing.rb compare`, or do a single run with `ruby -Ilib examples/group_pairing.rb`. Source: [group_pairing.rb](../group_pairing.rb).
