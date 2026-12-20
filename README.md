# Canopy Sentinel

Canopy Sentinel hears and sees a forest through its sound recorders and camera traps. It names the species it knows with a calibrated confidence, refuses to force an unfamiliar animal into a known name, and puts the unfamiliar observations into one ranked review queue for experts, each flag with its reasons.

Team Scholar Scribe's entry for Ooty Hacks 2026 (online), Mission 02: Beyond the Canopy.

## What it does

- **Hears.** A recording is decoded at 32 kHz mono, band-passed to 150 to 15,000 Hz and turned into a log-mel spectrogram. A call detector keeps the most active five-second windows, and a sound network reads them. The network starts from ImageNet weights, learns from unlabelled recordings first (contrastive training), then learns the species.
- **Sees.** An animal finder boxes the animals in a photo or camera-trap frame. The best box is cut out, and the whole frame and the cut-out are both described by a picture network.
- **Knows the place.** A habitat model, trained on where each known species has been recorded (place, climate, elevation and month), says how likely each species is at a given place and month.
- **Joins the evidence.** Sound, photo and place are joined by weighted log-linear pooling. The weights, and the rule itself (against Dempster's rule), were chosen on validation. When the sources disagree, the disagreement is measured and shown.
- **Says how sure it is.** Every answer is calibrated (temperature scaling) and comes with a conformal set of plausible species built to hold the right one 95% of the time. Each observation gets one of four verdicts: known, ambiguous (with its plausible set), unfamiliar, or noise.
- **Flags the unfamiliar.** A novelty gate scores how unlike the training data an observation is, and calls it unfamiliar instead of forcing a known name. Unfamiliar observations are grouped into clusters, so a repeated unknown call shows up as a group.
- **Ranks what to check first.** One review queue scores every unfamiliar observation on six signals, the way banks rank fraud alerts, and gives three reasons for each place in the queue.
- **Keeps a registry of potential discoveries.** Unknown candidates are told apart from noise and from unusual variants of known species, grouped without names into entries (UNKNOWN-001 and on), ranked by novelty, recurrence and reliability, and added as prototypes without retraining. New observations are matched to the entries or start new ones.
- **Shows its evidence.** Every number in the app carries its bar and the log it came from.
- **Answers questions.** The Ask tab answers a question from the project's own record and follows on from the questions before it. Its written answers come from Adaption AI's hosted model when a key is set, or else from a local model, and a sentence is kept only when every number in it stands in the records. Asked to improve the model, it starts a real training run and keeps the new model only if it does better on validation.

## Try it

The app has twelve tabs: Analyse (upload a recording or a picture, with an optional place and month), Species, Map, Sounds, Camera traps, Unfamiliar, Discoveries, Trends, Review queue, Game, Evidence and Ask.

To run it on your own machine, with R 4.6 and the packages in CREDITS.md:

    R -e "shiny::runApp('app', port = 8080)"

To put a whole folder of recordings and pictures through the same path the app uses:

    Rscript R/cs_batch.R dir=<folder> [kind=photo|camera] [labels=auto]

The answers go to batch_out/answers.csv. When the folder carries species names (a CSV with file and label columns, or one sub-folder per species), the same command also scores the answers.

## How well it works

<!-- numbers:start -->

| What the brief asks | Measure | Result | n | Bar | Met | Source |
|---|---|---|---|---|---|---|
| Accuracy of known species recognition | fused macro-F1 | 0.852 (95% CI 0.826 to 0.871) | 1,233 | >= 0.90 | no | species test |
|  | worst known-species recall | 0.633 (95% CI 0.294 to 0.658) | 40 | >= 0.50 | yes | species test |
|  | Western Ghats strip, fused macro-F1 (15 species) | 0.784 (95% CI 0.562 to 0.856) | 72 | >= 0.75 | yes | strip test |
|  | Western Ghats strip, fused right among those named | 0.960 (95% CI 0.900 to 1.000) | 50 |  |  | strip test |
| Unknown species detection | held-out species flagged, AUROC | 0.748 (95% CI 0.724 to 0.770) | 1,240 | >= 0.90 | no | species test |
|  | held-out species, FPR at 95% TPR | 0.603 (95% CI 0.558 to 0.661) | 1,240 | <= 0.35 | no | species test |
|  | held-out items given a known label | 0.449 (95% CI 0.418 to 0.479) | 1,240 | <= 0.10 | no | species test |
|  | held-out camera classes flagged, AUROC | 0.869 (95% CI 0.827 to 0.907) | 643 | >= 0.90 | no | camera test |
| Multimodal data integration | fusion gain over sound alone (paired), points | 13.900 (95% CI 11.910 to 16.905) | 1,233 | >= 5, p < 0.01 | yes | species test |
|  | fusion gain permutation p | 0.0005 |  | < 0.01 | yes | species test |
|  | accuracy with photo removed / full | 0.982 (95% CI 0.966 to 0.995) | 1,233 | >= 0.90 | yes | species test |
|  | accuracy with sound removed / full | 0.547 (95% CI 0.504 to 0.597) | 1,233 | >= 0.90 | no | species test |
|  | cross-modal conflicts settled (right or ambiguous) | 0.923 (95% CI 0.906 to 0.939) | 1,134 | >= 0.80 | yes | species test |
| Acoustic signals and spectrograms | alone macro-F1, sound | 0.713 (95% CI 0.676 to 0.730) | 1,233 | >= 0.80 | no | species test |
|  | Western Ghats strip, sound macro-F1 (15 species) | 0.760 (95% CI 0.500 to 0.835) | 72 | >= 0.75 | yes | strip test |
| Noise resilience and uncertainty | worst-quality quartile accuracy / best | 0.858 (95% CI 0.789 to 0.937) | 1,233 | >= 0.80 | yes | species test |
|  | grade D and E accuracy / grade A | 0.705 (95% CI 0.532 to 0.866) | 869 | >= 0.75 | no | species test |
|  | Spearman of uncertainty with grade | -0.175 (95% CI -0.244 to -0.106) | 869 | <= -0.5 | no | species test |
|  | frames called noise, precision | 0.735 (95% CI 0.538 to 0.955) | 49 | >= 0.90 | no | camera test |
| Camera-trap observations | camera macro-F1 | 0.350 (95% CI 0.267 to 0.359) | 599 | >= 0.80 | no | camera test |
|  | false triggers against animal frames, AUROC | 0.972 (95% CI 0.942 to 0.997) | 633 | >= 0.95 | yes | camera test |
|  | animal finder, box AP at IoU 0.5 | 0.857 (95% CI 0.817 to 0.897) | 579 frames | >= 0.50 | yes | finder test |
|  | Kruger frames with no animal told apart from frames with one, AUROC | 0.938 (95% CI 0.781 to 1.000) | 54 frames |  |  | finder test |
| Clustering of biological patterns and unknown biological clusters | clusters NMI (test) | 0.502 (95% CI 0.466 to 0.539) | 154 | >= 0.60 | no | queue test |
|  | clusters ARI (test) | 0.093 (95% CI 0.060 to 0.161) | 154 | >= 0.50 | no | queue test |
|  | artefact against biological clusters, purity | 0.897 (95% CI 0.830 to 0.960) | 117 | >= 0.90 | no | queue test |
|  | cluster stability (bootstrap Jaccard) | 0.374 (95% CI 0.270 to 0.480) | 14 clusters | >= 0.75 | no | queue test |
| Explainability and scientific reasoning | ambiguous error rate / rest | 6.709 (95% CI 5.389 to 8.627) | 174 | >= 2 | yes | species test |
| Biodiversity trends and ecological correlations | alone macro-F1, place | 0.387 (95% CI 0.353 to 0.411) | 1,233 |  |  | species test |
|  | before-2022 head against the random-split head | 0.665 (95% CI 0.584 to 0.742) | 711 | 0.90 to 1.10 (within 10%) | no | time test |
|  | habitat model, test AUC over 40 species: median (lowest) | 0.960 (95% CI 0.948 to 0.979; lowest 0.804) | 40 species | 0.80 or more | yes | habitat test |
| Overall functionality and innovation | automated tests, last run of each group: passed of run | data 17 of 17; maths 43 of 43; app 4 of 5 |  | all pass | no | test suite |
|  | live path, sound: median (slowest) seconds per observation, 1 CPU thread | 1.239 (95% CI 0.675 to 1.931; slowest 2.089) | 10 timed | 2 s or less each | no | speed log |
|  | live path, camera: median (slowest) seconds per observation, 1 CPU thread | 2.832 (95% CI 2.621 to 2.932; slowest 3.155) | 10 timed | 2 s or less each | no | speed log |
|  | live path, photo: median (slowest) seconds per observation, 1 CPU thread | 2.462 (95% CI 2.415 to 2.536; slowest 2.667) | 10 timed | 2 s or less each | no | speed log |
|  | live path, sound: median (slowest) seconds per observation, 2 CPU threads | 0.930 (95% CI 0.539 to 1.536; slowest 1.621) | 10 timed | 2 s or less each | yes | speed log |
|  | live path, camera: median (slowest) seconds per observation, 2 CPU threads | 1.616 (95% CI 1.525 to 1.768; slowest 1.970) | 10 timed | 2 s or less each | yes | speed log |
|  | live path, photo: median (slowest) seconds per observation, 2 CPU threads | 1.451 (95% CI 1.402 to 1.474; slowest 1.529) | 10 timed | 2 s or less each | yes | speed log |
| Prediction confidence and investigation priorities | expected calibration error | 0.040 (95% CI 0.032 to 0.060) | 1,233 | <= 0.05 | yes | species test |
|  | conformal coverage | 0.959 (95% CI 0.947 to 0.972) | 1,233 | 0.93 to 0.97 | yes | species test |
|  | queue top 5% unfamiliar rate / base rate (design roles) | 0.000 (95% CI 0.000 to 0.000) | 1,356 | >= 3 | no | queue test |
|  | queue top 5% unfamiliar rate / base rate (with the pool's other species) | 1.939 (95% CI 1.515 to 2.885) | 1,820 | >= 3 | no | queue test |

17 of the 39 measures with a bar meet it. Test-split measures were read once per frozen model, each reading logged in logs/test_reads.csv. Each interval is a 95% percentile bootstrap of 1,000 resamples (whole recordist or site groups for test answers, species for the habitat model, timed observations for speed; for the clusters' NMI, which reads higher on any resample's fewer distinct items, the estimate plus or minus 1.96 bootstrap standard errors), recomputed from the saved answers of that one reading and kept only where the recomputation gives the logged estimate again (logs/*_ci.csv); n is the number of items behind each number. Counts, the slowest timing, the lowest species and the permutation p-value are observed values, not estimates, and carry no interval. The full tables, the five-seed spread and the validation choices are in docs/RESULTS.md; the baselines, the ablations and the error analysis are in docs/REPORT.md.

Sources:

- species test: logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv
- strip test: logs/test_geo.csv
- camera test: logs/test_camera_crops_0_3_both_s2026.csv
- finder test: logs/dets_eval.csv
- queue test: logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv
- time test: logs/test_temporal.csv
- habitat test: logs/habitat_test.csv
- test suite: logs/tests.csv
- speed log: logs/latency.csv

<!-- numbers:end -->

## What did not work

<!-- misses:start -->

- fused macro-F1: 0.852, against a bar of >= 0.90 (logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv).
- alone macro-F1, sound: 0.713, against a bar of >= 0.80 (logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv).
- alone macro-F1, photo: 0.179, against a bar of >= 0.80 (logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv).
- accuracy with sound removed / full: 0.547, against a bar of >= 0.90 (logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv).
- held-out species flagged, AUROC: 0.748, against a bar of >= 0.90 (logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv).
- held-out species, FPR at 95% TPR: 0.603, against a bar of <= 0.35 (logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv).
- held-out items given a known label: 0.449, against a bar of <= 0.10 (logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv).
- grade D and E accuracy / grade A: 0.705, against a bar of >= 0.75 (logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv).
- Spearman of uncertainty with grade: -0.175, against a bar of <= -0.5 (logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv).
- camera macro-F1: 0.350, against a bar of >= 0.80 (logs/test_camera_crops_0_3_both_s2026.csv).
- worst camera-class recall: 0.000, against a bar of >= 0.50 (logs/test_camera_crops_0_3_both_s2026.csv).
- held-out camera classes flagged, AUROC: 0.869, against a bar of >= 0.90 (logs/test_camera_crops_0_3_both_s2026.csv).
- held-out camera classes, FPR at 95% TPR: 0.381, against a bar of <= 0.35 (logs/test_camera_crops_0_3_both_s2026.csv).
- held-out frames given a known label: 0.190, against a bar of <= 0.10 (logs/test_camera_crops_0_3_both_s2026.csv).
- frames called noise, precision: 0.735, against a bar of >= 0.90 (logs/test_camera_crops_0_3_both_s2026.csv).
- queue top 5% unfamiliar rate / base rate (design roles): 0.000, against a bar of >= 3 (logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv).
- queue top 5% unfamiliar rate / base rate (with the pool's other species): 1.939, against a bar of >= 3 (logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv).
- clusters NMI (test): 0.502, against a bar of >= 0.60 (logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv).
- clusters ARI (test): 0.093, against a bar of >= 0.50 (logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv).
- artefact against biological clusters, purity: 0.897, against a bar of >= 0.90 (logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv).
- cluster stability (bootstrap Jaccard): 0.374, against a bar of >= 0.75 (logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv).
- before-2022 head against the random-split head: 0.665, against a bar of 0.90 to 1.10 (within 10%) (logs/test_temporal.csv).
- ambiguous error rate / rest (five seeds): mean 6.881, SD 0.210, 6.694 to 7.185, against a bar of SD <= 0.02 of its mean (a ratio) (logs/test_seeds_fused_sound_tune_tune_resnet18_ssl_s2026_sx_photo_crops_0_1_both_sx_sx.csv).
- held-out species flagged, AUROC (five seeds): mean 0.749, SD 0.002, 0.747 to 0.753, against a bar of each seed >= 0.90 (logs/test_seeds_fused_sound_tune_tune_resnet18_ssl_s2026_sx_photo_crops_0_1_both_sx_sx.csv).
- held-out species, FPR at 95% TPR (five seeds): mean 0.604, SD 0.005, 0.599 to 0.613, against a bar of each seed <= 0.35 (logs/test_seeds_fused_sound_tune_tune_resnet18_ssl_s2026_sx_photo_crops_0_1_both_sx_sx.csv).
- held-out items given a known label (five seeds): mean 0.450, SD 0.006, 0.440 to 0.457, against a bar of each seed <= 0.10, spread 2 points or less (logs/test_seeds_fused_sound_tune_tune_resnet18_ssl_s2026_sx_photo_crops_0_1_both_sx_sx.csv).
- conformal coverage (five seeds): mean 0.929, SD 0.008, 0.915 to 0.935, against a bar of each seed within 0.02 of 0.95 (logs/test_seeds_camera_crops_0_3_both_sx.csv).
- ambiguous error rate / rest (five seeds): mean 3.986, SD 0.335, 3.606 to 4.491, against a bar of SD <= 0.02 of its mean (a ratio) (logs/test_seeds_camera_crops_0_3_both_sx.csv).
- held-out camera classes flagged, AUROC (five seeds): mean 0.868, SD 0.002, 0.865 to 0.870, against a bar of each seed >= 0.90 (logs/test_seeds_camera_crops_0_3_both_sx.csv).
- held-out camera classes, FPR at 95% TPR (five seeds): mean 0.393, SD 0.008, 0.381 to 0.402, against a bar of each seed <= 0.35 (logs/test_seeds_camera_crops_0_3_both_sx.csv).
- held-out frames given a known label (five seeds): mean 0.180, SD 0.020, 0.160 to 0.210, against a bar of each seed <= 0.10, spread 2 points or less (logs/test_seeds_camera_crops_0_3_both_sx.csv).
- frames called noise, precision (five seeds): mean 0.779, SD 0.061, 0.735 to 0.854, against a bar of SD <= 0.02 (logs/test_seeds_camera_crops_0_3_both_sx.csv).
- live path, sound, slowest timed observation on 1 CPU thread (s): 2.089, against a bar of 2 s or less (logs/latency.csv).
- live path, camera, slowest timed observation on 1 CPU thread (s): 3.155, against a bar of 2 s or less (logs/latency.csv).
- live path, photo, slowest timed observation on 1 CPU thread (s): 2.667, against a bar of 2 s or less (logs/latency.csv).
- Why the head trained on recordings made before 2022 falls short, read on validation only: on the 263 validation recordings made from 2023 on, it scores a macro-F1 of 0.345, random draws of the same size 0.398 and the whole random split 0.495. So 65% of the gap is the smaller training set; on the 35 species it heard before 2022 it trails a same-size draw by 0.014 (logs/temporal_why.csv).
- Five sound networks together reach a validation macro-F1 of 0.739 against 0.716 for one, but take up to 3.640 s per recording against the 2 s bar, so the app runs one (logs/ensemble_decision.csv).
- A plain baseline matches or beats the system, the max-softmax threshold: held-out species flagged, AUROC: ours 0.748, the baseline 0.792, difference -0.044, 95% CI -0.073 to -0.019; held-out species, FPR at 95% TPR: ours 0.603, the baseline 0.588; validation: unfamiliar pool species flagged, AUROC: ours 0.795, the baseline 0.888 (logs/report_baselines.csv; docs/REPORT.md).
- A plain baseline matches or beats the system, the max-softmax threshold (0.574, naming 81.8% of known items as ours does): held-out items given a known name: ours 0.449, the baseline 0.440; names right among known items named: ours 0.933, the baseline 0.937; wrong names per 100 names given: ours 39.911, the baseline 39.228 (logs/report_baselines.csv; docs/REPORT.md).
- The species test read covers the 1,233 known test observations with a recording; the 124 with a photo and no recording were left out of it. Scored apart from the same saved answers, they reach a macro-F1 of 0.922 and an accuracy of 0.919 over 39 species (logs/report_photo_only.csv).
- On one CPU thread the live path is slower than the 2 s bar: median sound 1.24 s, camera 2.83 s, photo 2.46 s per observation (run of 2026-12-20 15:54:53). The speed above is read on two threads, the free host's count, on the build laptop's CPU; the free host's own cores were not timed (logs/latency.csv).
- The unlabelled pool holds the Western Ghats strip alone: the wider South Asian part the plan adds (section 1.2) was never fetched (docs/DATA_CARD.md).

<!-- misses:end -->

## The 12th-hour mission: The Uncharted Signal

The mission sends new observations from unexplored forest regions, some of them from species in no reference set. We play it on our own data. The train, validation and calibration splits are the first batch, and discovery runs on them without reading a single name. The test split, with the 12 held-out species, arrives afterwards as the new observations and is read once for each version of the settings. The steps and bars were fixed first in docs/PLAN_12TH_HOUR.md. Each of its four amendments carries its time and its reason, version 2's settings were chosen on the first batch alone (amendment 4), and every test reading is logged in logs/test_reads.csv.

- **Unknown, noise or a variant.** The noise detector and the novelty gate decide first. For an unfamiliar observation, its distance to each known species' centre over that species' own radius tells a possible unusual variant from an unknown candidate. The cut was set on the validation and calibration splits alone.
- **Pattern discovery.** Unknown candidates are grouped without names (UMAP and HDBSCAN), separately for sounds, field photos and camera frames. Each group becomes a registry entry with a temporary id, its members, recordists or sites, regions and months.
- **New evidence.** A new observation joins the nearest entry when it falls inside that entry's radius; the rest form new entries, and older candidates are checked again against them. An observation with a recording and a photo is seen by both, and their agreement is reported.
- **Priority and evidence.** Each entry is ranked by novelty, recurrence and reliability (bootstrap stability times quality), with its three most typical members for an expert.
- **Learning without retraining.** Each entry is added as a prototype. The known species' path is unchanged.

Every entry is a potential discovery, not a confirmed new species.

<!-- discover:start -->

| Deliverable | Where |
| --- | --- |
| Updated platform | the app's Discoveries tab; R/cs_discover.R |
| Unknown biological signature registry | docs/UNKNOWN_REGISTRY.csv: 38 entries (21 from the first batch, 17 from the new observations) |
| Interactive visualisation of the discovered clusters | Discoveries tab: every unfamiliar item in feature space; click a point to open its entry |
| Confidence and uncertainty analysis | each entry's novelty, stability and membership; the distance-over-radius histogram with its cut |
| Before-and-after performance comparison | the table below, version 1 and version 2 side by side |
| Automated scientific investigation report | docs/INVESTIGATION_REPORT.md |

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

<!-- discover:end -->

## How it works

1. **Items** (R/cs_items.R). Every recording, photo and camera-trap frame from five public sources sits in one table with its GBIF Backbone key, role, split, place, date, quality, licence and rights holder. Splits are drawn by recordist, observer or camera site, so no person or site sits in two splits. Held-out species never reach training, calibration or any threshold.
2. **Sound measures** (R/cs_feats.R). Decoding, band-pass, call events found by a CFAR detector, the most active five-second windows kept as log-mel shards, and measures per recording (MFCC, eco-acoustic indices, signal-to-noise ratio).
3. **Sound network** (R/cs_ssl.R, R/cs_nn.R). ResNet-18 from ImageNet weights reads three channels per window (log-mel, PCEN and change over time). It is adapted by contrastive training (SimCLR, NT-Xent loss) on unlabelled windows, then fine-tuned with class-balanced sampling.
4. **Pictures** (R/cs_pics.R, R/cs_dets.R). ConvNeXt-Tiny embeddings for every photo and frame. RF-DETR boxes the animals, and the best box is cut out and embedded too. ENA24 near-duplicates are grouped so that they share a split.
5. **Place** (R/cs_place.R). WorldClim 2.1 elevation and four climate values are joined to every record with a place, and a habitat forest is fitted per known species against a target-group background.
6. **Heads and gates** (R/cs_heads.R). A linear species head per modality, temperature scaling on calibration, a Mondrian conformal gate, the novelty score picked on validation, and a noise and false-trigger detector.
7. **Joining and the test reading** (R/cs_eval.R). Sound, photo and place are joined. This is the only step that reads test labels, once per frozen model.
8. **Review queue and clusters** (R/cs_triage.R). UMAP and HDBSCAN on the unfamiliar observations, and the triage score fitted on calibration with three reason codes for each observation.
9. **Trends** (R/cs_trends.R). Monthly activity change points (CUSUM), Mann-Kendall trends with Holm correction, richness and Shannon diversity against a permutation band, richness against elevation and climate, and camera-trap visits by hour of day (Rayleigh test).
10. **App** (R/cs_bundle.R, app/). One frozen run is packed into the app. app/infer.R scores a new upload the way the pipeline scores an item, and R/cs_live.R checks that the two give the same answer.
11. **Discovery registry** (R/cs_discover.R). The 12th-hour mission: the variant cut, the registry built on the first batch, the second batch matched to it, the before-and-after reading on test, and the investigation report.

## Keeping the numbers honest

- The analysis plan (docs/ANALYSIS_PLAN version 9.0.md) fixed the bars, splits and methods before the test split was read. Every change to it is listed in it, with its reason.
- Settings were chosen on validation. Calibration items fit the temperature, the conformal thresholds and the queue.
- The test split is read once per frozen model. Each reading is logged with the model's and the data's MD5 in logs/test_reads.csv, and a second reading is refused.
- Intervals are bootstrapped over recordist or site groups, the fusion gain is tested by permutation, and the shipped models were refitted on five seeds to show their spread.
- R/cs_tests.R checks the maths against hand-worked answers and the data against its guarantees: no group in two splits, no held-out species known, one test reading per model, and the app's answers equal to the pipeline's.
- docs/MISSION_CHECKLIST.md takes every line of the two mission texts to its screen, its number and its status, met or partly, and says what is missing where a line is only partly met. The mission group of R/cs_tests.R checks the 12th-hour constraints on the files themselves: no species name written in the discovery code, every registry entry carrying its measures, and every unknown shown as a potential discovery.

## Adaption AI

The organiser asks every team to build in Adaption AI (adaptionlabs.ai). In Canopy Sentinel it writes the Ask tab's answers, and on the public host, where no local model runs, it is the only writer. With a key set (ADAPTION_API_KEY, CS_ADAPTION_KEY_FILE naming the file that holds it, or a sender handed in through options(cs.adaption.perform), which adds the key from the team's key store to each request so that the key never sits in the environment or a file), app/ask.R sends the question, the earlier questions of the conversation and the three closest records to Adaption's hosted model gemma-4-31b-it through its Responses API. The same number check as for the local model keeps only the sentences whose numbers stand in the records. Gemma is the default because it answers at once; Adaption's larger qwen3.5-397b used the whole 900-token budget thinking and gave no answer, with thinking switched off and at low effort alike (CS_ADAPTION_MODEL picks another model). A reply cut off before any answer counts as an error, never as a decline, and Adaption's rate limit (HTTP 429) is waited out, up to 5 tries. Without a key, the local model writes the answers.

R/cs_askeval.R scores a writer on the 34 questions of the answer bank (the numbers of the recorded answer it keeps, the sentences the check leaves out, the questions it declines and the seconds it takes), logs/ask_eval_runs.csv keeps every run, and R/cs_askcompare.R compares two writers question by question (logs/ask_eval_compare.csv). Adaption's Gemma answered all 34 questions with no error and no decline, at a median of 1.15 s a question (the local model 0.70 s). On the 32 questions with numbers it kept 0.695 of them against 0.600 for the local model, kept every number in 0.531 of the answers against 0.406, and did better on 16 questions and worse on 5 (11 equal). The mean gain, +0.095, has a 95% bootstrap interval of -0.069 to +0.244 (sign-flip p 0.25), so it is not yet shown beyond chance.

## Data and credits

Every item is a real public record: Xeno-canto and iNaturalist sounds and photos, ESC-50 environmental sounds, and LILA's ENA24 and Snapshot Kruger camera-trap frames. Nothing is simulated. docs/DATA_CARD.md gives the counts, roles, splits and species, and what was left out and why. CREDITS.md names every source, licence, pretrained network and R package. Each record keeps its own licence, rights holder and link, and the app shows them beside every recording, photo and frame, with a link to the licence and a note of what was changed. docs/LICENCES.md lists each licence in use, how many items carry it and how its terms are met; the whole text of each one is kept in licences/.

Made with Scholar Scribe AI system.

## Rebuild

One command rebuilds everything from the raw files:

    Rscript R/cs_build.R

It runs the steps in order (env, items, feats, pics, items2, pool, sound, sound_seeds, dets, place, heads, fuse, seeds, triage, trends, tests_read, bundle, tests), stops at the first step that fails, and logs each step's time in logs/build.csv. `from=` and `to=` run part of it, `dry=yes` lists the steps without running them, and `gpu=no` keeps everything on the CPU.

## Licence

The code is under the MIT licence (LICENSE). The data keep their own licences (docs/LICENCES.md, with each whole text in licences/), and the pretrained weights the terms their publishers set.
