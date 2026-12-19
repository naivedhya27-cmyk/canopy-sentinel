# Canopy Sentinel: analysis plan

Version 2.0, written on 19 Dec 2026 before any model was trained and before any test item was scored. It replaces version 1 (docs/ANALYSIS_PLAN.md, commit 1aed358). The changes and their reasons are listed in section 7. The commit that adds this file carries its hash and time, and every result names the version it follows.

## 1. Data and roles

1.1 Species plan. Fixed by a stated rule with seed 2026 from the GBIF Xeno-canto pool and the iNaturalist pool: 40 known species and 12 held-out species.
- 14 known species are the Western Ghats species with the most Xeno-canto recordings inside the Western Ghats strip (12+ inside it, 80+ worldwide).
- 26 known species are spread over six continents, ranked by iNaturalist observations that carry both a sound and a photo (40+ paired, 80+ recordings). Where a continent is short, a second tier fills it (20+ paired, 50+ recordings).
- The 12 held-out species are drawn at random from the next ranks of each stratum.
- File: data/meta/species_plan.csv.

1.2 Sound.
- Xeno-canto recordings through GBIF. Licences with no-derivatives terms and recordings shorter than 3 s are left out. A recording is inside the Western Ghats strip when its point falls inside the strip polygon.
- Known species learn only from recordings made outside the strip: at most 90 per known species and 8 per recordist per species. One sixth of each quota goes to archive grades D and E, for the noise tests.
- Held-out species: at most 45 recordings each, from anywhere.
- The unlabelled pool is the Western Ghats local case. It holds the strip's recordings of every species except the 12 held-out species: at most 25 per species, 5 per recordist per species and 3,000 in all.
- The pool's names are hidden from every model. They are used only to score clustering, to score the geographic check (6) and, on calibration items alone, to fit the triage model's target "not a known species".
- iNaturalist research-grade observations with an open-licence sound, photo or both: at most 40 paired, 15 sound-only and 15 photo-only per species, and 5 per observer.
- iNaturalist observations of known species made inside the strip join the unlabelled pool the same way, with their names hidden.

1.3 Pictures.
- The iNaturalist photos above.
- LILA ENA24-detection: up to 170 images per class, 22 classes, a box on every animal.
- LILA Snapshot Kruger season 1: the first frame of up to 40 sequences per species, 520 animal and 420 empty sequences. Human and corrupt frames are left out.

1.4 Noise and false triggers.
- ESC-50 environmental classes: rain, wind, thunderstorm, sea waves, water drops, pouring water, crackling fire, chainsaw, hand saw, engine, train, airplane, helicopter, car horn, siren, church bells, fireworks, footsteps and breathing.
- An ESC-50 clip with 5% or more digitally silent frames (frame mean at the -100 dB floor) is left out of training and of every test.
- Camera false triggers: Kruger empty frames and ENA24 vehicle frames.

1.5 Unfamiliar biological signals.
- The 12 held-out species.
- ESC-50 frog, insects, crickets, dog, rooster, cow, pig, cat, hen and sheep.
- The held-out camera classes (2.3).
- The unlabelled pool's species outside the known 40.
- ESC-50 crow and chirping birds may hold known species, so they are scored apart and never counted as unfamiliar.

## 2. Splits

2.1 No group ever sits in two splits. Each recordist (Xeno-canto), observer (iNaturalist), camera site (Kruger) and near-duplicate group (ENA24) gets a number u in [0, 1) from the MD5 hash of "canopy|2026|<group>". The cuts are:

| Split | u |
|---|---|
| Train | below 0.50 |
| Validation | 0.50 to 0.60 |
| Calibration | 0.60 to 0.80 |
| Test | 0.80 and above |

ESC-50 keeps its own folds: 1 and 2 for training, 3 for validation, 4 for calibration and 5 for test. A source recording that ESC-50 placed in two folds is left out whole.

2.2 ENA24 near-duplicate groups: images are joined when the cosine similarity of their pretrained picture embeddings is 0.95 or more (connected components).

2.3 Held-out camera classes are drawn with seed 2026 among species-rank labels that are not a known species in another modality:
- 3 ENA24 classes from those with 150 or more planned images;
- 5 Kruger species from those with 10 or more planned sequences.

