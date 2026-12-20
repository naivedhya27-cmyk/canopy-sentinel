## cs_docs.R - Canopy Sentinel documents from the records: the data card (sources, licences, counts by role and split, the species and camera-trap classes, what was left out and why) from the item table and the species plan; the results page (test readings, five-seed spread, time and place checks, validation choices, speed, tests, every bar not met) from the logs the steps wrote; the README's two marked blocks (the brief's eleven criteria against the test readings, and every bar not met) from the same logs; and the credits (datasets with their licences, the pretrained networks, every R package the code loads, with its version) from the item table and the code itself, so no count or number in them is typed by hand
## Use: Rscript R/cs_docs.R data | results | readme | fill | keys | credits | licences | all   [data=<dir>]   (keys: every {{key}} a template can use, with its number; fill:every docs/templates/*.md written to docs/ with each {{key}} replaced by its number from the logs; licences: each licence's whole text into licences/ from its own site, needs the network once, and docs/LICENCES.md)
## Not: the words of the README, the model cards and the judge questions - those are written by hand; only their numbers come from here
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "all"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); DOC <- file.path(ROOT, "docs")
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
fmt <- function(x) formatC(x, format = "d", big.mark = ",")
and_list <- function(x) if (length(x) <= 1) x else paste0(paste(head(x, -1), collapse = ", "), " and ", tail(x, 1))
place <- function(s) tools::toTitleCase(gsub("_", " ", s))
md_table <- function(D) { D <- as.data.frame(D); h <- paste0("| ", paste(names(D), collapse = " | "), " |"); s <- paste0("|", paste(rep("---", ncol(D)), collapse = "|"), "|")
  b <- apply(D, 1, function(r) paste0("| ", paste(r, collapse = " | "), " |")); c(h, s, b) }
big <- function(D) D[, lapply(.SD, function(v) if (is.numeric(v)) fmt(v) else v)]
## licence names as people read them: the Creative Commons links and short codes become "CC BY-NC-SA 4.0", "CC0 1.0", "CC BY"; ESC-50's own licence over every clip is named once, apart
ESC0 <- "CC BY-NC 3.0 (ESC-50); source clip "
lic_name <- function(x) { y <- sub(ESC0, "", x, fixed = TRUE)
  cc <- grepl("creativecommons.org/licenses/", y); y[cc] <- sub("^.*/licenses/([a-z-]+)/([0-9.]+)/?$", "CC \\U\\1\\E \\2", y[cc], perl = TRUE)
  pd <- grepl("creativecommons.org/publicdomain/zero/", y); y[pd] <- sub("^.*/zero/([0-9.]+)/?$", "CC0 \\1", y[pd])
  lo <- grepl("^(cc|CC)[-0]", y) & !cc & !pd; y[lo] <- sub("SAMPLING+", "Sampling+", sub("^CC-", "CC ", toupper(y[lo])), fixed = TRUE); y }
SRC <- data.table(source = c("xeno-canto", "inaturalist", "esc50", "ena24", "kruger"),
                  short = c("Xeno-canto", "iNaturalist", "ESC-50", "ENA24", "Kruger"),
                  name = c("Xeno-canto bird sound recordings (through GBIF)", "iNaturalist research-grade observations", "ESC-50 environmental sounds", "LILA ENA24-detection camera-trap images", "LILA Snapshot Kruger, season 1"),
                  where = c("https://xeno-canto.org, records read through https://www.gbif.org", "https://www.inaturalist.org", "https://github.com/karolpiczak/ESC-50", "https://lila.science/datasets/ena24detection", "https://lila.science/datasets/snapshot-kruger"))
SHORT <- setNames(SRC$short, SRC$source); CAMS <- c("ena24", "kruger")
I <- fread(file.path(DATA, "items", "items.csv")); U <- I[role != "unused"]; U[, lic := lic_name(licence)]
SP <- fread(file.path(DATA, "meta", "species_plan.csv"))

if (verb %in% c("data", "all")) {
  L <- c("# Data card", "",
         "Every item is a real public record: bird and animal sound recordings, wildlife photos and camera-trap frames, with environmental noise for the noise tests. Nothing is simulated. This card is written by R/cs_docs.R from the item table (data/items/items.csv) and the species plan (data/meta/species_plan.csv); the rules behind it are in docs/ANALYSIS_PLAN version 9.0.md, sections 1 and 2.", "",
         "## Sources", "")
  S <- U[, .(items = .N, used = sum(role != "excluded")), by = source]
  lic <- U[, .N, by = .(source, lic)][order(source, -N)]
  topl <- lic[, .(licences = paste0(if (.BY$source == "esc50") "ESC-50 itself: CC BY-NC 3.0; its source clips: " else "",
                                    paste(sprintf("%s (%s)", head(lic, 4), fmt(head(N, 4))), collapse = ", "), if (.N > 4) sprintf(", and %d more", .N - 4L) else "")), by = source]
  T1 <- merge(SRC, merge(S, topl, by = "source"), by = "source")[match(SRC$source, source)]
  nd <- U[grepl("(^|[- ])ND([- ]|$)", lic), .N]; esc_unused <- I[role == "unused", .N]
  L <- c(L, md_table(T1[, .(Source = name, Items = fmt(items), `Used (not left out)` = fmt(used), `Most common licences (items)` = licences, Where = where)]), "",
         paste("Each item keeps its own licence, rights holder and page link in the item table, and the app shows them beside every observation.",
               if (nd == 0) "No item carries a no-derivatives licence term." else sprintf("%s items carry a no-derivatives licence term.", fmt(nd)),
               sprintf("The other %s ESC-50 clips belong to categories outside the roles below and are not used.", fmt(esc_unused))), "",
         "## Roles", "")
  nK <- SP[role == "known", .N]; H <- SP[role == "heldout"][order(stratum, species)]
  hc <- file.path(DATA, "items", "heldout_camera_classes.txt"); hcl <- if (file.exists(hc)) readLines(hc, warn = FALSE) else character()
  CC <- U[source %in% CAMS & role == "known", .N, by = .(source, label)][order(match(source, CAMS), -N)]
  L <- c(L, sprintf("- known: one of the %d known species, or one of the %d camera-trap classes in the table further down.", nK, nrow(CC)),
         sprintf("- heldout: one of the %d held-out species or %d held-out camera-trap classes. They never enter training, validation, calibration or any threshold, and are read once, in the test reading.", nrow(H), length(hcl)),
         "- unlabelled: the unlabelled pool. Its names are hidden from every model.",
         "- noise and unfamiliar_bio: ESC-50 environmental noise, and ESC-50 animals that are none of the known species.",
         "- possibly_known: ESC-50 crow and chirping-bird clips, which may hold a known species; they are scored apart and never counted as unfamiliar.",
         "- empty and false_trigger: camera frames with no animal (Kruger), and frames triggered by a vehicle (ENA24).",
         "- excluded: left out, with the reason further down.", "")
  R <- dcast(U[, .N, by = .(source, role)], role ~ source, value.var = "N", fill = 0)
  setcolorder(R, c("role", intersect(SRC$source, names(R)))); R[, Total := rowSums(.SD), .SDcols = -1]
  setnames(R, c("role", intersect(SRC$source, names(R))), c("Role", SHORT[intersect(SRC$source, names(R))]))
  L <- c(L, md_table(big(R)), "", "## Splits", "",
         "No recordist, observer or camera-site group sits in two splits (R/cs_tests.R checks it): each group's split comes from the MD5 hash of its name, train below 0.50, validation 0.50 to 0.60, calibration 0.60 to 0.80, test 0.80 and above. ESC-50 keeps its own five folds: folds 1 and 2 train, 3 validation, 4 calibration, 5 test. Held-out items have a split of their own.", "")
  P <- dcast(U[role != "excluded", .N, by = .(split, role)], role ~ split, value.var = "N", fill = 0)
  sp <- intersect(c("train", "val", "cal", "test", "heldout", "pending"), names(P)); setcolorder(P, c("role", sp))
  setnames(P, c("role", sp), c("Role", c(train = "Train", val = "Validation", cal = "Calibration", test = "Test", heldout = "Held out", pending = "Pending")[sp]))
  K <- SP[role == "known"]; nwg <- K[stratum == "western_ghats", .N]; oth <- place(sort(unique(K[stratum != "western_ghats", stratum])))
  kin <- U[role == "known" & wg %in% TRUE, .N]
  L <- c(L, md_table(big(P)), "", "## Known species", "",
         paste(sprintf("%d of the %d known species are Western Ghats birds; the other %d come from %s (data/meta/species_plan.csv).", nwg, nrow(K), nrow(K) - nwg, and_list(oth)),
               if (kin == 0) "No known item was recorded or photographed inside the Western Ghats strip: the models learn every known species from records made elsewhere, and the strip's own records are the unlabelled local case."
               else sprintf("%s known items lie inside the Western Ghats strip.", fmt(kin))), "")
  cnt <- U[role == "known" & !is.na(label), .(sound = sum(modality == "sound"), photos = sum(modality == "picture")), by = .(label)]
  K <- merge(K, cnt, by.x = "species", by.y = "label", all.x = TRUE)[order(stratum, species)]
  L <- c(L, md_table(K[, .(Species = paste0("*", species, "*"), `Common name` = common, Group = class, Region = place(stratum), `Sound items` = fmt(fcoalesce(sound, 0L)), Photos = fmt(fcoalesce(photos, 0L)))]), "",
         "## Camera-trap classes", "",
         sprintf("Frames per class in the known role. Besides these, %s Kruger frames hold no animal and %s ENA24 frames were triggered by a vehicle.", fmt(U[role == "empty", .N]), fmt(U[role == "false_trigger", .N])), "",
         md_table(CC[, .(Class = sub("^(ena24|kruger) ", "", label), Set = SHORT[source], Frames = fmt(N))]), "",
         "## Held-out species and camera-trap classes", "",
         sprintf("The %d held-out species (never trained on): %s.", nrow(H), and_list(sprintf("*%s* (%s)", H$species, H$common))), "",
         if (length(hcl)) c(sprintf("The %d held-out camera-trap classes: %s.", length(hcl), and_list(sprintf("%s (%s)", sub("^(ena24|kruger) ", "", hcl), SHORT[sub("^(ena24|kruger) .*$", "\\1", hcl)]))), "") else character())
  W <-U[role == "unlabelled", .N, by = .(source, part = fifelse(wg %in% TRUE, "inside the Western Ghats strip", "outside the strip"))][order(-N)]
  more <- file.exists(file.path(DATA, "meta", "xc_more_get.csv")); out_strip <- U[role == "unlabelled" & !(wg %in% TRUE), .N]
  L <- c(L, "## Unlabelled pool", "", md_table(W[, .(Source = SHORT[source], Part = part, Items = fmt(N))]), "",
         paste("Its names are hidden from every model. They are read only on validation items, to pick the novelty score and to check the review queue; on calibration items, to fit the review queue's target; and to score the clusters.",
               if (!more && out_strip == 0) "The wider South Asian part that the plan adds from its own list (section 1.2, data/meta/xc_more_get.csv) is not in it: that list was never fetched, so the pool is the strip alone, and the validation stand-ins all come from inside the strip." else ""), "")
  ## the audit's own lists when R/cs_items.R audit has written them: every row left out or never read with its reason, and every stated rule with its count
  LOF <- file.path(ROOT, "logs", "data_left_out.csv"); AUF <- file.path(ROOT, "logs", "data_audit.csv"); INF <- file.path(ROOT, "logs", "data_inconsistencies.csv")
  if (file.exists(LOF)) { LX <- fread(LOF); X <- LX[role != "unused", .N, by = .(why = fcoalesce(reason, "no logged reason"))][order(-N)]
  } else { X <- U[role == "excluded", .N, by = .(why = sub("^same bytes as .*$", "the same file content as an item kept (the Xeno-canto copy is kept first)", fcoalesce(why_out, "left out by the plan's rules")))][, .(N = sum(N)), by = why][order(-N)]
    nod <- U[role != "excluded" & !(on_disk %in% TRUE), .N]; if (nod) X <- rbind(X, data.table(why = "the file could not be fetched (the row stays in the table and is never read)", N = nod)) }
  L <- c(L, "## Left out, and why", "", md_table(X[, .(Reason = why, Items = fmt(N))]), "")
  if (file.exists(AUF) && file.exists(LOF)) { AU <- fread(AUF); IN <- if (file.exists(INF)) fread(INF) else data.table(kind = character())
    mv <- AU[step == "missing value"]; un <- mv[grepl("no stated rule covers it", rule), sum(count)]
    L <- c(L, "## Audit: every rule and its count", "",
           sprintf("R/cs_items.R audit writes one log tying every stated rule to its count (logs/data_audit.csv, %d rules), lists every inconsistency it finds one row each (logs/data_inconsistencies.csv, %s rows: duplicate keys, shared bytes, near-copy pictures, joined groups, names reconciled to the GBIF Backbone, synonyms) and every row left out or never read with its reason (logs/data_left_out.csv, %s rows, %s without a reason). Every missing value in every column of the item table falls under a stated rule: %s missing values in %d columns, %s that no rule covers (rules %s to %s of the log, each with its handling). The other rules, counted on the same item table (MD5 %s):",
                   nrow(AU), fmt(nrow(IN)), fmt(nrow(LX)), fmt(LX[is.na(reason) | !nzchar(reason), .N]), fmt(sum(mv$count)), uniqueN(sub(" missing.*$", "", mv$rule)), fmt(un), mv$id[1], mv$id[nrow(mv)], AU$items_md5[1]), "",
           md_table(AU[step != "missing value", .(Rule = id, Step = step, What = rule, Count = fmt(count), Unit = unit, Handling = handling)]), "") }
  L <- c(L,
         "## People", "",
         sprintf("Recordists, observers and photographers appear only as each record's rights holder (%s distinct names), for credit and to keep each person's records in one split. iNaturalist points the observer chose to obscure are used as given and flagged (%s items). Beyond each record's own place, date and page link, nothing about any person is kept.",
                 fmt(uniqueN(U$rightsholder)), fmt(sum(U$obscured %in% TRUE))), "")
  writeLines(L, file.path(DOC, "DATA_CARD.md"), useBytes = TRUE); say("DATA_CARD.md: %d lines (%s items, %d sources)", length(L), fmt(nrow(U)), nrow(T1))
  say("  facts: known items not on disk %d; pool items outside the strip %d; camera classes %d; unused ESC-50 %d", U[role == "known" & !(on_disk %in% TRUE), .N], U[role == "unlabelled" & !(wg %in% TRUE), .N], nrow(CC), esc_unused)
}

