# Canopy Sentinel: analysis plan

Version 9.0, written on 19 Dec 2026 before any species, gate, fusion, queue or cluster test read. It replaces version 8.0 (docs/ANALYSIS_PLAN version 8.0.md, commit 8688cda), which replaced version 7.0 (commit a33861c), version 6.0 (commit cf24563), version 5.0 (commit cfae72c), version 4.0 (commit bc1a49b), version 3.0 (commit 911a6a1), version 2.0 (commit 4996724) and version 1 (commit 1aed358). The changes from version 8.0 and their reasons are listed in section 14, those from version 7.0 in section 13, those from version 6.0 in section 12, those from version 5.0 in section 11, those from version 4.0 in section 10, those from version 3.0 in section 9, those from version 2.0 in section 8 and those from version 1 in section 7. The commit that adds this file carries its hash and time, and every result names the version it follows.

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
- A wider South Asian part joins the unlabelled pool: up to 3,000 Xeno-canto recordings from India and Sri Lanka made outside the strip, of species outside the 52 planned, at most 10 per species and 3 per recordist per species. They are drawn with seed 2026 from 90 random pages of 100 GBIF records, under the same licence, length and date rules.
- The pool's names are hidden from every model. They are used only to score clustering, to score the geographic check (6), on validation items alone to pick the open-set score (3.7) and, on calibration items alone, to fit the triage model's target "not a known species".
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

1.6 Reading the files.
- Xeno-canto files are read from their start: the first 512 KB of an MP3 and the first 3 MB of a WAV. iNaturalist sounds: the first 3 MB of a WAV, the first 1 MB of an MP3 and the whole of an M4A, whose index can sit at the end. Photos are the medium size.
- Features use at most the first 30 s.
- A file whose last packet was cut by the partial read is read again up to 20, 10 and then 5 s. An MP3 that FFmpeg still refuses is decoded by libmad (tuneR), which skips a broken frame. A file that still fails is logged with its reason and left out.
- A file is used only when the manifest holds its pull with the same size on disk.
- A picture file that holds several frames is read at its first frame.

1.7 Dates. A recording cannot be made after it was uploaded, and Xeno-canto catalogue numbers rise with upload time. Catalogue numbers are cut into blocks of 50,000. A year above its block's running 90th-centile year plus one is a misread date and is set to missing.

1.8 Place and climate.
- Every field record (Xeno-canto and iNaturalist) with a point gets WorldClim 2.1 elevation (2.5 minutes) and four climate layers (5 minutes, 1970 to 2000): annual mean temperature (bio1), temperature seasonality (bio4), annual precipitation (bio12) and precipitation seasonality (bio15).
- A point in a cell with no value (sea or a lake) takes the mean of the land cells within 20 km, and is flagged.
- WorldClim is free for academic and other non-commercial use, and redistribution is not allowed without permission. The rasters stay out of the repository and the app, which carry only values derived from them.
- ESC-50, ENA24 and Kruger carry no coordinates. They are reported apart, and the place prior is not used for them.

## 2. Splits

2.1 No group ever sits in two splits. Each recordist (Xeno-canto), observer (iNaturalist), camera site (Kruger) and near-duplicate group (ENA24) gets a number u in [0, 1) from the MD5 hash of "canopy|2026|<group>". The cuts are:

| Split | u |
|---|---|
| Train | below 0.50 |
| Validation | 0.50 to 0.60 |
| Calibration | 0.60 to 0.80 |
| Test | 0.80 and above |

ESC-50 keeps its own folds: 1 and 2 for training, 3 for validation, 4 for calibration and 5 for test. A source recording that ESC-50 placed in two folds is left out whole.

Before the hash, Xeno-canto and iNaturalist groups are joined into sets. Two groups join when they share a file's content (MD5), when both recorded one species on the same day at the same place (coordinates rounded to 0.01 degree), or when their names match once cut to lower-case letters and digits (5 or more). A set takes the number u of its first name in UTF-8 byte order, without the rec: or obs: prefix.

2.2 ENA24 near-duplicate groups: images are joined when the cosine similarity of their pretrained picture embeddings is 0.95 or more (connected components).

2.3 Held-out camera classes are drawn with seed 2026 among species-rank labels that are not a known species in another modality:
- 3 ENA24 classes from those with 150 or more planned images;
- 5 Kruger species from those with 10 or more planned sequences.

