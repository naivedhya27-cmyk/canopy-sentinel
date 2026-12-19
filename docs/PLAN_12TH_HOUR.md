# The 12th-hour mission: The Uncharted Signal

Written on 20 Dec 2026, before any of the analysis below was run. It adds to the analysis plan (version 9.0) and changes nothing in it. `R/cs_discover.R` carries it out.

## What arrives, and what we do with it

The mission sends new observations from forest regions the system has not seen. Some of them match no species in the reference set. We treat our own data the same way:

1. **Batch 1 (before):** every observation in the train, validation and calibration splits. Discovery runs on these alone.
2. **Batch 2 (after):** the test split. It plays the new observations from unexplored regions and is read once, in one logged reading.

No hidden name is read while discovering. Names are read only to score the results.

## Steps (the mission's objectives A to E)

- **A. Unknown, noise or a variant of a known species.** The noise detector and the novelty gate decide as before. For an observation the gate calls unfamiliar, we measure its distance to the nearest known species' centre in the network's own feature space. Each centre is the mean of the species' training items, and each radius is the 95th percentile of its calibration items' distances. Inside the radius, the observation is a possible unusual variant of that species. Outside it, it is an unknown candidate.
- **B. Pattern discovery.** Unknown candidates in batch 1 are clustered with UMAP (10 dimensions, cosine) and HDBSCAN (minimum cluster size 8), separately for sounds, field photos and camera frames. Each cluster becomes a registry entry with a temporary id: UNKNOWN-001, UNKNOWN-002 and so on. Each entry records:
  - its members;
  - its recordists or sites, regions and months;
  - its novelty (the median of 1 minus the novelty p-value);
  - its reliability: stability over 20 bootstrap refits of 80% of the data, the median recording or photo quality, and the median HDBSCAN membership;
  - the nearest known species and how far away it is.
- **C. New evidence.** Each batch 2 candidate is matched to the nearest registry entry if it falls within that entry's radius (the 95th percentile of its own members' distances). Otherwise it stays new, and the new ones are clustered into further entries. Batch 1 candidates left unclustered are then checked against the new entries (reassessment). Missing modalities and sound-then-photo reassessment are read from the joined model's own ablations.
- **D. Priority.** Each entry's priority is the mean of three percentile ranks, equal weights fixed here: novelty, recurrence (distinct recordists or sites) and reliability (stability times quality). Each entry lists these three numbers as its evidence, with its three most typical members.
- **E. Learning without retraining.** Each registry entry is added to the system as a prototype: the mean of its members' unit-length features. Nothing is retrained. The known species' path is unchanged: prototypes only answer observations that the gate already called unfamiliar.

## Bars, fixed now

| Measure on batch 2 (test) | Bar |
|---|---|
| Re-identification precision: test observations given a registry id whose members' majority name matches theirs | >= 0.80 |
| Known species: change in named-species macro-F1 after the update (an answer counts only when the verdict is known or ambiguous) | drop <= 0.005 |
| Variant flag precision: flagged observations that are a known species | >= 0.60 |
| New entries found in batch 2: NMI against the hidden names | >= 0.50 |
| Batch 1 entries whose members are at least 70% one name | >= 60% of entries |
| Interference routed to noise: wind; rain and storms; human-made sounds | >= 0.80 each |
| Animal sounds kept out of noise | >= 0.80 |

Every unknown pattern is reported as a potential discovery, never as a confirmed new species.

## Amendment 1 (20 Dec 2026, before any test reading)

The first run stopped on a file-format error before batch 2 was scored. Nothing on test was read, and logs/test_reads.csv has no line for it. Its counts, which use no names, showed that the 95th-percentile radius put 571 of 649 unfamiliar sound observations and 282 of 348 unfamiliar camera frames inside some known species' radius. So the variant test told almost nothing apart. Three changes, all made before the test reading:

1. **The variant cut is set on the validation and calibration splits alone.** It is set the same way the novelty gate's own cut was set: from whether each unfamiliar observation there is one of the known species (never which one). The cut on distance over radius is the largest one below which precision on those observations stays at or above 0.80, with at least 5 flags. If no cut does, the most precise cut is used only if its precision reaches 0.60. Otherwise nothing is flagged as a variant. The nearest species is the one with the smallest distance over its own radius.
2. **Batch 2 is the test split and the held-out-species split.** The pipeline keeps the 12 held-out species in a split of their own, read only with test. The first version had left that split in batch 1 by mistake.
3. **Field photos are taken from every observation with a photo**, not only photo-only ones (only 29 photo-only observations were unfamiliar, too few to cluster). An observation with a recording and a photo is then seen by both. How often its sound entry and its photo entry agree is reported as cross-modal evidence, with no bar.

