## cs_report.R - Canopy Sentinel report from the saved test answers: baselines (max-softmax threshold, conformal set alone, closed set, each modality alone), ablations (each modality, the place prior, the joining rule, each gate) and the error analysis (top 10 confusions, top 10 missed unfamiliar items with links to their recordings); no model is re-scored
## Use: Rscript R/cs_report.R [all|taxa|baselines|ablate|errors] [fused=<fused tag>] [data=<data dir>]
##      taxa = family and order of the bird species from the GBIF Backbone into ref/bird_taxa_gbif.csv (needs the network once); the others read data/preds/<fused tag>.csv and write logs/report_<part>.csv; all also writes docs/REPORT.md
## Not: cs_eval.R test - that is the one test read of a frozen model; this summarises the same saved answers and changes no model, threshold or choice
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages(library(data.table))
source(file.path(here, "cs_lib.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "all"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data")))
PR <- file.path(DATA, "preds"); LG <- file.path(ROOT, "logs"); REF <- file.path(ROOT, "ref"); ITEMS <- file.path(DATA, "items", "items.csv")
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
ALPHA <- 0.05; B <- 1000L; SEED <- 2026L
FTAG <- kv("fused", "fused_sound_tune_tune_resnet18_ssl_s2026_s2026_photo_crops_0_1_both_s2026_s2026")
TX <- file.path(REF, "bird_taxa_gbif.csv")

## ---------------------------------------------------------------- bird species to the GBIF Backbone (family and order for the error analysis)
if (verb == "taxa") {
  suppressPackageStartupMessages(library(httr2)); g <- function(x, d = NA_character_) if (is.null(x)) d else x
  I <- fread(ITEMS, select = c("label", "role", "source"))
  sp <- sort(unique(I[role %in% c("known", "heldout") & source %in% c("xeno-canto", "inaturalist") & nzchar(label), label]))
  m <- rbindlist(lapply(sp, function(s) {
    r <- tryCatch(request("https://api.gbif.org/v1/species/match") |> req_url_query(name = s, kingdom = "Animalia") |> req_user_agent("canopy-sentinel/1.0 (research use)") |>
      req_retry(max_tries = 4) |> req_perform() |> resp_body_json(), error = function(e) list())
    data.table(label = s, g_name = g(r$canonicalName), g_match = g(r$matchType), g_genus = g(r$genus), g_family = g(r$family), g_order = g(r$order)) }))
  fwrite(m, TX)
  say("TAXA %d bird species to the GBIF Backbone: %d with a family, %d with an order, %d exact matches; in %s", nrow(m), sum(!is.na(m$g_family)), sum(!is.na(m$g_order)), sum(m$g_match %in% "EXACT"), TX)
  quit(save = "no")
}

