# Model cards

One card for each model the app runs. Each card says what the model is for, what it learned from, how its settings were chosen, how well it does and where it falls short. Every number here is read from the logs by R/cs_docs.R (the words are in docs/templates/MODEL_CARDS.md); docs/RESULTS.md has the full tables and docs/DATA_CARD.md the data.

## 1. Sound network (tune_resnet18_ssl_s2026)

- **What it does.** Gives the probability of each of the 40 known species for a recording.
- **Input.** A recording of any length, decoded at 32 kHz mono and band-passed to 150 to 15,000 Hz. A CFAR detector finds the call events and the most active five-second windows are kept. On 120 real recordings of noise with no call in them (ESC-50 wind, rain and sea waves, 59,812 frames), the detector raises a false alarm on 0.0010 of frames (95% interval up to 0.0018; the worst kind, rain, up to 0.0049) against its set rate of 0.01, and that rate moves by 0.00005 when the same noise is 20 dB quieter or louder (R/cs_cfar_check.R). Each window becomes three channels: a 128-band log-mel spectrogram (FFT 1,024, hop 320), its PCEN version and its change over time.
- **Network.** ResNet-18 from ImageNet weights. It is first adapted by contrastive training (SimCLR, NT-Xent loss) on unlabelled training and validation windows, then fine-tuned on the known species' training recordings with class-balanced sampling. Window scores are averaged per recording, then temperature-scaled on calibration items.
- **Chosen on validation.** The backbone, by a linear probe on validation recordings (R/cs_ssl.R pick). Five seeds were trained. Together they reach a validation macro-F1 of 0.739 against 0.716 for seed 2026 alone, but take up to 3.64 s per recording, so the app runs seed 2026.
- **How well.** Validation macro-F1 0.716. On test, the sound alone scores a macro-F1 of 0.713. In the Western Ghats strip, where no known-species training record was made, it scores 0.760.
- **Use it for.** Field and phone recordings of the known species. Anything else should come out unfamiliar or noise through the gates in card 6.
- **Falls short.** Recordings made after the training years score lower: a head trained on recordings made before 2022 reaches 0.306 on recordings from 2023 on, against 0.461 for a head trained on the whole random split. On validation, 65% of that gap comes from the smaller training set (docs/RESULTS.md, across time and place).

## 2. Photo head (photo_crops_0_1_both_s2026)

- **What it does.** Names the known species in a wildlife photo.
- **Input.** The animal finder (card 4) boxes the animal and the best box is cut out. ConvNeXt-Tiny with ImageNet-22k weights describes both the whole photo and the cut-out.
- **Head.** A linear head (weight decay chosen on validation), temperature scaling on calibration, a Mondrian conformal gate at 95% and the maxlogit novelty score, chosen on validation.
- **How well.** Validation macro-F1 0.556. In the Western Ghats strip it scores 0.903.
- **Falls short.** Few test observations carry a photo, so taking the photo away keeps 0.982 of the joined answer's accuracy. The photo counts where there is one, and it barely moves the overall score.

## 3. Camera-trap head (camera_crops_0_3_both_s2026)

- **What it does.** Names the animal in a camera-trap frame among 56 classes, or calls the frame empty or a false trigger.
- **Input.** The same finder, cut-out and picture network as the photo head.
- **Head.** A linear head with temperature scaling and a Mondrian conformal gate, the maxlogit novelty score, and a boosted detector for empty frames and vehicle triggers, its threshold set on calibration.
- **How well.** On 599 test frames: macro-F1 0.350 (five seeds: 0.350 to 0.358), calibration error 0.032, conformal coverage 0.932. It tells false triggers from animals with an AUROC of 0.972.
- **Falls short.** Species naming is the weakest part of the system: rare classes are often missed, and some are never named right. Held-out classes are flagged with an AUROC of 0.869.

## 4. Animal finder (RF-DETR base, COCO weights)

- **What it does.** Boxes the animals, people and vehicles in a frame or photo. The kept boxes give an animal count, and the best box feeds cards 2 and 3.
- **Training.** Used as published, at 560 pixels, with no further training.
- **How well.** Against ENA24's hand-drawn boxes on test frames: box AP at IoU 0.5 0.857. It tells empty Kruger frames from frames with an animal with an AUROC of 0.938.

## 5. Habitat model (habitat_rf)

