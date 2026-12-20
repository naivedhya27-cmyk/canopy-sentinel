# Results

Every number on this page is read from a log that a step of the pipeline wrote; the file is named under each table, and R/cs_docs.R writes the page. Validation numbers chose the settings. Test numbers were read once per frozen model, each read logged in logs/test_reads.csv, under docs/ANALYSIS_PLAN version 9.0.md.

## Test reading: the shipped models (seed 2026)

### Species: the joined answer (sound, photo and place)

| Measure | Estimate | 95% CI | Bar | Met | n |
|---|---|---|---|---|---|
| fused macro-F1 | 0.852 | 0.826 to 0.871 | >= 0.90 | no | 1,233 |
| 95% CI half-width, fused macro-F1 | 0.023 |  | <= 0.05 | yes |  |
| worst known-species recall | 0.633 | 0.294 to 0.658 | >= 0.50 | yes | 40 |
| alone macro-F1, sound | 0.713 | 0.676 to 0.730 | >= 0.80 | no | 1,233 |
| alone macro-F1, photo | 0.179 | 0.140 to 0.224 | >= 0.80 | no | 1,233 |
| alone macro-F1, place | 0.387 | 0.353 to 0.411 |  |  | 1,233 |
| fusion gain over sound alone (paired), points | 13.900 | 11.910 to 16.905 | >= 5, p < 0.01 | yes | 1,233 |
| fusion gain permutation p | 0.000 |  | < 0.01 | yes |  |
| accuracy with photo removed / full | 0.982 | 0.966 to 0.995 | >= 0.90 | yes | 1,233 |
| accuracy with sound removed / full | 0.547 | 0.504 to 0.597 | >= 0.90 | no | 1,233 |
| log-linear pooling macro-F1 (paired) | 0.853 | 0.826 to 0.873 |  |  | 1,233 |
| fused macro-F1 (paired) | 0.852 | 0.825 to 0.872 |  |  | 1,233 |
| cross-modal conflicts settled (right or ambiguous) | 0.923 | 0.906 to 0.939 | >= 0.80 | yes | 1,134 |
| expected calibration error | 0.040 | 0.032 to 0.060 | <= 0.05 | yes | 1,233 |
| conformal coverage | 0.959 | 0.947 to 0.972 | 0.93 to 0.97 | yes | 1,233 |
| ambiguous error rate / rest | 6.709 | 5.389 to 8.627 | >= 2 | yes | 174 |
| known items called unfamiliar (about 0.05 by design) | 0.040 | 0.029 to 0.051 |  |  | 1,233 |
| held-out species called unfamiliar | 0.125 | 0.106 to 0.144 |  |  | 1,240 |
| held-out species flagged, AUROC | 0.748 | 0.724 to 0.770 | >= 0.90 | no | 1,240 |
| held-out species, FPR at 95% TPR | 0.603 | 0.558 to 0.661 | <= 0.35 | no | 1,240 |
| held-out items given a known label | 0.449 | 0.418 to 0.479 | <= 0.10 | no | 1,240 |
| grade D and E accuracy / grade A | 0.705 | 0.532 to 0.866 | >= 0.75 | no | 869 |
| Spearman of uncertainty with grade | -0.175 | -0.244 to -0.106 | <= -0.5 | no | 869 |
| worst-quality quartile accuracy / best | 0.858 | 0.789 to 0.937 | >= 0.80 | yes | 1,233 |

Source: logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv

### Camera traps