## ---------------------------------------------------------------- the saved answers of the frozen model (the same rows and answers as its one test read)
ff <- file.path(PR, paste0(FTAG, ".csv")); if (!file.exists(ff)) stop("no saved answers at ", ff)
F <- fread(ff); cls <- readLines(file.path(PR, paste0(FTAG, "_classes.txt"))); K <- length(cls)
for (c in c("s_item", "p_item", "s_top", "p_top_mod", "h_top", "ll_top", "nophoto_top", "nosound_top", "noplace_top", "top", "verdict")) { v <- as.character(F[[c]]); v[!is.na(v) & !nzchar(v)] <- NA_character_; set(F, j = c, value = v) }
for (c in c("q_s", "q_p", "nov_p", "p_top", "cp_max")) set(F, j = c, value = as.numeric(F[[c]]))
I <- fread(ITEMS, select = c("item_id", "label", "label_hidden"))
## the known items carry their name in label; held-out and unlabelled items may carry it only in label_hidden (never shown to any model)
F[, label := fcoalesce(I$label, I$label_hidden)[match(cs_first_item(s_item, p_item), I$item_id)]]
## the headline test read (cs_eval.R test) took each observation's name through its sound item; an observation with a photo only had an empty sound id there,
## so it was left out of the headline. The report keeps the headline's rows and scores the photo-only observations on their own line
te <- F[split %in% c("test", "heldout")]; tk <- te[split == "test" & role == "known" & label %in% cls & !is.na(s_item)]; th <- te[split == "heldout"]
tpo <- te[split == "test" & role == "known" & label %in% cls & is.na(s_item)]
## validation: known items, and as stand-in unfamiliar items the unlabelled pool's species outside the 40 (as in cs_eval.R fuse; the held-out species are read on test only)
vk_ <- F[split == "val" & role == "known" & label %in% cls]; vh_ <- F[split == "val" & role == "unlabelled" & !is.na(label) & !(label %in% cls)]
lf <- file.path(DATA, "models", paste0("live_", FTAG, ".rds")); if (!file.exists(lf)) stop("no live pieces at ", lf); LV <- readRDS(lf)
say("REPORT %s: %d known test observations, %d held-out; answers read from %s (no model re-scored)", FTAG, nrow(tk), nrow(th), basename(ff))
put <- function(D, nm) { D <- copy(D); D[, `:=`(fused = FTAG, time = stamp())]; f <- file.path(LG, paste0("report_", nm, ".csv")); fwrite(D, f); say("  %s: %d rows in %s", nm, nrow(D), f); invisible(D) }
mf1 <- function(t, l) cs_macro_f1(fifelse(is.na(t), "none", t), l, cls)
rnd <- function(D, cols, d = 4) { for (c in intersect(cols, names(D))) set(D, j = c, value = round(D[[c]], d)); D }

## the gate's verdict again from the saved conformal p-values and probabilities, with one part left out
gate <- function(D, variant) {
  P <- as.matrix(D[, paste0("pf_", seq_len(K)), with = FALSE]); CP <- as.matrix(D[, paste0("cp_", seq_len(K)), with = FALSE]); nz <- as.numeric(D$noise %in% TRUE)
  switch(variant,
    full = cs_verdict(CP, ALPHA, nz, 0.5, cls, P, LV$name_thr, D$nov_p)$verdict,
    no_novelty = cs_verdict(CP, ALPHA, nz, 0.5, cls, P, LV$name_thr, NULL)$verdict,
    no_name_thr = cs_verdict(CP, ALPHA, nz, 0.5, cls, NULL, NULL, D$nov_p)$verdict,
    no_conformal = cs_verdict(matrix(1, nrow(D), K), ALPHA, nz, 0.5, cls, P, LV$name_thr, D$nov_p)$verdict,
    closed = ifelse(D$noise %in% TRUE, "noise", "known"))
}
## what a verdict does on test: known items named, names right among them, held-out items given a known name, wrong names per 100 names given
vm <- function(vk, vh) { nk <- vk == "known"; nh <- vh == "known"
  list(known_named = mean(nk), names_right = if (any(nk)) mean(tk$top[nk] == tk$label[nk]) else NA_real_, heldout_named = mean(nh),
       wrong_per_100 = 100 * (sum(tk$top[nk] != tk$label[nk]) + sum(nh)) / max(1, sum(nk) + sum(nh))) }

