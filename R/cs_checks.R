## cs_checks.R - Canopy Sentinel temporal and geographic checks (plan 6), each read once on test and logged in logs/test_reads.csv: a head trained on recordings made before 2022 against one trained on the whole random training split, both scored on the test recordings made from 2023 on; and the known species' recordings inside the Western Ghats strip (the unlabelled pool's test split, never used with their names) scored by the shipped heads, every one of them trained outside the strip
## Use: Rscript R/cs_checks.R temporal [enc=emb:<file in models>] [seed=2026] [threads=2] [again=no] [ci=yes] | geo sound=<sound preds tag> [photo=<photo preds tag>] [fused=<fused tag>] [again=no] [ci=yes] (ci=yes: intervals for the logged reading from its own answers, no new read) | temporal_why [enc=] [seed=2026] (validation only, no test read) | status   [data=<dir>]
## Not: cs_eval.R - that reads the section 4 numbers on the random test split; these two ask whether the answers hold across time and place
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages({ library(data.table); library(torch) })
source(file.path(here, "cs_lib.R")); source(file.path(here, "cs_nn.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data")))
FE <- file.path(DATA, "feats"); MD <- file.path(DATA, "models"); PR <- file.path(DATA, "preds"); LG <- file.path(ROOT, "logs")
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
torch_set_num_threads(as.integer(kv("threads", "2")))
source(file.path(here, "cs_reps.R"))
ITEMS <- file.path(DATA, "items", "items.csv"); tr_f <- file.path(LG, "test_reads.csv")
md5f <- function(f) unname(digest::digest(file = f, algo = "md5")); md5s <- function(...) unname(digest::digest(paste(..., sep = "|"), algo = "md5", serialize = FALSE))
## a frozen model is read on test once (plan 5): the read is refused when its hash is already in the log, unless asked again as a reproduction
once <- function(mh, what) if (file.exists(tr_f) && kv("again", "no") != "yes") { R0 <- fread(tr_f); if (any(R0$model_md5 == mh)) stop(what, " was already read on test; a frozen model is read on test once (plan 5)") }
logread <- function(what, mh, n) fwrite(data.table(time = stamp(), what = what, model_md5 = mh, data_md5 = md5f(ITEMS), n = n, plan = "9.0"), tr_f, append = file.exists(tr_f))
res <- list(); add <- function(metric, est, lo = NA_real_, hi = NA_real_, bar = "", pass = NA, n = NA_integer_) res[[length(res) + 1]] <<- data.table(metric, est = round(est, 4), lo = round(lo, 4), hi = round(hi, 4), bar, pass, n)

