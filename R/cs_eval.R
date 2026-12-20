## cs_eval.R - Canopy Sentinel fusion and test scoring: joins each observation's sound and photo answers with its place prior by weighted log-linear pooling or by Dempster's rule (reliability = the modality's validation accuracy lowered by the item's own quality), whichever scores higher on validation, keeps Dempster's conflict either way, calibrates and gates the joined answer (temperature, Mondrian conformal, four verdicts), and is the only step that reads test labels, once per frozen output, with a line in logs/test_reads.csv
## Use: Rscript R/cs_eval.R fuse sound=<preds tag> [photo=<preds tag>] [place=1] [seed=2026] [cal_frac=0.8] | test fused=<fused tag> [again=no] | test_camera camera=<camera preds tag> [again=no] | ci fused=<fused tag> [B=1000] (95% intervals for every number of a reading already taken, from its saved answers) | seeds tags=<test tag with SEED for the seed> [seeds=2026:2030] | status   [data=<dir>]
## Not: cs_heads.R - that answers one modality at a time with its own gate; this joins the modalities per observation (plan 3.5) and reads the section 4 numbers on test
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages(library(data.table))
source(file.path(here, "cs_lib.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data")))
PR <- file.path(DATA, "preds"); LG <- file.path(ROOT, "logs"); ITEMS <- file.path(DATA, "items", "items.csv")
for (d in c(PR, LG)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
ALPHA <- 0.05

read_pred <- function(tag) list(D = fread(file.path(PR, paste0(tag, ".csv"))), cls = readLines(file.path(PR, paste0(tag, "_classes.txt"))))
## calibrated probabilities of the items in ids, in the order of cls; a class the modality never learned gets 0; absent items give NA rows
align <- function(pr, ids, cls) {
  M <- matrix(NA_real_, length(ids), length(cls)); i <- match(ids, pr$D$item_id); ok <- !is.na(i); if (!any(ok)) return(M)
  pc <- paste0("p_", seq_along(pr$cls)); A <- as.matrix(pr$D[i[ok], ..pc]); j <- match(cls, pr$cls)
  B <- matrix(0, sum(ok), length(cls)); B[, !is.na(j)] <- A[, j[!is.na(j)], drop = FALSE]; M[ok, ] <- B / pmax(rowSums(B), 1e-12); M
}
## quality factor 0.5 to 1: the item's percentile among the training items of the same modality; unknown quality sits at the middle (0.75)
qfac <- function(x, ref) { ref <- ref[is.finite(ref)]; q <- rep(0.75, length(x)); if (length(ref) < 10) return(q); f <- ecdf(ref); ok <- is.finite(x); q[ok] <- 0.5 + 0.5 * f(x[ok]); q }
top_of <- function(P, cls) { t <- rep(NA_character_, nrow(P)); ok <- !is.na(P[, 1]); t[ok] <- cls[max.col(P[ok, , drop = FALSE], ties.method = "first")]; t }

if (verb == "fuse") {
  stag <- kv("sound"); ptag <- kv("photo", ""); use_place <- kv("place", "1") == "1"; seed <- as.integer(kv("seed", "2026")); cal_frac <- as.numeric(kv("cal_frac", "0.8"))
  if (is.null(stag)) stop("give sound=<preds tag>"); set.seed(seed); t0 <- Sys.time()
  I <- fread(ITEMS); S <- read_pred(stag); cls <- S$cls; K <- length(cls); Ph <- if (nzchar(ptag)) read_pred(ptag) else NULL
  ## observations: every observation with a scored sound or photo item; an observation's facts come from its sound item, else its photo item
  snd <- I[item_id %in% S$D$item_id, .(obs_id, s_item = item_id)]
  img <- if (is.null(Ph)) data.table(obs_id = character(), p_item = character()) else I[item_id %in% Ph$D$item_id, .(obs_id, p_item = item_id)]
  O <- merge(snd[!duplicated(obs_id)], img[!duplicated(obs_id)], by = "obs_id", all = TRUE)
  O <- cbind(O, I[match(fcoalesce(O$s_item, O$p_item), item_id), .(label, label_hidden, label_key, role, split, group, source, quality, stratum, year)])
  lab <- O$label; known <- O$role == "known" & !is.na(lab) & lab %in% cls
  Ps <- align(S, O$s_item, cls); Pp <- if (is.null(Ph)) matrix(NA_real_, nrow(O), K) else align(Ph, O$p_item, cls)
  ## place prior (plan 3.4): the habitat forest's 40-way suitability at the observation's place and month
  H <- matrix(NA_real_, nrow(O), K); imp <- rep(NA_real_, nrow(O))
  if (use_place) {
    PP <- fread(file.path(DATA, "items", "place_prior.csv")); km <- unique(I[role == "known" & !is.na(label_key) & label %in% cls, .(label, label_key)])
    hk <- paste0("hp_k", km$label_key[match(cls, km$label)])
    if (all(hk %in% names(PP))) { ip <- match(O$s_item, PP$item_id); ip2 <- match(O$p_item, PP$item_id); ip[is.na(ip)] <- ip2[is.na(ip)]; ok <- !is.na(ip)
      H[ok, ] <- as.matrix(PP[ip[ok], ..hk]); z <- rowSums(H) <= 0; z[is.na(z)] <- FALSE; H[z, ] <- NA; H <- H / rowSums(H) }
    else say("  place prior: %d of %d classes have no habitat column; place left out", sum(!(hk %in% names(PP))), K)
  }
  ## reliability w: the modality's validation accuracy (top-1 on validation observations of known species), lowered by the item's quality (plan 3.5)
  va <- O$split == "val" & known
  acc <- function(P, rows) { ok <- rows & !is.na(P[, 1]); if (!any(ok)) return(NA_real_); mean(top_of(P[ok, , drop = FALSE], cls) == lab[ok]) }
  w <- c(sound = acc(Ps, va), photo = acc(Pp, va), place = acc(H, va)); w[is.na(w)] <- 0
  AR <- fread(file.path(DATA, "feats", "audio", "audio_rows.csv"), select = c("item_id", "ok", "snr_db"))[ok == TRUE]
  pf <- file.path(DATA, "feats", "pics_convnext_tiny_22k_rows.csv"); PB <- if (file.exists(pf)) fread(pf, select = c("item_id", "ok", "blur"))[ok == TRUE] else data.table(item_id = character(), blur = numeric())
  trs <- I[split == "train" & modality == "sound", item_id]; trp <- I[split == "train" & source == "inaturalist" & modality == "picture", item_id]
  q_s <- qfac(AR$snr_db[match(O$s_item, AR$item_id)], AR[item_id %in% trs, snr_db])
  q_p <- qfac(log1p(PB$blur[match(O$p_item, PB$item_id)]), log1p(PB[item_id %in% trp, blur]))
  ## an absent modality is vacuous: all its mass on the whole frame (filled by column, never by a recycled row vector)
  bba <- function(P, wv) { m <- cbind(P * wv, theta = 1 - wv); na <- is.na(m[, 1]); if (any(na)) { m[na, 1:K] <- 0; m[na, K + 1] <- 1 }; m }
  ms <- bba(Ps, w["sound"] * q_s); mp <- bba(Pp, w["photo"] * q_p); mh <- bba(H, rep(w["place"], nrow(O)))
  bet <- function(m) { B <- m[, 1:K, drop = FALSE] + m[, K + 1] / K; B / rowSums(B) }
  c1 <- cs_ds_combine(ms, mp); c2 <- cs_ds_combine(c1$m, mh); Kc <- 1 - (1 - c1$conflict) * (1 - c2$conflict)
  B <- bet(c2$m)
  ## variants for the section 4 checks: one modality removed, no place, and log-linear pooling as the baseline
  B_nophoto <- bet(cs_ds_combine(ms, mh)$m); B_nosound <- bet(cs_ds_combine(mp, mh)$m); B_noplace <- bet(c1$m)
  llp <- function(...) { L <- Reduce(`+`, lapply(list(...), function(P) { X <- log(pmax(P, 1e-6)); X[is.na(X)] <- 0; X })); cs_softmax(L) }
  B_ll <- llp(Ps, Pp, H)
  ## temperature and the conformal gate on a seeded draw of calibration groups
  cg <- unique(O[split == "cal", group]); cg <- if (cal_frac < 1) sample(cg, max(1, round(cal_frac * length(cg)))) else cg
  ca <- O$split == "cal" & O$group %in% cg & known; yc <- match(lab[ca], cls)
  LB <- log(pmax(B, 1e-9)); Tf <- cs_temperature(LB[ca, , drop = FALSE], yc); Pds <- cs_softmax(LB / Tf)
  ## a second joining rule (plan 3.5, version 6.0): reliability-weighted log-linear pooling, one exponent per modality fitted on the same calibration draw by log loss;
  ## the rule with the higher validation macro-F1 over all validation observations is kept, and both are logged
  lp <- function(P) { X <- log(pmax(P, 1e-6)); X[is.na(X)] <- 0; X }; Ls <- lp(Ps); Lq <- lp(Pp); Lh <- lp(H)
  nll <- function(wv) { Z <- wv[1] * Ls[ca, , drop = FALSE] + wv[2] * Lq[ca, , drop = FALSE] + wv[3] * Lh[ca, , drop = FALSE]; Z <- Z - apply(Z, 1, max)
    -mean(Z[cbind(seq_len(nrow(Z)), yc)] - log(rowSums(exp(Z)))) }
  wl <- setNames(optim(c(1, 1, 1), nll, method = "L-BFGS-B", lower = rep(0, 3), upper = rep(5, 3))$par, c("sound", "photo", "place"))
  Pwl <- cs_softmax(wl[1] * Ls + wl[2] * Lq + wl[3] * Lh)
  vk <- which(va); mf <- function(t, r) if (length(r)) cs_macro_f1(t[r], lab[r], cls) else NA_real_
  f_rule <- c(ds = mf(top_of(Pds, cls), vk), loglinear = mf(top_of(Pwl, cls), vk)); rule <- if (isTRUE(f_rule[["loglinear"]] > f_rule[["ds"]])) "loglinear" else "ds"
  Pf <- if (rule == "ds") Pds else Pwl
  if (rule == "loglinear") { B_nophoto <- cs_softmax(wl[1] * Ls + wl[3] * Lh); B_nosound <- cs_softmax(wl[2] * Lq + wl[3] * Lh); B_noplace <- cs_softmax(wl[1] * Ls + wl[2] * Lq) }
  cfit <- cs_conformal_fit((1 - Pf)[ca, , drop = FALSE], yc, K); CP <- cs_conformal_p(1 - Pf, cfit, u = cs_unif_of(O$obs_id))
  snd_v <- S$D$verdict[match(O$s_item, S$D$item_id)]; noise <- !is.na(snd_v) & snd_v == "noise" & is.na(O$p_item)
  ## the joined answer's novelty (plan 3.5, version 7.0): Fisher's combination of the present modalities' novelty p-values, with a split conformal p against the
  ## calibration observations that have the same modalities present; place does not enter it. A pattern with under 10 such observations takes Bonferroni's bound instead
  np_of <- function(pr, ids) if (is.null(pr) || !("nov_p" %in% names(pr$D))) rep(NA_real_, length(ids)) else pr$D$nov_p[match(ids, pr$D$item_id)]
  NPm <- cbind(sound = np_of(S, O$s_item), photo = np_of(Ph, O$p_item)); pat <- paste0(ifelse(is.na(NPm[, 1]), "", "s"), ifelse(is.na(NPm[, 2]), "", "p"))
  fst <- cs_fisher(NPm); nov_p <- rep(NA_real_, nrow(O)); uo <- cs_unif_of(O$obs_id); nov_cal <- list()
  for (g in setdiff(unique(pat), "")) { r <- pat == g; cg_s <- sort(fst[ca & r])
    if (length(cg_s) >= 10) { nov_cal[[g]] <- cg_s; nov_p[r] <- cs_novel_p(fst[r], cg_s, u = uo[r]) } else nov_p[r] <- pmin(1, nchar(g) * apply(NPm[r, , drop = FALSE], 1, min, na.rm = TRUE)) }
  ## naming threshold (plan 3.7, version 6.0): the lowest calibrated top probability at which the names given on calibration are right 90% of the time or more
  pc <- Pf[ca, , drop = FALSE]; tc <- max.col(pc, ties.method = "first"); ptc <- pc[cbind(seq_len(nrow(pc)), tc)]
  nt <- cs_thr_at_precision(ptc, cls[tc] == lab[ca], 0.90); nt$named <- mean(ptc >= nt$thr)
  V <- cs_verdict(CP, alpha = ALPHA, noise_p = as.numeric(noise), noise_thr = 0.5, classes = cls, P = Pf, name_thr = nt$thr, novel_p = nov_p)
  ## the answer is the most probable species; the gate's verdict comes from how many species stay plausible
  ti <- max.col(Pf, ties.method = "first"); ftop <- cls[ti]; cpt <- CP[cbind(seq_len(nrow(O)), ti)]
  ## triage inputs (plan 3.9): novelty as the percentile among calibration known items of each modality, implausibility against the species' 5th-percentile suitability
  nov <- function(pr, ids) { x <- pr$D$novelty[match(ids, pr$D$item_id)]; ref <- pr$D[item_id %in% O$s_item[ca] | item_id %in% O$p_item[ca], novelty]; qfac(x, ref) * 2 - 1 }
  nv <- pmax(nov(S, O$s_item), if (is.null(Ph)) -Inf else nov(Ph, O$p_item), na.rm = TRUE)
  if (use_place && file.exists(file.path(LG, "habitat_oob.csv"))) { HO <- fread(file.path(LG, "habitat_oob.csv")); kk <- km$label_key[match(ftop, km$label)]
    q05 <- HO$q05[match(paste0("k", kk), HO$cls)]; ht <- H[cbind(seq_len(nrow(O)), ti)]; imp <- pmax(0, 1 - ht / q05); imp[!is.finite(imp)] <- NA }
  out <- cbind(O[, .(obs_id, s_item, p_item, split, role, group, source, stratum, quality, year)],
               data.table(verdict = V$verdict, top = ftop, n_plausible = V$n_plausible, cp_top = cpt, cp_max = V$p_top, p_top = apply(Pf, 1, max), conflict = round(Kc, 5), conflict_sp = round(c1$conflict, 5),
                          q_s, q_p, novelty = nv, nov_p = nov_p, nov_stat = fst, implaus = imp, noise = noise, s_top = top_of(Ps, cls), p_top_mod = top_of(Pp, cls), h_top = top_of(H, cls),
                          ll_top = top_of(B_ll, cls), nophoto_top = top_of(B_nophoto, cls), nosound_top = top_of(B_nosound, cls), noplace_top = top_of(B_noplace, cls)),
               setnames(as.data.table(Pf), paste0("pf_", seq_len(K))), setnames(as.data.table(CP), paste0("cp_", seq_len(K))))
  tag <- sprintf("fused_%s_%s%s_s%d", stag, if (nzchar(ptag)) ptag else "nophoto", if (use_place) "" else "_noplace", seed)
  fwrite(out, file.path(PR, paste0(tag, ".csv"))); writeLines(cls, file.path(PR, paste0(tag, "_classes.txt")))
  ## the joined answer's own pieces for the app's live path (app/infer.R): reliabilities, the quality references, temperature and the gate's calibration
  saveRDS(list(tag = tag, sound = stag, photo = ptag, place = use_place, classes = cls, w = w, snr_ref = AR[item_id %in% trs, snr_db], blur_ref = log1p(PB[item_id %in% trp, blur]),
               temperature = Tf, conformal = cfit, alpha = ALPHA, name_thr = nt$thr, rule = rule, wl = wl, nov_cal = nov_cal, label_key = if (use_place) km$label_key[match(cls, km$label)] else NULL, made = stamp()),
          file.path(DATA, "models", paste0("live_", tag, ".rds")))
  ## validation numbers only (choices are made here; test is read by the test verb)
  vk <- which(va); pair <- !is.na(O$s_item) & !is.na(O$p_item); vp <- which(va & pair)
  mf <- function(t, r) if (length(r)) cs_macro_f1(t[r], lab[r], cls) else NA_real_
  cov <- if (length(vk)) mean(CP[cbind(vk, match(lab[vk], cls))] > ALPHA) else NA_real_
  ## on validation the unfamiliar items are the unlabelled pool's species outside the known classes (the held-out species are read on test only, plan 2.4), as in cs_heads.R
  vh <- which(O$split == "val" & O$role == "unlabelled" & !is.na(O$label_hidden) & !(O$label_hidden %in% cls))
  auh <- if (length(vh) && length(vk)) cs_auroc(1 - V$p_top[c(vh, vk)], c(rep(TRUE, length(vh)), rep(FALSE, length(vk)))) else NA_real_
  au_ok <- function(s, pos) { ok <- is.finite(s); if (sum(ok & pos) && sum(ok & !pos)) cs_auroc(s[ok], pos[ok]) else NA_real_ }
  aun <- if (length(vh) && length(vk)) au_ok(1 - nov_p[c(vh, vk)], c(rep(TRUE, length(vh)), rep(FALSE, length(vk)))) else NA_real_
  unf <- c(known = if (length(vk)) mean(V$verdict[vk] == "unfamiliar") else NA_real_, new = if (length(vh)) mean(V$verdict[vh] == "unfamiliar") else NA_real_)
  lg <- data.table(time = stamp(), tag, sound = stag, photo = ptag, place = use_place, seed, observations = nrow(O), paired = sum(pair), K,
                   w_sound = round(w["sound"], 4), w_photo = round(w["photo"], 4), w_place = round(w["place"], 4), temperature = round(Tf, 4),
                   val_f1_fused = round(mf(out$top, vk), 4), val_f1_paired_fused = round(mf(out$top, vp), 4), val_f1_paired_sound = round(mf(out$s_top, vp), 4),
                   val_f1_paired_photo = round(mf(out$p_top_mod, vp), 4), val_f1_paired_loglinear = round(mf(out$ll_top, vp), 4), val_f1_noplace = round(mf(out$noplace_top, vk), 4),
                   val_ece = round(if (length(vk)) cs_ece(Pf[vk, , drop = FALSE], match(lab[vk], cls)) else NA_real_, 4), val_coverage = round(cov, 4), val_heldout_auroc = round(auh, 4),
                   val_novel_auroc = round(aun, 4), val_unfam_known = round(unf[["known"]], 4), val_unfam_new = round(unf[["new"]], 4),
                   rule, val_f1_ds = round(f_rule[["ds"]], 4), val_f1_loglinear_weighted = round(f_rule[["loglinear"]], 4), wl_sound = round(wl[["sound"]], 4), wl_photo = round(wl[["photo"]], 4), wl_place = round(wl[["place"]], 4),
                   name_thr = signif(nt$thr, 4), name_cal_precision = round(nt$precision, 4), name_cal_named = round(nt$named, 4),
                   val_named = round(if (length(vk)) mean(V$verdict[vk] == "known") else NA_real_, 4), val_named_right = round(if (any(V$verdict[vk] == "known")) mean(ftop[vk][V$verdict[vk] == "known"] == lab[vk][V$verdict[vk] == "known"]) else NA_real_, 4),
                   minutes = round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 2))
  cs_log_append(lg, file.path(LG, "fusion.csv"))
  say("FUSE %s: %d observations (%d with sound and photo), %d classes; reliability sound %.3f, photo %.3f, place %.3f; temperature %.3f",
      tag, nrow(O), sum(pair), K, w["sound"], w["photo"], w["place"], Tf)
  say("  validation macro-F1: fused %.3f (all %d), paired: fused %.3f, sound %.3f, photo %.3f, log-linear %.3f (%d); without place %.3f",
      lg$val_f1_fused, length(vk), lg$val_f1_paired_fused, lg$val_f1_paired_sound, lg$val_f1_paired_photo, lg$val_f1_paired_loglinear, length(vp), lg$val_f1_noplace)
  say("  joining rule kept: %s (validation macro-F1: Dempster-Shafer %.3f, weighted log-linear %.3f with exponents sound %.2f, photo %.2f, place %.2f); naming threshold %.3f, validation named %.0f%%, right %.3f",
      rule, f_rule[["ds"]], f_rule[["loglinear"]], wl[["sound"]], wl[["photo"]], wl[["place"]], nt$thr, 100 * lg$val_named, lg$val_named_right)
  say("  validation ECE %.3f, coverage %.3f (target 0.95), stand-in AUROC: class-wise gate %.3f, novelty gate %.3f (%d stand-ins); called unfamiliar: known %.3f, stand-ins %.3f; verdicts %s",
      lg$val_ece, cov, auh, aun, length(vh), unf[["known"]], unf[["new"]], paste(names(table(V$verdict)), table(V$verdict), sep = ":", collapse = " "))
}