run_baselines <- function() {
  pos <- c(rep(TRUE, nrow(th)), rep(FALSE, nrow(tk))); grp <- c(th$group, tk$group)
  S <- list(ours = c(1 - th$nov_p, 1 - tk$nov_p), msp = c(1 - th$p_top, 1 - tk$p_top), conformal = c(1 - th$cp_max, 1 - tk$cp_max))
  au <- function(s, ix = seq_along(pos)) { ok <- ix[is.finite(s[ix])]; cs_auroc(s[ok], pos[ok]) }
  fp <- function(s) { ok <- is.finite(s); cs_fpr_at_tpr(s[ok], pos[ok], 0.95) }
  nm <- c(msp = "max-softmax threshold", conformal = "conformal set alone")
  R <- list(); add <- function(...) R[[length(R) + 1]] <<- data.table(...)
  ## the same comparison on validation, where choices are made (unlabelled-pool species outside the 40 stand in for the unfamiliar)
  vpos <- c(rep(TRUE, nrow(vh_)), rep(FALSE, nrow(vk_))); VS <- list(ours = c(1 - vh_$nov_p, 1 - vk_$nov_p), msp = c(1 - vh_$p_top, 1 - vk_$p_top), conformal = c(1 - vh_$cp_max, 1 - vk_$cp_max))
  vau <- function(s) { ok <- is.finite(s); if (sum(ok & vpos) && sum(ok & !vpos)) cs_auroc(s[ok], vpos[ok]) else NA_real_ }
  for (b in names(nm)) {
    d <- cs_boot_ci(function(ix) au(S$ours, ix) - au(S[[b]], ix), length(pos), B = B, seed = SEED, groups = grp)
    add(baseline = nm[[b]], measure = "held-out species flagged, AUROC", ours = au(S$ours), base = au(S[[b]]), diff = d[["est"]], lo = d[["lo"]], hi = d[["hi"]], n = length(pos), better = "higher")
    add(baseline = nm[[b]], measure = "held-out species, FPR at 95% TPR", ours = fp(S$ours), base = fp(S[[b]]), diff = fp(S$ours) - fp(S[[b]]), lo = NA_real_, hi = NA_real_, n = length(pos), better = "lower")
    add(baseline = nm[[b]], measure = "validation: unfamiliar pool species flagged, AUROC", ours = vau(VS$ours), base = vau(VS[[b]]), diff = vau(VS$ours) - vau(VS[[b]]), lo = NA_real_, hi = NA_real_, n = length(vpos), better = "higher")
  }
  ## the max-softmax threshold set to name the same share of known items as ours
  o <- vm(tk$verdict, th$verdict); thr <- sort(tk$p_top, decreasing = TRUE)[max(1, round(o$known_named * nrow(tk)))]
  m <- vm(ifelse(tk$p_top >= thr, "known", "ambiguous"), ifelse(th$p_top >= thr, "known", "ambiguous")); c0 <- vm(gate(tk, "closed"), gate(th, "closed"))
  lab_m <- sprintf("max-softmax threshold (%.3f, naming %.1f%% of known items as ours does)", thr, 100 * o$known_named)
  add(baseline = lab_m, measure = "held-out items given a known name", ours = o$heldout_named, base = m$heldout_named, diff = o$heldout_named - m$heldout_named, lo = NA_real_, hi = NA_real_, n = nrow(th), better = "lower")
  add(baseline = lab_m, measure = "names right among known items named", ours = o$names_right, base = m$names_right, diff = o$names_right - m$names_right, lo = NA_real_, hi = NA_real_, n = nrow(tk), better = "higher")
  add(baseline = lab_m, measure = "wrong names per 100 names given", ours = o$wrong_per_100, base = m$wrong_per_100, diff = o$wrong_per_100 - m$wrong_per_100, lo = NA_real_, hi = NA_real_, n = nrow(tk) + nrow(th), better = "lower")
  add(baseline = "closed set (every item named)", measure = "held-out items given a known name", ours = o$heldout_named, base = c0$heldout_named, diff = o$heldout_named - c0$heldout_named, lo = NA_real_, hi = NA_real_, n = nrow(th), better = "lower")
  add(baseline = "closed set (every item named)", measure = "wrong names per 100 names given", ours = o$wrong_per_100, base = c0$wrong_per_100, diff = o$wrong_per_100 - c0$wrong_per_100, lo = NA_real_, hi = NA_real_, n = nrow(tk) + nrow(th), better = "lower")
  for (col in c("s_top", "p_top_mod", "h_top")) {
    d <- cs_boot_ci(function(ix) mf1(tk$top[ix], tk$label[ix]) - mf1(tk[[col]][ix], tk$label[ix]), nrow(tk), B = B, seed = SEED, groups = tk$group)
    add(baseline = c(s_top = "sound alone", p_top_mod = "photo alone", h_top = "place alone")[[col]], measure = "known-species macro-F1", ours = mf1(tk$top, tk$label), base = mf1(tk[[col]], tk$label),
        diff = d[["est"]], lo = d[["lo"]], hi = d[["hi"]], n = nrow(tk), better = "higher")
  }
  D <- rbindlist(R); D[, beaten := fifelse(better == "higher", diff > 0, diff < 0)]
  D[, ci_clear := fifelse(is.na(lo), NA, fifelse(better == "higher", lo > 0, hi < 0))]
  put(rnd(D, c("ours", "base", "diff", "lo", "hi")), "baselines")
}