2.4 Held-out species and held-out camera classes never enter training, self-supervised training, validation, calibration or threshold setting.

2.5 The self-supervised encoder sees only training and validation items, including those of the unlabelled pool.

2.6 Duplicates: a test item whose content MD5 matches a training item, or whose embedding cosine with one is 0.98 or more, is dropped and counted.

2.7 R/cs_items.R check must show 0 shared groups between splits, and 0 held-out species or classes in training, validation, calibration or the unlabelled pool, before any test read.

## 3. Models

Every choice is made on validation; calibration and test are never used for a choice.

3.1 Sound front end:
- mono at 32 kHz, band-pass 150 Hz to 15 kHz;
- 5 s windows, the up to 4 most call-active ones per recording (CFAR events);
- 128-band log-mel (1,024-point FFT, 10 ms hop) and PCEN;
- 20 MFCC means and SDs;
- ACI, NDSI and spectral entropy;
- CFAR call events on frame energy.

3.2 Sound encoder:
- An ImageNet-pretrained CNN (EfficientNet-B0 or ResNet-18, picked by the validation macro-F1 of a linear probe).
- It is adapted with a contrastive objective (SimCLR, NT-Xent, temperature 0.1) on unlabelled windows, using crops, time and frequency masks, and no mixing of recordings.
- A species head is trained on the training split with class-balanced sampling.
- A recording's score is the mean of its windows' log-probabilities.

3.3 Picture encoder: an ImageNet-pretrained ConvNeXt-Tiny (ImageNet-22k) or EfficientNet-B0 (picked on validation). It has a head for the 40 known species (iNaturalist photos) and a head for the camera classes plus empty.

3.4 Place prior:
- Per species, a habitat suitability model: a random forest on GBIF presence records against a random background in the same region.
- Features: elevation, month (sine and cosine), latitude and longitude.
- Plausibility is the predicted suitability at the observation's place and month.
- An observation is flagged out of range when its suitability falls below the 5th percentile of that species' training presences.

3.5 Fusion:
- Each modality's calibrated probabilities become belief masses with a reliability w (the modality's validation accuracy, lowered by the item's quality score).
- Dempster's rule combines the modalities, and the conflict K is kept.
- The place prior enters as a third source.
- Baselines: the best single modality and log-linear pooling.

3.6 Calibration: temperature scaling on the calibration split.

3.7 Open-set gate:
- Class-wise (Mondrian) split conformal on the calibration split.
- Two candidate nonconformity scores, picked on validation with the unlabelled pool's species outside the known 40 as stand-ins for unknowns: 1 minus the calibrated probability, and the k-nearest-neighbour distance in the encoder space.
- Target miscoverage α = 0.05.
- Verdicts, in this order:

| Verdict | When |
|---|---|
| Noise | The noise detector says so at its threshold, set for 0.90 precision on calibration |
| Unfamiliar | No known species has a conformal p above α |
| Known | Exactly one known species has a conformal p above α |
| Ambiguous | Two or more known species have a conformal p above α |

3.8 Noise detector: logistic regression or gradient boosting (picked on validation) on encoder embeddings plus the eco-acoustic indices. It is trained on ESC-50 noise folds 1 and 2 against training-split calls.

3.9 Triage:
- The score is a logistic model on six features: 1 minus the top conformal p, k-NN novelty, the conflict K, implausibility, quality and cluster size.
- It is fitted on calibration items, where the target is "not a known species".
- Each flag's top 3 reason codes are the features with the largest positive contributions (coefficient times standardised value).
- The review budget is 5% of items.

3.10 Clusters:
- UMAP (15 neighbours, 10 dimensions, cosine) on encoder embeddings of the items routed unfamiliar, then HDBSCAN (minimum cluster size 8).
- Stability is measured by 30-resample bootstrap Jaccard.

3.11 Activity change points:
- CUSUM on monthly standardised record counts per species, with the threshold set for 5% false alarms on permuted series.
- Mann-Kendall trends with Holm correction.

