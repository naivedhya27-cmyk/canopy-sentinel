# Model risk validation pack

This pack applies the US banking agencies' Revised Guidance on Model Risk Management to the models in Canopy Sentinel. The guidance is the attachment to Federal Reserve letter SR 26-2, issued on 17 April 2026 by the Federal Reserve Board, the OCC and the FDIC; it supersedes SR 11-7 (2011) and SR 21-8 (2021). It is written for banks, but its parts carry over to any model whose output people act on: a model inventory sized by risk, conceptual soundness, outcomes analysis, ongoing monitoring, governance, and the checking of third-party models. It covers statistical models and AI models that are neither generative nor agentic (its footnote 3); every model here is of that kind.

Every number below is read from docs/RESULTS.md and docs/MODEL_CARDS.md, which R/cs_docs.R writes from the logs. Test numbers come from one logged reading of the test split per frozen model (logs/test_reads.csv).

## 1. Inventory and materiality

The guidance sizes model risk by inherent risk (assumptions, complexity, input quality, data limits) and by materiality, which is exposure together with purpose. Here every output is decision support for an expert who reviews wildlife observations; no output acts on its own. Exposure is highest where an output decides what an expert sees first, or never sees: the gates and the review queue.

| # | Model | Purpose | Inherent risk | Materiality | Checks applied |
|---|---|---|---|---|---|
| 1 | Sound network (ResNet-18, contrastive adaptation, then fine-tuned) | names 40 known species from a recording | high: a deep network over recordings from many recorders and years | high: without the sound the joined answer keeps 0.547 of its accuracy | validation pick, five seeds, one test read, time and place checks |
| 2 | Photo head (ConvNeXt-Tiny features, linear head) | names known species in a photo | medium | low: without the photo the joined answer keeps 0.982 of its accuracy | validation pick, one test read |
| 3 | Camera-trap head | names 56 classes in a frame, or calls it empty or a false trigger | high: rare classes, night frames | medium | five seeds, one test read |
| 4 | Animal finder (RF-DETR, COCO weights, third party) | boxes and counts animals, feeds the cut-out to 2 and 3 | medium: used as published | medium | checked against ENA24 hand-drawn boxes |
| 5 | Habitat model (probability random forest) | prior: how likely each species is at a place and month | medium: it learns recording effort as well as presence | low: a prior, macro-F1 0.387 on its own | records from the test groups |
| 6 | Gates: novelty, plausible set, noise | the four-way verdict: known, ambiguous, unfamiliar, noise | high: open-set decisions on species never seen | high: an unfamiliar item named as known is hidden from experts | 19 novelty scores compared, conformal calibration, five seeds |
| 7 | Joining rule (weighted log-linear pooling) | joins sound, photo and place | medium | high | compared with Dempster's rule, permutation test |
| 8 | Review queue and clusters | orders what experts check, groups unfamiliar items | high: fitted on stand-in labels | high: it spends expert time | one test read, lift and cluster measures |

## 2. Conceptual soundness

The guidance asks for the design (key choices, assumptions, judgments and data selection), the construction and the developmental testing to be assessed and documented, with benchmarking against other models where theory alone is not practical.

Design choices and the evidence for each:

- Splits. Training, calibration, validation and test are split by group (recordist, camera site, observation). The held-out species are kept out of training and calibration. Every setting was chosen on validation, and the bars were written before the first test read (docs/ANALYSIS_PLAN version 9.0.md).
- Sound network. ResNet-18 from ImageNet weights, adapted by contrastive training (SimCLR) on unlabelled windows, then fine-tuned with class-balanced sampling. The backbone was picked by a linear probe on validation. Five networks together scored higher on validation (macro-F1 0.739 against 0.716) but took up to 3.64 s per recording on one thread against a 2 s bar, so the single network ships.
- Joining rule. Weighted log-linear pooling was benchmarked against Dempster's rule with each source's reliability lowered by its quality: macro-F1 0.853 against 0.798 on validation. Pooling ships; the evidence conflict is still computed and shown.
- Novelty gate. 19 novelty scores were benchmarked on validation stand-ins (pool recordings of species outside the known list), with AUROC from 0.534 to 0.833. The rmaha_l2 score (0.831) was picked for sound and the maxlogit score for pictures, and each was turned into a conformal p-value on calibration items.
- Plausible set. A Mondrian conformal set built to hold the right species 95% of the time, so its coverage is a finite-sample property under exchangeability, not a belief of the model.
- Habitat prior. A target-group background (other species recorded in the same archives) so that presences and background carry the same recording effort. Model card 5 states that this removes the effort bias only in part.
- Interpretability. Each queued item carries its three strongest reason codes, and each answer carries its evidence: the spectrogram, the nearest known examples, the plausible set and the habitat fit.