run_ablate <- function() {
  R <- list(); full <- mf1(tk$top, tk$label)
  addv <- function(what, t = NULL, vk = NULL, vh = NULL, note = "") {
    f1 <- if (is.null(t)) NA_real_ else mf1(t, tk$label)
    d <- if (is.null(t)) c(est = NA_real_, lo = NA_real_, hi = NA_real_) else cs_boot_ci(function(ix) mf1(tk$top[ix], tk$label[ix]) - mf1(t[ix], tk$label[ix]), nrow(tk), B = B, seed = SEED, groups = tk$group)
    g <- if (is.null(vk)) list(known_named = NA_real_, names_right = NA_real_, heldout_named = NA_real_, wrong_per_100 = NA_real_) else vm(vk, vh)
    R[[length(R) + 1]] <<- data.table(removed = what, macro_f1 = f1, loss_points = 100 * d[["est"]], lo = 100 * d[["lo"]], hi = 100 * d[["hi"]],
                                      known_named = g$known_named, names_right = g$names_right, heldout_named = g$heldout_named, wrong_per_100 = g$wrong_per_100, note = note) }
  vf <- gate(tk, "full"); hf <- gate(th, "full"); agree <- mean(c(vf == tk$verdict, hf == th$verdict))
  addv("nothing (the full system)", tk$top, vf, hf, sprintf("the verdicts worked out again from the saved answers match the saved ones for %.1f%% of the items", 100 * agree))
  addv("photo", tk$nophoto_top); addv("sound", tk$nosound_top); addv("place prior", tk$noplace_top)
  addv(sprintf("joining rule (%s replaced by plain log-linear pooling)", if (identical(LV$rule, "ds")) "Dempster's rule with reliabilities" else "reliability-weighted log-linear pooling"), tk$ll_top)
  gn <- "names unchanged: the gate decides only whether a name is given"
  addv("novelty gate", NULL, gate(tk, "no_novelty"), gate(th, "no_novelty"), gn)
  addv("naming threshold", NULL, gate(tk, "no_name_thr"), gate(th, "no_name_thr"), gn)
  addv("conformal set", NULL, gate(tk, "no_conformal"), gate(th, "no_conformal"), gn)
  addv("all three gates (a closed set)", NULL, gate(tk, "closed"), gate(th, "closed"), gn)
  addv("CFAR call detector", NULL, note = "not measured from the saved answers: it needs the sound model run again on windows chosen without the detector")
  D <- rbindlist(R); D[, full_macro_f1 := full]
  put(rnd(D, c("macro_f1", "loss_points", "lo", "hi", "known_named", "names_right", "heldout_named", "wrong_per_100", "full_macro_f1")), "ablation")
}