if (verb == "temporal") {
  ## the self-supervised encoder learned without any name, so only the head sees the years; each head's weight decay is picked from the same grid on the validation recordings it could have had (made before 2022 for the first, all for the second)
  enc <- kv("enc", "emb:emb_ssl_resnet18_s2026.pt"); seed <- as.integer(kv("seed", "2026")); ef <- file.path(MD, sub("^emb:", "", enc))
  ## ci=yes fits the two heads again with the logged seed and grid; where their test answers give the logged estimates, every number gets its interval from those answers, and no new read is logged (nothing is chosen)
  mh <- md5s("temporal", enc, md5f(ef), seed); CIM <- kv("ci", "no") == "yes"; if (!CIM) once(mh, "the temporal check")
  I <- fread(ITEMS)[modality == "sound" & role == "known" & !is.na(label) & split %in% c("train", "val", "test")]
  E <- rep_emb(sub("^emb:", "", enc)); I <- I[item_id %in% rownames(E)]; cls <- sort(unique(I$label)); K <- length(cls)
  tr_all <- I[split == "train"]; tr_old <- tr_all[!is.na(year) & year < 2022]; va <- I[split == "val"]; va_old <- va[!is.na(year) & year < 2022]; te <- I[split == "test" & !is.na(year) & year >= 2023]
  if (nrow(tr_old) < 100 || nrow(va_old) < 40 || nrow(te) < 40) stop(sprintf("too few recordings: %d made before 2022 in training, %d in validation, %d made from 2023 on in test", nrow(tr_old), nrow(va_old), nrow(te)))
  fit_pick <- function(tr, vv) { best <- NULL; ids <- c(vv$item_id, te$item_id); lvv <- sort(unique(vv$label))
    for (wd in c(1e-3, 1e-2, 0.1, 1)) { torch_manual_seed(seed)
      pr <- nn_probe(torch_tensor(E[tr$item_id, , drop = FALSE], dtype = torch_float()), match(tr$label, cls), torch_tensor(E[ids, , drop = FALSE], dtype = torch_float()), K, wd = wd)
      Z <- as_array(pr$va); f <- cs_macro_f1(cls[max.col(Z[seq_len(nrow(vv)), , drop = FALSE], ties.method = "first")], vv$label, levels = lvv)
      if (is.null(best) || f > best$f) best <- list(f = f, wd = wd, te = cls[max.col(Z[nrow(vv) + seq_len(nrow(te)), , drop = FALSE], ties.method = "first")]) }
    best }
  a <- fit_pick(tr_old, va_old); b <- fit_pick(tr_all, va); lv <- sort(unique(te$label))
  fa <- cs_macro_f1(a$te, te$label, levels = lv); fb <- cs_macro_f1(b$te, te$label, levels = lv)
  ## each resample averages over the species it holds, as the estimate does over the test split's
  ca <- cs_boot_ci(function(ix) cs_macro_f1(a$te[ix], te$label[ix]), nrow(te), B = 1000, seed = 2026, groups = te$group)
  cb <- cs_boot_ci(function(ix) cs_macro_f1(b$te[ix], te$label[ix]), nrow(te), B = 1000, seed = 2026, groups = te$group)
  add("macro-F1, head trained on recordings made before 2022", fa, ca["lo"], ca["hi"], n = nrow(te)); add("macro-F1, head trained on the whole random training split", fb, cb["lo"], cb["hi"], n = nrow(te))
  ## the ratio's interval: both heads scored on the same resample of whole groups
  cr <- cs_boot_ci(function(ix) cs_macro_f1(a$te[ix], te$label[ix]) / cs_macro_f1(b$te[ix], te$label[ix]), nrow(te), B = 1000, seed = 2026, groups = te$group)
  add("before-2022 head against the random-split head", fa / fb, cr["lo"], cr["hi"], bar = "0.90 to 1.10 (within 10%)", pass = abs(fa - fb) / fb <= 0.10, n = nrow(te))
  R <- rbindlist(res); R[, `:=`(time = stamp(), check = "temporal", enc = enc, train_before_2022 = nrow(tr_old), train_all = nrow(tr_all), classes_before_2022 = uniqueN(tr_old$label),
                                test_from_2023 = nrow(te), classes_in_test = length(lv), wd_before_2022 = a$wd, wd_all = b$wd)]
  if (CIM) { CI <- cs_ci_fill(R, file.path(LG, "test_temporal.csv"), "the two heads fitted again with the logged seed and weight-decay grid on the same recordings; where their test answers give the logged estimates to 4 decimals, the intervals come from those answers (1,000 resamples of whole recordist or site groups); nothing is chosen, so no new read is logged")
    print(CI[, .(metric, est_logged, est_again, lo, hi, same)]) } else { fwrite(R, file.path(LG, "test_temporal.csv")); logread("temporal check (plan 6)", mh, nrow(te)); print(R[, .(metric, est, lo, hi, bar, pass, n)]) }
  say("TEMPORAL %s: %d test recordings made from 2023 on (%d species); head on %d recordings made before 2022 (%d species) macro-F1 %.3f, head on all %d training recordings %.3f, ratio %.3f",
      enc, nrow(te), length(lv), nrow(tr_old), uniqueN(tr_old$label), fa, nrow(tr_all), fb, fa / fb)
}

