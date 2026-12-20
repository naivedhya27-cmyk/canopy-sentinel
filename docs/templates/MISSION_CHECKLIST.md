# Mission checklist

Every line of the two mission texts, where Canopy Sentinel meets it, and the number that shows it. The texts are Mission 02, Beyond the Canopy, and its 12th-hour bonus mission, The Uncharted Signal. Each number is filled from the log a pipeline step wrote, by R/cs_docs.R; these words are in docs/templates/MISSION_CHECKLIST.md.

Met means the line is built and measured, and every bar set for it beforehand is met. Partly means it is built and measured but a bar is missed, or part of the line is not built; the row says which. The three constraints of the 12th-hour mission are checked by the mission group of R/cs_tests.R, and {{mc_line}} passed in its last run.

## The 12th-hour mission's constraints

| Constraint | How it is checked | Result | Status |
|---|---|---|---|
| Hardcoded predictions and rule-based shortcuts that bypass the discovery process are prohibited | every species name in the data, known or held out, is searched for in the discovery and clustering code | {{mc1}} | {{mc1_status}} |
| All discoveries must be supported by measurable evidence | every registry entry is checked for its measures and its typical members | {{mc2}} | {{mc2_status}} |
| Unknown patterns are presented as potential discoveries, not confirmed new species | the registry's labels, and every page, report and app text that names a new or confirmed species | {{mc3}} | {{mc3_status}} |

## The 12th-hour mission: emergency scenario

| Line | Where | Number | Status |
|---|---|---|---|
| Unknown species signatures: detect patterns absent from the reference database | Discoveries tab; docs/UNKNOWN_REGISTRY.csv | {{dis_entries_v2}} registry entries found without a single name; the entries found among the new observations match the hidden names with an NMI of {{dis_nmi_v2}} (bar 0.50) | Met |
| Overlapping vocalisations: separate multiple calls within one recording | Sounds tab; R/cs_feats.R | the call detector finds each call event in a recording and the most active windows are kept; calls that overlap in time are not split into separate sources | Partly: no source separation |
| Environmental interference: wind, rain and human-made noise | Sounds tab; the noise detector | routed to noise on test: rain {{dis_rain}} of {{dis_rain_n}}, wind {{dis_wind}} of {{dis_wind_n}}, human-made {{dis_human}} of {{dis_human_n}}; animal sounds kept out of noise {{dis_animal}} (bar 80% for each) | Partly: wind and human-made below 80% |
| Missing modalities: reliable analysis when audio, imagery or metadata is missing | Analyse tab | top-1 accuracy {{dis_top_all}} with every source, {{dis_top_nophoto}} with the photo missing, {{dis_top_nosound}} with the sound missing, {{dis_top_noplace}} with the place missing ({{dis_top_n}} test observations) | Met |
| Conflicting observations: resolve inconsistencies across sources | Analyse tab | {{conflicts_settled}} of the disagreements between sources end right or marked ambiguous | Met |
| Distribution shift: observations from unseen ecological environments | Evidence tab; logs/test_geo.csv, logs/test_temporal.csv | a Western Ghats strip kept out of training: fused macro-F1 {{strip_fused_f1}} over {{strip_species}} species, against {{fused_f1}} overall; a head trained only on recordings made before 2022 keeps {{temporal_ratio}} of the random-split head's macro-F1 | Partly: accuracy falls under shift |

## The 12th-hour mission: mandatory objectives

| Line | Where | Number | Status |
|---|---|---|---|
| A. Detect unfamiliar biological signatures | Unfamiliar and Discoveries tabs | held-out species flagged with an AUROC of {{heldout_auroc}} on {{test_heldout_obs}} test items | Met |
| A. Differentiate unknown species candidates from noise and unusual variations of known species | Discoveries tab | the noise detector decides first (rows above); a candidate's distance over a known species' radius flags a possible variant, with a precision of {{dis_var_prec}} on test (bar 0.60) | Partly: variant precision below 0.60 |
| A. Generate uncertainty and confidence scores | every entry and every answer | calibration error {{fused_ece}}; each entry carries its novelty, bootstrap stability and membership | Met |
| B. Automatically cluster similar unidentified observations | Discoveries tab | UMAP and HDBSCAN without names; NMI {{dis_nmi_v2}} against the hidden names (bar 0.50) | Met |
| B. Assign temporary identifiers such as UNKNOWN-001 | docs/UNKNOWN_REGISTRY.csv | {{dis_entries_v2}} entries, UNKNOWN-001 onwards | Met |
| B. Discover recurring signatures across recordings and images | Discoveries tab | each entry's recurrence (recordists or sites); {{dis_cross_v2}} of the observations with a sound entry and a photo entry agree across the two, with no names used | Met |
| C. Correlate evidence across recordings, camera-trap imagery and metadata | Analyse tab | joining sound, photo and place adds {{gain_points}} points of macro-F1 over the sound alone (permutation p {{gain_p}}) | Met |
| C. Maintain functionality when modalities are missing | Analyse tab | the missing-modality accuracies above | Met |
| C. Reassess previous predictions when new evidence arrives | Discoveries and Analyse tabs | {{dis_reassessed_v2}} first-batch candidates reassessed into an entry found later; sound-only answers corrected once the photo and place arrive {{dis_corrected}}, made wrong {{dis_made_wrong}} | Met |
| D. Rank unidentified observations by novelty, recurrence and reliability | Discoveries tab, Review queue | every entry's priority joins the three; the queue's top 5% holds the pool's other species at {{queue_lift_pool}} times their base rate | Met |
| D. Explainable evidence for each shortlisted discovery | docs/INVESTIGATION_REPORT.md | each entry's measures, nearest known species and three typical members; answers marked ambiguous are wrong {{ambig_ratio}} times as often as the rest | Met |
| D. Recommend observations for expert investigation | Review queue | three typical members per entry, ranked for an expert | Met |
| E. Integrate new patterns without retraining from scratch | Discoveries tab | each entry is added as a prototype and the known species' path is unchanged; new observations are re-identified to first-batch entries with a precision of {{dis_reid_v2}} (bar 0.80) | Partly: re-identification precision below 0.80 |
| E. Minimise degradation on known species | README, the before-and-after table | known species macro-F1 {{dis_f1_before}} before the update and {{dis_f1_after}} after (bar: a drop of 0.005 or less) | Met |

