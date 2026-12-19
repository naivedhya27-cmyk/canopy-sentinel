# Automated investigation report: The Uncharted Signal

Written by `R/cs_discover.R report` on 20 Dec 2026, 00:52 from the files the run wrote (app/data/registry.csv, discover.csv, discover_metrics.csv). The steps and bars were fixed first in docs/PLAN_12TH_HOUR.md.

Every pattern below is a **potential discovery**, not a confirmed new species. Names from the archives were read only after discovery, to check the groups.

## What was examined

- 1,026 observations the novelty gate called unfamiliar, seen through 649 sound items, 137 photo items, 348 camera items. An observation with both a recording and a photo is seen by both.
- 38 of these items sit close enough to a known species to be a possible unusual variant of it. The cut was set on the validation and calibration splits alone. The rest are unknown candidates.
- Batch 1 (train, validation and calibration splits) gave 21 registry entries; batch 2 (the test split, as the new observations) added 17.

## Before and after the update

| Measure (test split, read once for each version) | Version 1 | Version 2 | Bar | Met, version 1 | Met, version 2 | n, version 1 | n, version 2 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| sound: variant cut on distance over radius, set on validation and calibration | 0.500 | 0.500 |  |  |  | 246 | 246 |
| sound: variant precision at that cut, validation and calibration | 0.643 | 0.643 |  |  |  | 246 | 246 |
| photo: variant cut on distance over radius, set on validation and calibration | 0.580 | 0.580 |  |  |  | 48 | 48 |
| photo: variant precision at that cut, validation and calibration | 0.600 | 0.600 |  |  |  | 48 | 48 |
| camera: variant cut on distance over radius, set on validation and calibration | 0.000 | 0.000 |  |  |  | 124 | 124 |
| camera: variant precision at that cut, validation and calibration |  |  |  |  |  | 124 | 124 |
| cross-modal: observations with a sound entry and a photo entry whose photo entry is their sound entry's most common one (no names) | 0.843 | 0.790 |  |  |  | 70 | 62 |
| re-identification precision: test observations given a batch-1 registry id whose members' majority name matches theirs | 0.045 | 0.012 | >= 0.80 | no | no | 381 | 247 |
| re-identification recall: test candidates of a name some batch-1 entry is mostly made of, given that entry | 0.737 | 0.227 |  |  |  | 19 | 22 |
| batch-1 entries whose members are at least 70% one name | 0.067 | 0.095 | >= 0.60 | no | no | 15 | 21 |
| entries found in batch 2: NMI against the hidden names | 0.499 | 0.502 | >= 0.50 | no | yes | 223 | 343 |
| variant flag precision: flagged test observations that are a known species | 0.381 | 0.381 | >= 0.60 | no | no | 21 | 21 |
| variant flag recall: known-species test observations the gate called unfamiliar that are flagged as a variant | 0.076 | 0.076 |  |  |  | 105 | 105 |
| variant flag names the right species | 0.750 | 0.750 |  |  |  | 8 | 8 |
| nearness to a known species (distance over its radius) tells known from outside species, AUROC | 0.528 | 0.528 |  |  |  | 659 | 659 |
| known species, named-species macro-F1 before the update (fused, test) | 0.843 | 0.843 |  |  |  | 1233 | 1233 |
| known species, named-species macro-F1 after the update | 0.843 | 0.843 | drop <= 0.005 | yes | yes | 1233 | 1233 |
| known species macro-F1 if a possible variant's species is taken as its name | 0.846 | 0.846 |  |  |  | 1233 | 1233 |
| wind routed to noise (test) | 0.375 | 0.375 | >= 0.80 | no | no | 8 | 8 |
| rain and storms routed to noise (test) | 0.812 | 0.812 | >= 0.80 | yes | yes | 16 | 16 |
| human-made routed to noise (test) | 0.670 | 0.670 | >= 0.80 | no | no | 88 | 88 |
| animal sounds kept out of noise (test) | 0.932 | 0.932 | >= 0.80 | yes | yes | 74 | 74 |
| other water and fire sounds routed to noise (test) | 0.741 | 0.741 |  |  |  | 27 | 27 |
| top-1 accuracy with every source | 0.873 | 0.873 |  |  |  | 251 | 251 |
| top-1 accuracy with the photo missing | 0.793 | 0.793 |  |  |  | 251 | 251 |
| top-1 accuracy with the sound missing | 0.749 | 0.749 |  |  |  | 251 | 251 |
| top-1 accuracy with the place missing | 0.777 | 0.777 |  |  |  | 251 | 251 |
| top-1 accuracy with the sound alone | 0.693 | 0.693 |  |  |  | 251 | 251 |
| top-1 accuracy with the photo alone | 0.554 | 0.554 |  |  |  | 251 | 251 |
| top-1 accuracy with the place alone | 0.414 | 0.414 |  |  |  | 251 | 251 |
| new evidence: sound-only answers corrected once the photo and place arrive | 0.191 | 0.191 |  |  |  | 251 | 251 |
| new evidence: sound-only answers made wrong once the photo and place arrive | 0.012 | 0.012 |  |  |  | 251 | 251 |
| batch-1 candidates reassessed into an entry found in batch 2 | 119 | 48 |  |  |  | 167 | 143 |