| Measure | Estimate | 95% CI | Bar | Met | n |
|---|---|---|---|---|---|
| camera macro-F1 | 0.350 | 0.267 to 0.359 | >= 0.80 | no | 599 |
| 95% CI half-width, camera macro-F1 | 0.046 |  | <= 0.05 | yes |  |
| worst camera-class recall | 0.000 | 0.000 to 0.000 | >= 0.50 | no | 34 |
| expected calibration error | 0.032 | 0.031 to 0.068 | <= 0.05 | yes | 599 |
| conformal coverage | 0.932 | 0.900 to 0.960 | 0.93 to 0.97 | yes | 599 |
| ambiguous error rate / rest | 3.784 | 2.605 to 5.893 | >= 2 | yes | 80 |
| known frames called unfamiliar (about 0.05 by design) | 0.063 | 0.030 to 0.103 |  |  | 599 |
| held-out camera classes called unfamiliar | 0.381 | 0.338 to 0.423 |  |  | 643 |
| held-out camera classes flagged, AUROC | 0.869 | 0.827 to 0.907 | >= 0.90 | no | 643 |
| held-out camera classes, FPR at 95% TPR | 0.381 | 0.296 to 0.478 | <= 0.35 | no | 643 |
| held-out frames given a known label | 0.190 | 0.156 to 0.224 | <= 0.10 | no | 643 |
| false triggers against animal frames, AUROC | 0.972 | 0.942 to 0.997 | >= 0.95 | yes | 633 |
| frames called noise, precision | 0.735 | 0.538 to 0.955 | >= 0.90 | no | 49 |

Source: logs/test_camera_crops_0_3_both_s2026.csv

### Five seeds (2026 to 2030): heads, calibration draws and conformal thresholds repeated

Joined answer:

| Measure | Seeds | Mean | SD | Lowest | Highest | Bar | Met |
|---|---|---|---|---|---|---|---|
| fused macro-F1 | 5 | 0.852 | 0.001 | 0.851 | 0.854 | SD <= 0.02 | yes |
| 95% CI half-width, fused macro-F1 | 5 | 0.023 | 0.000 | 0.023 | 0.024 | SD <= 0.02 | yes |
| worst known-species recall | 5 | 0.633 | 0.000 | 0.633 | 0.633 | SD <= 0.02 | yes |
| alone macro-F1, sound | 5 | 0.713 | 0.000 | 0.713 | 0.713 | SD <= 0.02 | yes |
| alone macro-F1, photo | 5 | 0.177 | 0.004 | 0.173 | 0.181 | SD <= 0.02 | yes |
| alone macro-F1, place | 5 | 0.387 | 0.000 | 0.387 | 0.387 | SD <= 0.02 | yes |
| fusion gain over sound alone (paired), points | 5 | 13.979 | 0.130 | 13.816 | 14.160 | SD <= 2 points (0.02 as a share) | yes |
| fusion gain permutation p | 5 | 0.000 | 0.000 | 0.000 | 0.000 | SD <= 0.02 | yes |
| accuracy with photo removed / full | 5 | 0.982 | 0.001 | 0.981 | 0.983 | SD <= 0.02 of its mean (a ratio) | yes |
| accuracy with sound removed / full | 5 | 0.545 | 0.001 | 0.544 | 0.547 | SD <= 0.02 of its mean (a ratio) | yes |
| log-linear pooling macro-F1 (paired) | 5 | 0.853 | 0.001 | 0.852 | 0.854 | SD <= 0.02 | yes |
| fused macro-F1 (paired) | 5 | 0.852 | 0.001 | 0.851 | 0.854 | SD <= 0.02 | yes |
| cross-modal conflicts settled (right or ambiguous) | 5 | 0.926 | 0.002 | 0.923 | 0.929 | SD <= 0.02 | yes |
| expected calibration error | 5 | 0.036 | 0.004 | 0.032 | 0.041 | SD <= 0.02 | yes |
| conformal coverage | 5 | 0.953 | 0.005 | 0.946 | 0.959 | each seed within 0.02 of 0.95 | yes |
| ambiguous error rate / rest | 5 | 6.881 | 0.210 | 6.694 | 7.185 | SD <= 0.02 of its mean (a ratio) | no |
| known items called unfamiliar (about 0.05 by design) | 5 | 0.039 | 0.002 | 0.036 | 0.041 | SD <= 0.02 | yes |
| held-out species called unfamiliar | 5 | 0.121 | 0.009 | 0.111 | 0.133 | SD <= 0.02 | yes |
| held-out species flagged, AUROC | 5 | 0.749 | 0.002 | 0.747 | 0.753 | each seed >= 0.90 | no |
| held-out species, FPR at 95% TPR | 5 | 0.604 | 0.005 | 0.599 | 0.613 | each seed <= 0.35 | no |
| held-out items given a known label | 5 | 0.450 | 0.006 | 0.440 | 0.457 | each seed <= 0.10, spread 2 points or less | no |
| grade D and E accuracy / grade A | 5 | 0.704 | 0.001 | 0.702 | 0.705 | SD <= 0.02 of its mean (a ratio) | yes |
| Spearman of uncertainty with grade | 5 | -0.175 | 0.000 | -0.175 | -0.174 | SD <= 0.02 | yes |
| worst-quality quartile accuracy / best | 5 | 0.860 | 0.007 | 0.852 | 0.872 | SD <= 0.02 of its mean (a ratio) | yes |

