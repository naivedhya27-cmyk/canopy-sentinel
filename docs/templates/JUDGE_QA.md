# Questions a judge may ask

Twenty-five questions with short answers; the last five are on the 12th-hour mission, The Uncharted Signal. Every number is read from the logs by R/cs_docs.R (the words are in docs/templates/JUDGE_QA.md). The README maps each of the mission's criteria to its measures.

**1. What does Canopy Sentinel do?**
It listens to forest recordings and looks at photos and camera-trap frames. It names the species it knows, with a calibrated confidence, and calls the rest unfamiliar instead of forcing a name. Unfamiliar observations go into one ranked review queue, each with three reasons.

**2. What did it learn from?**
{{n_items}} public records from five sources: Xeno-canto and iNaturalist for sounds and photos, ESC-50 for environmental noise, and LILA's ENA24 and Snapshot Kruger for camera traps. There are {{n_known_species}} known species and {{n_heldout_species}} held-out species that no model ever saw. Nothing is simulated.

**3. How accurate is it on species it knows?**
On {{test_known_obs}} test observations with a recording, read once, the joined answer has a macro-F1 of {{fused_f1}} (95% CI {{fused_f1_lo}} to {{fused_f1_hi}}). Five seeds give {{seeds_fused_lo}} to {{seeds_fused_hi}}. The species it does worst on is still recalled {{worst_recall_pct}} of the time. The {{po_n}} known test observations with a photo and no recording were left out of that reading; scored apart from the same saved answers, they reach a macro-F1 of {{po_f1}} over {{po_species}} species.

**4. How does it find species it has never seen?**
A novelty gate scores how far an observation sits from everything the models learned: a Mahalanobis distance on the sound network's features, and the max-logit for pictures. Each score was chosen on validation stand-ins and turned into a conformal p-value. On {{test_heldout_obs}} held-out test items, the gate flags held-out species with an AUROC of {{heldout_auroc}}.

**5. Why not threshold the softmax?**
We measured it after the test reading, and it does better than our gate. A plain max-softmax threshold flags held-out species with an AUROC of {{rep_msp_auroc}} against our gate's {{rep_ours_auroc}} (difference {{rep_msp_diff}}, 95% CI {{rep_msp_lo}} to {{rep_msp_hi}}), and on validation {{rep_msp_val}} against {{rep_ours_val}}. Our validation compared the gate only with the conformal score, which the gate does beat on test (AUROC {{rep_conf_diff}} higher, 95% CI {{rep_conf_lo}} to {{rep_conf_hi}}). At the same naming rate the two give about the same wrong names: {{rep_msp_wrong}} against {{rep_ours_wrong}} per 100. Switching now would be choosing on test, so the next model chooses between them on validation. Temperature scaling keeps the confidence honest either way (calibration error {{fused_ece}}). docs/REPORT.md has the full comparison.

**6. How are sound, photo and place joined?**
By weighted log-linear pooling, with the weights chosen on validation. Dempster's rule was the alternative and scored {{val_ds}} on validation, against {{val_fused}}. On test, joining adds {{gain_points}} points of macro-F1 over the sound alone on the same observations (permutation p {{gain_p}}).

**7. What if the sound and the photo disagree?**
The disagreement is measured and shown with the answer. Of the test observations where the sources disagree, {{conflicts_settled}} end either right or marked ambiguous.

**8. How does it cope with noisy recordings?**
A band-pass filter, a call detector that keeps the most active windows, and a PCEN channel that damps steady background noise. The worst-quality quarter of test recordings keeps {{quartile_ratio}} of the best quarter's accuracy. A noise detector routes pure noise away from the species answers.

**9. How do I know when to trust an answer?**
Each answer comes with a calibrated probability and a plausible set that held the right species {{fused_coverage_pct}} of the time on test, against a target of 95%. Answers marked ambiguous are wrong {{ambig_ratio}} times as often as the rest, so the label means something.