## Amendment 2 (20 Dec 2026, 00:26)

The second run reached the scoring step and stopped on a code error before any number was computed. Nothing was printed or written, and its registry is discarded; logs/test_reads.csv records that reading with the registry's hash. The error came from founding members that carry no name at all (pool recordings). Its calibration lines showed a second flaw. In the validation and calibration splits, 24 of 24 unfamiliar photos and 61 of 63 unfamiliar camera frames are known species. With almost no outside species there, precision was trivially high, the cut went to the top of the grid, and every photo and frame became a variant. Two changes:

1. **Stand-ins for unknown species.** When the validation and calibration splits hold fewer than 5 outside-species observations for a kind of evidence, each known-species observation there also plays an unknown species: its own species is taken out of the reference set, and its distance over radius to the nearest remaining species is a negative. This is the usual leave-one-class-out check for open-set recognition. A cut needs at least 5 positives and 5 negatives; otherwise nothing is flagged as a variant. Sounds keep their real outside-species observations (173 of them).
2. **Majority names over named members only.** An entry's majority name and purity are computed over its named founding members. A member with no name is left out of the check, never guessed, and so is any test observation without a name.

## Amendment 3 (20 Dec 2026, 00:31): the scoring code only

The registry was scored on test once (logs/test_reads.csv, 00:29:09). One bookkeeping line in that code was wrong. Inside the step that writes an entry's members, a column named `found` hid the function argument of the same name. So no founding member's batch was recorded, and two measures came out empty (re-identification precision and the purity of first-batch entries, each with n = 0). The registry, its hash, the variant cuts and every other measure do not depend on that column.

The fix renames the argument. The same frozen registry, with the same hash, is scored once more, and that second reading is logged as its own line. Nothing that shapes the registry changed after the first reading. The measures read the first time, and met or missed, stand as they were:
- batch-2 NMI 0.499 against a bar of 0.50: missed;
- variant precision 0.381 against 0.60: missed;
- wind 0.375 and human-made sounds 0.671 against 0.80: missed;
- rain and storms 0.813: met;
- animal sounds kept out of noise 0.932: met;
- known-species macro-F1 drop 0.000 against 0.005: met.

The corrected reading (00:32:46) adds the two measures that had come out empty. Re-identification precision is 0.045 on 381 test observations (bar 0.80: missed). One of 15 first-batch entries is at least 70% one name (bar 60%: missed). The first-batch sound entries are mixtures of ESC-50 animal sounds (frog, sheep, pig, cat, crickets), and the 95% matching radius takes in most new candidates. These readings are version 1 and stay reported as they are.

## Amendment 4 (20 Dec 2026, 00:46): a version 2, chosen on the first batch alone

Version 1's test reading showed impure entries. A version 2 may be tried, and it is chosen without touching the test split again:

1. **Choices on the first batch alone.** Inside batch 1, discovery runs on the train-split candidates, and the validation and calibration candidates play the new observations. The archive names of these batch-1 items are read to score the choices, the same way the novelty gate's cut was set on validation. No test name is read.
2. **The choices.** The sound features: the tuned network (version 1), the five-seed ensemble of it, the hand-made sound measures, or the tuned network joined with the hand-made measures. The minimum cluster size: 5, 8 or 15. The matching radius: the 50th, 75th or 95th percentile of an entry's own member distances. For camera frames: the frame-and-crop features (version 1) or the whole-frame features.
3. **The rule, fixed now.** Pick the choice with the highest re-identification precision on the batch-1 new observations, among choices with at least 10 matches, at least 30% of the old candidates in entries, and at least 3 entries. Ties go to the higher share of entries at least 70% one name. If version 1's own choice wins, there is no version 2.
4. **One reading.** Version 2 is frozen, and its test reading is logged once with its own hash. The report shows version 1 and version 2 side by side.

**Outcome on batch 1 (00:47, logs/discover_dev.csv), written before the test reading.** The training split holds 117 unfamiliar sound candidates, no unfamiliar field photo and 2 unfamiliar camera frames, so only sounds can be tuned this way.

- Sounds: the tuned network, minimum cluster size 5, matching radius at the 50th percentile. Re-identification 0.222 on 27 batch-1 matches; 1 of 7 entries at least 70% one name; 84% of the old candidates in entries. Version 1's own choice scored 0.070 on 199 matches there. The hand-made measures and the joined features made 2 to 5 entries and lower re-identification.
- Field photos and camera frames: no choice met the rule's floors, so they stay as in version 1 (minimum cluster size 8, 95th-percentile radius).
- So version 2 changes the sound settings alone. Its test reading is the last one for this mission.