## every number read from the log the step wrote, its file named beside it; the frozen tags are the ones the app ships (R/cs_build.R)
LG <- file.path(ROOT, "logs"); rel <- function(f) sub(paste0("^", ROOT, "/"), "", f)
f3 <- function(x) ifelse(is.na(x), "", formatC(as.numeric(x), format = "f", digits = 3))
SND <- "tune_resnet18_ssl_s2026"; ST <- paste0("sound_tune_", SND, "_s2026"); PT <- "photo_crops_0_1_both_s2026"; CT <- "camera_crops_0_3_both_s2026"
FT <- sprintf("fused_%s_%s_s2026", ST, PT); CL <- sprintf("clusters_%s_tune_%s", FT, SND); QT <- sprintf("queue_%s_%s_s2026_cl", ST, PT)
## the live path's last timed run, warm-up left out
last_speed <- function() { lt <- file.path(LG, "latency.csv"); if (!file.exists(lt)) return(NULL); Lt <- fread(lt)[!(warm_up %in% TRUE)]; Lt[, .SD[time == max(time)], by = threads] }   # the last timed run on each thread count
## every bar not met: the test readings, the five-seed summaries, the live path's speed and the animal finder
bars_missed <- function() {
  fs <- c(file.path(LG, paste0("test_", c(FT, CT, QT), ".csv")), file.path(LG, c("test_temporal.csv", "test_geo.csv")))
  miss <- rbindlist(lapply(fs[file.exists(fs)], function(f) { D <- fread(f); if (!("pass" %in% names(D))) return(NULL); D[pass %in% FALSE, .(Measure = metric, Estimate = f3(est), Bar = bar, Source = rel(f))] }))
  sf <- file.path(LG, c(sprintf("test_seeds_fused_sound_tune_%s_sx_photo_crops_0_1_both_sx_sx.csv", SND), "test_seeds_camera_crops_0_3_both_sx.csv"))
  miss <- rbind(miss, rbindlist(lapply(sf[file.exists(sf)], function(f) fread(f)[pass %in% FALSE, .(Measure = paste(metric, "(five seeds)"), Estimate = sprintf("mean %s, SD %s, %s to %s", f3(mean), f3(sd), f3(lowest), f3(highest)), Bar = bar, Source = rel(f))])), fill = TRUE)
  Wl <- last_speed()
  if (!is.null(Wl) && nrow(Wl)) miss <- rbind(miss, Wl[, .(hi = max(secs)), by = .(kind, threads)][hi > 2, .(Measure = sprintf("live path, %s, slowest timed observation on %s CPU thread%s (s)", kind, threads, fifelse(threads == 1, "", "s")),
                                                                                                       Estimate = f3(hi), Bar = "2 s or less", Source = rel(file.path(LG, "latency.csv")))], fill = TRUE)
  de <- file.path(LG, "dets_eval.csv")
  if (file.exists(de)) { Dd <- fread(de)[split == "test" & !is.na(box_ap50)]
    if (nrow(Dd) && Dd$box_ap50[nrow(Dd)] < 0.50) miss <- rbind(miss, data.table(Measure = "animal finder, box AP at IoU 0.5", Estimate = f3(Dd$box_ap50[nrow(Dd)]), Bar = ">= 0.50", Source = rel(de)), fill = TRUE) }
  miss }