## The 12th-hour mission: deliverables

| Deliverable | Where | Status |
|---|---|---|
| Updated biodiversity intelligence platform | the app's Discoveries tab; R/cs_discover.R | Met |
| Unknown biological signature registry | docs/UNKNOWN_REGISTRY.csv, {{dis_entries_v2}} entries | Met |
| Interactive visualisation of the discovered clusters | Discoveries tab: every unfamiliar item in feature space, a click opens its entry | Met |
| Confidence and uncertainty analysis | each entry's novelty, stability and membership, and the distance-over-radius histogram with its cut | Met |
| Before-and-after performance comparison | README, the version 1 and version 2 table | Met |
| Automated scientific investigation report | docs/INVESTIGATION_REPORT.md, written by R/cs_discover.R | Met |

## Mission 02: problem statement and objective

| Line | Where | Number | Status |
|---|---|---|---|
| Recognise uncertainty | every answer | calibration error {{fused_ece}}; the plausible set holds the right species {{fused_coverage_pct}} of the time | Met |
| Distinguish environmental noise from biological signals | the noise detector | the noise rows above | Partly: wind and human-made below 80% |
| Correlate evidence across multiple data sources | Analyse tab | {{gain_points}} points of macro-F1 added by joining the sources | Met |
| Multimodal artificial intelligence | R/cs_eval.R | sound, photo and place joined; the numbers above | Met |
| Acoustic signal processing | R/cs_feats.R | band-pass, a CFAR call detector, log-mel and PCEN windows, each checked in the maths tests ({{tests_line}}); on {{cfar_clips}} real noise-only recordings the detector's false-alarm rate is {{cfar_rate}} a frame against its set {{cfar_set}} | Met |
| Self-supervised learning | R/cs_ssl.R | contrastive training (SimCLR, NT-Xent loss) on unlabelled windows before fine-tuning; logs/backbone_pick.csv and logs/ssl_resnet18_s2026.csv | Met |
| Open-set recognition | R/cs_heads.R | held-out species AUROC {{heldout_auroc}}; {{heldout_known_pct}} of held-out test items still get a known name | Partly: too many held-out items named |
| Unsupervised clustering | R/cs_triage.R, R/cs_discover.R | purity {{purity}}, NMI {{nmi}}, bootstrap stability {{stability}} | Partly: stability is low |
| Explainable AI | Review queue, Evidence tab | three named reasons on every queued flag; ambiguous answers wrong {{ambig_ratio}} times as often | Met |

## Mission 02: dataset environment

| Line | Where | Number | Status |
|---|---|---|---|
| Wildlife acoustic recordings | Xeno-canto through GBIF; docs/DATA_CARD.md | part of {{n_items}} real public items | Met |
| Camera-trap imagery | LILA ENA24 and Snapshot Kruger | {{n_camera_classes}} camera classes | Met |
| Acoustic signal features | R/cs_feats.R | MFCC, eco-acoustic indices and signal-to-noise ratio per recording | Met |
| Environmental noise recordings | ESC-50 | the noise rows above | Met |
| Species reference and taxonomic information | every item carries its GBIF Backbone key | {{n_known_species}} known and {{n_heldout_species}} held-out species | Met |
| Ecological and environmental metadata | R/cs_place.R, WorldClim 2.1 | habitat test AUC median {{habitat_median}}, lowest {{habitat_min}}, over {{habitat_n}} species | Met |
| Incomplete records | Analyse tab | the missing-modality accuracies above | Met |
| Inconsistent formats | R/cs_items.R; docs/DATA_CARD.md | every inconsistency counted and handled in logs/data_inconsistencies.csv; data tests in {{tests_line}} | Met |
| Unlabelled observations | R/cs_ssl.R, R/cs_triage.R | used for contrastive training and clustered without names | Met |
| Imbalanced species distributions | R/cs_nn.R | class-balanced sampling; the worst species is recalled {{worst_recall_pct}} of the time | Met |
| Misleading environmental signals | the noise detector; camera frames | empty camera frames told apart with an AUROC of {{kruger_empty_auroc}}; the noise rows above | Partly: wind and human-made below 80% |