3.12 Cluster portfolio: clusters are ranked by expected new species per expert hour (the cluster's novelty probability times its size, over its review time). This is compared with ranking by size alone.

## 4. Metrics and bars

Test split unless stated.

| Quantity | Bar |
|---|---|
| Fused known-species macro-F1 (test, split by recordist or site) | 0.90 or more, with 95% CI |
| Each modality alone, macro-F1 | 0.80 or more |
| Worst known-species recall | 0.50 or more |
| Fusion gain over the best single modality (paired observations) | 5 points or more, permutation p below 0.01 |
| Accuracy with one modality removed | 90% or more of the full model |
| Settled cross-modal conflicts | right 80% or more, or routed to ambiguous |
| Held-out species flagged (AUROC; FPR at 95% TPR) | 0.90 or more; 0.35 or less; 5 seeds |
| Held-out items given a known label at 95% coverage | 10% or less, 5 seeds within 2 points |
| Noise against calls, AUROC | 0.95 or more |
| Items labelled noise, precision | 0.90 or more |
| Ambiguous items' error rate against the rest | 2 times or more |
| Expected calibration error after temperature scaling | 0.05 or less |
| Conformal coverage | within 2 points of 0.95 over 5 seeds |
| Grade D and E accuracy against grade A | 75% or more; Spearman of uncertainty with grade -0.5 or stronger |
| Worst-quality quartile against the best | 80% or more |
| Clustering of unfamiliar items: NMI, ARI, stability | 0.60, 0.50, 0.75 or more |
| Artefact clusters against biological, purity | 0.90 or more |
| Self-supervised probe against the same encoder untrained | 20 points or more |
| Probe with 10% of labels against all labels | 90% or more |
| Habitat model AUC (held-out records) | 0.80 or more |
| Out-of-range flags, precision | 0.80 or more |
| Top 5% of the queue, unfamiliar rate against base rate | 3 times or more |
| Deletion test (top 10% salient area removed) | score drop 30% or more |
| CFAR false-alarm rate on test noise | within 2 points of the set rate |
| Temporal hold-out macro-F1 against the random split | within 10% |
| Geographic hold-out (Western Ghats strip, never trained on with names) | macro-F1 0.75 or more |
| 95% CI half-width of each headline number | 0.05 or less |

## 5. Statistics

- 95% CIs come from a group bootstrap with 1,000 resamples (recordists, observers, sites).
- Each claimed gain gets a paired permutation test (10,000 swaps; 2,000 for macro-F1), with p below 0.01. Holm correction applies within each family.
- Heads, calibration draws and conformal thresholds are repeated over seeds 2026 to 2030, and each headline metric's SD is reported. The encoders are trained once at seed 2026, with one re-run at seed 2027 compared.
- Every scoring of a test set adds a line to logs/test_reads.csv: time, model hash and data hash. A frozen model is scored on test once.
- What did not work goes in the README with its numbers.

## 6. Temporal and geographic checks

- Temporal: heads trained on recordings made before 2022 are tested on test-split recordings made from 2023 on, and compared with the random split.
- Geographic: the known species' recordings in the unlabelled pool's test split (inside the Western Ghats strip, never used with their names) are scored by heads trained only on recordings from outside the strip.

## 7. Changes from version 1, and why

1. The unlabelled pool is now every Western Ghats strip recording except those of the held-out species (at most 3,000), and known species learn only from recordings outside the strip.
   - Why: the version 1 pool (600 recordings of other species) was about 4% of the data, too small for the self-supervised encoder and the clustering.
   - It also makes the strip a region the named models never trained on, which the geographic check needs.
2. ESC-50 clips with 5% or more digitally silent frames are left out.
   - Why: the ESC-50 README warns of class-dependent preprocessing in some source recordings, and its clips are padded with exact digital silence. No field recording has that, so a detector could learn it as a shortcut.
3. Held-out camera classes are drawn among species-rank labels that are not known in another modality.
   - Why: a class such as "Bird" mixes many species, and a species known by sound (American Crow) cannot be unseen in pictures.
4. Sound windows: the up to 4 most call-active windows per recording, ranked by CFAR events (version 1 said up to 6). No mixing of recordings in the self-supervised views.
5. iNaturalist observations of known species made inside the Western Ghats strip join the unlabelled pool.
   - Why: the same reason as change 1, for the second sound and picture source.
6. A source recording that ESC-50 placed in two folds is left out whole.
   - Why: the leak check found four Freesound sources (131943, 134049, 209698 and 234879), nine clips in all, each cut into two classes in two neighbouring folds (clock tick and clock alarm; hen and rooster). Each would put one recording in two splits.