## the numbers the hand-written pages quote, each read from its log, keyed for the {{key}} marks in docs/templates
dict <- function() {
  d <- list(); put <- function(k, v) d[[k]] <<- as.character(v)
  rdl <- function(f) { f <- file.path(LG, f); if (file.exists(f)) fread(f) else NULL }
  g <- function(D, m, col = "est", pre = FALSE) { if (is.null(D)) return(NA_real_); r <- D[if (pre) startsWith(metric, m) else metric == m]; if (!nrow(r)) NA_real_ else as.numeric(r[[col]][1]) }
  pc <- function(x) if (is.na(x)) "" else sprintf("%.0f%%", 100 * x)
  Tf <- rdl(paste0("test_", FT, ".csv")); Tc <- rdl(paste0("test_", CT, ".csv")); Tq <- rdl(paste0("test_", QT, ".csv")); Tg <- rdl("test_geo.csv"); Tt <- rdl("test_temporal.csv")
  for (x in list(c("fused_f1", "fused macro-F1"), c("sound_alone", "alone macro-F1, sound"), c("photo_alone", "alone macro-F1, photo"), c("place_alone", "alone macro-F1, place"),
                 c("photo_removed", "accuracy with photo removed / full"), c("sound_removed", "accuracy with sound removed / full"), c("conflicts_settled", "cross-modal conflicts settled (right or ambiguous)"),
                 c("fused_ece", "expected calibration error"), c("fused_coverage", "conformal coverage"), c("heldout_auroc", "held-out species flagged, AUROC"),
                 c("heldout_fpr95", "held-out species, FPR at 95% TPR"), c("heldout_known", "held-out items given a known label"), c("worst_recall", "worst known-species recall"),
                 c("known_unfam", "known items called unfamiliar (about 0.05 by design)"), c("quartile_ratio", "worst-quality quartile accuracy / best"), c("grade_ratio", "grade D and E accuracy / grade A")))
    put(x[1], f3(g(Tf, x[2])))
  put("fused_f1_lo", f3(g(Tf, "fused macro-F1", "lo"))); put("fused_f1_hi", f3(g(Tf, "fused macro-F1", "hi"))); put("heldout_known_pct", pc(g(Tf, "held-out items given a known label")))
  put("worst_recall_pct", pc(g(Tf, "worst known-species recall"))); put("fused_coverage_pct", pc(g(Tf, "conformal coverage")))
  put("strip_fused_right_pct", pc(g(Tg, "Western Ghats strip, fused right among those named", pre = TRUE)))
  put("gain_points", sprintf("%.1f", g(Tf, "fusion gain over sound alone (paired), points"))); put("gain_p", formatC(g(Tf, "fusion gain permutation p"), format = "g", digits = 2))
  put("ambig_ratio", sprintf("%.1f", g(Tf, "ambiguous error rate / rest"))); put("test_known_obs", fmt(g(Tf, "fused macro-F1", "n"))); put("test_heldout_obs", fmt(g(Tf, "held-out species flagged, AUROC", "n")))
  for (x in list(c("camera_f1", "camera macro-F1"), c("camera_heldout_auroc", "held-out camera classes flagged, AUROC"), c("camera_false_auroc", "false triggers against animal frames, AUROC"),
                 c("camera_ece", "expected calibration error"), c("camera_coverage", "conformal coverage"), c("camera_noise_precision", "frames called noise, precision"),
                 c("camera_heldout_known", "held-out frames given a known label"))) put(x[1], f3(g(Tc, x[2])))
  put("camera_known_frames", fmt(g(Tc, "camera macro-F1", "n"))); put("camera_heldout_frames", fmt(g(Tc, "held-out camera classes flagged, AUROC", "n")))
  for (x in list(c("queue_lift_design", "queue top 5% unfamiliar rate / base rate (design roles)"), c("queue_lift_pool", "queue top 5% unfamiliar rate / base rate (with the pool's other species)"),
                 c("nmi", "clusters NMI (test)"), c("ari", "clusters ARI (test)"), c("purity", "artefact against biological clusters, purity"), c("stability", "cluster stability (bootstrap Jaccard)"))) put(x[1], f3(g(Tq, x[2])))
  for (x in list(c("strip_sound_f1", "Western Ghats strip, sound macro-F1"), c("strip_photo_f1", "Western Ghats strip, photo macro-F1"), c("strip_fused_f1", "Western Ghats strip, fused macro-F1"),
                 c("strip_fused_right", "Western Ghats strip, fused right among those named"), c("strip_fused_named", "Western Ghats strip, fused named known"))) put(x[1], f3(g(Tg, x[2], pre = TRUE)))
  put("strip_n", fmt(g(Tg, "Western Ghats strip, fused macro-F1", "n", pre = TRUE)))
  if (!is.null(Tg)) put("strip_species", sub("^.*\\(([0-9]+) species\\).*$", "\\1", Tg[startsWith(metric, "Western Ghats strip, fused macro-F1"), metric][1]))
  put("temporal_old", f3(g(Tt, "macro-F1, head trained on recordings made before 2022"))); put("temporal_all", f3(g(Tt, "macro-F1, head trained on the whole random training split")))
  put("temporal_ratio", f3(g(Tt, "before-2022 head against the random-split head"))); put("temporal_n", fmt(g(Tt, "before-2022 head against the random-split head", "n")))
  tw <- rdl("temporal_why.csv")
  if (!is.null(tw)) { S <- tw[, .(a = mean(f1_all), s = mean(f1_shared)), by = head]; b <- S[head == "made before 2022"]; dd <- S[head == "random draw of the same size"]; w <- S[head == "whole random training split"]
    if (nrow(b) && nrow(dd) && nrow(w)) { put("why_size_share", sprintf("%.0f%%", 100 * (w$a - dd$a) / (w$a - b$a))); put("why_shared_gap", f3(dd$s - b$s)) } }
  H <- rdl("habitat_test.csv"); if (!is.null(H)) { put("habitat_n", nrow(H)); put("habitat_median", f3(median(H$test_auc))); put("habitat_min", f3(min(H$test_auc))) }
  De <- rdl("dets_eval.csv")
  if (!is.null(De)) { d1 <- De[split == "test" & !is.na(box_ap50)]; if (nrow(d1)) { put("finder_ap50", f3(d1$box_ap50[nrow(d1)])); put("kruger_empty_auroc", f3(d1$kruger_empty_auroc[nrow(d1)])) } }
  Wl <- last_speed()
  if (!is.null(Wl) && nrow(Wl)) { for (k in unique(Wl$kind)) { put(paste0("speed_", k, "_median"), sprintf("%.2f", median(Wl[kind == k, secs]))); put(paste0("speed_", k, "_max"), sprintf("%.2f", max(Wl[kind == k, secs]))) }
    put("speed_threads", Wl$threads[1]); nw <- c("one", "two", "three", "four")[Wl$threads[1]]
    put("speed_threads_words", sprintf("%s CPU thread%s", if (is.na(nw)) Wl$threads[1] else nw, if (Wl$threads[1] == 1) "" else "s")) }
  E <- rdl("ensemble_decision.csv"); if (!is.null(E)) { E <- E[.N]; put("ens_one", f3(E$val_macro_f1_one)); put("ens_five", f3(E$val_macro_f1_five)); put("ens_max_s", sprintf("%.2f", E$sound_max_s)) }
  S5 <- rdl(sprintf("test_seeds_fused_sound_tune_%s_sx_photo_crops_0_1_both_sx_sx.csv", SND)); if (!is.null(S5)) { r <- S5[metric == "fused macro-F1"]; if (nrow(r)) { put("seeds_fused_lo", f3(r$lowest)); put("seeds_fused_hi", f3(r$highest)) } }
  C5 <- rdl("test_seeds_camera_crops_0_3_both_sx.csv"); if (!is.null(C5)) { r <- C5[metric == "camera macro-F1"]; if (nrow(r)) { put("seeds_camera_lo", f3(r$lowest)); put("seeds_camera_hi", f3(r$highest)) } }
  Fu <- rdl("fusion.csv"); if (!is.null(Fu)) { Fu <- Fu[tag == FT]; if (nrow(Fu)) { Fu <- Fu[.N]; put("val_fused", f3(Fu$val_f1_fused)); put("val_ds", f3(Fu$val_f1_ds)); put("val_noplace", f3(Fu$val_f1_noplace)) } }
  Hd <- rdl("heads.csv")
  if (!is.null(Hd)) { Hd <- Hd[tag %in% c(ST, PT, CT)][, .SD[.N], by = tag]
    for (j in 1:3) { r <- Hd[tag == c(ST, PT, CT)[j]]; k <- c("sound", "photo", "camera")[j]; if (nrow(r)) { put(paste0("val_", k, "_f1"), f3(r$val_macro_f1)); put(paste0("nov_", k), r$nov_score) } } }
  Ts <- rdl("tests.csv"); if (!is.null(Ts)) { Ts <- Ts[only != "all", .SD[.N], by = only]; put("tests_line", paste(sprintf("%s %d of %d", Ts$only, Ts$pass, Ts$tests), collapse = ", ")) }
  CF <- rdl("cfar_noise_runs.csv"); if (!is.null(CF) && nrow(CF)) { cf <- CF[.N]; put("cfar_set", sprintf("%.2f", cf$set_rate)); put("cfar_rate", sprintf("%.4f", cf$rate)); put("cfar_hi", sprintf("%.4f", cf$hi))
    put("cfar_clips", fmt(cf$clips)); put("cfar_frames", fmt(cf$frames)); put("cfar_worst", cf$worst_noise); put("cfar_worst_hi", sprintf("%.4f", cf$worst_hi)); put("cfar_shift", sprintf("%.5f", cf$max_level_shift)) }
  MC <- rdl("mission_checks.csv"); if (!is.null(MC) && nrow(MC)) { for (j in seq_len(nrow(MC))) { put(sprintf("mc%d", j), MC$detail[j]); put(sprintf("mc%d_status", j), if (MC$status[j] == "pass") "Met" else "Not met") }; put("mc_line", sprintf("%d of %d", sum(MC$status == "pass"), nrow(MC))) }
  AE <- rdl("ask_eval_runs.csv"); if (!is.null(AE) && nrow(AE)) { AE <- AE[questions == max(questions), .SD[.N], by = writer]
    for (w in AE$writer) { a <- AE[writer == w]; put(paste0("ask_", w, "_model"), a$model); put(paste0("ask_", w, "_n"), a$questions); put(paste0("ask_", w, "_kept"), f3(a$numbers_kept))
      put(paste0("ask_", w, "_all"), f3(a$all_numbers_kept)); put(paste0("ask_", w, "_declined"), f3(a$declined)); put(paste0("ask_", w, "_secs"), sprintf("%.2f", a$median_secs)) } }
  TR <- rdl("test_reads.csv"); if (!is.null(TR)) put("n_test_reads", nrow(TR))
  ## the report's plain baselines, the photo-only observations and the speed on one thread (R/cs_report.R, logs/latency.csv)
  Rb <- rdl("report_baselines.csv")
  if (!is.null(Rb)) { gb <- function(b, m) Rb[baseline == b & measure == m][1]
    ra <- gb("max-softmax threshold", "held-out species flagged, AUROC"); if (!is.na(ra$ours)) { put("rep_ours_auroc", f3(ra$ours)); put("rep_msp_auroc", f3(ra$base)); put("rep_msp_diff", f3(ra$diff)); put("rep_msp_lo", f3(ra$lo)); put("rep_msp_hi", f3(ra$hi)) }
    rv <- gb("max-softmax threshold", "validation: unfamiliar pool species flagged, AUROC"); if (!is.na(rv$ours)) { put("rep_ours_val", f3(rv$ours)); put("rep_msp_val", f3(rv$base)) }
    rw <- Rb[grepl("^max-softmax threshold \\(", baseline) & grepl("^wrong names per 100", measure)][1]; if (!is.na(rw$ours)) { put("rep_ours_wrong", sprintf("%.1f", rw$ours)); put("rep_msp_wrong", sprintf("%.1f", rw$base)) }
    rk <- gb("conformal set alone", "held-out species flagged, AUROC"); if (!is.na(rk$ours)) { put("rep_conf_diff", f3(rk$diff)); put("rep_conf_lo", f3(rk$lo)); put("rep_conf_hi", f3(rk$hi)) } }
  Po <- rdl("report_photo_only.csv"); if (!is.null(Po)) { Po <- Po[.N]; put("po_n", Po$n_photo_only); put("po_f1", f3(Po$macro_f1)); put("po_species", Po$species) }
  L1 <- rdl("latency.csv"); if (!is.null(L1)) { L1 <- L1[threads == 1 & !(warm_up %in% TRUE)]; if (nrow(L1)) { L1 <- L1[time == max(time)]; for (k1 in unique(L1$kind)) put(paste0("speed1_", k1, "_median"), sprintf("%.2f", median(L1[kind == k1, secs]))) } }
  ## the 12th-hour discovery measures (docs/PLAN_12TH_HOUR.md), from the app's copies: version 1 fixed by the plan, version 2 chosen on batch 1 alone (amendment 4)
  AD <- file.path(ROOT, "app", "data"); rda <- function(f) { f <- file.path(AD, f); if (file.exists(f)) fread(f) else NULL }
  for (v in c("v1", "v2")) { Dm <- rda(sprintf("discover_metrics_%s.csv", v)); if (is.null(Dm)) next
    gd <- function(m, col = "est") g(Dm, m, col, pre = TRUE); k <- function(x) paste0("dis_", x, "_", v)
    put(k("reid"), f3(gd("re-identification precision"))); put(k("reid_n"), fmt(gd("re-identification precision", "n"))); put(k("recall"), f3(gd("re-identification recall")))
    pn <- gd("batch-1 entries whose members", "n"); put(k("pure"), sprintf("%d of %d", as.integer(round(gd("batch-1 entries whose members") * pn)), as.integer(pn)))
    put(k("nmi"), f3(gd("entries found in batch 2: NMI"))); put(k("nmi_n"), fmt(gd("entries found in batch 2: NMI", "n")))
    put(k("cross"), f3(gd("cross-modal:"))); put(k("cross_n"), fmt(gd("cross-modal:", "n")))
    put(k("reassessed"), sprintf("%d of %d", as.integer(gd("batch-1 candidates reassessed")), as.integer(gd("batch-1 candidates reassessed", "n"))))
    Rg <- if (v == "v1") rda("registry_v1.csv") else { r2 <- rda("registry_v2.csv"); if (is.null(r2)) rda("registry.csv") else r2 }
    if (!is.null(Rg)) { put(k("entries"), nrow(Rg)); put(k("entries_b1"), Rg[found_in == 1, .N]); put(k("entries_b2"), Rg[found_in == 2, .N]) } }
  Dm <- rda("discover_metrics_v2.csv"); if (is.null(Dm)) Dm <- rda("discover_metrics.csv")
  if (!is.null(Dm)) { gd <- function(m, col = "est") g(Dm, m, col, pre = TRUE)
    put("dis_var_prec", f3(gd("variant flag precision"))); put("dis_var_n", fmt(gd("variant flag precision", "n"))); put("dis_var_recall", pc(gd("variant flag recall")))
    put("dis_f1_before", f3(gd("known species, named-species macro-F1 before"))); put("dis_f1_after", f3(gd("known species, named-species macro-F1 after"))); put("dis_f1_n", fmt(gd("known species, named-species macro-F1 after", "n")))
    for (x in list(c("dis_wind", "wind routed"), c("dis_rain", "rain and storms routed"), c("dis_human", "human-made routed"), c("dis_animal", "animal sounds kept out"))) { put(x[1], pc(gd(x[2]))); put(paste0(x[1], "_n"), fmt(gd(x[2], "n"))) }
    for (x in list(c("dis_top_all", "top-1 accuracy with every source"), c("dis_top_nophoto", "top-1 accuracy with the photo missing"), c("dis_top_nosound", "top-1 accuracy with the sound missing"),
                   c("dis_top_noplace", "top-1 accuracy with the place missing"), c("dis_top_sound", "top-1 accuracy with the sound alone"))) put(x[1], f3(gd(x[2])))
    put("dis_top_n", fmt(gd("top-1 accuracy with every source", "n")))
    put("dis_corrected", pc(gd("new evidence: sound-only answers corrected"))); put("dis_made_wrong", sprintf("%.1f%%", 100 * gd("new evidence: sound-only answers made wrong"))) }
  put("n_items", fmt(nrow(U))); put("n_known_species", SP[role == "known", .N]); put("n_heldout_species", SP[role == "heldout", .N]); put("n_camera_classes", U[source %in% CAMS & role == "known", uniqueN(label)])
  unlist(d) }