Assumptions, and how far each holds on held-out data:

| Assumption | Check | Result |
|---|---|---|
| Calibration items are exchangeable with new items | conformal coverage on test | 0.959 against a target of 0.95 (band 0.93 to 0.97); camera 0.932 |
| Validation stand-ins behave like truly new species | held-out species on test | AUROC 0.748 against 0.827 on the stand-ins: holds only in part |
| Recording years do not change the sound | a head trained on recordings made before 2022, tested on recordings from 2023 on | macro-F1 0.306 against 0.461 for the random split: does not hold; on validation, 65% of the gap comes from the smaller training set |
| A model trained elsewhere carries to the Western Ghats | the strip with no known-species training record | fused macro-F1 0.784 (95% CI 0.562 to 0.856), against a bar of 0.75 |

## 3. Outcomes analysis

The guidance compares model outputs with real-world outcomes against set performance thresholds, by back-testing or outlier analysis, and calls for adjustment, recalibration or redevelopment where deviations persist. Here the outcomes are held-out test observations whose species are known, split by group and read once per frozen model. The thresholds are the bars of the analysis plan.

Within the thresholds:

| Measure | Test | Bar | n |
|---|---|---|---|
| fused macro-F1, 95% CI half-width | 0.023 | 0.05 or less | 1,233 |
| worst known-species recall | 0.633 | 0.50 or more | 40 species |
| fusion gain over the sound alone | 13.9 points, permutation p below 0.01 | 5 points or more | 1,233 |
| accuracy with the photo removed, against the full answer | 0.982 | 0.90 or more | 1,233 |
| conflicts between sources settled right or as ambiguous | 0.923 | 0.80 or more | 1,134 |
| expected calibration error | 0.040 (camera 0.032) | 0.05 or less | 1,233 (599) |
| conformal coverage | 0.959 (camera 0.932) | 0.93 to 0.97 | 1,233 (599) |
| error rate of ambiguous answers against the rest | 6.709 (camera 3.784) | 2 or more | 174 (80) |
| worst-quality quartile accuracy against the best | 0.858 | 0.80 or more | 1,233 |
| false triggers told from animal frames, AUROC | 0.972 | 0.95 or more | 633 |
| Western Ghats strip, fused macro-F1 | 0.784 | 0.75 or more | 72 |
| habitat model, lowest species AUC | 0.804 (median 0.960) | 0.80 or more | 40 species |
| five seeds, SD of fused macro-F1 | 0.001 | 0.02 or less | 5 seeds |

Outside the thresholds, with the limit on use this pack sets while each deviation persists:

| Measure | Test | Bar | Limit on use |
|---|---|---|---|
| fused macro-F1 | 0.852 (95% CI 0.826 to 0.871) | 0.90 or more | read every name with its plausible set and calibrated confidence |
| held-out species flagged, AUROC | 0.748 (camera 0.869) | 0.90 or more | an unfamiliar answer is a potential discovery for expert review, never a confirmed species |
| held-out items given a known name | 0.449 (camera 0.190) | 0.10 or less | a known name on a rare or out-of-range record is checked by an expert before use |
| camera macro-F1 | 0.350 | 0.80 or more | camera species names are suggestions; the empty and false-trigger filter is the camera's reliable output |
| accuracy with the sound removed, against the full answer | 0.547 | 0.90 or more | photo-only and camera-only answers are weighed by their own, lower scores |
| grade D and E accuracy against grade A | 0.705 | 0.75 or more | answers on poor recordings are read with their quality grade |
| uncertainty against quality grade, Spearman | -0.175 | -0.5 or stronger | as above |
| review queue, top 5% lift for held-out species inside the same collections (known test items of Xeno-canto and iNaturalist against the held-out species of the same two sources), drawn at the test split's own share of unfamiliar animals, 2.9% | median 3.035 (95% interval 1.517 to 5.058 over 1,000 draws; 3 or more in 56.5% of draws); the queue score's AUROC 0.743 (95% CI 0.724 to 0.761); read after the test reading with o35_patk.R, a counting script kept outside the app | 3 or more | borderline: the median sits at the bar and the interval reaches well below it; experts also read the gate's unfamiliar verdicts directly |
| review queue on the test split's unfamiliar animals, all 59 of them ESC-50 clips | the top 100 hold 30 of the 59 (precision 0.30 against a base rate of 0.029), but inside ESC-50 alone the score's AUROC is 0.510; the app's own test reading, 0.000, took only Xeno-canto and iNaturalist rows, which hold none of the 59; read after the test reading with o35_patk.R, a counting script kept outside the app | 3 or more | a high rank for a recording from a collection unlike the training data is not by itself a sign of a new species |
| clusters: NMI, ARI, bootstrap stability | 0.502, 0.093, 0.374 | 0.60, 0.50, 0.75 | clusters are leads for review, not species |
| head trained before 2022 against the random-split head | 0.665 | 0.90 to 1.10 | retrain when recordings from new years arrive (section 4) |
| frames called noise, precision | 0.735 | 0.90 or more | a camera frame called noise can still hold an animal |