Source: logs/test_seeds_fused_sound_tune_tune_resnet18_ssl_s2026_sx_photo_crops_0_1_both_sx_sx.csv

Camera traps:

| Measure | Seeds | Mean | SD | Lowest | Highest | Bar | Met |
|---|---|---|---|---|---|---|---|
| camera macro-F1 | 5 | 0.355 | 0.004 | 0.350 | 0.358 | SD <= 0.02 | yes |
| 95% CI half-width, camera macro-F1 | 5 | 0.050 | 0.002 | 0.046 | 0.052 | SD <= 0.02 | yes |
| worst camera-class recall | 5 | 0.000 | 0.000 | 0.000 | 0.000 | SD <= 0.02 | yes |
| expected calibration error | 5 | 0.027 | 0.004 | 0.022 | 0.032 | SD <= 0.02 | yes |
| conformal coverage | 5 | 0.929 | 0.008 | 0.915 | 0.935 | each seed within 0.02 of 0.95 | no |
| ambiguous error rate / rest | 5 | 3.986 | 0.335 | 3.606 | 4.491 | SD <= 0.02 of its mean (a ratio) | no |
| known frames called unfamiliar (about 0.05 by design) | 5 | 0.065 | 0.006 | 0.058 | 0.073 | SD <= 0.02 | yes |
| held-out camera classes called unfamiliar | 5 | 0.372 | 0.020 | 0.345 | 0.394 | SD <= 0.02 | yes |
| held-out camera classes flagged, AUROC | 5 | 0.868 | 0.002 | 0.865 | 0.870 | each seed >= 0.90 | no |
| held-out camera classes, FPR at 95% TPR | 5 | 0.393 | 0.008 | 0.381 | 0.402 | each seed <= 0.35 | no |
| held-out frames given a known label | 5 | 0.180 | 0.020 | 0.160 | 0.210 | each seed <= 0.10, spread 2 points or less | no |
| false triggers against animal frames, AUROC | 5 | 0.977 | 0.008 | 0.970 | 0.987 | each seed >= 0.90 | yes |
| frames called noise, precision | 5 | 0.779 | 0.061 | 0.735 | 0.854 | SD <= 0.02 | no |

Source: logs/test_seeds_camera_crops_0_3_both_sx.csv

### Review queue and clusters of unfamiliar observations

