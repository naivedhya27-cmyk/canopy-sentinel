# Baselines, ablations and errors

Every number here is worked out by R/cs_report.R from the saved answers of the frozen model fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026: the same rows and the same answers as its one test read in logs/test_fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026.csv. No model, threshold or choice was changed after that read. Intervals are 95% group bootstrap intervals over recordists, observers and sites (1000 resamples). Test: 1,233 observations of the 40 known species and 1,240 observations of the 12 held-out species.

## Baselines

| Baseline | Measure | Ours | Baseline result | Difference (95% CI) | Beaten |
|---|---|---|---|---|---|
| max-softmax threshold | held-out species flagged, AUROC | 0.748 | 0.792 | -0.044 (-0.073 to -0.019) | no |
| max-softmax threshold | held-out species, FPR at 95% TPR | 0.603 | 0.588 | 0.015 | no |
| max-softmax threshold | validation: unfamiliar pool species flagged, AUROC | 0.795 | 0.888 | -0.093 | no |
| conformal set alone | held-out species flagged, AUROC | 0.748 | 0.715 | 0.033 (0.001 to 0.061) | yes |
| conformal set alone | held-out species, FPR at 95% TPR | 0.603 | 0.702 | -0.099 | yes |
| conformal set alone | validation: unfamiliar pool species flagged, AUROC | 0.795 | 0.793 | 0.002 | yes |
| max-softmax threshold (0.574, naming 81.8% of known items as ours does) | held-out items given a known name | 0.449 | 0.440 | 0.009 | no |
| max-softmax threshold (0.574, naming 81.8% of known items as ours does) | names right among known items named | 0.933 | 0.937 | -0.004 | no |
| max-softmax threshold (0.574, naming 81.8% of known items as ours does) | wrong names per 100 names given | 39.911 | 39.228 | 0.682 | no |
| closed set (every item named) | held-out items given a known name | 0.449 | 0.999 | -0.550 | yes |
| closed set (every item named) | wrong names per 100 names given | 39.911 | 57.629 | -17.718 | yes |
| sound alone | known-species macro-F1 | 0.852 | 0.713 | 0.139 (0.118 to 0.169) | yes |
| photo alone | known-species macro-F1 | 0.852 | 0.179 | 0.672 (0.624 to 0.713) | yes |
| place alone | known-species macro-F1 | 0.852 | 0.387 | 0.465 (0.435 to 0.495) | yes |

A finding we report rather than use: the plain max-softmax score flags the held-out species better than the novelty gate on test (AUROC 0.792 against 0.748). The validation log (logs/fusion.csv) compared the novelty gate with the conformal score only, not with the max-softmax score; on validation the two score 0.888 (max-softmax) and 0.795 (novelty gate). It came to light after the one test read, so the system keeps the gate it was frozen with: swapping it in now would be a choice made on test. The naming threshold already works on the same top probability, which is why the two name held-out items at nearly the same rate when set to name the same share of known items.

## Ablations: each part removed in turn

Full system macro-F1 0.852 on the known species.

| Removed | Macro-F1 | Loss in points (95% CI) | Known items named | Names right | Held-out given a name | Wrong names per 100 | Note |
|---|---|---|---|---|---|---|---|
| nothing (the full system) | 0.852 | 0.0 (0.0 to 0.0) | 81.8% | 93.3% | 44.9% | 39.9 | the verdicts worked out again from the saved answers match the saved ones for 100.0% of the items |
| photo | 0.837 | 1.5 (0.4 to 2.9) |  |  |  |  |  |
| sound | 0.460 | 39.2 (35.4 to 42.4) |  |  |  |  |  |
| place prior | 0.729 | 12.3 (10.2 to 15.0) |  |  |  |  |  |
| joining rule (reliability-weighted log-linear pooling replaced by plain log-linear pooling) | 0.853 | -0.1 (-0.6 to 0.3) |  |  |  |  |  |
| novelty gate |  |  | 84.7% | 92.5% | 50.4% | 42.1 | names unchanged: the gate decides only whether a name is given |
| naming threshold |  |  | 11.1% | 99.3% | 2.3% | 18.1 | names unchanged: the gate decides only whether a name is given |
| conformal set |  |  | 82.4% | 93.2% | 45.6% | 40.1 | names unchanged: the gate decides only whether a name is given |
| all three gates (a closed set) |  |  | 99.9% | 85.0% | 99.9% | 57.6 | names unchanged: the gate decides only whether a name is given |
| CFAR call detector |  |  |  |  |  |  | not measured from the saved answers: it needs the sound model run again on windows chosen without the detector |