if (verb == "geo") {
  ## the pool's test split inside the strip, of the known species by their hidden names: the names are read here, once, and nowhere before for these items
  st <- kv("sound"); if (is.null(st)) stop("give sound=<sound preds tag>"); pt <- kv("photo"); ft <- kv("fused")
  fs <- c(sound = file.path(PR, paste0(st, ".csv")), photo = if (!is.null(pt)) file.path(PR, paste0(pt, ".csv")), fused = if (!is.null(ft)) file.path(PR, paste0(ft, ".csv")))
  ## ci=yes reads the same saved answers again and gives every number its interval; nothing is chosen, so no new read is logged
  mh <- md5s("geo", vapply(fs, md5f, "")); CIM <- kv("ci", "no") == "yes"; if (!CIM) once(mh, "the geographic check")
  I <- fread(ITEMS, select = c("item_id", "label_hidden", "role", "split", "wg", "group", "modality"))
  P <- I[role == "unlabelled" & split == "test" & wg %in% TRUE & !is.na(label_hidden)]
  one <- function(what, f, item_cols) { D <- fread(f); cls <- readLines(sub("\\.csv$", "_classes.txt", f))
    D[, item := if (length(item_cols) == 1) get(item_cols) else fcoalesce(as.character(get(item_cols[1])), as.character(get(item_cols[2])))]
    g <- merge(D[, .(item, top, verdict)], P[label_hidden %in% cls], by.x = "item", by.y = "item_id"); if (nrow(g) < 10) { say("  %s: %d items, too few to read", what, nrow(g)); return(invisible(nrow(g))) }
    lv <- sort(unique(g$label_hidden)); f1 <- cs_macro_f1(g$top, g$label_hidden, levels = lv)
    ci <- cs_boot_ci(function(ix) cs_macro_f1(g$top[ix], g$label_hidden[ix]), nrow(g), B = 1000, seed = 2026, groups = g$group)
    add(sprintf("Western Ghats strip, %s macro-F1 (%d species)", what, length(lv)), f1, ci["lo"], ci["hi"], bar = ">= 0.75", pass = f1 >= 0.75, n = nrow(g))
    bc <- function(f) cs_boot_ci(f, nrow(g), B = 1000, seed = 2026, groups = g$group)
    c1 <- bc(function(ix) mean(g$top[ix] == g$label_hidden[ix])); add(sprintf("Western Ghats strip, %s top-1 accuracy", what), mean(g$top == g$label_hidden), c1["lo"], c1["hi"], n = nrow(g))
    nm <- g$verdict == "known"; c2 <- bc(function(ix) mean(nm[ix])); add(sprintf("Western Ghats strip, %s named known", what), mean(nm), c2["lo"], c2["hi"], n = nrow(g))
    ## among those named: a resample that names none gives no value and is left out of the percentiles
    if (any(nm)) { c3 <- bc(function(ix) { k <- ix[nm[ix]]; if (length(k)) mean(g$top[k] == g$label_hidden[k]) else NA_real_ })
      add(sprintf("Western Ghats strip, %s right among those named", what), mean(g$top[nm] == g$label_hidden[nm]), c3["lo"], c3["hi"], n = sum(nm)) }
    nrow(g) }
  nn <- c(one("sound", fs[["sound"]], "item_id"), if (!is.null(pt)) one("photo", fs[["photo"]], "item_id"), if (!is.null(ft)) one("fused", fs[["fused"]], c("s_item", "p_item")))
  if (!length(res)) stop("no part of the pool's test split could be read")
  R <- rbindlist(res); R[, `:=`(time = stamp(), check = "geographic", sound = st, photo = pt %||% "", fused = ft %||% "")]
  if (CIM) { CI <- cs_ci_fill(R, file.path(LG, "test_geo.csv"), "recomputed from the same saved answers (data/preds) and hidden names; 1,000 resamples of whole recordist or site groups; nothing is chosen, so no new read is logged")
    print(CI[, .(metric, est_logged, est_again, lo, hi, same)]) } else { fwrite(R, file.path(LG, "test_geo.csv")); logread("geographic check (plan 6)", mh, max(nn)); print(R[, .(metric, est, lo, hi, bar, pass, n)]) }
  say("GEO: %d pool test items inside the Western Ghats strip with a hidden name; %d rows -> logs/test_geo.csv", nrow(P), nrow(R))
}