if (verb == "test") {
  ftag <- kv("fused"); if (is.null(ftag)) stop("give fused=<fused tag>")
  ff <- file.path(PR, paste0(ftag, ".csv")); F <- fread(ff); cls <- readLines(file.path(PR, paste0(ftag, "_classes.txt"))); K <- length(cls)
  ## a column that is empty in every row comes back from fread as logical
  for (c in c("s_item", "p_item", "s_top", "p_top_mod", "h_top", "ll_top", "nophoto_top", "nosound_top", "noplace_top")) set(F, j = c, value = as.character(F[[c]]))
  for (c in intersect(c("q_s", "q_p", "novelty", "nov_p", "conflict", "implaus", "cp_max", "cp_top"), names(F))) set(F, j = c, value = as.numeric(F[[c]]))
  if (!("nov_p" %in% names(F))) stop("this fused output has no novelty p-value (plan 7.0, 3.5); fuse it again with the version 7.0 heads")
  mh <- unname(digest::digest(file = ff, algo = "md5")); dh <- unname(digest::digest(file = ITEMS, algo = "md5")); tr_f <- file.path(LG, "test_reads.csv")
  if (file.exists(tr_f) && kv("again", "no") != "yes") { R0 <- fread(tr_f); if (any(R0$model_md5 == mh)) stop("this frozen output was already scored on test (", ftag, "); a frozen model is scored on test once (plan 5)") }
  ## a photo-only observation has an empty recording id: the test read logged before this fix joined the raw ids, so photo-only observations got no label and were left out of it (docs/REPORT.md scores the 124 known ones separately)
  I <- fread(ITEMS, select = c("item_id", "obs_id", "label", "label_hidden")); F[, label := I$label[match(cs_first_item(s_item, p_item), I$item_id)]]
  ## test observations and the held-out species (their own split, never used before this read, plan 2.4)
  te <- F[split %in% c("test", "heldout")]; tk <- te[split == "test" & role == "known" & label %in% cls]; y <- match(tk$label, cls)
  res <- list(); add <- function(metric, est, lo = NA_real_, hi = NA_real_, bar = "", pass = NA, n = NA_integer_) res[[length(res) + 1]] <<- data.table(metric, est = round(est, 4), lo = round(lo, 4), hi = round(hi, 4), bar, pass, n)
  f1g <- function(t, d) function(ix) cs_macro_f1(t[ix], d$label[ix], cls)
  ## headline: fused known-species macro-F1 with a group bootstrap CI (recordists, observers, sites)
  ci <- cs_boot_ci(f1g(tk$top, tk), nrow(tk), B = 1000, seed = 2026, groups = tk$group); add("fused macro-F1", ci["est"], ci["lo"], ci["hi"], ">= 0.90", ci["est"] >= 0.90, nrow(tk))
  add("95% CI half-width, fused macro-F1", (ci["hi"] - ci["lo"]) / 2, bar = "<= 0.05", pass = (ci["hi"] - ci["lo"]) / 2 <= 0.05)
  rec <- sapply(cls, function(k) { r <- tk$label == k; if (!any(r)) NA_real_ else mean(tk$top[r] == k) }); add("worst known-species recall", min(rec, na.rm = TRUE), bar = ">= 0.50", pass = min(rec, na.rm = TRUE) >= 0.50, n = sum(!is.na(rec)))
  ## the same read, species by species, for the species page and the model card (no second test read: the same rows and the same answers)
  pc <- data.table(species = cls, n_test = vapply(cls, function(k) sum(tk$label == k), 1L), recall = round(rec, 4),
                   precision = round(vapply(cls, function(k) { r <- tk$top == k; if (!any(r)) NA_real_ else mean(tk$label[r] == k) }, 0), 4))
  pc[, f1 := round(fifelse(recall + precision > 0, 2 * recall * precision / (recall + precision), 0), 4)]; fwrite(pc, file.path(LG, paste0("test_", ftag, "_species.csv")))
  for (m in c("s_top", "p_top_mod", "h_top")) { r <- !is.na(tk[[m]]); if (any(r)) { v <- cs_macro_f1(tk[[m]][r], tk$label[r], cls); add(paste("alone macro-F1,", c(s_top = "sound", p_top_mod = "photo", h_top = "place")[m]), v, bar = if (m == "h_top") "" else ">= 0.80", pass = if (m == "h_top") NA else v >= 0.80, n = sum(r)) } }
  ## paired observations: fusion gain over the best single modality (picked on validation in the fusion log), one modality removed, settled conflicts
  pk <- tk[!is.na(s_item) & !is.na(p_item)]
  if (nrow(pk) >= 20) {
    fl <- fread(file.path(LG, "fusion.csv"))[tag == ftag][.N]; best <- if (isTRUE(fl$val_f1_paired_photo >= fl$val_f1_paired_sound)) "p_top_mod" else "s_top"
    pt <- cs_perm_test_f1(pk[[best]], pk$top, pk$label, B = 2000, seed = 2026); add(sprintf("fusion gain over %s alone (paired), points", c(s_top = "sound", p_top_mod = "photo")[best]), 100 * pt["gain"], bar = ">= 5, p < 0.01", pass = 100 * pt["gain"] >= 5 & pt["p"] < 0.01, n = nrow(pk))
    add("fusion gain permutation p", pt["p"], bar = "< 0.01", pass = pt["p"] < 0.01)
    full <- mean(pk$top == pk$label); add("accuracy with photo removed / full", mean(pk$nophoto_top == pk$label) / full, bar = ">= 0.90", pass = mean(pk$nophoto_top == pk$label) / full >= 0.90, n = nrow(pk))
    add("accuracy with sound removed / full", mean(pk$nosound_top == pk$label) / full, bar = ">= 0.90", pass = mean(pk$nosound_top == pk$label) / full >= 0.90, n = nrow(pk))
    add("log-linear pooling macro-F1 (paired)", cs_macro_f1(pk$ll_top, pk$label, cls), n = nrow(pk)); add("fused macro-F1 (paired)", cs_macro_f1(pk$top, pk$label, cls), n = nrow(pk))
    cf <- pk[s_top != p_top_mod]; if (nrow(cf)) add("cross-modal conflicts settled (right or ambiguous)", mean(cf$top == cf$label | cf$verdict == "ambiguous"), bar = ">= 0.80", pass = mean(cf$top == cf$label | cf$verdict == "ambiguous") >= 0.80, n = nrow(cf))
  }
  ## calibration and the open-set gate
  Pf <- as.matrix(tk[, paste0("pf_", seq_len(K)), with = FALSE]); CPk <- as.matrix(tk[, paste0("cp_", seq_len(K)), with = FALSE])
  e <- cs_ece(Pf, y); add("expected calibration error", e, bar = "<= 0.05", pass = e <= 0.05, n = nrow(tk))
  cv <- mean(CPk[cbind(seq_len(nrow(tk)), y)] > ALPHA); add("conformal coverage", cv, bar = "0.93 to 0.97", pass = abs(cv - 0.95) <= 0.02, n = nrow(tk))
  amb <- tk$verdict == "ambiguous"; if (any(amb) && any(!amb)) add("ambiguous error rate / rest", mean(tk$top[amb] != tk$label[amb]) / max(mean(tk$top[!amb] != tk$label[!amb]), 1e-9), bar = ">= 2", pass = mean(tk$top[amb] != tk$label[amb]) / max(mean(tk$top[!amb] != tk$label[!amb]), 1e-9) >= 2, n = sum(amb))
  th <- te[split == "heldout"]
  add("known items called unfamiliar (about 0.05 by design)", mean(tk$verdict == "unfamiliar"), n = nrow(tk))
  ## plan 3.7, version 7.0: the held-out species are flagged by the novelty gate's p-value
  if (nrow(th)) { sc <- c(1 - th$nov_p, 1 - tk$nov_p); pos <- c(rep(TRUE, nrow(th)), rep(FALSE, nrow(tk))); okn <- is.finite(sc); sc <- sc[okn]; pos <- pos[okn]
    add("held-out species called unfamiliar", mean(th$verdict == "unfamiliar"), n = nrow(th))
    a <- cs_auroc(sc, pos); fp <- cs_fpr_at_tpr(sc, pos, 0.95); kl <- mean(th$verdict == "known")
    add("held-out species flagged, AUROC", a, bar = ">= 0.90", pass = a >= 0.90, n = nrow(th)); add("held-out species, FPR at 95% TPR", fp, bar = "<= 0.35", pass = fp <= 0.35, n = nrow(th))
    add("held-out items given a known label", kl, bar = "<= 0.10", pass = kl <= 0.10, n = nrow(th)) }
  ## quality: archive grades D and E (1, 2) against A (5); the worst signal-to-noise quartile against the best
  g <- tk[!is.na(quality)]; if (nrow(g[quality %in% 1:2]) && nrow(g[quality == 5])) { r <- mean(g[quality %in% 1:2, top == label]) / mean(g[quality == 5, top == label])
    add("grade D and E accuracy / grade A", r, bar = ">= 0.75", pass = r >= 0.75, n = nrow(g)); sp <- suppressWarnings(cor(1 - g$p_top, g$quality, method = "spearman")); add("Spearman of uncertainty with grade", sp, bar = "<= -0.5", pass = sp <= -0.5, n = nrow(g)) }
  qq <- tk[!is.na(s_item)]; if (nrow(qq) >= 40) { lo_q <- qq$q_s <= quantile(qq$q_s, 0.25); hi_q <- qq$q_s >= quantile(qq$q_s, 0.75)
    r <- mean(qq$top[lo_q] == qq$label[lo_q]) / mean(qq$top[hi_q] == qq$label[hi_q]); add("worst-quality quartile accuracy / best", r, bar = ">= 0.80", pass = r >= 0.80, n = nrow(qq)) }
  R <- rbindlist(res); R[, `:=`(time = stamp(), fused = ftag)]
  fwrite(R, file.path(LG, paste0("test_", ftag, ".csv")))
  fwrite(data.table(time = stamp(), what = paste("fused test", ftag), model_md5 = mh, data_md5 = dh, n = nrow(te), plan = "9.0"), tr_f, append = file.exists(tr_f))
  print(R[, .(metric, est, lo, hi, bar, pass, n)])
  say("TEST %s: %d test observations (%d known, %d held-out); %d of %d bars met; logged in %s", ftag, nrow(te), nrow(tk), nrow(th), sum(R$pass %in% TRUE), sum(!is.na(R$pass)), tr_f)
}