if (verb %in% c("results", "all")) {
  src <- function(f) c("", sprintf("Source: %s", rel(f)), "")
  mt <- function(f) { if (!file.exists(f)) return(c("Not read yet.", "")); D <- fread(f)
    for (c in c("lo", "hi", "n")) if (!(c %in% names(D))) D[, (c) := NA]
    D <- D[, .(Measure = metric, Estimate = f3(est), `95% CI` = fifelse(is.na(lo), "", paste(f3(lo), "to", f3(hi))), Bar = fcoalesce(as.character(bar), ""),
               Met = fcase(pass %in% TRUE, "yes", pass %in% FALSE, "no", default = ""), n = fifelse(is.na(n), "", fmt(as.integer(n))))]
    c(md_table(D), src(f)) }
  st <- function(f) { if (!file.exists(f)) return(c("Not read yet.", "")); D <- fread(f)
    c(md_table(D[, .(Measure = metric, Seeds = seeds, Mean = f3(mean), SD = f3(sd), Lowest = f3(lowest), Highest = f3(highest), Bar = bar, Met = fifelse(pass %in% TRUE, "yes", "no"))]), src(f)) }
  L <- c("# Results", "",
         "Every number on this page is read from a log that a step of the pipeline wrote; the file is named under each table, and R/cs_docs.R writes the page. Validation numbers chose the settings. Test numbers were read once per frozen model, each read logged in logs/test_reads.csv, under docs/ANALYSIS_PLAN version 9.0.md.", "",
         "## Test reading: the shipped models (seed 2026)", "", "### Species: the joined answer (sound, photo and place)", "", mt(file.path(LG, paste0("test_", FT, ".csv"))),
         "### Camera traps", "", mt(file.path(LG, paste0("test_", CT, ".csv"))),
         "### Five seeds (2026 to 2030): heads, calibration draws and conformal thresholds repeated", "", "Joined answer:", "", st(file.path(LG, sprintf("test_seeds_fused_sound_tune_%s_sx_photo_crops_0_1_both_sx_sx.csv", SND))),
         "Camera traps:", "", st(file.path(LG, "test_seeds_camera_crops_0_3_both_sx.csv")),
         "### Review queue and clusters of unfamiliar observations", "", mt(file.path(LG, paste0("test_", QT, ".csv"))),
         "### Across time and place (plan section 6)", "", mt(file.path(LG, "test_temporal.csv")))
  tw <- file.path(LG, "temporal_why.csv")
  if (file.exists(tw)) { Tw <- fread(tw); S <- Tw[, .(Recordings = recordings[1], Species = species[1], Draws = .N, f1a = mean(f1_all), f1s = mean(f1_shared)), by = head]
    L <- c(L, sprintf("Why the head trained before 2022 falls short, read on the %d validation recordings made from 2023 on (%d species, %d of them heard before 2022; validation only, no test read):", Tw$eval_recordings[1], Tw$eval_species[1], Tw$shared_species[1]), "",
           md_table(S[, .(Head = head, Recordings = fmt(Recordings), Species, Draws, `Macro-F1, all species` = f3(f1a), `Macro-F1, the species heard before 2022` = f3(f1s))]), src(tw)) }
  L <- c(L, mt(file.path(LG, "test_geo.csv")))
  de <- file.path(LG, "dets_eval.csv")
  if (file.exists(de)) { D <- fread(de)[split == "test"]
    L <- c(L, "### Animal finder (camera frames)", "", if (nrow(D)) c(md_table(D[, .(`Box score at least` = threshold, Frames = frames, `Hand boxes` = hand_boxes, `Box recall` = f3(box_recall), `Box precision` = f3(box_precision),
                                                                                    `Count exact` = f3(count_exact), `Count MAE` = f3(count_mae), `Empty Kruger frames, AUROC` = f3(kruger_empty_auroc), `Box AP at IoU 0.5` = f3(box_ap50))]), src(de)) else c("Not read yet.", "")) }
  ht <- file.path(LG, "habitat_test.csv")
  if (file.exists(ht)) { H <- fread(ht)
    L <- c(L, "### Habitat model (held-out records)", "", sprintf("%d species: test AUC median %s, lowest %s (%s), %d of %d at 0.80 or more.", nrow(H), f3(median(H$test_auc)), f3(min(H$test_auc)), H$species[which.min(H$test_auc)], sum(H$test_auc >= 0.80), nrow(H)), src(ht)) }
  ## validation: what chose the settings
  hd <- file.path(LG, "heads.csv"); fu <- file.path(LG, "fusion.csv"); ed <- file.path(LG, "ensemble_decision.csv"); nd <- file.path(LG, "novelty_dig.csv")
  L <- c(L, "## Validation: what chose the settings", "")
  if (file.exists(hd)) { Hd <- fread(hd); Hd <- Hd[tag %in% c(ST, PT, CT)][, .SD[.N], by = tag]
    L <- c(L, md_table(Hd[, .(Head = c(setNames(c("sound (fine-tuned network)", "photo (with the animal finder's cut-out)", "camera frames (with the cut-out)"), c(ST, PT, CT)))[tag], Classes = classes, `Macro-F1` = f3(val_macro_f1),
                              Temperature = f3(temperature), `Novelty score picked` = nov_score, `Known called unfamiliar` = f3(val_unfam_known), `Stand-ins called unfamiliar` = f3(val_unfam_new))]), src(hd)) }
  if (file.exists(fu)) { Fu <- fread(fu)[tag == FT][.N]
    if (nrow(Fu)) L <- c(L, sprintf(paste("Joined answer on validation: macro-F1 %s over %s observations; on the %s with both a recording and a photo %s, against %s by sound alone and %s by photo alone; %s without the place prior.",
                                          "Joining rule kept: %s (Dempster-Shafer %s). Expected calibration error %s; conformal coverage %s against 0.95. Stand-ins (species held out of training) flagged with AUROC %s by the novelty gate (%s by the class-wise gate); called unfamiliar: %s of known observations, %s of stand-ins."),
                                    f3(Fu$val_f1_fused), fmt(Fu$observations), fmt(Fu$paired), f3(Fu$val_f1_paired_fused), f3(Fu$val_f1_paired_sound), f3(Fu$val_f1_paired_photo), f3(Fu$val_f1_noplace),
                                    if (identical(Fu$rule, "loglinear")) "weighted log-linear pooling" else Fu$rule, f3(Fu$val_f1_ds), f3(Fu$val_ece), f3(Fu$val_coverage),
                                    f3(Fu$val_novel_auroc), f3(Fu$val_heldout_auroc), f3(Fu$val_unfam_known), f3(Fu$val_unfam_new)), src(fu)) }
  if (file.exists(ed)) { E <- fread(ed)[.N]
    L <- c(L, "### Five sound networks together (plan 14.2)", "",
           sprintf("Validation macro-F1 %s with the five against %s with seed 2026 alone (condition a: %s). On one CPU thread the five took a median %s s, at most %s s, per recording against the 2 s bar (condition b: %s). So %s.",
                   f3(E$val_macro_f1_five), f3(E$val_macro_f1_one), if (E$a_holds) "met" else "not met", f3(E$sound_median_s), f3(E$sound_max_s), if (E$b_holds) "met" else "not met",
                   if (E$a_holds && E$b_holds) "the five are used" else "the seed 2026 network stays"), src(ed)) }
  if (file.exists(nd)) { N <- fread(nd)[enc == paste0("tune:", SND)][, .SD[.N], by = score][order(-val_auroc)]
    if (nrow(N)) L <- c(L, "### Novelty scores tried on validation (sound, shipped network)", "", md_table(N[, .(Score = score, How = what, AUROC = f3(val_auroc), `FPR at 95% TPR` = f3(val_fpr95), Known = known, `Stand-ins` = stand_ins)]), src(nd)) }
  ## speed and the automated tests
  lt <- file.path(LG, "latency.csv"); ts <- file.path(LG, "tests.csv")
  Wl <- NULL
  if (file.exists(lt)) { Lt <- fread(lt); last <- max(Lt$time); Wl <- Lt[time == last & warm_up == FALSE]
    L <- c(L, "## Speed and tests", "", sprintf("Live path on %s, %s CPU thread, %s:", unique(Wl$cpu)[1], unique(Wl$threads)[1], last), "",
           md_table(Wl[, .(Observations = .N, Median = f3(median(secs)), `95th` = f3(quantile(secs, 0.95, names = FALSE)), Highest = f3(max(secs))), by = .(Kind = kind)]), src(lt)) }
  if (file.exists(ts)) { Ts <- fread(ts)[, .SD[.N], by = only]
    L <- c(L, md_table(Ts[, .(Group = only, Run = time, Tests = tests, Pass = pass, Fail = fail, Skipped = skip)]), src(ts)) }
  miss <- bars_missed()
  trf <- file.path(LG, "test_reads.csv")
  if (file.exists(trf)) { TR <- fread(trf); L <- c(L, "## Every reading of the test split", "", md_table(TR[, .(Time = time, What = what, Items = n, Plan = plan)]), src(trf)) }
  L <- c(L, "## Bars not met", "", if (nrow(miss)) md_table(miss) else "None of the bars read so far is missed.", "")
  writeLines(L, file.path(DOC, "RESULTS.md"), useBytes = TRUE); say("RESULTS.md: %d lines, %d bars not met", length(L), nrow(miss))
}

