# Demo video script

The path R/cs_video.R films through the running app, one row a scene. Tabs named card: are drawn, not filmed; in a card, " // " starts a new line. Numbers come from the logs (R/cs_docs.R fill).

| scene | tab | do | secs | criteria | caption |
|---|---|---|---|---|---|
| 1 | card:title | | 6 | Mission 02: Beyond the Canopy | Canopy Sentinel // Hears and sees the forest. Names the species it knows, and flags the ones it does not. // Team Scholar Scribe · Ooty Hacks 2026 |
| 2 | Analyse | click:demo_snd | 11 | Accuracy of known species recognition · Multimodal data integration · Prediction confidence | A real test recording with its place and month. Sound and habitat are joined, and the answer comes with a calibrated probability and the species still plausible. |
| 3 | Analyse | scroll:#spec_card | 8 | Acoustic signals and spectrograms · Explainability and scientific reasoning | What the model heard: the log-mel spectrogram with the call events boxed, and every reason for the answer written out. |
| 4 | Analyse | top;click:demo_cam;scroll:#spec_card | 9 | Camera-trap observations | A real camera-trap frame: the animal finder boxes the animal and the picture network names it. Empty frames are told apart with an AUROC of {{kruger_empty_auroc}}. |
| 5 | Species | | 8 | Accuracy of known species recognition | {{n_known_species}} known species. On {{test_known_obs}} test observations, read once, the joined answer scores a macro-F1 of {{fused_f1}} (95% CI {{fused_f1_lo}} to {{fused_f1_hi}}). |
| 6 | Unfamiliar | | 9 | Unknown species detection · Clustering of biological patterns | Species no model has seen are called unfamiliar instead of forced into a known name (AUROC {{heldout_auroc}}), then grouped into clusters with UMAP and HDBSCAN. |
| 7 | Review queue | | 9 | Prediction confidence and investigation priorities | One review queue ranks what an expert should check first, each observation with its three strongest reasons, the way banks rank fraud alerts. |
| 8 | Map | | 8 | Biodiversity trends and ecological correlations | The habitat model shows where and when each species fits, from place, climate, elevation and month. |
| 9 | Trends | | 8 | Biodiversity trends and ecological correlations | Monthly activity with change points, Mann-Kendall trends with Holm correction, and richness and Shannon diversity against a permutation band. |
| 10 | Sounds | | 7 | Noise resilience and uncertainty · Acoustic signals and spectrograms | Real recordings with their spectrograms. The noisiest quarter keeps {{quartile_ratio}} of the cleanest quarter's accuracy, and pure noise is routed away. |
| 11 | Camera traps | | 7 | Camera-trap observations | Camera-trap frames with the finder's boxes, by site and by hour of day. |
| 12 | Evidence | | 9 | Explainability and scientific reasoning · Noise resilience and uncertainty | Every number carries its bar and the log it came from. Calibration error is {{fused_ece}}, and the plausible sets held the right species {{fused_coverage_pct}} of the time. |
| 13 | card:numbers | | 10 | Overall functionality and innovation | On test data no model learned from // Known species: macro-F1 {{fused_f1}}; joining sound and place adds {{gain_points}} points over sound alone // Unfamiliar species flagged with an AUROC of {{heldout_auroc}}; empty camera frames {{kruger_empty_auroc}} // Calibration error {{fused_ece}}; plausible sets held the right species {{fused_coverage_pct}} of the time // A recording answered in {{speed_sound_median}} s (median, {{speed_threads_words}}) // Still weak: naming the species in camera frames (macro-F1 {{camera_f1}}) |
| 14 | card:end | | 4 | | Canopy Sentinel // Team Scholar Scribe |