if (verb == "ci") {
  ## 95% intervals for the numbers of a test reading already taken, from the very rows that reading scored: no model reads test again and nothing is chosen from them.
  ## A percentile bootstrap that redraws whole groups (recordists, observers, camera sites), the known rows and the held-out rows apart, B draws from seed 2026.
  ## Each estimate is first recomputed on all rows, and an interval is written into the reading's log only where the recomputed estimate equals the logged one;
  ## a p-value or a design figure (the CI half-width) gets none. Every interval is also kept in logs/test_<tag>_ci.csv with how it was drawn.
  ftag <- kv("fused"); mtag <- kv("camera"); if (is.null(ftag) == is.null(mtag)) stop("give fused=<fused tag> or camera=<camera preds tag>")
  B <- as.integer(kv("B", "1000")); tag <- if (is.null(ftag)) mtag else ftag; nz <- NULL
  lf <- file.path(LG, paste0("test_", tag, ".csv")); if (!file.exists(lf)) stop("no test reading is logged for ", tag, "; the intervals come after the one reading"); L0 <- fread(lf)
  if (!is.null(ftag)) {
  F <- fread(file.path(PR, paste0(ftag, ".csv"))); cls <- readLines(file.path(PR, paste0(ftag, "_classes.txt"))); K <- length(cls)
  for (c in c("s_item", "p_item", "s_top", "p_top_mod", "h_top", "ll_top", "nophoto_top", "nosound_top", "noplace_top")) set(F, j = c, value = as.character(F[[c]]))
  for (c in intersect(c("q_s", "q_p", "novelty", "nov_p", "conflict", "implaus", "cp_max", "cp_top"), names(F))) set(F, j = c, value = as.numeric(F[[c]]))
  I <- fread(ITEMS, select = c("item_id", "obs_id", "label", "label_hidden")); n0 <- L0[metric == "fused macro-F1", n][1]
  ## the rows the logged reading scored: a reading taken before the photo-only fix (see the test verb) joined each label through the recording id alone
  lab_fix <- I$label[match(cs_first_item(F$s_item, F$p_item), I$item_id)]; lab_old <- I$label[match(F$s_item, I$item_id)]; nk <- function(l) sum(F$split == "test" & F$role == "known" & l %in% cls)
  rows_how <- "labels joined through each observation's first item"; F[, label := lab_fix]
  if (!is.na(n0) && nk(lab_fix) != n0 && nk(lab_old) == n0) { F[, label := lab_old]; rows_how <- "labels joined through the recording id alone, as the logged reading did (photo-only observations unlabelled, docs/REPORT.md scores them apart)" }
  te <- F[split %in% c("test", "heldout")]; tk <- te[split == "test" & role == "known" & label %in% cls]; th <- te[split == "heldout"]; y <- match(tk$label, cls)
  Pf <- as.matrix(tk[, paste0("pf_", seq_len(K)), with = FALSE]); CPk <- as.matrix(tk[, paste0("cp_", seq_len(K)), with = FALSE])
  fl <- fread(file.path(LG, "fusion.csv"))[tag == ftag][.N]; best <- if (isTRUE(fl$val_f1_paired_photo >= fl$val_f1_paired_sound)) "p_top_mod" else "s_top"
  mf <- function(t, l) cs_macro_f1(t, l, cls); pkf <- function(ik) ik[!is.na(tk$s_item[ik]) & !is.na(tk$p_item[ik])]
  nov <- function(ik, ih) { s <- c(1 - th$nov_p[ih], 1 - tk$nov_p[ik]); p <- c(rep(TRUE, length(ih)), rep(FALSE, length(ik))); o <- is.finite(s); list(s = s[o], p = p[o]) }
  ## every number as the test verb computes it, as a function of the known rows ik and the held-out rows ih drawn
  M <- list(
    "worst known-species recall" = function(ik, ih) min(vapply(cls, function(k) { s <- tk$label[ik] == k; if (!any(s)) NA_real_ else mean(tk$top[ik][s] == k) }, 0), na.rm = TRUE),
    "alone macro-F1, sound" = function(ik, ih) { t <- tk$s_top[ik]; r <- !is.na(t); mf(t[r], tk$label[ik][r]) },
    "alone macro-F1, photo" = function(ik, ih) { t <- tk$p_top_mod[ik]; r <- !is.na(t); mf(t[r], tk$label[ik][r]) },
    "alone macro-F1, place" = function(ik, ih) { t <- tk$h_top[ik]; r <- !is.na(t); mf(t[r], tk$label[ik][r]) },
    gain = function(ik, ih) { j <- pkf(ik); lv <- sort(unique(tk$label[j])); 100 * (cs_macro_f1(tk$top[j], tk$label[j], lv) - cs_macro_f1(tk[[best]][j], tk$label[j], lv)) },
    "accuracy with photo removed / full" = function(ik, ih) { j <- pkf(ik); mean(tk$nophoto_top[j] == tk$label[j]) / mean(tk$top[j] == tk$label[j]) },
    "accuracy with sound removed / full" = function(ik, ih) { j <- pkf(ik); mean(tk$nosound_top[j] == tk$label[j]) / mean(tk$top[j] == tk$label[j]) },
    "log-linear pooling macro-F1 (paired)" = function(ik, ih) { j <- pkf(ik); mf(tk$ll_top[j], tk$label[j]) },
    "fused macro-F1 (paired)" = function(ik, ih) { j <- pkf(ik); mf(tk$top[j], tk$label[j]) },
    "cross-modal conflicts settled (right or ambiguous)" = function(ik, ih) { j <- pkf(ik); j <- j[which(tk$s_top[j] != tk$p_top_mod[j])]; mean(tk$top[j] == tk$label[j] | tk$verdict[j] == "ambiguous") },
    "expected calibration error" = function(ik, ih) cs_ece(Pf[ik, , drop = FALSE], y[ik]),
    "conformal coverage" = function(ik, ih) mean(CPk[cbind(ik, y[ik])] > ALPHA),
    "ambiguous error rate / rest" = function(ik, ih) { a <- tk$verdict[ik] == "ambiguous"; e <- tk$top[ik] != tk$label[ik]; mean(e[a]) / max(mean(e[!a]), 1e-9) },
    "known items called unfamiliar (about 0.05 by design)" = function(ik, ih) mean(tk$verdict[ik] == "unfamiliar"),
    "held-out species called unfamiliar" = function(ik, ih) mean(th$verdict[ih] == "unfamiliar"),
    "held-out species flagged, AUROC" = function(ik, ih) { z <- nov(ik, ih); cs_auroc(z$s, z$p) },
    "held-out species, FPR at 95% TPR" = function(ik, ih) { z <- nov(ik, ih); cs_fpr_at_tpr(z$s, z$p, 0.95) },
    "held-out items given a known label" = function(ik, ih) mean(th$verdict[ih] == "known"),
    "grade D and E accuracy / grade A" = function(ik, ih) { j <- ik[!is.na(tk$quality[ik])]; h <- tk$top[j] == tk$label[j]; q <- tk$quality[j]; mean(h[q %in% 1:2]) / mean(h[q == 5]) },
    "Spearman of uncertainty with grade" = function(ik, ih) { j <- ik[!is.na(tk$quality[ik])]; suppressWarnings(cor(1 - tk$p_top[j], tk$quality[j], method = "spearman")) },
    "worst-quality quartile accuracy / best" = function(ik, ih) { j <- ik[!is.na(tk$s_item[ik])]; q <- tk$q_s[j]; h <- tk$top[j] == tk$label[j]; mean(h[q <= quantile(q, 0.25)]) / mean(h[q >= quantile(q, 0.75)]) })
  names(M)[names(M) == "gain"] <- sprintf("fusion gain over %s alone (paired), points", c(s_top = "sound", p_top_mod = "photo")[best])
  } else {
    ## the camera reading's rows exactly as the test_camera verb takes them; its macro-F1 keeps the interval drawn at the reading
    Mc <- fread(file.path(PR, paste0(mtag, ".csv"))); cls <- readLines(file.path(PR, paste0(mtag, "_classes.txt"))); K <- length(cls)
    I <- fread(ITEMS, select = c("item_id", "label", "role", "split", "group")); Mc <- merge(Mc, I, by = "item_id")
    te <- Mc[split %in% c("test", "heldout")]; tk <- te[split == "test" & role %in% c("known", "empty") & label %in% cls]; th <- te[split == "heldout"]; y <- match(tk$label, cls)
    nz <- te[split == "test" & role %in% c("empty", "false_trigger", "known")]; isn <- nz$role %in% c("empty", "false_trigger"); rows_how <- "the camera reading's own rows"
    Pm <- as.matrix(tk[, paste0("p_", seq_len(K)), with = FALSE]); CPm <- as.matrix(tk[, paste0("cp_", seq_len(K)), with = FALSE])
    nov <- function(ik, ih) { s <- c(1 - th$nov_p[ih], 1 - tk$nov_p[ik]); p <- c(rep(TRUE, length(ih)), rep(FALSE, length(ik))); o <- is.finite(s); list(s = s[o], p = p[o]) }
    M <- list(
      "worst camera-class recall" = function(ik, ih) min(vapply(cls, function(k) { s <- tk$label[ik] == k; if (!any(s)) NA_real_ else mean(tk$top[ik][s] == k) }, 0), na.rm = TRUE),
      "expected calibration error" = function(ik, ih) cs_ece(Pm[ik, , drop = FALSE], y[ik]),
      "conformal coverage" = function(ik, ih) mean(CPm[cbind(ik, y[ik])] > ALPHA),
      "ambiguous error rate / rest" = function(ik, ih) { a <- tk$verdict[ik] == "ambiguous"; e <- tk$top[ik] != tk$label[ik]; mean(e[a]) / max(mean(e[!a]), 1e-9) },
      "known frames called unfamiliar (about 0.05 by design)" = function(ik, ih) mean(tk$verdict[ik] == "unfamiliar"),
      "held-out camera classes called unfamiliar" = function(ik, ih) mean(th$verdict[ih] == "unfamiliar"),
      "held-out camera classes flagged, AUROC" = function(ik, ih) { z <- nov(ik, ih); cs_auroc(z$s, z$p) },
      "held-out camera classes, FPR at 95% TPR" = function(ik, ih) { z <- nov(ik, ih); cs_fpr_at_tpr(z$s, z$p, 0.95) },
      "held-out frames given a known label" = function(ik, ih) mean(th$verdict[ih] == "known"),
      "false triggers against animal frames, AUROC" = function(ik, ih, iz) cs_auroc(nz$noise_p[iz], isn[iz]),
      "frames called noise, precision" = function(ik, ih, iz) { cn <- nz$verdict[iz] == "noise"; mean(isn[iz][cn]) })
  }
  grp <- function(g) { g <- as.character(g); na <- is.na(g) | !nzchar(g); g[na] <- paste("row", which(na)); unname(split(seq_along(g), g)) }
  Gk <- grp(tk$group); Gh <- grp(th$group); Gz <- if (is.null(nz)) list() else grp(nz$group); one <- function(G) if (length(G)) unlist(G[sample.int(length(G), replace = TRUE)], use.names = FALSE) else integer()
  set.seed(2026); D <- replicate(B, list(k = one(Gk), h = one(Gh), z = one(Gz)), simplify = FALSE)   # the frames the noise numbers read are drawn by their own sites
  ev <- function(f, d) if (length(formals(f)) >= 3) f(d$k, d$h, d$z) else f(d$k, d$h); t0 <- Sys.time()
  CI <- rbindlist(lapply(names(M), function(m) {
    e0 <- ev(M[[m]], list(k = seq_len(nrow(tk)), h = seq_len(nrow(th)), z = if (is.null(nz)) integer() else seq_len(nrow(nz))))
    v <- vapply(D, function(d) { x <- tryCatch(suppressWarnings(ev(M[[m]], d)), error = function(e) NA_real_); if (length(x) == 1 && is.finite(x)) x else NA_real_ }, 0)
    q <- quantile(v, c(0.025, 0.975), na.rm = TRUE, names = FALSE); lg <- L0[metric == m]
    data.table(metric = m, est_logged = if (nrow(lg)) lg$est[nrow(lg)] else NA_real_, est_again = round(e0, 4), lo = round(q[1], 4), hi = round(q[2], 4), draws_used = sum(is.finite(v))) }))
  CI[, same := !is.na(est_logged) & abs(est_logged - est_again) < 1e-4]
  CI[, `:=`(time = stamp(), reading = tag, B = B, seed = 2026L, groups_known = length(Gk), groups_heldout = length(Gh), rows = rows_how, known_rows = nrow(tk), heldout_rows = nrow(th),
    how = "percentile bootstrap redrawing whole groups, known and held-out rows apart, from the saved answers of the one test reading")]
  fwrite(CI, file.path(LG, paste0("test_", tag, "_ci.csv")))
  L0[, `:=`(lo = as.numeric(lo), hi = as.numeric(hi))]   # a log whose intervals are all empty comes back from fread as logical
  ## the fused macro-F1's own interval, drawn at the reading, is not in M and stays as it was
  for (i in which(CI$same)) { r <- which(L0$metric == CI$metric[i]); r <- r[length(r)]; set(L0, r, "lo", CI$lo[i]); set(L0, r, "hi", CI$hi[i]) }
  fwrite(L0, lf); print(CI[, .(metric, est_logged, est_again, lo, hi, draws_used, same)])
  say("CI %s: %d numbers, %d recomputed equal to the log and given an interval (%d draws of %d known and %d held-out groups, %.1f min) -> %s", tag, nrow(CI), sum(CI$same), B, length(Gk), length(Gh),
      as.numeric(difftime(Sys.time(), t0, units = "mins")), lf)
}

