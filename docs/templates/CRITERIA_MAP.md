# Where each criterion lives in the app

One sheet for the judges: each of the mission's seven criteria and six dashboard items, the screen that shows it, and one number for it. Every number is read from its log by R/cs_docs.R (the words are in docs/templates/CRITERIA_MAP.md); the README's table under "How well it works" gives every measure, its bar and its source.

## The seven criteria

| Criterion | Screen | Number | Source |
|---|---|---|---|
| Accuracy of known species recognition | Analyse, Species | macro-F1 {{fused_f1}} (95% CI {{fused_f1_lo}} to {{fused_f1_hi}}) on {{test_known_obs}} test observations; worst species recalled {{worst_recall_pct}} of the time | species test |
| Unknown species detection | Unfamiliar | held-out species flagged with an AUROC of {{heldout_auroc}} on {{test_heldout_obs}} held-out test items; {{heldout_known_pct}} still get a known name (bar missed) | species test |
| Multimodal data integration | Analyse | joining sound, photo and place adds {{gain_points}} points of macro-F1 over the sound alone (permutation p {{gain_p}}); {{conflicts_settled}} of the disagreements end right or marked ambiguous | species test |
| Noise resilience and uncertainty | Sounds, Analyse | the worst-quality quarter keeps {{quartile_ratio}} of the best quarter's accuracy; the plausible set holds the right species {{fused_coverage_pct}} of the time | species test |
| Clustering of biological patterns | Unfamiliar, Discoveries | purity {{purity}}, NMI {{nmi}}, stability {{stability}}; in the 12th-hour registry ({{dis_entries_v2}} entries) the new observations' entries match the hidden names with an NMI of {{dis_nmi_v2}} | queue test, discovery test |
| Explainability and scientific reasoning | Review queue, Evidence | three named reasons on every queued flag; answers marked ambiguous are wrong {{ambig_ratio}} times as often as the rest | species test |
| Overall functionality and innovation | Evidence | automated checks, {{tests_line}}; median {{speed_sound_median}} s per recording, {{speed_photo_median}} s per photo, {{speed_camera_median}} s per camera frame | test suite, latency |

## The six dashboard items

| Dashboard item | Screen | Number | Source |
|---|---|---|---|
| Species recognition results | Species, Analyse | {{n_known_species}} known species, macro-F1 {{fused_f1}} | species test |
| Acoustic signals and spectrograms | Sounds | spectrogram and answer for any recording, median {{speed_sound_median}} s | latency |
| Camera-trap observations | Camera traps | animal boxes AP {{finder_ap50}}; empty frames told apart with an AUROC of {{kruger_empty_auroc}}; species naming macro-F1 {{camera_f1}} over {{n_camera_classes}} classes | camera test |
| Unknown biological clusters | Unfamiliar, Discoveries | purity {{purity}}, NMI {{nmi}}; {{dis_entries_v2}} registry entries shown as potential discoveries | queue test, discovery test |
| Biodiversity trends and ecological correlations | Trends, Map | habitat test AUC median {{habitat_median}}, lowest {{habitat_min}}, over {{habitat_n}} species | habitat test |
| Prediction confidence and investigation priorities | Review queue | calibration error {{fused_ece}}; the queue's top 5% holds the pool's other species at {{queue_lift_pool}} times their base rate | species test, queue test |