| Measure | Estimate | 95% CI | Bar | Met | n |
|---|---|---|---|---|---|
| queue top 5% unfamiliar rate / base rate (design roles) | 0.000 | 0.000 to 0.000 | >= 3 | no | 1,356 |
| queue top 5% unfamiliar rate / base rate (with the pool's other species) | 1.939 | 1.515 to 2.885 | >= 3 | no | 1,820 |
| clusters NMI (test) | 0.502 | 0.466 to 0.539 | >= 0.60 | no | 154 |
| clusters ARI (test) | 0.093 | 0.060 to 0.161 | >= 0.50 | no | 154 |
| artefact against biological clusters, purity | 0.897 | 0.830 to 0.960 | >= 0.90 | no | 117 |
| cluster stability (bootstrap Jaccard) | 0.374 | 0.270 to 0.480 | >= 0.75 | no |  |

Source: logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv

### Across time and place (plan section 6)

| Measure | Estimate | 95% CI | Bar | Met | n |
|---|---|---|---|---|---|
| macro-F1, head trained on recordings made before 2022 | 0.306 | 0.258 to 0.333 |  |  | 711 |
| macro-F1, head trained on the whole random training split | 0.461 | 0.408 to 0.484 |  |  | 711 |
| before-2022 head against the random-split head | 0.665 | 0.584 to 0.742 | 0.90 to 1.10 (within 10%) | no | 711 |

Source: logs/test_temporal.csv

Why the head trained before 2022 falls short, read on the 263 validation recordings made from 2023 on (38 species, 35 of them heard before 2022; validation only, no test read):

| Head | Recordings | Species | Draws | Macro-F1, all species | Macro-F1, the species heard before 2022 |
|---|---|---|---|---|---|
| made before 2022 | 1,029 | 37 | 1 | 0.345 | 0.413 |
| random draw of the same size | 1,029 | 40 | 5 | 0.398 | 0.427 |
| whole random training split | 2,703 | 40 | 1 | 0.495 | 0.532 |

Source: logs/temporal_why.csv

| Measure | Estimate | 95% CI | Bar | Met | n |
|---|---|---|---|---|---|
| Western Ghats strip, sound macro-F1 (15 species) | 0.760 | 0.500 to 0.835 | >= 0.75 | yes | 72 |
| Western Ghats strip, sound top-1 accuracy | 0.681 | 0.466 to 0.785 |  |  | 72 |
| Western Ghats strip, sound named known | 0.569 | 0.394 to 0.683 |  |  | 72 |
| Western Ghats strip, sound right among those named | 0.951 | 0.875 to 1.000 |  |  | 41 |
| Western Ghats strip, photo macro-F1 (7 species) | 0.903 | 0.643 to 0.980 | >= 0.75 | yes | 13 |
| Western Ghats strip, photo top-1 accuracy | 0.769 | 0.571 to 0.935 |  |  | 13 |
| Western Ghats strip, photo named known | 0.462 | 0.154 to 0.750 |  |  | 13 |
| Western Ghats strip, photo right among those named | 1.000 | 1.000 to 1.000 |  |  | 6 |
| Western Ghats strip, fused macro-F1 (15 species) | 0.784 | 0.562 to 0.856 | >= 0.75 | yes | 72 |
| Western Ghats strip, fused top-1 accuracy | 0.792 | 0.659 to 0.879 |  |  | 72 |
| Western Ghats strip, fused named known | 0.694 | 0.487 to 0.798 |  |  | 72 |
| Western Ghats strip, fused right among those named | 0.960 | 0.900 to 1.000 |  |  | 50 |

Source: logs/test_geo.csv

### Animal finder (camera frames)

| Box score at least | Frames | Hand boxes | Box recall | Box precision | Count exact | Count MAE | Empty Kruger frames, AUROC | Box AP at IoU 0.5 |
|---|---|---|---|---|---|---|---|---|
| 0.1 | 579 | 640 | 0.887 | 0.569 | 0.573 | 0.789 | 0.938 | 0.857 |
| 0.2 | 579 | 640 | 0.812 | 0.816 | 0.700 | 0.339 | 0.938 | 0.857 |
| 0.3 | 579 | 640 | 0.731 | 0.912 | 0.682 | 0.328 | 0.938 | 0.857 |
| 0.4 | 579 | 640 | 0.617 | 0.959 | 0.584 | 0.430 | 0.938 | 0.857 |
| 0.5 | 579 | 640 | 0.517 | 0.982 | 0.484 | 0.535 | 0.938 | 0.857 |
| 0.6 | 579 | 640 | 0.419 | 0.982 | 0.383 | 0.646 | 0.938 | 0.857 |

Source: logs/dets_eval.csv

### Habitat model (held-out records)

40 species: test AUC median 0.960, lowest 0.804 (Passer domesticus), 40 of 40 at 0.80 or more.

Source: logs/habitat_test.csv

## Validation: what chose the settings

| Head | Classes | Macro-F1 | Temperature | Novelty score picked | Known called unfamiliar | Stand-ins called unfamiliar |
|---|---|---|---|---|---|---|
| sound (fine-tuned network) | 40 | 0.716 | 0.610 | rmaha_l2 | 0.037 | 0.215 |
| camera frames (with the cut-out) | 57 | 0.356 | 1.253 | maxlogit | 0.068 |  |
| photo (with the animal finder's cut-out) | 40 | 0.556 | 1.329 | maxlogit | 0.036 |  |

Source: logs/heads.csv

Joined answer on validation: macro-F1 0.853 over 10,163 observations; on the 1,638 with both a recording and a photo 0.719, against 0.614 by sound alone and 0.469 by photo alone; 0.741 without the place prior. Joining rule kept: weighted log-linear pooling (Dempster-Shafer 0.798). Expected calibration error 0.030; conformal coverage 0.965 against 0.95. Stand-ins (species held out of training) flagged with AUROC 0.827 by the novelty gate (0.815 by the class-wise gate); called unfamiliar: 0.033 of known observations, 0.207 of stand-ins.

Source: logs/fusion.csv

### Five sound networks together (plan 14.2)

Validation macro-F1 0.739 with the five against 0.716 with seed 2026 alone (condition a: met). On one CPU thread the five took a median 1.910 s, at most 3.640 s, per recording against the 2 s bar (condition b: not met). So the seed 2026 network stays.

Source: logs/ensemble_decision.csv

### Novelty scores tried on validation (sound, shipped network)

| Score | How | AUROC | FPR at 95% TPR | Known | Stand-ins |
|---|---|---|---|---|---|
| rank:rmaha_l2+w_rmaha_min | mean percentile rank among validation knowns | 0.833 | 0.506 | 433 | 116 |
| rmaha_l2 | unit-length pooled features, then as rmaha | 0.831 | 0.524 | 433 | 116 |
| rank:rmaha_l2+w_rmaha_min+w_rmaha_l2_mean | mean percentile rank among validation knowns | 0.831 | 0.533 | 433 | 116 |
| rank:rmaha_l2+w_rmaha_l2_mean | mean percentile rank among validation knowns | 0.826 | 0.580 | 433 | 116 |
| rank:w_rmaha_min+w_rmaha_l2_mean | mean percentile rank among validation knowns | 0.825 | 0.533 | 433 | 116 |
| w_rmaha_min | relative Mahalanobis per window, the most familiar window of the recording | 0.821 | 0.520 | 433 | 116 |
| w_rmaha_l2_mean | unit-length window features, relative Mahalanobis averaged over the recording | 0.816 | 0.633 | 433 | 116 |
| rmaha | the same minus the distance to the training mean | 0.811 | 0.529 | 433 | 116 |
| w_rmaha_mean | relative Mahalanobis per window, averaged over the recording | 0.800 | 0.630 | 433 | 116 |
| nn5 | cosine distance to the fifth nearest training recording of any class | 0.792 | 0.630 | 433 | 116 |
| nn1 | cosine distance to the nearest training recording of any class | 0.785 | 0.681 | 433 | 116 |
| knn | the plan's score: the smallest over classes of the fifth-neighbour cosine distance | 0.775 | 0.633 | 433 | 116 |
| maha_l2 | unit-length pooled features, then as maha | 0.713 | 0.700 | 433 | 116 |
| maha | pooled features standardised, nearest class mean, shared shrunk covariance | 0.701 | 0.660 | 433 | 116 |
| w_maha_min | Mahalanobis per window, the most familiar window of the recording | 0.697 | 0.644 | 433 | 116 |
| resid90 | length off the first 97 principal directions (90% of the training variance) | 0.627 | 0.841 | 433 | 116 |
| resid95 | length off the first 172 principal directions (95% of the training variance) | 0.621 | 0.806 | 433 | 116 |
| resid80 | length off the first 47 principal directions (80% of the training variance) | 0.601 | 0.871 | 433 | 116 |
| resid50 | length off the first 19 principal directions (50% of the training variance) | 0.534 | 0.947 | 433 | 116 |

Source: logs/novelty_dig.csv

## Speed and tests

Live path on Intel64 Family 6 Model 198 Stepping 2, GenuineIntel, 1 CPU thread, 2026-12-20 15:54:53:

| Kind | Observations | Median | 95th | Highest |
|---|---|---|---|---|
| sound | 10 | 1.239 | 2.019 | 2.089 |
| camera | 10 | 2.832 | 3.076 | 3.155 |
| photo | 10 | 2.462 | 2.635 | 2.667 |

Source: logs/latency.csv

| Group | Run | Tests | Pass | Fail | Skipped |
|---|---|---|---|---|---|
| all | 2026-12-20 04:37:10 | 65 | 65 | 0 | 0 |
| data | 2026-12-20 03:04:41 | 17 | 17 | 0 | 0 |
| maths | 2026-12-20 03:01:03 | 43 | 43 | 0 | 0 |
| app | 2026-12-20 15:54:53 |  5 |  4 | 1 | 0 |

Source: logs/tests.csv

## Every reading of the test split

| Time | What | Items | Plan |
|---|---|---|---|
| 2026-12-19 10:43:56 | habitat forest, test-group records (plan 3.4) | 8923 | 3.0 |
| 2026-12-19 21:00:25 | temporal check (plan 6) |  711 | 9.0 |
| 2026-12-19 21:00:48 | geographic check (plan 6) |   72 | 9.0 |
| 2026-12-19 21:09:56 | fused test fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026 | 3283 | 9.0 |
| 2026-12-19 21:10:05 | fused test fused_sound_tune_tune_resnet18_ssl_s2026_s2027_photo_crops_0_1_both_s2027_s2027 | 3283 | 9.0 |
| 2026-12-19 21:10:14 | fused test fused_sound_tune_tune_resnet18_ssl_s2026_s2028_photo_crops_0_1_both_s2028_s2028 | 3283 | 9.0 |
| 2026-12-19 21:10:23 | fused test fused_sound_tune_tune_resnet18_ssl_s2026_s2029_photo_crops_0_1_both_s2029_s2029 | 3283 | 9.0 |
| 2026-12-19 21:10:33 | fused test fused_sound_tune_tune_resnet18_ssl_s2026_s2030_photo_crops_0_1_both_s2030_s2030 | 3283 | 9.0 |
| 2026-12-19 21:10:34 | camera test camera_crops_0_3_both_s2026 | 1276 | 9.0 |
| 2026-12-19 21:10:36 | camera test camera_crops_0_3_both_s2027 | 1276 | 9.0 |
| 2026-12-19 21:10:38 | camera test camera_crops_0_3_both_s2028 | 1276 | 9.0 |
| 2026-12-19 21:10:40 | camera test camera_crops_0_3_both_s2029 | 1276 | 9.0 |
| 2026-12-19 21:10:42 | camera test camera_crops_0_3_both_s2030 | 1276 | 9.0 |
| 2026-12-19 21:10:44 | queue test queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl clusters_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_tune_tune_resnet18_ssl_s2026 | 1829 | 9.0 |
| 2026-12-19 21:11:01 | animal finder boxes and counts test |  579 | 9.0 |
| 2026-12-20 00:23:50 | 12th-hour discovery test: stopped on a code error before any number was computed; nothing printed or written; this registry was discarded (plan, amendment 2) | NA | 12th hour 1.0 |
| 2026-12-20 00:29:09 | 12th-hour discovery test fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026 |  682 | 12th hour 1.0 |
| 2026-12-20 00:32:46 | 12th-hour discovery test, the same registry scored again after the scoring-code fix (plan, amendment 3), fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026 |  682 | 12th hour 1.0 |
| 2026-12-20 00:50:34 | 12th-hour discovery test, version 2 chosen on batch 1 alone (plan, amendment 4), fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026 |  682 | 12th hour 1.0 |

Source: logs/test_reads.csv

## Bars not met

| Measure | Estimate | Bar | Source |
|---|---|---|---|
| fused macro-F1 | 0.852 | >= 0.90 | logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv |
| alone macro-F1, sound | 0.713 | >= 0.80 | logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv |
| alone macro-F1, photo | 0.179 | >= 0.80 | logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv |
| accuracy with sound removed / full | 0.547 | >= 0.90 | logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv |
| held-out species flagged, AUROC | 0.748 | >= 0.90 | logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv |
| held-out species, FPR at 95% TPR | 0.603 | <= 0.35 | logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv |
| held-out items given a known label | 0.449 | <= 0.10 | logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv |
| grade D and E accuracy / grade A | 0.705 | >= 0.75 | logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv |
| Spearman of uncertainty with grade | -0.175 | <= -0.5 | logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv |
| camera macro-F1 | 0.350 | >= 0.80 | logs/test_camera_crops_0_3_both_s2026.csv |
| worst camera-class recall | 0.000 | >= 0.50 | logs/test_camera_crops_0_3_both_s2026.csv |
| held-out camera classes flagged, AUROC | 0.869 | >= 0.90 | logs/test_camera_crops_0_3_both_s2026.csv |
| held-out camera classes, FPR at 95% TPR | 0.381 | <= 0.35 | logs/test_camera_crops_0_3_both_s2026.csv |
| held-out frames given a known label | 0.190 | <= 0.10 | logs/test_camera_crops_0_3_both_s2026.csv |
| frames called noise, precision | 0.735 | >= 0.90 | logs/test_camera_crops_0_3_both_s2026.csv |
| queue top 5% unfamiliar rate / base rate (design roles) | 0.000 | >= 3 | logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv |
| queue top 5% unfamiliar rate / base rate (with the pool's other species) | 1.939 | >= 3 | logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv |
| clusters NMI (test) | 0.502 | >= 0.60 | logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv |
| clusters ARI (test) | 0.093 | >= 0.50 | logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv |
| artefact against biological clusters, purity | 0.897 | >= 0.90 | logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv |
| cluster stability (bootstrap Jaccard) | 0.374 | >= 0.75 | logs/test_queue_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026_cl.csv |
| before-2022 head against the random-split head | 0.665 | 0.90 to 1.10 (within 10%) | logs/test_temporal.csv |
| ambiguous error rate / rest (five seeds) | mean 6.881, SD 0.210, 6.694 to 7.185 | SD <= 0.02 of its mean (a ratio) | logs/test_seeds_fused_sound_tune_tune_resnet18_ssl_s2026_sx_photo_crops_0_1_both_sx_sx.csv |
| held-out species flagged, AUROC (five seeds) | mean 0.749, SD 0.002, 0.747 to 0.753 | each seed >= 0.90 | logs/test_seeds_fused_sound_tune_tune_resnet18_ssl_s2026_sx_photo_crops_0_1_both_sx_sx.csv |
| held-out species, FPR at 95% TPR (five seeds) | mean 0.604, SD 0.005, 0.599 to 0.613 | each seed <= 0.35 | logs/test_seeds_fused_sound_tune_tune_resnet18_ssl_s2026_sx_photo_crops_0_1_both_sx_sx.csv |
| held-out items given a known label (five seeds) | mean 0.450, SD 0.006, 0.440 to 0.457 | each seed <= 0.10, spread 2 points or less | logs/test_seeds_fused_sound_tune_tune_resnet18_ssl_s2026_sx_photo_crops_0_1_both_sx_sx.csv |
| conformal coverage (five seeds) | mean 0.929, SD 0.008, 0.915 to 0.935 | each seed within 0.02 of 0.95 | logs/test_seeds_camera_crops_0_3_both_sx.csv |
| ambiguous error rate / rest (five seeds) | mean 3.986, SD 0.335, 3.606 to 4.491 | SD <= 0.02 of its mean (a ratio) | logs/test_seeds_camera_crops_0_3_both_sx.csv |
| held-out camera classes flagged, AUROC (five seeds) | mean 0.868, SD 0.002, 0.865 to 0.870 | each seed >= 0.90 | logs/test_seeds_camera_crops_0_3_both_sx.csv |
| held-out camera classes, FPR at 95% TPR (five seeds) | mean 0.393, SD 0.008, 0.381 to 0.402 | each seed <= 0.35 | logs/test_seeds_camera_crops_0_3_both_sx.csv |
| held-out frames given a known label (five seeds) | mean 0.180, SD 0.020, 0.160 to 0.210 | each seed <= 0.10, spread 2 points or less | logs/test_seeds_camera_crops_0_3_both_sx.csv |
| frames called noise, precision (five seeds) | mean 0.779, SD 0.061, 0.735 to 0.854 | SD <= 0.02 | logs/test_seeds_camera_crops_0_3_both_sx.csv |
| live path, sound, slowest timed observation on 1 CPU thread (s) | 2.089 | 2 s or less | logs/latency.csv |
| live path, camera, slowest timed observation on 1 CPU thread (s) | 3.155 | 2 s or less | logs/latency.csv |
| live path, photo, slowest timed observation on 1 CPU thread (s) | 2.667 | 2 s or less | logs/latency.csv |