if (verb %in% c("readme", "all")) {
  ## the README's two marked blocks: the brief's eleven criteria against the test readings, and every bar not met; the words around them are written by hand
  rf <- file.path(ROOT, "README.md"); R0 <- readLines(rf, warn = FALSE, encoding = "UTF-8")
  CRIT <- c("Accuracy of known species recognition", "Unknown species detection", "Multimodal data integration", "Acoustic signals and spectrograms", "Noise resilience and uncertainty",
            "Camera-trap observations", "Clustering of biological patterns and unknown biological clusters", "Explainability and scientific reasoning",
            "Biodiversity trends and ecological correlations", "Overall functionality and innovation", "Prediction confidence and investigation priorities")
  TL <- c(f = paste0("test_", FT, ".csv"), c = paste0("test_", CT, ".csv"), q = paste0("test_", QT, ".csv"), g = "test_geo.csv", t = "test_temporal.csv")
  SN <- c(f = "species test", c = "camera test", q = "queue test", g = "strip test", t = "time test")
  TD <- lapply(TL, function(f) { f <- file.path(LG, f); if (file.exists(f)) fread(f) else NULL })
  one <- function(k, m) { D <- TD[[k]]; if (is.null(D)) return(NULL); r <- D[metric == m]; if (!nrow(r)) return(NULL); r <- r[.N]
    ci <- if (all(c("lo", "hi") %in% names(r)) && !is.na(r$lo)) sprintf(" (95%% CI %s to %s)", f3(r$lo), f3(r$hi)) else ""
    sf <- file.path(LG, paste0(CL, "_stability.csv"))          # the stability is a mean over clusters: its n is the clusters, from their own values
    nn <- if ("n" %in% names(r) && !is.na(r$n)) fmt(as.integer(r$n)) else if (m == "cluster stability (bootstrap Jaccard)" && file.exists(sf)) sprintf("%d clusters", nrow(fread(sf))) else ""
    data.table(Measure = m, Result = paste0(if (grepl(" p$", m)) formatC(r$est, format = "g", digits = 2) else f3(r$est), ci), n = nn,
               Bar = fcoalesce(as.character(r$bar), ""), Met = fcase(r$pass %in% TRUE, "yes", r$pass %in% FALSE, "no", default = ""), Source = SN[[k]], File = file.path("logs", TL[[k]])) }
  add <- function(i, m, r, b, ok, s, f, n = "") data.table(Measure = m, Result = r, n = as.character(n), Bar = b, Met = if (is.na(ok)) "" else if (ok) "yes" else "no", Source = s, File = rel(f), crit = CRIT[i])
  ## which test measure answers which criterion of the brief, in the brief's order
  CR <- fread(sep = "|", header = TRUE, colClasses = list(integer = "i", character = c("k", "m")), text = c("i|k|m",
    "1|f|fused macro-F1", "1|f|worst known-species recall", "1|g|Western Ghats strip, fused macro-F1 (15 species)", "1|g|Western Ghats strip, fused right among those named",
    "2|f|held-out species flagged, AUROC", "2|f|held-out species, FPR at 95% TPR", "2|f|held-out items given a known label", "2|c|held-out camera classes flagged, AUROC",
    "3|f|fusion gain over sound alone (paired), points", "3|f|fusion gain permutation p", "3|f|accuracy with photo removed / full", "3|f|accuracy with sound removed / full",
    "3|f|cross-modal conflicts settled (right or ambiguous)",
    "4|f|alone macro-F1, sound", "4|g|Western Ghats strip, sound macro-F1 (15 species)",
    "5|f|worst-quality quartile accuracy / best", "5|f|grade D and E accuracy / grade A", "5|f|Spearman of uncertainty with grade", "5|c|frames called noise, precision",
    "6|c|camera macro-F1", "6|c|false triggers against animal frames, AUROC",
    "7|q|clusters NMI (test)", "7|q|clusters ARI (test)", "7|q|artefact against biological clusters, purity", "7|q|cluster stability (bootstrap Jaccard)",
    "8|f|ambiguous error rate / rest",
    "9|f|alone macro-F1, place", "9|t|before-2022 head against the random-split head",
    "11|f|expected calibration error", "11|f|conformal coverage", "11|q|queue top 5% unfamiliar rate / base rate (design roles)",
    "11|q|queue top 5% unfamiliar rate / base rate (with the pool's other species)"))
  N <- rbindlist(lapply(seq_len(nrow(CR)), function(j) { x <- one(CR$k[j], CR$m[j]); if (!is.null(x)) x[, crit := CRIT[CR$i[j]]]; x }))
  de <- file.path(LG, "dets_eval.csv"); ht <- file.path(LG, "habitat_test.csv"); ts <- file.path(LG, "tests.csv")
  ## the finder's intervals come from its own recomputation (cs_dets.R eval split=test ci=yes), kept only where it gave the logged estimate again
  dci <- file.path(LG, "dets_eval_ci.csv"); DC <- if (file.exists(dci)) fread(dci)[same %in% TRUE] else NULL
  cif <- function(m) { if (is.null(DC)) return(""); r <- DC[metric == m]; if (!nrow(r)) "" else sprintf(" (95%% CI %s to %s)", f3(r$lo[nrow(r)]), f3(r$hi[nrow(r)])) }
  if (file.exists(de)) { Dd <- fread(de)[split == "test" & !is.na(box_ap50)]
    if (nrow(Dd)) { d <- Dd[.N]; ma <- "animal finder, box AP at IoU 0.5"; mk <- "Kruger frames with no animal told apart from frames with one, AUROC"
      N <- rbind(N, add(6, ma, paste0(f3(d$box_ap50), cif(ma)), ">= 0.50", d$box_ap50 >= 0.50, "finder test", de, n = sprintf("%s frames", fmt(d$frames))),
                    add(6, mk, paste0(f3(d$kruger_empty_auroc), cif(mk)), "", NA, "finder test", de, n = sprintf("%s frames", fmt(d$kruger_frames)))) } }
  ## the habitat model's median over species: its interval resamples the species (1,000 draws); the lowest species is an observed value
  if (file.exists(ht)) { H <- fread(ht)[is.finite(test_auc)]; set.seed(2026); hb <- replicate(1000, median(H$test_auc[sample.int(nrow(H), nrow(H), replace = TRUE)]))
    N <- rbind(N, add(9, sprintf("habitat model, test AUC over %d species: median (lowest)", nrow(H)),
                      sprintf("%s (95%% CI %s to %s; lowest %s)", f3(median(H$test_auc)), f3(quantile(hb, 0.025, names = FALSE)), f3(quantile(hb, 0.975, names = FALSE)), f3(min(H$test_auc))),
                      "0.80 or more", all(H$test_auc >= 0.80), "habitat test", ht, n = sprintf("%d species", nrow(H)))) }
  if (file.exists(ts)) { Ts <- fread(ts)[only != "all", .SD[.N], by = only]
    N <- rbind(N, add(10, "automated tests, last run of each group: passed of run", paste(sprintf("%s %d of %d", Ts$only, Ts$pass, Ts$tests), collapse = "; "), "all pass", all(Ts$fail == 0), "test suite", ts)) }
  Wl <- last_speed()
  ## the live path's median per kind and thread count: its interval resamples the timed observations (1,000 draws); the slowest is an observed value
  if (!is.null(Wl) && nrow(Wl)) { S <- Wl[, { set.seed(2026); b <- replicate(1000, median(secs[sample.int(.N, .N, replace = TRUE)]))
      .(md = median(secs), lo = quantile(b, 0.025, names = FALSE), up = quantile(b, 0.975, names = FALSE), hi = max(secs), n = .N) }, by = .(kind, threads)]
    N <- rbind(N, rbindlist(lapply(seq_len(nrow(S)), function(j) add(10, sprintf("live path, %s: median (slowest) seconds per observation, %d CPU thread%s", S$kind[j], S$threads[j], if (S$threads[j] == 1) "" else "s"),
                                                                    sprintf("%s (95%% CI %s to %s; slowest %s)", f3(S$md[j]), f3(S$lo[j]), f3(S$up[j]), f3(S$hi[j])), "2 s or less each", S$hi[j] <= 2, "speed log", file.path(LG, "latency.csv"),
                                                                    n = sprintf("%d timed", S$n[j]))))) }
  N[, o := match(crit, CRIT)]; setorder(N, o); N[, What := fifelse(rowid(crit) == 1L, crit, "")]
  nb <- N[Met %in% c("yes", "no")]; leg <- unique(N[, .(Source, File)])
  body <- c("", md_table(N[, .(`What the brief asks` = What, Measure, Result, n, Bar, Met, Source)]), "",
            sprintf("%d of the %d measures with a bar meet it. Test-split measures were read once per frozen model, each reading logged in logs/test_reads.csv. Each interval is a 95%% percentile bootstrap of 1,000 resamples (whole recordist or site groups for test answers, species for the habitat model, timed observations for speed; for the clusters' NMI, which reads higher on any resample's fewer distinct items, the estimate plus or minus 1.96 bootstrap standard errors), recomputed from the saved answers of that one reading and kept only where the recomputation gives the logged estimate again (logs/*_ci.csv); n is the number of items behind each number. Counts, the slowest timing, the lowest species and the permutation p-value are observed values, not estimates, and carry no interval. The full tables, the five-seed spread and the validation choices are in docs/RESULTS.md; the baselines, the ablations and the error analysis are in docs/REPORT.md.", nb[Met == "yes", .N], nrow(nb)), "",
            "Sources:", "", sprintf("- %s: %s", leg$Source, leg$File), "")
  miss <- bars_missed()
  M <- if (nrow(miss)) sprintf("- %s: %s, against a bar of %s (%s).", miss$Measure, miss$Estimate, miss$Bar, miss$Source) else "- Every bar read so far is met."
  tw <- file.path(LG, "temporal_why.csv")
  if (file.exists(tw)) { Tw <- fread(tw); S <- Tw[, .(a = mean(f1_all), s = mean(f1_shared)), by = head]
    b <- S[head == "made before 2022"]; d <- S[head == "random draw of the same size"]; w <- S[head == "whole random training split"]
    if (nrow(b) && nrow(d) && nrow(w)) M <- c(M, sprintf("- Why the head trained on recordings made before 2022 falls short, read on validation only: on the %d validation recordings made from 2023 on, it scores a macro-F1 of %s, random draws of the same size %s and the whole random split %s. So %.0f%% of the gap is the smaller training set; on the %d species it heard before 2022 it trails a same-size draw by %s (%s).",
                                                     Tw$eval_recordings[1], f3(b$a), f3(d$a), f3(w$a), 100 * (w$a - d$a) / (w$a - b$a), Tw$shared_species[1], f3(d$s - b$s), rel(tw))) }
  ed <- file.path(LG, "ensemble_decision.csv")
  if (file.exists(ed)) { E <- fread(ed)[.N]
    if (!(E$a_holds && E$b_holds)) M <- c(M, sprintf("- Five sound networks together reach a validation macro-F1 of %s against %s for one, but take up to %s s per recording against the 2 s bar, so the app runs one (%s).", f3(E$val_macro_f1_five), f3(E$val_macro_f1_one), f3(E$sound_max_s), rel(ed))) }
  ## the report's plain baselines that do as well or better (docs/REPORT.md), one line per baseline
  rb <- file.path(LG, "report_baselines.csv")
  if (file.exists(rb)) { Bn <- fread(rb)[beaten %in% FALSE]
    if (nrow(Bn)) { Bn[, ci := fifelse(is.na(lo), "", sprintf(", difference %s, 95%% CI %s to %s", f3(diff), f3(lo), f3(hi)))]
      Bl <- Bn[, .(t = paste(sprintf("%s: ours %s, the baseline %s%s", measure, f3(ours), f3(base), ci), collapse = "; ")), by = baseline]
      M <- c(M, sprintf("- A plain baseline matches or beats the system, the %s: %s (%s; docs/REPORT.md).", Bl$baseline, Bl$t, rel(rb))) } }
  ## the known test observations with a photo and no recording, which the species test read left out
  po <- file.path(LG, "report_photo_only.csv")
  if (file.exists(po)) { P <- fread(po)[.N]
    if (P$n_photo_only > 0) M <- c(M, sprintf("- The species test read covers the %s known test observations with a recording; the %d with a photo and no recording were left out of it. Scored apart from the same saved answers, they reach a macro-F1 of %s and an accuracy of %s over %d species (%s).",
                                               format(P$n_with_recording, big.mark = ","), P$n_photo_only, f3(P$macro_f1), f3(P$accuracy), P$species, rel(po))) }
  ## the live path on one CPU thread, when its last timed run there misses the bar
  lt1 <- file.path(LG, "latency.csv")
  if (file.exists(lt1)) { L1 <- fread(lt1)[threads == 1 & !(warm_up %in% TRUE)]
    if (nrow(L1)) { L1 <- L1[time == max(time)]; S1 <- L1[, .(md = median(secs)), by = kind]
      if (any(S1$md > 2)) M <- c(M, sprintf("- On one CPU thread the live path is slower than the 2 s bar: median %s per observation (run of %s). The speed above is read on two threads, the free host's count, on the build laptop's CPU; the free host's own cores were not timed (%s).",
                                            paste(sprintf("%s %.2f s", S1$kind, S1$md), collapse = ", "), L1$time[1], rel(lt1))) } }
  if (!file.exists(file.path(DATA, "meta", "xc_more_get.csv")) && U[role == "unlabelled" & !(wg %in% TRUE), .N] == 0)
    M <- c(M, "- The unlabelled pool holds the Western Ghats strip alone: the wider South Asian part the plan adds (section 1.2) was never fetched (docs/DATA_CARD.md).")
  fill <- function(x, tag, body) { a <- grep(sprintf("<!-- %s:start -->", tag), x, fixed = TRUE); b <- grep(sprintf("<!-- %s:end -->", tag), x, fixed = TRUE)
    if (length(a) != 1 || length(b) != 1 || b <= a) stop(sprintf("README.md needs one <!-- %s:start --> line and one <!-- %s:end --> line after it", tag, tag))
    c(x[seq_len(a)], body, x[b:length(x)]) }
  R1 <- fill(fill(R0, "numbers", body), "misses", c("", M, ""))
  writeLines(R1, rf, useBytes = TRUE)
  say("README.md: %d lines; %d measures under the brief's criteria, %d of %d with a bar met; %d lines under what did not work", length(R1), nrow(N), nb[Met == "yes", .N], nrow(nb), length(M))
}