## Mission 02: core technical requirements

| Line | Where | Number | Status |
|---|---|---|---|
| A. Process heterogeneous audio, image and tabular datasets | R/cs_items.R | {{n_items}} items from five public sources in one table | Met |
| A. Handle missing values, duplicates and inconsistent annotations | R/cs_items.R; docs/DATA_CARD.md | ENA24 near-duplicates grouped into one split; logs/data_audit.csv; data tests in {{tests_line}} | Met |
| A. Extract meaningful biological features | R/cs_feats.R, R/cs_pics.R | sound windows, ConvNeXt-Tiny picture embeddings, animal crops | Met |
| A. Integrate ecological information across independent sources | R/cs_place.R | WorldClim elevation and four climate values joined to every record with a place | Met |
| B. Identify known species through vocalisations and imagery | Species and Analyse tabs | macro-F1 {{fused_f1}} (95% CI {{fused_f1_lo}} to {{fused_f1_hi}}) on {{test_known_obs}} test observations of {{n_known_species}} species | Met |
| B. Detect overlapping biological signals and multiple animal observations | Sounds and Camera traps tabs | every call event found in a recording; every animal boxed in a frame (box AP {{finder_ap50}}); overlapping calls are not split into sources | Partly: no source separation |
| B. Separate environmental noise from meaningful acoustic signals | the noise detector | the noise rows above | Partly: wind and human-made below 80% |
| B. Handle low-quality, blurred and partially obstructed observations | Analyse tab | the worst-quality quarter keeps {{quartile_ratio}} of the best quarter's accuracy; camera frames are read from the animal's crop | Met |
| C. Combine acoustic, visual and ecological evidence | Analyse tab | {{gain_points}} points of macro-F1 added | Met |
| C. Resolve conflicting predictions across modalities | Analyse tab | {{conflicts_settled}} of the disagreements end right or marked ambiguous | Met |
| D. Extract representations from unlabelled observations | R/cs_ssl.R | contrastive training on unlabelled windows | Met |
| D. Discover recurring biological patterns | Discoveries tab | {{dis_entries_v2}} registry entries with their recurrence | Met |
| D. Maintain reliable predictions when modalities are unavailable | Analyse tab | the missing-modality accuracies above | Met |
| D. Cluster related unfamiliar acoustic and visual observations | Unfamiliar and Discoveries tabs | purity {{purity}}, NMI {{nmi}}, stability {{stability}} | Partly: stability is low |
| D. Assess the ecological plausibility of identified species | Map and Analyse tabs | the habitat model's test AUC median {{habitat_median}} | Met |
| D. Distinguish biological similarities from environmental artefacts | Unfamiliar tab | artefact against biological clusters, purity {{purity}} | Met |
| E. Distinguish known species, potentially unfamiliar observations, noise and false detections, and ambiguous observations | every answer | a four-way verdict (known, unfamiliar, ambiguous, noise), checked in the maths tests | Met |
| E. Avoid forcing unfamiliar observations into predefined species | Unfamiliar tab | an unfamiliar verdict is always open; still, {{heldout_known_pct}} of held-out test items get a known name (camera frames: held-out AUROC {{camera_heldout_auroc}}) | Partly: too many held-out items named |
| F. Analyse biodiversity distribution and unusual ecological patterns | Trends and Map tabs | monthly change points, Mann-Kendall trends with Holm correction, richness and Shannon diversity against a permutation band | Met |
| F. Evaluate species predictions using habitat and environmental information | Map and Analyse tabs | the habitat model's test AUC median {{habitat_median}} | Met |
| F. Generate confidence scores and evidence-based explanations | every answer, Review queue | calibration error {{fused_ece}}; three named reasons per flag | Met |
| F. Prioritise unusual observations for scientific investigation | Review queue | the queue's top 5% holds the pool's other species at {{queue_lift_pool}} times their base rate | Met |

## Mission 02: dashboard and evaluation criteria

The six dashboard items and the seven evaluation criteria each have their screen and their number in docs/CRITERIA_MAP.md. In short: species recognition macro-F1 {{fused_f1}}; unknown detection AUROC {{heldout_auroc}} with {{heldout_known_pct}} of held-out items still named (Partly); sources joined for {{gain_points}} points; noise and uncertainty as above (Partly for wind and human-made); clusters with NMI {{nmi}} and stability {{stability}} (Partly); three reasons on every flag; and the automated checks {{tests_line}}.