- **What it does.** Says how likely each known species is at a place and month.
- **Model.** One probability random forest (200 trees, minimum node size 20, 30% of the records per tree) over the known species and "other". "Other" is the records of every other species in the same two archives, a target-group background that carries the same recording effort. Class-balanced weights.
- **Inputs.** Latitude, longitude, WorldClim 2.1 elevation, annual mean temperature, temperature seasonality, annual precipitation, precipitation seasonality, and the month as sine and cosine.
- **Learned from.** Xeno-canto and iNaturalist records from the training and validation groups, outside the Western Ghats strip, with obscured points left out.
- **How well.** On records from the test groups, AUC per species: median 0.960, lowest 0.804, over 40 species.
- **Falls short.** It learns where people record as well as where species live; the target-group background only partly removes that. On its own, the place names the right species with a macro-F1 of 0.387. It is a prior, not an answer.

## 6. Gates: novelty, noise and the plausible set

- **Novelty.** Sound: the rmaha_l2 score, a Mahalanobis distance on unit-length features with a shrunk covariance. Pictures: the maxlogit score. Each was chosen among several on validation stand-ins (pool recordings of species outside the known list) and turned into a conformal p-value on calibration. For the joined answer the p-values are combined by Fisher's method; the place does not enter it.
- **Plausible set.** A Mondrian conformal set built to hold the right species 95% of the time.
- **Noise.** A boosted detector, its threshold set on calibration, calls a recording noise. Noise is routed apart and never queued.
- **Verdicts.** Known when the answer is clear, ambiguous when several species stay plausible, unfamiliar when the novelty gate fires, and noise when the noise detector does.
- **How well.** Known test items called unfamiliar: 0.040 (about 0.05 by design). Held-out species flagged with an AUROC of 0.748. Ambiguous answers are wrong 6.7 times as often as the rest.
- **Falls short.** 45% of the held-out test items still get a known name. The plausible set and the review queue catch part of them; the novelty bar of 0.90 AUROC is not met.

## 7. Joining rule

- **What it does.** Joins the sound, the photo and the place into one answer.
- **Rule.** Weighted log-linear pooling, with the weights chosen on validation. Dempster's rule, with each source's reliability lowered by the item's own quality, was the alternative. It scored 0.798 on validation against 0.853, and its conflict is still measured and shown. Temperature scaling, the plausible set and the four verdicts follow.
- **How well.** On 1,233 test observations: macro-F1 0.852 (95% CI 0.826 to 0.871; five seeds 0.851 to 0.854). That is 13.9 points over the sound alone on the same observations (permutation p 0.0005). Calibration error 0.040, conformal coverage 0.959. Of the observations where the sources disagree, 0.923 end right or ambiguous.
- **Falls short.** The bar of 0.90 is not met. Without the sound, the answer keeps only 0.547 of its accuracy, so the sound carries it.

## 8. Review queue and clusters

- **Queue.** A logistic score on six signals, each standardised on calibration items: no known species fits well, far from every known species, sound, photo and place disagree, out of the species' range for the place and month, poor recording or photo, and part of a recurring unfamiliar group. It is fitted on calibration field observations, where a known species counts 0 and a pool recording whose hidden name is not a known species counts 1. The three signals that push an observation up most are its reasons.
- **Clusters.** UMAP, then HDBSCAN, on the sound network's features of the observations the gate calls unfamiliar, with stability from bootstrap draws.
- **How well.** The queue's top 5% holds the pool's other species at 1.939 times their base rate. The clusters tell artefacts from biological groups with a purity of 0.897, and match the hidden species with an NMI of 0.502.
- **Falls short.** The app's own test reading of the queue gave a lift of 0.000, but the rows it read hold none of the held-out species, which sit in their own split, so it measured nothing. Read afterwards inside the same collections with o35_patk.R, a counting script kept outside the app, the top 5% holds held-out species at a median of 3.035 times their base rate (95% interval 1.517 to 5.058): at the bar of 3, not clear of it. On the test split's ESC-50 animals the score is at chance inside ESC-50 (AUROC 0.510). Cluster stability is 0.374, against a bar of 0.75.

## Weights and their terms

The ResNet-18, ConvNeXt-Tiny and RF-DETR weights are loaded through the torchvision package for R and keep the terms their publishers set. The heads, the gates, the habitat forest and the fine-tuned sound network are trained here, from the data in docs/DATA_CARD.md.