2.4 Held-out species and held-out camera classes never enter training, self-supervised training, validation, calibration or threshold setting. Their items carry a split of their own and are read once, in the test reading (11.7).

2.5 The self-supervised encoder sees only training and validation items, including those of the unlabelled pool.

2.6 Duplicates: every extra copy of the same file content (MD5) is left out when the item table is built, whatever its split, and counted. The Xeno-canto copy is kept before the iNaturalist one. A test item whose embedding cosine with a training item is 0.98 or more is dropped and counted.

2.7 R/cs_items.R check must show 0 shared groups between splits, 0 held-out species or classes in training, validation, calibration or the unlabelled pool, and 0 file contents used twice, before any test read.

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
- A species head is trained with the encoder on the training split with class-balanced sampling, for up to 30 epochs. The epoch with the best validation macro-F1 is kept (11.1).
- A recording's score is the mean of its windows' log-probabilities.
- Three linear probes are reported side by side on the same windows: the encoder with random weights, with ImageNet weights alone, and after the contrastive step.

3.3 Picture encoder: an ImageNet-pretrained ConvNeXt-Tiny (ImageNet-22k) or EfficientNet-B0 (picked on validation). It has a head for the 40 known species (iNaturalist photos) and a head for the camera classes plus empty.
- An animal finder (RF-DETR base with COCO weights, frames set to 560 x 560) boxes the animals, people and vehicles in each camera frame and photo. The best kept box is cut out as a square around its centre (its longer side plus 15% on each side, kept inside the frame) and embedded by the same picture network (11.3).
- Each head reads the whole frame, the cut-out, or both side by side. The reading and the box score threshold τ (0.1, 0.3 or 0.5) are picked on validation macro-F1. A frame with no box at τ or more keeps its whole-frame embedding.

3.4 Place prior:
- Per known species, a habitat suitability model: a probability random forest (200 trees, minimum node size 20, 30% of the records per tree; see 9.1) on the species' Xeno-canto and iNaturalist records against a target-group background, the records of every other species in the same two archives. The background then carries the same recording effort as the presences, so the forest learns habitat rather than where people record.
- Features: WorldClim elevation, bio1, bio4, bio12 and bio15 (1.8), month (sine and cosine), latitude and longitude.
- Records are split by the same recordist and observer hash as the items (2.1). The forests learn from training and validation groups, and their AUC is read on test groups.
- Plausibility is the predicted suitability at the observation's place and month.
- An observation is flagged out of range when its suitability falls below the 5th percentile of that species' training presences.
- Out-of-range precision is read on test records, half with their own label and half with the label of a random other known species. A flag is right when it falls on a swapped label.

3.5 Fusion:
- Each modality's calibrated probabilities become belief masses with a reliability w (the modality's validation accuracy, lowered by the item's quality score).
- The quality factor is 0.5 + 0.5 times the item's percentile among the training items of its modality: signal-to-noise ratio for sound, log sharpness (variance of the Laplacian) for photos. An item with no quality reading sits at 0.75. The place prior's w is its own validation accuracy (9.3).
- Dempster's rule combines the modalities, and the conflict K is kept. An absent modality is vacuous (all its mass on the whole frame).
- The place prior enters as a third source.
- A second joining rule is fitted beside it: reliability-weighted log-linear pooling, with one exponent per modality (sound, photo, place) fitted by log loss on the calibration draw, as the temperature is. An absent modality adds nothing. The rule with the higher validation macro-F1 over the validation observations of known species is kept, and both are logged (11.5). The conflict K comes from Dempster's rule either way.
- The joined answer is the most probable species under the kept rule. Under Dempster's rule that is the highest pignistic probability, with temperature scaling on its logarithm. The Mondrian gate of 3.7 (on 1 minus the joined probability) and the naming threshold are fitted on calibration observations of known species. The verdict follows 3.7 (9.4).
- The joined answer's novelty (12.3): each present modality's novelty p-value (3.7) enters Fisher's combination, minus twice the sum of their logarithms. Its split conformal p is taken against the calibration observations of known species that have the same modalities present (sound alone, photo alone, or both), smoothed with the observation's u. Place does not enter it.
- Baselines: the best single modality and unweighted log-linear pooling.