run_errors <- function() {
  TXT <- if (file.exists(TX)) fread(TX) else data.table(label = character(), g_family = character(), g_order = character())
  fam <- function(x) TXT$g_family[match(x, TXT$label)]; ord <- function(x) TXT$g_order[match(x, TXT$label)]; gen <- function(x) sub(" .*", "", x)
  same <- function(x, y) !is.na(x) & !is.na(y) & x == y
  rel <- function(a, b) fifelse(gen(a) == gen(b), paste("same genus,", gen(a)), fifelse(same(fam(a), fam(b)), paste("same family,", fam(a)),
                                fifelse(same(ord(a), ord(b)), paste("same order,", ord(a)), "different orders")))
  pc <- function(q) as.integer(round(100 * pmin(1, pmax(0, (q - 0.5) * 2))))
  page <- function(s, o = rep(NA_character_, length(s))) fifelse(!is.na(s) & grepl("^xc:XC", s), paste0("https://xeno-canto.org/", sub("^xc:XC", "", s)),
                                                             fifelse(!is.na(o) & grepl("^in:[0-9]+$", o), paste0("https://www.inaturalist.org/observations/", sub("^in:", "", o)), NA_character_))
  said <- function(s, p, h, nm) vapply(seq_along(nm), function(i) { w <- c(if (!is.na(s[i]) && s[i] == nm[i]) "sound", if (!is.na(p[i]) && p[i] == nm[i]) "photo", if (!is.na(h[i]) && h[i] == nm[i]) "place")
    if (!length(w)) "no single modality gave this name alone" else paste(paste(w, collapse = " and "), "gave this name") }, "")
  ## top 10 confusions among the known test observations
  E <- tk[top != label]; nsp <- tk[, .N, by = label]
  C <- E[, .(n = .N, ambiguous = sum(verdict == "ambiguous"), sound_named = sum(s_top %in% top), photo_named = sum(p_top_mod %in% top), place_named = sum(h_top %in% top),
             snr_pct = as.integer(median(pc(q_s), na.rm = TRUE)), example = obs_id[which.max(p_top)], example_page = page(s_item[which.max(p_top)], obs_id[which.max(p_top)]), example_p = max(p_top)), by = .(true_species = label, named_as = top)]
  C[, of_its_items := n / nsp$N[match(true_species, nsp$label)]]; setorder(C, -n, -of_its_items); C <- head(C, 10)
  C[, relation := rel(true_species, named_as)]
  C[, why := sprintf("%s; the sound model gave this name in %d of %d, the photo model in %d, the place prior in %d; %d of %d were flagged ambiguous for review; median recording quality at the %s percentile",
                     relation, sound_named, n, photo_named, place_named, ambiguous, n, fifelse(is.na(snr_pct), "unknown", as.character(snr_pct)))]
  put(rnd(C, c("example_p", "of_its_items"), 3), "confusions")
  ## top 10 missed unfamiliar items: held-out observations given a known name, the most ordinary-looking first (highest novelty p-value)
  M <- th[verdict == "known"]; setorder(M, -nov_p, -p_top); M <- head(M, 10)
  M <- M[, .(obs_id, true_species = label, named_as = top, relation = rel(label, top), p_top, nov_p, who = said(s_top, p_top_mod, h_top, top), snr_pct = pc(q_s), page = page(s_item, obs_id))]
  M[, why := sprintf("%s; %s; novelty p-value %.2f, so it looked as ordinary as the known items; top probability %.2f; recording quality at the %s percentile",
                     relation, who, nov_p, p_top, fifelse(is.na(snr_pct), "unknown", as.character(snr_pct)))]
  put(rnd(M, c("p_top", "nov_p"), 3), "missed")
  ## the 12 held-out species one by one, and whether a known relative explains how often each is given a known name
  rel_known <- function(s) { if (is.na(s)) return(c("none", "")); k <- cls[gen(cls) == gen(s)]; if (length(k)) return(c("same genus", paste(k, collapse = "; ")))
    f <- fam(s); k <- if (is.na(f)) character() else cls[fam(cls) %in% f]; if (length(k)) return(c("same family", paste(k, collapse = "; "))); c("none", "") }
  HS <- th[, .(n = .N, given_known_name = mean(verdict == "known"), flagged_unfamiliar = mean(verdict == "unfamiliar"), ambiguous = mean(verdict == "ambiguous"),
               median_nov_p = median(nov_p, na.rm = TRUE), commonest_name = { z <- top[verdict == "known"]; if (length(z)) names(sort(table(z), decreasing = TRUE))[1] else NA_character_ }), by = .(heldout_species = label)]
  rk <- lapply(HS$heldout_species, rel_known); HS[, `:=`(known_relative = vapply(rk, `[`, "", 1), relatives = vapply(rk, `[`, "", 2))]
  HS[, name_relation := fifelse(is.na(commonest_name), "", rel(heldout_species, commonest_name))]; setorder(HS, -given_known_name)
  put(rnd(HS, c("given_known_name", "flagged_unfamiliar", "ambiguous", "median_nov_p"), 3), "missed_species")
  g <- HS[, .(species = .N, items = sum(n), given_known_name = sum(n * given_known_name) / sum(n)), by = .(has_relative = known_relative != "none")]
  say("  held-out species with a known relative in the same genus or family: %s", paste(sprintf("%s %d species, %d items, %.1f%% given a known name", fifelse(g$has_relative, "with", "without"), g$species, g$items, 100 * g$given_known_name), collapse = "; "))
  invisible(list(C = C, M = M, HS = HS, g = g))
}