## Observations with a photo only

The headline test read took each observation's name through its recording, so the 124 known-species test observations that have a photo and no recording were left out of it (a fault in the scoring script, found by this report). On their own they score macro-F1 0.922 and accuracy 91.9% (39 of the 40 species present). They are reported here and not merged into the headline, which stays as it was read.

## Top 10 confusions among the known species

| True species | Named as | Count | Share of its test items | Example | What led there |
|---|---|---|---|---|---|
| Rupornis magnirostris | Pitangus sulphuratus | 5 | 16.1% | [in:192731172](https://www.inaturalist.org/observations/192731172) | different orders; the sound model gave this name in 2 of 5, the photo model in 1, the place prior in 3; 0 of 5 were flagged ambiguous for review; median recording quality at the 42 percentile |
| Agelaius phoeniceus | Melospiza melodia | 4 | 9.3% | [in:387044092](https://www.inaturalist.org/observations/387044092) | same order, Passeriformes; the sound model gave this name in 3 of 4, the photo model in 0, the place prior in 1; 1 of 4 were flagged ambiguous for review; median recording quality at the 35 percentile |
| Pycnonotus barbatus | Telophorus zeylonus | 3 | 11.5% | [in:235965055](https://www.inaturalist.org/observations/235965055) | same order, Passeriformes; the sound model gave this name in 1 of 3, the photo model in 1, the place prior in 1; 0 of 3 were flagged ambiguous for review; median recording quality at the 46 percentile |
| Halcyon smyrnensis | Dendrocitta vagabunda | 3 | 10.7% | [xc:XC284528](https://xeno-canto.org/284528) | different orders; the sound model gave this name in 1 of 3, the photo model in 0, the place prior in 3; 1 of 3 were flagged ambiguous for review; median recording quality at the 86 percentile |
| Spilornis cheela | Pycnonotus sinensis | 3 | 10.0% | [in:335781298](https://www.inaturalist.org/observations/335781298) | different orders; the sound model gave this name in 0 of 3, the photo model in 0, the place prior in 3; 1 of 3 were flagged ambiguous for review; median recording quality at the 53 percentile |
| Passer domesticus | Corvus corax | 3 | 10.0% | [xc:XC704368](https://xeno-canto.org/704368) | same order, Passeriformes; the sound model gave this name in 0 of 3, the photo model in 0, the place prior in 2; 2 of 3 were flagged ambiguous for review; median recording quality at the 35 percentile |
| Mimus polyglottos | Melospiza melodia | 3 | 8.8% | [xc:XC433083](https://xeno-canto.org/433083) | same order, Passeriformes; the sound model gave this name in 1 of 3, the photo model in 0, the place prior in 1; 2 of 3 were flagged ambiguous for review; median recording quality at the 42 percentile |
| Mimus polyglottos | Cardinalis cardinalis | 3 | 8.8% | [xc:XC493656](https://xeno-canto.org/493656) | same order, Passeriformes; the sound model gave this name in 0 of 3, the photo model in 0, the place prior in 2; 3 of 3 were flagged ambiguous for review; median recording quality at the 75 percentile |
| Dendrocitta vagabunda | Eudynamys scolopaceus | 3 | 8.8% | [xc:XC979522](https://xeno-canto.org/979522) | different orders; the sound model gave this name in 1 of 3, the photo model in 0, the place prior in 0; 3 of 3 were flagged ambiguous for review; median recording quality at the 53 percentile |
| Hypothymis azurea | Psilopogon haemacephalus | 3 | 7.9% | [in:419577384](https://www.inaturalist.org/observations/419577384) | different orders; the sound model gave this name in 1 of 3, the photo model in 0, the place prior in 3; 2 of 3 were flagged ambiguous for review; median recording quality at the 68 percentile |

## Top 10 missed unfamiliar observations

Held-out observations given a known name, the most ordinary-looking first (the highest novelty p-value).

| Observation | True species (held out) | Named as | What led there |
|---|---|---|---|
| [xc:XC600743](https://xeno-canto.org/600743) | Quiscalus quiscula | Agelaius phoeniceus | same family, Icteridae; sound and place gave this name; novelty p-value 0.95, so it looked as ordinary as the known items; top probability 1.00; recording quality at the 37 percentile |
| [xc:XC860965](https://xeno-canto.org/860965) | Quiscalus quiscula | Agelaius phoeniceus | same family, Icteridae; sound and place gave this name; novelty p-value 0.91, so it looked as ordinary as the known items; top probability 1.00; recording quality at the 61 percentile |
| [in:417087799](https://www.inaturalist.org/observations/417087799) | Erithacus rubecula | Phylloscopus collybita | same order, Passeriformes; sound and place gave this name; novelty p-value 0.89, so it looked as ordinary as the known items; top probability 1.00; recording quality at the 28 percentile |
| [xc:XC1078826](https://xeno-canto.org/1078826) | Turdus philomelos | Turdus merula | same genus, Turdus; sound gave this name; novelty p-value 0.84, so it looked as ordinary as the known items; top probability 0.96; recording quality at the 1 percentile |
| [xc:XC507036](https://xeno-canto.org/507036) | Tadorna ferruginea | Corvus corax | different orders; sound gave this name; novelty p-value 0.83, so it looked as ordinary as the known items; top probability 0.99; recording quality at the 28 percentile |
| [in:420477103](https://www.inaturalist.org/observations/420477103) | Dumetella carolinensis | Mimus polyglottos | same family, Mimidae; no single modality gave this name alone; novelty p-value 0.80, so it looked as ordinary as the known items; top probability 0.75; recording quality at the 50 percentile |
| [in:417458581](https://www.inaturalist.org/observations/417458581) | Dumetella carolinensis | Mimus polyglottos | same family, Mimidae; no single modality gave this name alone; novelty p-value 0.80, so it looked as ordinary as the known items; top probability 0.54; recording quality at the 50 percentile |
| [in:122288997](https://www.inaturalist.org/observations/122288997) | Acrocephalus dumetorum | Phylloscopus trochiloides | same order, Passeriformes; photo and place gave this name; novelty p-value 0.79, so it looked as ordinary as the known items; top probability 1.00; recording quality at the 74 percentile |
| [in:414950980](https://www.inaturalist.org/observations/414950980) | Erithacus rubecula | Turdus merula | same order, Passeriformes; place gave this name; novelty p-value 0.79, so it looked as ordinary as the known items; top probability 0.58; recording quality at the 13 percentile |
| [in:104965572](https://www.inaturalist.org/observations/104965572) | Tadorna ferruginea | Corvus macrorhynchos | different orders; sound and place gave this name; novelty p-value 0.77, so it looked as ordinary as the known items; top probability 1.00; recording quality at the 36 percentile |

## The 12 held-out species one by one

With a known relative in the same genus or family among the 40 known species: 7 species, 715 items, 46.7% given a known name. Without one: 5 species, 525 items, 42.5% given a known name.

| Held-out species | Items | Given a known name | Flagged unfamiliar | Ambiguous | Commonest name given | Known relative |
|---|---|---|---|---|---|---|
| Andropadus importunus |  90 | 77.8% | 7.8% | 14.4% | Laniarius ferrugineus | same family: Hypsipetes leucocephalus; Pycnonotus barbatus; Pycnonotus jocosus; Pycnonotus sinensis |
| Acrocephalus dumetorum | 105 | 60.0% | 0.0% | 40.0% | Phylloscopus trochiloides | none among the 40 |
| Erithacus rubecula | 105 | 56.2% | 4.8% | 39.0% | Turdus merula | none among the 40 |
| Quiscalus quiscula | 105 | 54.3% | 9.5% | 36.2% | Agelaius phoeniceus | same family: Agelaius phoeniceus |
| Turdus philomelos | 105 | 47.6% | 11.4% | 41.0% | Turdus merula | same genus: Turdus merula; Turdus migratorius |
| Pycnonotus cafer | 105 | 41.0% | 11.4% | 47.6% | Pycnonotus jocosus | same genus: Pycnonotus barbatus; Pycnonotus jocosus; Pycnonotus sinensis |
| Dumetella carolinensis | 105 | 39.0% | 4.8% | 56.2% | Mimus polyglottos | same family: Mimus polyglottos |
| Dicrurus macrocercus | 103 | 35.9% | 12.6% | 51.5% | Hypsipetes leucocephalus | same genus: Dicrurus paradiseus |
| Dicrurus bracteatus | 102 | 35.3% | 12.7% | 52.0% | Cracticus torquatus | same genus: Dicrurus paradiseus |
| Vanellus indicus | 105 | 33.3% | 18.1% | 48.6% | Cinnyris asiaticus | none among the 40 |
| Tadorna ferruginea | 105 | 32.4% | 31.4% | 36.2% | Corvus corax | none among the 40 |
| Dendrocygna autumnalis | 105 | 30.5% | 24.8% | 43.8% | Pitangus sulphuratus | none among the 40 |

Family and order come from the GBIF Backbone Taxonomy (ref/bird_taxa_gbif.csv). Recording quality is the signal-to-noise percentile among the training recordings.