## Version 1 and version 2

- Version 1 used one setting for every kind of evidence: minimum cluster size 8, and a matching radius at the 95th percentile of an entry's own member distances.
- Version 2 was chosen on batch 1 alone, by a rule fixed beforehand (plan, amendment 4). The training split's candidates founded the entries; the validation and calibration candidates played the new observations. Only sounds had enough candidates there to choose. Version 2 sets sounds to minimum cluster size 5 and a radius at the 50th percentile; field photos and camera frames keep version 1's settings.
- On batch 1, sound re-identification was 0.070 on 199 matches with version 1's settings and 0.222 on 27 with version 2's.
- On the test split, read once for each version: re-identification precision 0.045 and 0.012 (bar 0.80); entries at least 70% one name 0.067 and 0.095 (bar 0.60); NMI of the entries found in batch 2 0.499 and 0.502 (bar 0.50).
- The app shows version 2, because the rule chose it before the test reading. On test, its re-identification fell below version 1's.

## The registry, by priority

Priority is the mean of three percentile ranks with equal weights: novelty (1 minus the novelty p-value, median), recurrence (distinct recordists, observers or sites) and reliability (bootstrap stability times median quality).

| Rank | Id | Kind | Found in batch | Members | Recordists | Regions | Novelty | Reliability | Nearest known species (distance over its radius) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | UNKNOWN-031 | sound | 2 | 33 | 29 | 3 | 0.986 | 0.711 | Corvus brachyrhynchos (0.76) |
| 2 | UNKNOWN-004 | sound | 1 | 19 | 16 | 3 | 0.993 | 0.640 | Corvus brachyrhynchos (0.67) |
| 3 | UNKNOWN-019 | camera | 1 | 185 | 124 | 2 | 0.983 | 0.907 | Bobcat (0.62) |
| 4 | UNKNOWN-037 | camera | 2 | 27 | 26 | 1 | 0.986 | 0.654 | Bobcat (0.72) |
| 5 | UNKNOWN-020 | camera | 1 | 63 | 57 | 2 | 0.980 | 0.788 | Eastern Fox Squirrel (0.69) |
| 6 | UNKNOWN-036 | camera | 2 | 26 | 14 | 2 | 0.986 | 0.933 | birdother (0.76) |
| 7 | UNKNOWN-029 | sound | 2 | 26 | 17 | 6 | 0.991 | 0.459 | Psilopogon haemacephalus (0.73) |
| 8 | UNKNOWN-010 | sound | 1 | 19 | 17 | 4 | 0.989 | 0.375 | Psilopogon haemacephalus (0.71) |
| 9 | UNKNOWN-035 | camera | 2 | 13 | 9 | 1 | 0.987 | 0.825 | zebraburchells (1.00) |
| 10 | UNKNOWN-030 | sound | 2 | 24 | 24 | 4 | 0.987 | 0.442 | Corvus brachyrhynchos (0.71) |
| 11 | UNKNOWN-033 | photo | 2 | 91 | 85 | 7 | 0.976 | 0.695 | Turdus merula (0.82) |
| 12 | UNKNOWN-028 | sound | 2 | 31 | 26 | 7 | 0.988 | 0.281 | Halcyon smyrnensis (0.71) |
| 13 | UNKNOWN-017 | sound | 1 | 10 | 10 | 3 | 0.988 | 0.540 | Sturnus vulgaris (0.75) |
| 14 | UNKNOWN-022 | sound | 2 | 17 | 14 | 3 | 0.985 | 0.580 | Laniarius ferrugineus (0.67) |
| 15 | UNKNOWN-032 | photo | 2 | 12 | 12 | 1 | 0.985 | 0.616 | Turdus migratorius (0.93) |
| 16 | UNKNOWN-016 | sound | 1 | 15 | 14 | 3 | 0.985 | 0.491 | Sturnus vulgaris (0.76) |
| 17 | UNKNOWN-009 | sound | 1 | 22 | 14 | 2 | 0.991 | 0.300 | Dicrurus paradiseus (0.73) |
| 18 | UNKNOWN-034 | photo | 2 | 14 | 13 | 2 | 0.984 | 0.560 | Phylloscopus nitidus (0.89) |
| 19 | UNKNOWN-003 | sound | 1 | 9 | 9 | 3 | 0.986 | 0.490 | Cardinalis cardinalis (0.80) |
| 20 | UNKNOWN-008 | sound | 1 | 9 | 7 | 1 | 0.992 | 0.366 | Cracticus torquatus (0.72) |
| 21 | UNKNOWN-026 | sound | 2 | 7 | 2 | 1 | 0.993 | 0.461 | Corvus brachyrhynchos (0.73) |
| 22 | UNKNOWN-007 | sound | 1 | 29 | 20 | 4 | 0.981 | 0.360 | Sturnus vulgaris (0.71) |
| 23 | UNKNOWN-027 | sound | 2 | 24 | 24 | 4 | 0.969 | 0.477 | Mimus polyglottos (0.72) |
| 24 | UNKNOWN-023 | sound | 2 | 16 | 16 | 6 | 0.979 | 0.457 | Sturnus vulgaris (0.76) |
| 25 | UNKNOWN-038 | camera | 2 | 12 | 11 | 2 | 0.986 | 0.356 | Bobcat (1.06) |
| 26 | UNKNOWN-012 | sound | 1 | 65 | 52 | 8 | 0.971 | 0.331 | Sturnus vulgaris (0.65) |
| 27 | UNKNOWN-014 | sound | 1 | 12 | 11 | 5 | 0.988 | 0.150 | Sturnus vulgaris (0.77) |
| 28 | UNKNOWN-013 | sound | 1 | 6 | 6 | 2 | 0.994 | 0.135 | Cracticus torquatus (0.84) |
| 29 | UNKNOWN-011 | sound | 1 | 22 | 15 | 2 | 0.979 | 0.294 | Cinnyris asiaticus (0.67) |
| 30 | UNKNOWN-018 | sound | 1 | 6 | 4 | 1 | 0.978 | 0.583 | Mimus polyglottos (0.78) |
| 31 | UNKNOWN-006 | sound | 1 | 11 | 8 | 1 | 0.981 | 0.340 | Halcyon smyrnensis (0.94) |
| 32 | UNKNOWN-015 | sound | 1 | 9 | 8 | 3 | 0.985 | 0.233 | Corvus brachyrhynchos (0.64) |
| 33 | UNKNOWN-002 | sound | 1 | 6 | 1 | 1 | 0.977 | 0.507 | Melospiza melodia (0.77) |
| 34 | UNKNOWN-005 | sound | 1 | 7 | 4 | 1 | 0.986 | 0.206 | Halcyon smyrnensis (0.87) |
| 35 | UNKNOWN-025 | sound | 2 | 13 | 13 | 5 | 0.961 | 0.238 | Sturnus vulgaris (0.66) |
| 36 | UNKNOWN-001 | sound | 1 | 5 | 3 | 2 | 0.979 | 0.188 | Orthotomus sutorius (0.64) |
| 37 | UNKNOWN-024 | sound | 2 | 5 | 5 | 3 | 0.978 | 0.162 | Melospiza melodia (0.78) |
| 38 | UNKNOWN-021 | camera | 1 | 10 | 3 | 1 | 0.964 | 0.317 | Bobcat (0.94) |