3.6 Calibration: temperature scaling on the calibration split.

3.7 Open-set gate:
- Class-wise (Mondrian) split conformal on the calibration split, with smoothed p-values: for class k with n_k calibration scores, p = (number of calibration scores above the item's score + u x (number equal to it + 1)) / (n_k + 1), where u is a fixed number in [0, 1) taken from the MD5 of the item's id (of the file's content in the app), so the same item always gets the same answer (11.4).
- Two candidate nonconformity scores, picked on validation with the unlabelled pool's species outside the known 40 as stand-ins for unknowns: 1 minus the calibrated probability, and the k-nearest-neighbour distance in the encoder space.
- Target miscoverage α = 0.05.
- Novelty gate (12.1): one novelty score per item, higher for a stranger item. Its split conformal p-value is taken against the calibration items of known species, all classes together, smoothed with the same u. An item whose novelty p is at or below α is unfamiliar, so about 5% of known items are called unfamiliar by design.
- The novelty score is picked on validation by AUROC for the stand-ins against known items, from eight candidates (12.2, 14.1):
  - 1 minus the calibrated top probability;
  - the energy: minus the log-sum-exp of the head's raw scores (for the fine-tuned sound head, the mean over a recording's windows);
  - minus the largest raw score (the same window rule);
  - the k-nearest-neighbour distance to the nearest class (k = 5, as above);
  - the Mahalanobis distance to the nearest class mean, with one covariance for all classes shrunk towards a scaled identity by the Ledoit-Wolf rule, on features standardised by the training items;
  - the same distance minus the distance to the mean of all training items (relative Mahalanobis);
  - the last two again on features first scaled to unit length, then standardised (14.1).
- The two best candidates are then joined: each becomes its percentile among the validation known items, and the two percentiles are averaged. The pair is kept only if its validation AUROC beats both.
- A modality with no stand-ins on validation (photos and camera frames) uses minus the largest raw score (13.1).
- Naming threshold: the lowest calibrated top probability at which the names given to calibration items of known species are right 90% of the time or more (11.2).
- Verdicts, in this order:

| Verdict | When |
|---|---|
| Noise | The noise detector says so at its threshold, set for 0.90 precision on calibration |
| Unfamiliar | The novelty p is at or below α, or no known species has a conformal p above α |
| Known | The most probable species has a conformal p above α, and its calibrated probability is at or above the naming threshold |
| Ambiguous | One or more known species have a conformal p above α, and the answer is not named |

3.8 Noise detector: logistic regression or gradient boosting (picked on validation) on encoder embeddings plus the eco-acoustic indices. It is trained on ESC-50 noise folds 1 and 2 against training-split calls. Its AUROC is also read inside ESC-50 alone (noise against ESC-50 animals), so a detector that only tells the archives apart shows up (9.5). For camera frames, the animal finder's highest box score is read as a second empty-frame score on Kruger frames (AUROC on validation).

3.9 Triage:
- The score is a logistic model on six features: 1 minus the top conformal p, k-NN novelty, the conflict K, implausibility, quality and cluster size.
- It is fitted on calibration items, where the target is "not a known species".
- The fit and every reading of the queue use field observations only (Xeno-canto and iNaturalist), and items called noise are never queued (9.6). The test reading is given two ways: with the design roles alone (held-out species against known species), and with the pool's species outside the known 40 added, their hidden names read for scoring only (9.7).
- Each flag's top 3 reason codes are the features with the largest positive contributions (coefficient times standardised value).
- The review budget is 5% of items.

3.10 Clusters:
- UMAP (15 neighbours, 10 dimensions, cosine) on encoder embeddings of the items routed unfamiliar, then HDBSCAN (minimum cluster size 8).
- Stability is measured by 30-resample bootstrap Jaccard.

3.11 Activity change points:
- CUSUM on monthly standardised record counts per species, with the threshold set for 5% false alarms on permuted series.
- Mann-Kendall trends with Holm correction.

3.12 Cluster portfolio: clusters are ranked by expected new species per expert hour (the cluster's novelty probability times its size, over its review time). This is compared with ranking by size alone.

3.13 Picture heads and counts.
- Logistic heads on the frozen picture embeddings (3.3): one for the 40 known species (iNaturalist photos), one for the camera classes plus empty. Their weight decay is picked on validation macro-F1 from 0.001, 0.01, 0.1 and 1, and every grid point is logged (11.6).
- ENA24 animal counts: the number of the animal finder's boxes with score τ or more, after boxes that overlap at IoU 0.5 or more are joined into one whatever their class (the highest score kept). τ is picked on validation by exact-count accuracy. ENA24's hand-drawn boxes are scaled from the 2,048 x 1,536 originals to the size of the files served. Mean absolute error and exact-count accuracy are reported against predicting each class's mean count from the training frames, and box recall and precision at IoU 0.5 against the hand-drawn boxes (11.3).

3.14 Saliency. Grad-CAM maps for the sound and picture encoders. Deletion test: the 10% most salient area is masked, and the true-class score drop is compared with masking a random 10% of the same item (paired, 5 seeds).

3.15 Recurring patterns.
- Call types: within each known species with 30 or more recordings, UMAP and HDBSCAN on window embeddings. Each cluster is described by the hours and months of its recordings. Stability is measured by 30-resample bootstrap Jaccard.
- Kruger visits by hour: the trigger hours per species are compared with a uniform day by a Rayleigh test, with Holm correction.

3.16 Diversity. Species richness and Shannon diversity per 1-degree cell and month from the field records, with a band from 1,000 label permutations within each cell.

3.17 Review effort. The triage queue is compared with random order by the unfamiliar items found per hour of expert review. Seconds per item come from a published study, read whole before use.

3.18 Overlapping calls. Multi-label scoring needs recordings with every species present listed, and Xeno-canto background species are not carried in the GBIF records. The Powdermill dawn-chorus soundscapes (Dryad, CC0, 48 species, 16,052 boxes) are the planned test-only set if the file pull succeeds. They are never used for training or for a choice. Mean average precision is read on the species the 40 known share with them.

## 4. Metrics and bars

Test split unless stated. The held-out species are read from their own split (2.4).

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
| Deletion test (top 10% salient area removed, against a random 10%) | score drop 30% or more |
| Linear probe on the features, known-species macro-F1 | 0.80 or more |
| Multi-label mean average precision (3.18), and camera boxes (3.13) | 0.50 or more |
| Expert time to find the unfamiliar items, queue against random order (3.17) | cut by 80% or more |
| CFAR false-alarm rate on test noise | within 2 points of the set rate |
| Temporal hold-out macro-F1 against the random split | within 10% |
| Geographic hold-out (Western Ghats strip, never trained on with names) | macro-F1 0.75 or more |
| 95% CI half-width of each headline number | 0.05 or less |

## 5. Statistics

- 95% CIs come from a group bootstrap with 1,000 resamples (recordists, observers, sites).
- Each claimed gain gets a paired permutation test (10,000 swaps; 2,000 for macro-F1), with p below 0.01. Holm correction applies within each family.
- Heads, calibration draws and conformal thresholds are repeated over seeds 2026 to 2030, and each headline metric's SD is reported. The encoders are trained once at seed 2026. The fine-tuned sound network is re-run at seeds 2027 to 2030 and compared; the five together replace the seed 2026 network only under the two conditions of 14.2, else seed 2026 stays the one used (12.4).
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

## 8. Changes from version 2.0, and why

1. A wider South Asian part joins the unlabelled pool (1.2).
   - Why: the strip pool alone left 854 of the 4,616 sound items of the self-supervised pool unlabelled (18.5%), too few for the encoder and the clustering.
   - It holds no planned species and nothing from the strip, so the held-out species and the geographic check are untouched.
2. The list of uses of the pool's names in 1.2 now includes the open-set score choice on validation items, which 3.7 already set out.
3. Partial file reads and the decoding fallback (1.6).
   - Why: the features read at most the first 30 s of a file. A cut file can end in a broken packet, and FFmpeg stopped on 42 of the first 1,400 field recordings read.
4. The misread-date rule (1.7), applied when picking.
   - Why: a recording cannot be dated after its upload, and one in the main pick was.
5. The place prior learns against a target-group background, with WorldClim climate beside elevation (3.4, 1.8).
   - Why: a random background mixes habitat with where people record, and climate carries what elevation alone misses.
6. The ImageNet-only probe is reported beside the untrained and contrastive probes (3.2).
   - Why: it shows what the contrastive step adds beyond ImageNet weights.
7. Sections 3.13 to 3.18 are new: picture heads and counts, saliency, recurring patterns, diversity, review effort and overlapping calls. Each test is fixed here, before any test read, and section 4 gains their bars.

## 9. Changes from version 3.0, and why

1. The habitat forests have 200 trees (minimum node size 20, 30% of the records per tree), not 500.
   - Why: with the CPU shared and held at its heat limit, the 500-tree fit was projected at over 30 minutes. The 200-tree fit took 9.4 minutes, with out-of-bag AUC median 0.972 and lowest 0.871 across the 40 species.
   - This was fixed before the habitat test read. The 500-tree forest was never fitted, so no comparison was made.
2. The target-group background holds the records of the other 39 known species only.
   - Why: the iNaturalist record table holds only the 52 planned species, and held-out species are never trained on. The out-of-range check (3.4) therefore swaps labels between known species.
3. The quality factor and the place prior's reliability (3.5) are now fixed in numbers. Version 3.0 named them without numbers.
4. The joined answer, its calibration and its gate are now set out (3.5).
   - Why: the class with the highest conformal p-value is not the most probable class, and ties at p = 1 fall to the first class in the list. The answer is the most probable species. The gate only counts the species left plausible.
5. The noise detector's AUROC is also read inside one archive (3.8).
   - Why: on validation with the hand-made sound measures, the AUROC was 0.967 across archives but 0.897 inside ESC-50 alone. Part of the first number came from telling the archives apart.
6. The queue learns from and is read on field observations only (3.9).
   - Why: ESC-50 clips carry no place, so the conflict and implausibility signals told the archive apart from the animal. On the baseline, this alone gave a validation lift of 5.11. Restricted to field observations, the baseline had no calibration positives until the held-out and pool recordings were read.
7. The queue's test reading is given two ways (3.9).
   - Why: the pool's other species are the realistic case for an expert. The design roles alone use no hidden name.
8. Calibration draws: each seed (2026 to 2030) takes 80% of the calibration groups at random, for temperature, the conformal thresholds and the noise threshold.

## 10. Changes from version 4.0, and why

1. Groups that share a recording, an outing or a name are joined into one set before the split (2.1). Every extra copy of the same file content is left out when the item table is built (2.6).
   - Why: the item audit found 9 sets of files with identical content (MD5). Five were one recording posted to both Xeno-canto and iNaturalist, under a recordist name on one site and an observer login on the other. Under version 4.0 the two copies sat in two groups and could fall in two splits.
   - The joins found 45 links (shared content, one species recorded on the same day at one place, or one name written two ways, such as one recordist's name in two capitalisations) and made 38 sets. 595 items took their set's split, and 10 extra copies were left out. R/cs_items.R check then showed 0 shared groups, 0 held-out leaks and 0 contents used twice.
   - This was fixed before any species, gate, fusion, queue or cluster test read. The habitat model's test read (3.4) was made under version 4.0's groups and is not repeated.

## 11. Changes from version 5.0, and why

All of these were fixed on training, validation and calibration items, before any species, gate, fusion, queue or cluster test read.

1. The sound head is trained with the encoder for up to 30 epochs, and the epoch with the best validation macro-F1 is kept (3.2).
   - Why: over 12 epochs the validation macro-F1 rose to the last epoch (0.538 after the first, 0.693 after the twelfth), so 12 epochs stopped the training early.
2. A species is named only when the gate leaves it plausible and its calibrated probability is at or above the naming threshold, set on calibration for names right 90% of the time (3.7).
   - Why: at α = 0.05 the class-wise sets held two or more species for nearly every item. With the fine-tuned sound head, none of the 8,744 items not called noise had exactly one plausible species, so the version 5.0 rule never gave a name.
3. The animal finder, the cut-outs and the counts from its boxes (3.3, 3.13).
   - Why: in a camera frame the animal often fills a small part of the picture. The whole-frame embedding gave a validation macro-F1 of 0.338 over the 57 camera classes. The boxes also give each animal's place in the frame, which a count regressed on the whole-frame embedding (version 5.0) does not.
   - ENA24's hand-drawn boxes are drawn on the 2,048 x 1,536 originals, and LILA serves the frames at 1,024 x 768, so the boxes are scaled before any check.
4. Smoothed conformal p-values (3.7).
   - Why: the plain p-value never falls below 1 / (n_k + 1), so at α = 0.05 a class with fewer than 19 calibration items can never be ruled out. The joined answer's validation coverage was 0.979 with the plain p-value, against a target of 0.95.
5. Weighted log-linear pooling is fitted beside Dempster's rule, and the rule with the higher validation macro-F1 is kept (3.5).
   - Why: Dempster's rule with the reliabilities of 3.5 gave a fused validation macro-F1 of 0.751 over the 487 validation observations of known species. Weighted log-linear pooling gave 0.828.
6. The linear heads' weight decay is picked on validation from a fixed grid (3.13).
   - Why: version 5.0 fixed no value. Each grid point's validation score is in logs/probe_choice.csv.
7. The held-out species are read from their own split in the test reading (2.4, section 4).
   - Why: the item table gives the held-out species a split of their own, so a reading of the test split alone would leave them out. On validation, the gate is read with the stand-ins of 3.7.

## 12. Changes from version 6.0, and why

All of these were fixed on training, validation and calibration items, before any species, gate, fusion, queue or cluster test read.

1. A novelty gate joins the class-wise gate, and either one can call an item unfamiliar (3.7).
   - Why: with the fine-tuned sound head (30 epochs), none of the 9,374 sound items was called unfamiliar, and 4 of the 14,700 joined observations were. A known item's own probability is often low, so at α = 0.05 the class-wise sets nearly always keep some species. A held-out species could then only be named or called ambiguous.
2. Six novelty scores are tried, and the pair of the best two (3.7).
   - Why: version 6.0 tried two. On validation the better one reached an AUROC of 0.751 for the 116 stand-ins against the 433 known items.
3. The joined answer's novelty is Fisher's combination of the modalities' novelty p-values, calibrated on observations with the same modalities present (3.5). Place does not enter it.
   - Why: on validation the stand-ins all come from the South Asian pool, while the known species' items come from outside the strip. A novelty score that used place would partly learn the region.
4. The fine-tuned sound network is re-run at seeds 2027 to 2030 (5).
   - Why: version 6.0 re-ran it once, at seed 2027. The seed 2026 network stays the one used, whatever the re-runs score, so no seed is picked by its result.

## 13. Changes from version 7.0, and why

Fixed before any species, gate, fusion, queue or cluster test read, and before any fit used the version 7.0 novelty gate.

1. A modality with no stand-ins on validation uses minus the largest raw score (3.7).
   - Why: the photo head's validation split holds no stand-ins either (168 photos, all of known species), so version 7.0's rule for camera frames, the photo head's pick, had nothing to pick from. Minus the largest raw score needs no stand-ins.

## 14. Changes from version 8.0, and why

Fixed before any species, gate, fusion, queue or cluster test read, and before the five sound networks of section 5 were scored together on anything.

1. Two more novelty candidates (3.7): the Mahalanobis score and the relative Mahalanobis score on features first scaled to unit length, then standardised. The pick rule of 3.7 does not change: the best validation stand-in AUROC, the pair of the best two kept only if it beats both.
   - Why: a recording's feature length carries its loudness and length as well as its species. A comparison on validation alone (R/cs_novdig.R, logs/novelty_dig.csv) gave 0.831 for the relative score on unit-length features against 0.811 on the features as they are, for the same 116 stand-ins and 433 known items. A residual off the main directions of the training features (0.53 to 0.63) and the nearest training recording of any class (0.78 to 0.79) did worse and do not enter.
2. The sound answer may come from all five fine-tuned networks (seeds 2026 to 2030, section 5) instead of seed 2026 alone. For every 5-second window the five give the mean of their log-probabilities and the mean of their features, and the recording is then scored as before. The five replace seed 2026 if, and only if, both hold:
   - (a) the sound head's validation macro-F1 with the five is higher than with seed 2026 alone;
   - (b) the live path's speed test in R/cs_tests.R still passes with the five, at 2 seconds or less per observation on the CPU.
   - Otherwise seed 2026 stays, as 12.4 says. The spread of the five seeds' own validation scores is reported either way.
   - Why: five networks trained from different starts disagree most on the items none of them has learned, so their mean is often both more accurate and better at telling a new species apart. No single seed is picked by its score.