if (verb == "test_camera") {
  ## the camera-trap head read once on test with the section 4 bars that apply to it: macro-F1 over the camera classes plus empty with a group bootstrap CI, calibration and conformal coverage, the held-out camera classes against the novelty gate, and false triggers against the noise detector (plan 3.3, 3.8, 4, 5)
  mtag <- kv("camera"); if (is.null(mtag)) stop("give camera=<camera preds tag>")
  ff <- file.path(PR, paste0(mtag, ".csv")); M <- fread(ff); cls <- readLines(file.path(PR, paste0(mtag, "_classes.txt"))); K <- length(cls)
  if (!all(paste0("cp_", seq_len(K)) %in% names(M))) stop("this camera output has no conformal p-values per class")
  mh <- unname(digest::digest(file = ff, algo = "md5")); dh <- unname(digest::digest(file = ITEMS, algo = "md5")); tr_f <- file.path(LG, "test_reads.csv")
  if (file.exists(tr_f) && kv("again", "no") != "yes") { R0 <- fread(tr_f); if (any(R0$model_md5 == mh)) stop("this frozen output was already scored on test (", mtag, "); a frozen model is scored on test once (plan 5)") }
  I <- fread(ITEMS, select = c("item_id", "label", "role", "split", "group")); M <- merge(M, I, by = "item_id")
  te <- M[split %in% c("test", "heldout")]; tk <- te[split == "test" & role %in% c("known", "empty") & label %in% cls]; y <- match(tk$label, cls)
  res <- list(); add <- function(metric, est, lo = NA_real_, hi = NA_real_, bar = "", pass = NA, n = NA_integer_) res[[length(res) + 1]] <<- data.table(metric, est = round(est, 4), lo = round(lo, 4), hi = round(hi, 4), bar, pass, n)
  ci <- cs_boot_ci(function(ix) cs_macro_f1(tk$top[ix], tk$label[ix], cls), nrow(tk), B = 1000, seed = 2026, groups = tk$group)
  add("camera macro-F1", ci["est"], ci["lo"], ci["hi"], ">= 0.80", ci["est"] >= 0.80, nrow(tk)); add("95% CI half-width, camera macro-F1", (ci["hi"] - ci["lo"]) / 2, bar = "<= 0.05", pass = (ci["hi"] - ci["lo"]) / 2 <= 0.05)
  rec <- sapply(cls, function(k) { r <- tk$label == k; if (!any(r)) NA_real_ else mean(tk$top[r] == k) }); add("worst camera-class recall", min(rec, na.rm = TRUE), bar = ">= 0.50", pass = min(rec, na.rm = TRUE) >= 0.50, n = sum(!is.na(rec)))
  pc <- data.table(class = cls, n_test = vapply(cls, function(k) sum(tk$label == k), 1L), recall = round(rec, 4),
                   precision = round(vapply(cls, function(k) { r <- tk$top == k; if (!any(r)) NA_real_ else mean(tk$label[r] == k) }, 0), 4))
  pc[, f1 := round(fifelse(recall + precision > 0, 2 * recall * precision / (recall + precision), 0), 4)]; fwrite(pc, file.path(LG, paste0("test_", mtag, "_classes.csv")))
  Pm <- as.matrix(tk[, paste0("p_", seq_len(K)), with = FALSE]); CPm <- as.matrix(tk[, paste0("cp_", seq_len(K)), with = FALSE])
  e <- cs_ece(Pm, y); add("expected calibration error", e, bar = "<= 0.05", pass = e <= 0.05, n = nrow(tk))
  cv <- mean(CPm[cbind(seq_len(nrow(tk)), y)] > ALPHA); add("conformal coverage", cv, bar = "0.93 to 0.97", pass = abs(cv - 0.95) <= 0.02, n = nrow(tk))
  amb <- tk$verdict == "ambiguous"; if (any(amb) && any(!amb)) { r <- mean(tk$top[amb] != tk$label[amb]) / max(mean(tk$top[!amb] != tk$label[!amb]), 1e-9); add("ambiguous error rate / rest", r, bar = ">= 2", pass = r >= 2, n = sum(amb)) }
  add("known frames called unfamiliar (about 0.05 by design)", mean(tk$verdict == "unfamiliar"), n = nrow(tk))
  th <- te[split == "heldout"]
  if (nrow(th)) { sc <- c(1 - th$nov_p, 1 - tk$nov_p); pos <- c(rep(TRUE, nrow(th)), rep(FALSE, nrow(tk))); okn <- is.finite(sc); sc <- sc[okn]; pos <- pos[okn]
    a <- cs_auroc(sc, pos); fp <- cs_fpr_at_tpr(sc, pos, 0.95); kl <- mean(th$verdict == "known")
    add("held-out camera classes called unfamiliar", mean(th$verdict == "unfamiliar"), n = nrow(th))
    add("held-out camera classes flagged, AUROC", a, bar = ">= 0.90", pass = a >= 0.90, n = nrow(th)); add("held-out camera classes, FPR at 95% TPR", fp, bar = "<= 0.35", pass = fp <= 0.35, n = nrow(th))
    add("held-out frames given a known label", kl, bar = "<= 0.10", pass = kl <= 0.10, n = nrow(th)) }
  ## false triggers: empty frames and vehicle triggers against the animal frames, by the noise detector's probability; and how often a frame called noise is one
  nz <- te[split == "test" & role %in% c("empty", "false_trigger", "known")]; isn <- nz$role %in% c("empty", "false_trigger")
  if (length(unique(isn)) == 2) { a <- cs_auroc(nz$noise_p, isn); add("false triggers against animal frames, AUROC", a, bar = ">= 0.95", pass = a >= 0.95, n = nrow(nz))
    cn <- nz$verdict == "noise"; if (any(cn)) add("frames called noise, precision", mean(isn[cn]), bar = ">= 0.90", pass = mean(isn[cn]) >= 0.90, n = sum(cn)) }
  R <- rbindlist(res); R[, `:=`(time = stamp(), camera = mtag)]; fwrite(R, file.path(LG, paste0("test_", mtag, ".csv")))
  fwrite(data.table(time = stamp(), what = paste("camera test", mtag), model_md5 = mh, data_md5 = dh, n = nrow(te), plan = "9.0"), tr_f, append = file.exists(tr_f))
  print(R[, .(metric, est, lo, hi, bar, pass, n)])
  say("TEST %s: %d test frames (%d of the known classes or empty, %d held-out); %d of %d bars met; logged in %s", mtag, nrow(te), nrow(tk), nrow(th), sum(R$pass %in% TRUE), sum(!is.na(R$pass)), tr_f)
}