## ---------------------------------------------------------------- docs/REPORT.md from the four logs
md_tab <- function(D) c(paste0("| ", paste(names(D), collapse = " | "), " |"), paste0("|", paste(rep("---", ncol(D)), collapse = "|"), "|"),
                        apply(D, 1, function(r) paste0("| ", paste(ifelse(is.na(r) | r == "NA", "", r), collapse = " | "), " |")))
f3 <- function(x) ifelse(is.na(x), "", formatC(x, format = "f", digits = 3)); p1 <- function(x) ifelse(is.na(x), "", sprintf("%.1f%%", 100 * x))
write_md <- function(Bt, Ab, Er) {
  ci <- function(d, lo, hi, k = 1) ifelse(is.na(lo), f3(d * k), sprintf("%s (%s to %s)", f3(d * k), f3(lo * k), f3(hi * k)))
  bt <- Bt[, .(Baseline = baseline, Measure = measure, Ours = f3(ours), Baseline_value = f3(base), `Difference (95% CI)` = ci(diff, lo, hi), Beaten = fifelse(beaten, "yes", "no"))]
  setnames(bt, "Baseline_value", "Baseline result")
  ab <- Ab[, .(Removed = removed, `Macro-F1` = f3(macro_f1), `Loss in points (95% CI)` = ifelse(is.na(loss_points), "", ifelse(is.na(lo), sprintf("%.1f", loss_points), sprintf("%.1f (%.1f to %.1f)", loss_points, lo, hi))),
               `Known items named` = p1(known_named), `Names right` = p1(names_right), `Held-out given a name` = p1(heldout_named), `Wrong names per 100` = ifelse(is.na(wrong_per_100), "", sprintf("%.1f", wrong_per_100)), Note = note)]
  cf <- Er$C[, .(`True species` = true_species, `Named as` = named_as, Count = n, `Share of its test items` = p1(of_its_items), Example = ifelse(is.na(example_page), example, sprintf("[%s](%s)", example, example_page)), `What led there` = why)]
  ms <- Er$M[, .(Observation = ifelse(is.na(page), obs_id, sprintf("[%s](%s)", obs_id, page)), `True species (held out)` = true_species, `Named as` = named_as, `What led there` = why)]
  hs <- Er$HS[, .(`Held-out species` = heldout_species, Items = n, `Given a known name` = p1(given_known_name), `Flagged unfamiliar` = p1(flagged_unfamiliar), Ambiguous = p1(ambiguous),
                  `Commonest name given` = fifelse(is.na(commonest_name), "", commonest_name), `Known relative` = fifelse(known_relative == "none", "none among the 40", paste0(known_relative, ": ", relatives)))]
  g <- Er$g; gl <- function(h) { r <- g[has_relative == h]; if (!nrow(r)) "none" else sprintf("%d species, %d items, %.1f%% given a known name", r$species, r$items, 100 * r$given_known_name) }
  L <- c("# Baselines, ablations and errors", "",
         sprintf("Every number here is worked out by R/cs_report.R from the saved answers of the frozen model %s: the same rows and the same answers as its one test read in logs/test_%s.csv. No model, threshold or choice was changed after that read. Intervals are 95%% group bootstrap intervals over recordists, observers and sites (%d resamples). Test: %s observations of the 40 known species and %s observations of the 12 held-out species.",
                 FTAG, FTAG, B, format(nrow(tk), big.mark = ","), format(nrow(th), big.mark = ",")), "",
         "## Baselines", "", md_tab(bt), "",
         { a <- Bt[baseline == "max-softmax threshold" & measure == "held-out species flagged, AUROC"]; v <- Bt[baseline == "max-softmax threshold" & grepl("^validation", measure)]
           if (nrow(a) && isTRUE(a$base > a$ours)) sprintf("A finding we report rather than use: the plain max-softmax score flags the held-out species better than the novelty gate on test (AUROC %s against %s). The validation log (logs/fusion.csv) compared the novelty gate with the conformal score only, not with the max-softmax score; on validation the two score %s (max-softmax) and %s (novelty gate). It came to light after the one test read, so the system keeps the gate it was frozen with: swapping it in now would be a choice made on test. The naming threshold already works on the same top probability, which is why the two name held-out items at nearly the same rate when set to name the same share of known items.",
                                                       f3(a$base), f3(a$ours), f3(v$base), f3(v$ours)) else "The novelty gate is not beaten by the plain max-softmax score on test." }, "",
         "## Ablations: each part removed in turn", "", sprintf("Full system macro-F1 %s on the known species.", f3(Ab$full_macro_f1[1])), "", md_tab(ab), "",
         "## Observations with a photo only", "",
         sprintf("The headline test read took each observation's name through its recording, so the %s known-species test observations that have a photo and no recording were left out of it (a fault in the scoring script, found by this report). On their own they score macro-F1 %s and accuracy %s (%s of the 40 species present). They are reported here and not merged into the headline, which stays as it was read.",
                 format(nrow(tpo), big.mark = ","), if (nrow(tpo)) f3(cs_macro_f1(tpo$top, tpo$label, sort(unique(tpo$label)))) else "", if (nrow(tpo)) p1(mean(tpo$top == tpo$label)) else "", length(unique(tpo$label))), "",
         "## Top 10 confusions among the known species", "", md_tab(cf), "",
         "## Top 10 missed unfamiliar observations", "", "Held-out observations given a known name, the most ordinary-looking first (the highest novelty p-value).", "", md_tab(ms), "",
         "## The 12 held-out species one by one", "", sprintf("With a known relative in the same genus or family among the 40 known species: %s. Without one: %s.", gl(TRUE), gl(FALSE)), "", md_tab(hs), "",
         "Family and order come from the GBIF Backbone Taxonomy (ref/bird_taxa_gbif.csv). Recording quality is the signal-to-noise percentile among the training recordings.")
  f <- file.path(ROOT, "docs", "REPORT.md"); writeLines(L, f, useBytes = TRUE); say("  wrote %s (%d lines)", f, length(L))
}

if (verb %in% c("baselines", "all")) Bt <- run_baselines()
if (verb %in% c("ablate", "all")) Ab <- run_ablate()
if (verb %in% c("errors", "all")) Er <- run_errors()
if (verb == "all") { put(data.table(n_with_recording = nrow(tk), n_photo_only = nrow(tpo), macro_f1 = if (nrow(tpo)) round(cs_macro_f1(tpo$top, tpo$label, sort(unique(tpo$label))), 4) else NA_real_,
                                    accuracy = if (nrow(tpo)) round(mean(tpo$top == tpo$label), 4) else NA_real_, species = length(unique(tpo$label))), "photo_only")
  write_md(Bt, Ab, Er); say("REPORT done: baselines %d of %d beaten (%d with the whole 95%% CI clear); ablation %d parts; errors %d confusions, %d missed items, %d held-out species",
                                       sum(Bt$beaten), nrow(Bt), sum(Bt$ci_clear %in% TRUE), nrow(Ab), nrow(Er$C), nrow(Er$M), nrow(Er$HS)) }