if (verb %in% c("fill", "all")) {
  ## the hand-written pages: their words from docs/templates, each {{key}} replaced by its number from the logs; a key with no number stops the step
  dv <- dict(); tp <- list.files(file.path(DOC, "templates"), "\\.md$", full.names = TRUE)
  for (f in tp) { x <- readLines(f, warn = FALSE, encoding = "UTF-8"); keys <- unique(unlist(regmatches(x, gregexpr("\\{\\{[a-z0-9_]+\\}\\}", x)))); k <- gsub("[{}]", "", keys)
    bad <- k[!(k %in% names(dv))]; bad <- c(bad, k[k %in% names(dv) & (!nzchar(dv[k]) | dv[k] %in% c("NA", "NaN", "Inf", "-Inf"))])
    if (length(bad)) stop(sprintf("%s: no number for %s", basename(f), paste(unique(bad), collapse = ", ")))
    for (j in seq_along(k)) x <- gsub(keys[j], dv[[k[j]]], x, fixed = TRUE)
    writeLines(x, file.path(DOC, basename(f)), useBytes = TRUE); say("%s: %d lines, %d numbers filled from the logs", basename(f), length(x), length(k)) }
}

if (verb == "keys") {
  ## every {{key}} a template can use, each with its number from the logs, so a new page is written against keys that exist
  dv <- dict(); for (k in sort(names(dv))) say("%s = %s", k, dv[[k]])
}