if (verb == "seeds") {
  ## the five seeds' test reads side by side (plan 5: heads, calibration draws and conformal thresholds over seeds 2026 to 2030): mean, SD, lowest and highest of every metric, and the bars set over five seeds
  pat <- kv("tags"); if (is.null(pat)) stop("give tags=<test log tag with SEED where the seed goes>, e.g. tags=fused_sound_tune_tune_resnet18_ssl_s2026_sSEED_photo_crops_0_1_both_sSEED_sSEED")
  sd_txt <- kv("seeds", "2026:2030"); seeds <- eval(parse(text = sd_txt)); tg <- vapply(seeds, function(s) gsub("SEED", s, pat, fixed = TRUE), "")
  fs <- file.path(LG, paste0("test_", tg, ".csv")); miss <- tg[!file.exists(fs)]; if (length(miss)) stop("no test read yet for: ", paste(miss, collapse = ", "))
  A <- rbindlist(Map(function(f, s) fread(f)[, .(metric, est, seed = s)], fs, seeds))
  S5 <- A[, .(seeds = .N, mean = round(mean(est), 4), sd = round(sd(est), 4), lowest = round(min(est), 4), highest = round(max(est), 4)), by = metric]
  ## the SD bar of 0.02 is a share's; a metric kept in points is read as 2 points, and a ratio against 0.02 of its own mean
  bar5 <- function(m) fcase(grepl("AUROC", m), "each seed >= 0.90", grepl("FPR at 95% TPR", m), "each seed <= 0.35", grepl("given a known label", m), "each seed <= 0.10, spread 2 points or less",
                            m == "conformal coverage", "each seed within 0.02 of 0.95", grepl("points", m, fixed = TRUE), "SD <= 2 points (0.02 as a share)",
                            grepl(" / ", m, fixed = TRUE), "SD <= 0.02 of its mean (a ratio)", default = "SD <= 0.02")
  S5[, bar := bar5(metric)]
  S5[, pass := fcase(grepl("AUROC", metric), lowest >= 0.90, grepl("FPR at 95% TPR", metric), highest <= 0.35, grepl("given a known label", metric), highest <= 0.10 & (highest - lowest) <= 0.02,
                     metric == "conformal coverage", lowest >= 0.93 & highest <= 0.97, grepl("points", metric, fixed = TRUE), sd <= 2,
                     grepl(" / ", metric, fixed = TRUE), sd <= 0.02 * abs(mean), default = sd <= 0.02)]
  out <- file.path(LG, paste0("test_seeds_", gsub("SEED", "x", pat, fixed = TRUE), ".csv")); fwrite(S5, out); print(S5)
  say("SEEDS %d test reads (%s): %d of %d metrics within their five-seed bar -> %s", length(seeds), paste(seeds, collapse = ", "), sum(S5$pass %in% TRUE), nrow(S5), out)
}

if (verb == "status") { f <- file.path(LG, "fusion.csv"); if (file.exists(f)) print(fread(f)[, .(time, tag, observations, paired, val_f1_fused, val_f1_paired_fused, val_ece, val_coverage, val_heldout_auroc)])
  for (x in list.files(PR, "^fused_.*\\.csv$")) say("  %s", x) }