if (verb == "temporal_why") {
  ## why a head trained on recordings made before 2022 falls short, read on validation only (no test read): fewer recordings, species it never met, or the years themselves.
  ## Heads as in the temporal check; every weight decay picked on validation recordings made before 2022; all scored on validation recordings made from 2023 on.
  enc <- kv("enc", "emb:emb_ssl_resnet18_s2026.pt"); seed <- as.integer(kv("seed", "2026"))
  I <- fread(ITEMS)[modality == "sound" & role == "known" & !is.na(label) & split %in% c("train", "val")]
  E <- rep_emb(sub("^emb:", "", enc)); I <- I[item_id %in% rownames(E)]; cls <- sort(unique(I$label)); K <- length(cls)
  tr_all <- I[split == "train"]; tr_old <- tr_all[!is.na(year) & year < 2022]; va <- I[split == "val"]
  pk <- va[!is.na(year) & year < 2022]; ev <- va[!is.na(year) & year >= 2023]
  if (nrow(pk) < 40 || nrow(ev) < 40) stop(sprintf("too few validation recordings: %d made before 2022, %d made from 2023 on", nrow(pk), nrow(ev)))
  lv <- sort(unique(ev$label)); lv_in <- intersect(lv, sort(unique(tr_old$label))); sh <- ev$label %in% lv_in
  fit <- function(tr, s) { best <- NULL; ids <- c(pk$item_id, ev$item_id)
    for (wd in c(1e-3, 1e-2, 0.1, 1)) { torch_manual_seed(s)
      pr <- nn_probe(torch_tensor(E[tr$item_id, , drop = FALSE], dtype = torch_float()), match(tr$label, cls), torch_tensor(E[ids, , drop = FALSE], dtype = torch_float()), K, wd = wd)
      Z <- as_array(pr$va); f <- cs_macro_f1(cls[max.col(Z[seq_len(nrow(pk)), , drop = FALSE], ties.method = "first")], pk$label)
      if (is.null(best) || f > best$f) best <- list(f = f, wd = wd, ev = cls[max.col(Z[nrow(pk) + seq_len(nrow(ev)), , drop = FALSE], ties.method = "first")]) }
    data.table(recordings = nrow(tr), species = uniqueN(tr$label), wd = best$wd, f1_all = round(cs_macro_f1(best$ev, ev$label, levels = lv), 4),
               f1_shared = round(cs_macro_f1(best$ev[sh], ev$label[sh], levels = lv_in), 4)) }
  W <- rbind(data.table(head = "made before 2022", draw = NA_integer_, fit(tr_old, seed)),
             rbindlist(lapply(2026:2030, function(s) { set.seed(s); data.table(head = "random draw of the same size", draw = s, fit(tr_all[sample(.N, nrow(tr_old))], s)) })),
             data.table(head = "whole random training split", draw = NA_integer_, fit(tr_all, seed)))
  W[, `:=`(time = stamp(), enc = enc, eval_recordings = nrow(ev), eval_species = length(lv), shared_species = length(lv_in))]
  fwrite(W, file.path(LG, "temporal_why.csv")); print(W[, .(head, draw, recordings, species, wd, f1_all, f1_shared)])
  S <- W[, .(f1_all = mean(f1_all), f1_shared = mean(f1_shared)), by = head]
  say("TEMPORAL WHY (validation, %d recordings made from 2023 on, %d species, %d of them met before 2022): macro-F1 %s",
      nrow(ev), length(lv), length(lv_in), paste(sprintf("%s %.3f (%.3f on the shared species)", S$head, S$f1_all, S$f1_shared), collapse = "; "))
}

if (verb == "status") for (f in c("test_temporal.csv", "test_geo.csv", "temporal_why.csv")) { g <- file.path(LG, f); if (file.exists(g)) print(fread(g)) else say("no %s yet", f) }