**10. What does it do with camera traps?**
An animal finder boxes the animals (box AP {{finder_ap50}} against ENA24's hand-drawn boxes) and counts them. Empty frames are told apart with an AUROC of {{kruger_empty_auroc}}, and vehicle triggers with {{camera_false_auroc}}. Naming the species in a frame is the weakest part: macro-F1 {{camera_f1}} over {{n_camera_classes}} classes.

**11. Does it work in the Western Ghats?**
No known-species training record comes from the Western Ghats strip, so the strip is a true outside test. On {{strip_n}} test recordings of {{strip_species}} known species there, the joined answer has a macro-F1 of {{strip_fused_f1}}. When it names a species there, it is right {{strip_fused_right_pct}} of the time.

**12. Does it hold up over time?**
A head trained only on recordings made before 2022 scores {{temporal_old}} on recordings made from 2023 on, against {{temporal_all}} for a head trained on the whole random split. On validation, {{why_size_share}} of that gap comes from the smaller training set. On the species heard before 2022, the gap to a same-size random draw is {{why_shared_gap}}.

**13. How are the unfamiliar observations grouped?**
UMAP and HDBSCAN on the sound network's features. The clusters tell recording artefacts from biological groups with a purity of {{purity}}, and match the hidden species with an NMI of {{nmi}}. Their stability is {{stability}}, below our bar.

**14. How does it decide what an expert should check first?**
A logistic score on six signals, fitted on calibration items, the way banks rank fraud alerts: no known species fits well, far from every known species, sources disagree, out of range for the place and month, poor recording, and part of a recurring unfamiliar group. Each observation shows its three strongest reasons. On test, the top 5% holds the pool's other species at {{queue_lift_pool}} times their base rate.

**15. What does it say about ecology and trends?**
A habitat forest gives each species' likelihood at a place and month: test AUC median {{habitat_median}}, lowest {{habitat_min}}, over {{habitat_n}} species. The Trends tab shows monthly activity change points (CUSUM), Mann-Kendall trends with Holm correction, richness and Shannon diversity against a permutation band, and camera-trap activity by hour of day.

**16. How fast is it?**
On {{speed_threads_words}}: median {{speed_sound_median}} s per recording, {{speed_photo_median}} s per photo and {{speed_camera_median}} s per camera frame, including the animal finder. On one thread a photo takes {{speed1_photo_median}} s and a camera frame {{speed1_camera_median}} s, over the 2 s bar. Both were timed on the build laptop, not on the free host.

**17. How do we know you did not tune on the test set?**
The analysis plan fixed the bars, splits and methods first. Every setting was chosen on validation or calibration. The test split is read once per frozen model, logged with the model's and the data's MD5 ({{n_test_reads}} readings so far), and a second reading is refused. Splits are drawn by recordist, observer or camera site, so no person or site sits on both sides.

**18. Can I check the numbers myself?**
Yes. Every number in the app, the README and these pages names its log, and `Rscript R/cs_build.R` rebuilds everything from the raw files. R/cs_tests.R runs the checks: {{tests_line}}.

**19. What does not work yet?**
The README lists every bar we missed. The biggest misses: {{heldout_known_pct}} of held-out items still get a known name, a plain softmax threshold flags held-out species better than our gate, and camera-trap species naming is weak. The review queue sits at its bar rather than clear of it: the app's own test reading gave a lift of {{queue_lift_design}} only because the rows it read hold none of the held-out species, which sit in their own split; read afterwards inside the same collections, its top 5% holds held-out species at 3.0 times their base rate (95% interval 1.5 to 5.1).

**20. What would you do next?**
Feed the review queue's answers back as labels, so the Western Ghats pool teaches the models its own species. Fine-tune the picture network on the camera frames instead of reading frozen features. Fit the queue on held-out stand-ins as well as on the pool, so it ranks every kind of unfamiliar observation.

**21. What did the 12th-hour mission add?**
A registry of unnamed signatures, UNKNOWN-001 onwards. It holds {{dis_entries_v2}} entries: {{dis_entries_b1_v2}} from the first batch and {{dis_entries_b2_v2}} from the new observations. Each entry carries its prototype, its matching radius, its bootstrap stability, its exemplars and its rank on novelty, recurrence and reliability. Each is shown as a potential discovery, never as a confirmed species.

**22. How is an unknown told from noise, and from a variant of a known species?**
The noise detector goes first. On test it sends {{dis_rain}} of rain and storms, {{dis_human}} of human-made sounds and {{dis_wind}} of wind to noise, and keeps {{dis_animal}} of animal sounds out of it. A candidate that sits close to a known species, at a cut set on validation and calibration, is flagged as a possible variant of that species instead of a new signature. That flag was right {{dis_var_prec}} of the time on {{dis_var_n}} test flags, below our 0.60 bar.

**23. How does it learn from new observations without retraining?**
The networks stay frozen. A new observation is matched to the registry's prototypes, inside each entry's radius; the rest are clustered again and get new ids. Known-species macro-F1 is {{dis_f1_before}} before the update and {{dis_f1_after}} after it, on {{dis_f1_n}} test observations. When the photo and the place arrive after the sound, {{dis_corrected}} of the sound-only answers are corrected and {{dis_made_wrong}} are made wrong.

**24. Did the 12th-hour bars hold?**
Partly. The new observations' entries match the hidden names with an NMI of {{dis_nmi_v2}}, over the 0.50 bar. Re-identification missed: of the test observations given a first-batch id, {{dis_reid_v2}} share that entry's majority name, against a 0.80 bar, and {{dis_pure_v2}} first-batch entries are at least 70% one name, against 60%. The entries mix farm-animal, pet and insect sounds, so an id does not yet pick out one kind of animal.

**25. Why are there two versions?**
Version 1's settings were fixed in the plan before any reading. Its test reading missed re-identification ({{dis_reid_v1}} on {{dis_reid_n_v1}} observations) and NMI ({{dis_nmi_v1}}). The plan's amendment 4 then chose version 2's settings on the first batch alone, with the train split's candidates as old and the validation and calibration candidates as new, and the test was read once more. Version 2 lifted NMI over the bar but lowered re-identification precision. Both readings are logged with their hashes, and the app shows both side by side.