## Recommended for expert investigation

The five entries with the highest priority, each with its evidence and its three most typical members.

### UNKNOWN-031 (sound, priority rank 1)

- Novelty: median 0.986; the nearest known species, Corvus brachyrhynchos, is 0.76 times its own radius away.
- Recurrence: 33 members from 29 recordists or sites, 3 regions and 7 months.
- Reliability: stability 0.758 over bootstrap refits; median quality 0.938; median membership 0.497.
- Most typical members: [xc:XC996566](https://xeno-canto.org/996566), [xc:XC317469](https://xeno-canto.org/317469), [xc:XC1182281](https://xeno-canto.org/1182281).
- Across the senses: 4 of its members also have a photo entry, and 75% of them point to the same one.
- Checked afterwards against the archives' own names (never used to find it): 48% of its 29 founding members carry one name, Tadorna ferruginea.

### UNKNOWN-004 (sound, priority rank 2)

- Novelty: median 0.993; the nearest known species, Corvus brachyrhynchos, is 0.67 times its own radius away.
- Recurrence: 19 members from 16 recordists or sites, 3 regions and 4 months.
- Reliability: stability 0.664 over bootstrap refits; median quality 0.963; median membership 0.445.
- Most typical members: [esc:4-161303-A-5](https://doi.org/10.1145/2733373.2806390), [esc:4-149940-B-5](https://doi.org/10.1145/2733373.2806390), [esc:3-95695-B-5](https://doi.org/10.1145/2733373.2806390).
- Checked afterwards against the archives' own names (never used to find it): 60% of its 15 founding members carry one name, cat.

### UNKNOWN-019 (camera, priority rank 3)

- Novelty: median 0.983; the nearest known species, Bobcat, is 0.62 times its own radius away.
- Recurrence: 185 members from 124 recordists or sites, 2 regions and 3 months.
- Reliability: stability 0.907 over bootstrap refits; median quality 1.000; median membership 0.265.
- Most typical members: kru:KRU_S1#7#1#146, kru:KRU_S1#5#1#9, kru:KRU_S1#5#1#105.
- Checked afterwards against the archives' own names (never used to find it): 12% of its 32 founding members carry one name, impala.

### UNKNOWN-037 (camera, priority rank 4)

- Novelty: median 0.986; the nearest known species, Bobcat, is 0.72 times its own radius away.
- Recurrence: 27 members from 26 recordists or sites, 1 regions and 0 months.
- Reliability: stability 0.654 over bootstrap refits; median quality 1.000; median membership 0.215.
- Most typical members: [ena:9278](https://lila.science/datasets/ena24detection), [ena:9354](https://lila.science/datasets/ena24detection), [ena:9356](https://lila.science/datasets/ena24detection).
- Checked afterwards against the archives' own names (never used to find it): 96% of its 27 founding members carry one name, American Black Bear.

### UNKNOWN-020 (camera, priority rank 5)

- Novelty: median 0.980; the nearest known species, Eastern Fox Squirrel, is 0.69 times its own radius away.
- Recurrence: 63 members from 57 recordists or sites, 2 regions and 2 months.
- Reliability: stability 0.790 over bootstrap refits; median quality 0.998; median membership 0.497.
- Most typical members: [ena:5351](https://lila.science/datasets/ena24detection), [ena:2906](https://lila.science/datasets/ena24detection), [ena:7610](https://lila.science/datasets/ena24detection).
- Checked afterwards against the archives' own names (never used to find it): 26% of its 23 founding members carry one name, Bird.

## Limits

- The test split stands in for new observations from unexplored regions; no data from the organisers was used.
- Overlapping calls are handled by the call detector's separate events and windows; a recording with two species is answered by its most active windows.
- A registry entry is a group of observations that look and sound alike to the networks. An expert decides what it is.
- Re-identification stays below its bar. The sound entries mix farm-animal, pet and insect sounds from ESC-50, so a new observation matched to an entry seldom shares the entry's most common name. The sound features were tuned to tell known bird species apart, not to group unknown sounds.