## ================================================================== the licences in use: each one's whole text kept in licences/ (fetched from its own site), counts by source, and how the app meets the terms
if (verb %in% c("licences", "all")) {
  source(file.path(here, "cs_lib.R")); suppressPackageStartupMessages({ library(httr2); library(xml2) })
  LD <- file.path(ROOT, "licences"); dir.create(LD, showWarnings = FALSE); UA <- "canopy-sentinel/1.0 (research use)"
  U0 <- fread(file.path(DATA, "items", "items.csv"))[role != "unused"]; U0[, `:=`(url = cs_lic_url(licence), src_url = cs_lic_src_url(licence))]
  if (U0[is.na(url), .N]) stop("no licence link for: ", paste(head(U0[is.na(url), unique(licence)], 5), collapse = " | "))
  ob <- file.path(ROOT, "app", "data", "obs.csv"); B0 <- if (file.exists(ob)) fread(ob, select = c("source", "licence", "rightsholder", "page_url"), colClasses = "character") else NULL
  if (!is.null(B0)) B0[, url := cs_lic_url(licence)]
  N0 <- rbind(U0[, .(items = .N), by = .(url, source)], U0[!is.na(src_url), .(items = .N), by = .(url = src_url)][, source := "esc50 source clip"], use.names = TRUE)
  ## the plain-text legal code where Creative Commons publishes one (the 4.0 licences, CC0 1.0), else the words of the legal code page; CDLA-Permissive 1.0 from cdla.dev
  get <- function(u) tryCatch(request(u) |> req_user_agent(UA) |> req_timeout(60) |> req_perform(), error = function(e) NULL)
  words <- function(r) { h <- read_html(resp_body_string(r)); n <- xml_find_first(h, "//*[@id='legal-code-body' or @id='legalcode']"); if (inherits(n, "xml_missing")) n <- xml_find_first(h, "//main")
    if (inherits(n, "xml_missing")) n <- xml_find_first(h, "//body"); t <- if (requireNamespace("rvest", quietly = TRUE)) rvest::html_text2(n) else xml_text(n); gsub("\n{3,}", "\n\n", t) }
  ## whole means the text runs to the licence's own last clause
  whole <- function(u, t) { if (is.na(t) || nchar(t) < 2000) return(FALSE); t <- gsub("\\s+", " ", t)
    grepl(if (grepl("cdla.dev", u)) "any subsequent version published by the Steward" else if (grepl("publicdomain/zero", u)) "no duty or obligation with respect to this CC0"
          else if (grepl("sampling", u)) "may not be modified without the mutual written agreement of the Licensor and You" else "may be contacted at", t, ignore.case = TRUE) }
  IX <- rbindlist(lapply(sort(unique(N0$url)), function(u) { f <- file.path(LD, paste0(gsub("[^a-z0-9.+-]+", "_", sub("/$", "", sub("^https://[^/]+/", "", u))), ".txt"))
    if (!file.exists(f)) { txt <- NA_character_; from <- u
      if (grepl("creativecommons.org", u)) { from <- paste0(u, "legalcode.txt"); r <- get(from)
        if (!is.null(r) && grepl("text/plain", resp_content_type(r))) txt <- resp_body_string(r) else { from <- paste0(u, "legalcode"); r <- get(from); if (!is.null(r)) txt <- words(r) } }
      else { r <- get(u); if (!is.null(r)) txt <- words(r) }
      if (!whole(u, txt)) stop("the legal text of ", u, " did not come back whole from ", from)
      writeLines(enc2utf8(c(sprintf("%s, read whole from %s on %s", cs_lic_label(u), from, format(Sys.time(), "%Y-%m-%d %H:%M %Z")), "", txt)), f, useBytes = TRUE) }
    ## the hash is of the lines joined by a newline, so a checkout that changes the line endings does not change it
    tx <- readLines(f, warn = FALSE, encoding = "UTF-8")
    data.table(url = u, name = cs_lic_label(u), file = file.path("licences", basename(f)), chars = sum(nchar(tx)), md5 = digest::digest(paste(tx, collapse = "\n"), algo = "md5", serialize = FALSE)) }))
  fwrite(IX, file.path(LD, "index.csv"))
  ## GBIF's data user agreement: its page turns scripted reads away, so the text read whole in a browser (data/gbif_data_user_agreement.txt) is kept from its title to the MOU's last paragraph
  ga <- file.path(LD, "gbif_data_user_agreement.txt"); gs <- file.path(DATA, "gbif_data_user_agreement.txt")
  if (!file.exists(ga)) { if (!file.exists(gs)) stop("GBIF's data user agreement is not saved: read https://www.gbif.org/terms/data-user whole into ", gs)
    tx <- readLines(gs, warn = FALSE, encoding = "UTF-8"); a <- which(tx == "Data user agreement")[1]; b <- grep("^9\\. Technology Transfer", tx)[1] + 1L
    if (is.na(a) || is.na(b) || b > length(tx) || !grepl("informatics technology", tx[b])) stop("the saved GBIF agreement does not run from its title to the MOU's last paragraph")
    writeLines(enc2utf8(c(sprintf("GBIF data user agreement, read whole from https://www.gbif.org/terms/data-user on %s", format(file.mtime(gs), "%Y-%m-%d")), "", tx[a:b])), ga, useBytes = TRUE) }
  ## the GBIF datasets used, each cited as GBIF asks (provision 3), with the dates this project read them
  GD <- c(`The Xeno-canto records and the trend counts` = "b1047888-ae52-4179-9dd5-5448ea342a24", `The species keys` = "d7dddbf4-2cf0-4f39-9b2a-bb099caae36c")
  gf <- file.path(LD, "gbif_datasets.csv")
  if (!file.exists(gf)) fwrite(rbindlist(lapply(names(GD), function(k) { r <- get(paste0("https://api.gbif.org/v1/dataset/", GD[[k]])); if (is.null(r)) stop("GBIF's API did not answer for dataset ", GD[[k]]); j <- resp_body_json(r)
    data.table(use = k, dataset_key = GD[[k]], title = j$title, doi = paste0("https://doi.org/", j$doi), citation = j$citation$text, licence = if (is.null(j$license)) NA_character_ else j$license) })), gf)
  G <- fread(gf)
  if (!"cite" %in% names(G)) { rng <- function(f) { d <- as.Date(file.mtime(f[file.exists(f)])); if (!length(d)) NA_character_ else if (min(d) == max(d)) sprintf("on %s", min(d)) else sprintf("from %s to %s", min(d), max(d)) }
    when <- c(rng(c(list.files(file.path(DATA, "trends", "gbif_cache"), full.names = TRUE), file.path(DATA, "meta", "xc_meta.csv"))), rng(list.files(file.path(ROOT, "ref"), pattern = "_gbif\\.csv$", full.names = TRUE)))
    G[, cite := mapply(function(t, w) if (is.na(w)) t else sub("accessed via GBIF\\.org on [0-9-]+\\.?$", paste0("accessed via GBIF.org ", w, "."), t), citation, when[match(dataset_key, GD)])]; fwrite(G, gf) }
  ## the climate layers' and the pretrained networks' own terms, read whole from their own pages; the sound network in app/models is trained on from torchvision's ImageNet ResNet-18, so BSD-3 asks that its notice go with it
  OT <- data.table(what = c("WorldClim 2.1 climate and elevation layers", "ResNet-18 ImageNet weights (torchvision)", "ConvNeXt-Tiny ImageNet-22k weights", "RF-DETR base COCO weights"),
                   url = c("https://www.worldclim.org/about.html", "https://raw.githubusercontent.com/pytorch/vision/main/LICENSE", "https://raw.githubusercontent.com/facebookresearch/ConvNeXt/main/LICENSE", "https://raw.githubusercontent.com/roboflow/rf-detr/develop/LICENSE"),
                   name = c("WorldClim licence", "BSD-3-Clause", "MIT", "Apache-2.0"), file = c("worldclim_licence.txt", "model_torchvision_bsd3.txt", "model_convnext_mit.txt", "model_rfdetr_apache2.txt"),
                   end = c("Redistribution or commercial use is not allowed without prior permission", "EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE", "OTHER DEALINGS IN THE SOFTWARE", "limitations under the License"))
  for (i in seq_len(nrow(OT))) { f <- file.path(LD, OT$file[i]); if (file.exists(f)) next; r <- get(OT$url[i]); if (is.null(r)) stop("no answer from ", OT$url[i])
    txt <- if (grepl("text/plain", resp_content_type(r))) resp_body_string(r) else words(r)
    if (!grepl(OT$end[i], gsub("\\s+", " ", txt), fixed = TRUE)) stop("the text of ", OT$url[i], " did not come back whole")
    writeLines(enc2utf8(c(sprintf("%s, %s, read whole from %s on %s", OT$what[i], OT$name[i], OT$url[i], format(Sys.Date())), "", txt)), f, useBytes = TRUE) }
  AMD <- file.path(ROOT, "app", "models"); nets <- list.files(AMD, pattern = "resnet18.*\\.pt$")
  if (dir.exists(AMD)) writeLines(enc2utf8(c("Canopy Sentinel models", "",
    sprintf("%s: this project's sound network, trained on its own recordings from torchvision's ResNet-18 ImageNet weights. torchvision's licence, whose notice goes with it:", paste(nets, collapse = " and ")), "",
    readLines(file.path(LD, "model_torchvision_bsd3.txt"), warn = FALSE, encoding = "UTF-8")[-(1:2)], "",
    "habitat_rf.rds and the two habitat lookups: this project's habitat forest, trained on values from the WorldClim 2.1 layers, and its output on a land grid. They hold no climate value. WorldClim's licence is in licences/worldclim_licence.txt in the repository.",
    "live_photo.rds and live_camera.rds: this project's heads, calibration and reference features. The ConvNeXt-Tiny and RF-DETR weights under them are fetched by the torchvision package when the app starts (licences/model_convnext_mit.txt, licences/model_rfdetr_apache2.txt).")),
    file.path(AMD, "NOTICE.txt"), useBytes = TRUE)
  shown <- if (!is.null(B0)) B0[, .N, by = url] else data.table(url = character(), N = integer())
  T1 <- N0[, .(by_source = paste(sprintf("%s %s", fifelse(source == "esc50 source clip", "ESC-50 source clips", SHORT[source]), fmt(items)), collapse = ", "), items = sum(items)), by = url][IX, on = "url"]
  T1[, shown := fmt(fcoalesce(shown$N[match(url, shown$url)], 0L))]; setorder(T1, -items)
  full <- if (!is.null(B0)) B0[!is.na(rightsholder) & nzchar(rightsholder) & !is.na(url) & !is.na(page_url) & nzchar(page_url), .N] else NA_integer_
  L <- c("# Licences", "", "Every item keeps its own licence, rights holder and source page. This page lists each licence in use, how many items carry it, where its whole text is kept in this repository and how the app meets its terms. It is written by R/cs_docs.R licences from the item table and the app bundle.", "",
         "## The licences in use", "", md_table(T1[, .(Licence = sprintf("[%s](%s)", name, url), `Items, by source` = by_source, `Shown in the app` = shown, `Whole text` = file)]), "",
         "## How the terms are met", "",
         sprintf("- Credit: beside every recording, photo and camera-trap frame the app shows the rights holder, a link to the licence and a link to the source record. %s of the %s observations in the app bundle carry all three.", fmt(full), fmt(nrow(B0))),
         "- Changes marked: the app says beside each one that a clip is cut from the original recording, a spectrogram drawn from the clip, or a picture resized from the original (CC 4.0 section 3(a)(1)(B)), and the media folder carries a NOTICE.txt that says the same (CDLA-Permissive 1.0 section 3.1(b)).",
         "- Non-commercial: Canopy Sentinel is non-commercial research; the app sells nothing and carries no advertising, as the NC licences ask. A paid service would first be retrained without the NC items, or their rights holders asked.",
         "- ShareAlike: the clips and pictures the app shares are offered under their own licence, named and linked beside them. The MIT licence in LICENSE covers the code alone.",
         "- No derivatives: no item carries a no-derivatives term, and the item test refuses one.",
         "- CDLA-Permissive 1.0 (the LILA camera traps): its text is kept here and linked beside every frame, and the data provider's credit is kept (section 3.1(a) and (c)).",
         "- iNaturalist's short codes (cc-by-nc and the others) are the 4.0 licences: iNaturalist's own records on GBIF link each photo to the 4.0 licence (https://api.gbif.org/v1/occurrence/search?datasetKey=50c9509d-22c7-4a22-a47d-8c48425ef4a7&mediaType=StillImage&limit=3).",
         "- ESC-50 (2015) is CC BY-NC 3.0 as a whole and names each clip's Freesound licence without a version (CC-BY, CC-BY-NC, CC0, CC-Sampling+). Freesound offered the 3.0 licences until 4 April 2022, when uploaders could first move their sounds to 4.0 (https://blog.freesound.org/?p=1418), so each clip's licence is read as CC BY 3.0, CC BY-NC 3.0, CC0 1.0 or Sampling+ 1.0, as Freesound's own pages show (sound 110389 CC BY 3.0, 40730 Sampling+ 1.0, 100032 CC0 1.0). Sound 16568, CC BY-NC when ESC-50 cut it, now shows CC BY-NC 4.0: a licence once given is not withdrawn, and the use here meets the terms of both versions. Each clip's own licence is named beside it, and its text is kept here too.", "",
         "## GBIF", "",
         "GBIF's data user agreement (last updated 15 September 2026) is kept whole in licences/gbif_data_user_agreement.txt. What it asks, and how it is met:", "",
         "- The owner's identifier stays with every record shared onward (provision 2): each observation keeps its rights holder and its source page, in the app and in app/data/obs.csv.",
         "- The data publishers are cited, with each dataset's DOI (provision 3):", sprintf("  - %s: %s", G$use, G$cite),
         "- Each publisher's licence is followed (provision 4): the sections above.",
         "- The API is used within GBIF's technical rules and never so as to disrupt it (provision 7): the trend view asks for counts only (facets, no record pulled), keeps every answer so no question is asked twice, waits 0.15 s between calls and backs off before a retry.",
         "- The Xeno-canto records and the trend counts were read through the occurrence search API, which gives no download DOI. GBIF's citation guide asks that each data publisher be acknowledged, and Xeno-canto is the only one, cited above; a derived dataset with a DOI of its own needs a GBIF.org account and has not been made.",
         "- Provisions 5 (digital sequence information) and 6 (registration) do not apply: no sequence data is used and no account was made.", "",
         "## Climate layers and pretrained networks", "",
         "- WorldClim 2.1, the climate and elevation layers behind the habitat model (licences/worldclim_licence.txt): free for academic and other non-commercial use; redistribution or commercial use needs prior permission. The rasters stay on the machine that runs the pipeline. The repository and the app carry only the habitat forest and its output on a land grid, which hold no climate value, and nothing is sold.",
         "- ResNet-18 with ImageNet weights, through torchvision (BSD-3-Clause, licences/model_torchvision_bsd3.txt): the sound network in app/models is trained on from it, so app/models/NOTICE.txt carries torchvision's copyright notice, conditions and disclaimer, as clause 2 asks of a redistribution in binary form. The name of the copyright holder is used for no endorsement (clause 3).",
         "- ConvNeXt-Tiny with ImageNet-22k weights (MIT, licences/model_convnext_mit.txt) and RF-DETR base with COCO weights (Apache-2.0, licences/model_rfdetr_apache2.txt): used as published and fetched by the torchvision package when the app starts. The repository carries only this project's heads on top of them, and CREDITS.md names both.", "")
  writeLines(L, file.path(DOC, "LICENCES.md"), useBytes = TRUE)
  say("LICENCES.md: %d licences, %d texts kept in %s (%s characters); %s of %s app observations carry a rights holder, a licence link and a source page", nrow(IX), nrow(IX), LD, fmt(sum(IX$chars)), fmt(full), fmt(nrow(B0)))
}