## 4. Ongoing monitoring

The guidance asks whether each model keeps performing as conditions change (new data, new places, new uses), with a plan whose frequency follows the arrival of new data and whose responses are set in advance.

| Signal, on each new batch | Now | Trigger | Response |
|---|---|---|---|
| known items called unfamiliar | 0.040 (0.05 by design) | above 0.08 | look for input drift; recalibrate the novelty gate on fresh calibration items |
| conformal coverage, on items an expert has named | 0.959 | outside 0.93 to 0.97 | recalibrate the conformal thresholds |
| expected calibration error, on items an expert has named | 0.040 | above 0.05 | refit the temperature |
| error rate of ambiguous answers against the rest | 6.709 | below 2 | reset the ambiguity threshold |
| expert decisions on queued items (confirm, reject, name) | none recorded yet | rejections above half of a batch | refit the queue on the expert labels |
| share of recordings from years after the training years | low | above a quarter of a batch | retrain the sound network (out-of-time ratio 0.665) |
| share of grade D and E inputs | as in docs/DATA_CARD.md | a rising share | review the routing of poor inputs |

Frequency: on every new batch of data, and at least once a month while the system is in use. The app records each prediction with its model version, input hash and time, so a monitoring report can be rebuilt for any period.

## 5. Governance and controls

- Roles. One team builds and checks the models, so there is no separate validation group; this is the pack's thinnest point. The controls that stand in for independent review are: the bars and splits written and hashed before the first test read (docs/ANALYSIS_PLAN, versions 1.0 to 9.0 with their amendments); one logged test read per frozen model, with model and data hashes (logs/test_reads.csv, 19 reads); every bar reported whether met or not (docs/RESULTS.md, "Bars not met"); and automated tests (the last full run: 64 tests, 62 passed and 2 failed; the data, maths and app groups then passed 17 of 17, 43 of 43 and 5 of 5).
- Inventory. Section 1 of this pack, with one card per model in docs/MODEL_CARDS.md.
- Documentation. docs/RESULTS.md, docs/MODEL_CARDS.md, docs/DATA_CARD.md, docs/LICENCES.md, docs/ANALYSIS_PLAN and this pack.
- Third-party models. The ResNet-18 (ImageNet), ConvNeXt-Tiny (ImageNet-22k) and RF-DETR (COCO) weights are loaded through the torchvision package for R under their publishers' terms. RF-DETR is used as published and checked in use: box AP at IoU 0.5 of 0.857 against ENA24's hand-drawn boxes, and empty Kruger frames told from frames with an animal at an AUROC of 0.938. The two picture backbones are checked through the heads they feed: validation macro-F1 0.556 for photos and 0.356 for camera frames.
- Use. Decision support for wildlife experts only. Unfamiliar answers are potential discoveries, never confirmed species. Not for enforcement or legal decisions.

## Source

Board of Governors of the Federal Reserve System, Federal Deposit Insurance Corporation and Office of the Comptroller of the Currency. Supervisory Guidance on Model Risk Management, attachment to SR 26-2, 17 April 2026. https://www.federalreserve.gov/supervisionreg/srletters/SR2602.pdf
