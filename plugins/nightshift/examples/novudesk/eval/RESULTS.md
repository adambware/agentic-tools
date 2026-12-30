# Planted-bug eval results

<!-- results:start -->
**No runs yet.** The table is empty because nobody has run this eval with a real model.

| Date | Run id | Commit | Models | Caught | False positives | Other findings | Surfaces reviewed | Cost |
|---|---|---|---|---|---|---|---|---|
<!-- results:end -->

`scripts/eval-results.mjs` fills the table from each run's own records. Don't edit rows by hand.

## How to read it

- **Every run is listed**, including failed ones, and results are quoted as a range, not the best run.
- **Caught** is out of 4 planted bugs. A bug in an area the run skipped counts as missed.
- **False positives** counts findings on the 3 areas written to be correct.
- **Other findings** are on code the answer key doesn't cover. Nobody has judged them right or wrong.
- **Surfaces reviewed** is out of the 7 areas in the sample.
- **Cost** is Claude Code's own estimate at API prices. On a subscription it is usage, not a bill.

## What it can't tell you

The sample is small, covers one stack (Rails), and was written by nightshift's author, who also
planted the bugs. A good score here doesn't predict one on your code. Runs also load the
operator's own Claude Code settings, which can change what the agents do.