if (verb %in% c("credits", "all")) {
  lic <- U[, .N, by = .(source, lic)][order(source, -N)]
  holders <- function(s) { r <- U[source == s & !is.na(rightsholder) & nzchar(rightsholder), unique(rightsholder)]; if (length(r) == 1) sprintf("rights holder %s", r) else sprintf("%s rights holders", fmt(length(r))) }
  ## every package the code loads (library, requireNamespace or pkg::), with the version installed when this file was written; R's own base packages are left out
  files <- c(list.files(file.path(ROOT, "R"), "\\.R$", full.names = TRUE), list.files(file.path(ROOT, "app"), "\\.R$", full.names = TRUE))
  tx <- unlist(lapply(files, readLines, warn = FALSE)); tx <- tx[!grepl("^\\s*#", tx)]
  a <- sub("^.*\\(\\s*\"?", "", unlist(regmatches(tx, gregexpr("(library|require|requireNamespace)\\(\\s*\"?[A-Za-z][A-Za-z0-9.]*", tx))))
  b <- unlist(regmatches(tx, gregexpr("[A-Za-z][A-Za-z0-9.]*(?=:::?)", tx, perl = TRUE)))
  ip <- installed.packages(fields = "Priority"); basep <- rownames(ip)[ip[, "Priority"] %in% "base"]
  pk <- sort(setdiff(intersect(unique(c(a, b)), rownames(ip)), basep))
  pv <- data.table(Package = pk, Version = vapply(pk, function(p) as.character(packageVersion(p)), ""))
  L <- c("# Credits", "", "Canopy Sentinel stands on open data, open models and open software. Thank you to everyone below. This file is written by R/cs_docs.R from the item table and the code itself.", "",
         "## Data", "")
  for (s in SRC$source) { q <- lic[source == s]; if (!nrow(q)) next
    L <- c(L, sprintf("- %s (%s): %s items from %s. Licences: %s%s.", SRC[source == s, name], SRC[source == s, where], fmt(sum(q$N)), holders(s),
                      if (s == "esc50") "the set itself CC BY-NC 3.0, its source clips " else "", and_list(sprintf("%s (%s)", q$lic, fmt(q$N))))) }
  L <- c(L, "- WorldClim 2.1 climate and elevation layers (https://www.worldclim.org): free for academic and other non-commercial use; redistribution or commercial use is not allowed without prior permission. The rasters stay out of this repository and the app, which carry only values derived from them.",
         "- GBIF (https://www.gbif.org): the GBIF Backbone Taxonomy for species keys, the Xeno-canto records and the occurrence counts behind the trend view. Cited as GBIF asks:",
         if (file.exists(file.path(ROOT, "licences", "gbif_datasets.csv"))) paste0("  - ", fread(file.path(ROOT, "licences", "gbif_datasets.csv"))$cite), "",
         "## Pretrained networks", "",
         "Loaded through the torchvision package for R:", "",
         "- ResNet-18 with ImageNet weights (model_resnet18): the start of the sound network, which this project trains further on its own recordings, first without labels and then with them.",
         "- ConvNeXt-Tiny with ImageNet-22k weights (model_convnext_tiny_22k): the picture network.",
         "- RF-DETR base with COCO weights (model_rfdetr_base): the animal finder for camera frames and photos.", "",
         "## Software", "", sprintf("R %s.%s, with these packages:", R.version$major, R.version$minor), "",
         md_table(pv), "",
         "## Licence", "", "The code is under the MIT licence (LICENSE). The data keep the licences listed above, and the pretrained weights the terms their publishers set.")
  writeLines(L, file.path(ROOT, "CREDITS.md"), useBytes = TRUE); say("CREDITS.md: %d lines, %d packages", length(L), nrow(pv))
}
