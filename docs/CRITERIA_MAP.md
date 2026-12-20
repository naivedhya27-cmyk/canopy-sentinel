# Where each criterion lives in the app

One sheet for the judges: each of the mission's seven criteria and six dashboard items, the screen that shows it, and one number for it. Every number is read from its log by R/cs_docs.R (the words are in docs/templates/CRITERIA_MAP.md); the README's table under "How well it works" gives every measure, its bar and its source.

## The seven criteria

| Criterion | Screen | Number | Source |
|---|---|---|---|
| Accuracy of known species recognition | Analyse, Species | macro-F1 0.852 (95% CI 0.826 to 0.871) on 1,233 test observations; worst species recalled 63% of the time | species test |
| Unknown species detection | Unfamiliar | held-out species flagged with an AUROC of 0.748 on 1,240 held-out test items; 45% still get a known name (bar missed) | species test |
| Multimodal data integration | Analyse | joining sound, photo and place adds 13.9 points of macro-F1 over the sound alone (permutation p 0.0005); 0.923 of the disagreements end right or marked ambiguous | species test |
| Noise resilience and uncertainty | Sounds, Analyse | the worst-quality quarter keeps 0.858 of the best quarter's accuracy; the plausible set holds the right species 96% of the time | species test |
| Clustering of biological patterns | Unfamiliar, Discoveries | purity 0.897, NMI 0.502, stability 0.374; in the 12th-hour registry (38 entries) the new observations' entries match the hidden names with an NMI of 0.502 | queue test, discovery test |
| Explainability and scientific reasoning | Review queue, Evidence | three named reasons on every queued flag; answers marked ambiguous are wrong 6.7 times as often as the rest | species test |
| Overall functionality and innovation | Evidence | automated checks, data 17 of 17, maths 43 of 43, app 4 of 5, mission 3 of 3; median 0.99 s per recording, 1.88 s per photo, 2.08 s per camera frame | test suite, latency |

## The six dashboard items

| Dashboard item | Screen | Number | Source |
|---|---|---|---|
| Species recognition results | Species, Analyse | 40 known species, macro-F1 0.852 | species test |
| Acoustic signals and spectrograms | Sounds | spectrogram and answer for any recording, median 0.99 s | latency |
| Camera-trap observations | Camera traps | animal boxes AP 0.857; empty frames told apart with an AUROC of 0.938; species naming macro-F1 0.350 over 56 classes | camera test |
| Unknown biological clusters | Unfamiliar, Discoveries | purity 0.897, NMI 0.502; 38 registry entries shown as potential discoveries | queue test, discovery test |
| Biodiversity trends and ecological correlations | Trends, Map | habitat test AUC median 0.960, lowest 0.804, over 40 species | habitat test |
| Prediction confidence and investigation priorities | Review queue | calibration error 0.040; the queue's top 5% holds the pool's other species at 1.939 times their base rate | species test, queue test |
