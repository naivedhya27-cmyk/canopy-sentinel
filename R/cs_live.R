## cs_live.R - Canopy Sentinel live-path checks: cs_measure() against the stored batch rows for a sample of recordings (every measure within 1e-6), and the app's cs_infer() against the pipeline's own predictions for the same recordings (same answer, same verdict, probability within 1e-6), so the app and the pipeline cannot drift apart
## Use: Rscript R/cs_live.R measure [n=20] [seed=2026] | answers [n=40] [preds=<sound preds tag>] [seed=2026] | place fused=<fused tag> [layers=no|yes] [split=val] [n=40] | status   [data=<dir>] [app=<app folder>]
##   place: sound-only observations with a place and month, answered by the app with them, against the pipeline's joined answers; layers=no hides the climate layers,
##   as on a server without them, so the habitat lookup (R/cs_place.R lookup) gives the place prior; passes at the same answer for 95% or more and the same verdict for 90% or more
## Not: app/infer.R - that is the live path itself; this only holds it to the batch numbers and logs the result in logs/live_checks.csv
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages({ library(data.table); library(torch) })
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); LG <- file.path(ROOT, "logs"); dir.create(LG, showWarnings = FALSE)
SEED <- as.integer(kv("seed", "2026")); torch_set_num_threads(2L)
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
## one set of columns for every check; rows written before it (measure rows with sources and measures, answers rows one field longer than the header) are rewritten into it once
LCOL <- c("time", "check", "recordings", "same_top", "same_verdict", "max_abs_diff", "median_secs", "pass", "note")
logline <- function(...) { f <- file.path(LG, "live_checks.csv"); r <- data.table(time = stamp(), ...)
  for (k in setdiff(LCOL, names(r))) set(r, j = k, value = NA); r <- r[, ..LCOL]
  if (file.exists(f) && !identical(strsplit(readLines(f, n = 1L), ",", fixed = TRUE)[[1]], LCOL)) {
    O <- rbindlist(lapply(strsplit(readLines(f)[-1], ",", fixed = TRUE), function(x) if (x[2] == "measure")
      data.table(time = x[1], check = x[2], recordings = as.integer(x[3]), same_top = NA_integer_, same_verdict = NA_integer_, max_abs_diff = as.numeric(x[6]), median_secs = NA_real_,
                 pass = as.logical(x[7]), note = sprintf("%s sources, %s measures each", x[4], x[5]))
      else data.table(time = x[1], check = x[2], recordings = as.integer(x[3]), same_top = as.integer(x[4]), same_verdict = as.integer(x[5]), max_abs_diff = as.numeric(x[6]),
                      median_secs = as.numeric(x[7]), pass = as.logical(x[8]), note = NA_character_)))
    fwrite(O, f) }
  fwrite(r, f, append = file.exists(f)) }
I <- fread(file.path(DATA, "items", "items.csv"), select = c("item_id", "file", "source", "lat", "lon", "month", "split"))

if (verb == "measure") {
  source(file.path(here, "cs_lib.R"))
  R <- fread(file.path(DATA, "feats", "audio", "audio_rows.csv"))[ok == TRUE][!duplicated(item_id)]
  R <- merge(R, I[, .(item_id, file, source)], by = "item_id")[file.exists(file)]
  set.seed(SEED); n <- as.integer(kv("n", "20")); S <- R[, .SD[sample(.N, min(.N, ceiling(n / uniqueN(R$source))))], by = source]
  cols <- intersect(grep("^(mfcc[0-9]+_[ms]|aci|ndsi|entropy|snr_db|rms_db|crest_db|silent_share|n_events|cfar_hit|dur_s)$", names(R), value = TRUE), names(R))
  D <- rbindlist(lapply(seq_len(nrow(S)), function(i) { m <- tryCatch(cs_measure(S$file[i]), error = function(e) NULL); if (is.null(m)) return(data.table(item_id = S$item_id[i], col = "decode", diff = NA_real_))
    data.table(item_id = S$item_id[i], col = cols, diff = vapply(cols, function(cc) abs(as.numeric(m$row[[cc]]) - as.numeric(S[[cc]][i])), 0)) }))
  worst <- D[, .(max_diff = max(diff, na.rm = TRUE)), by = col][order(-max_diff)]
  ok <- all(is.finite(D$diff)) && max(D$diff) < 1e-6
  logline(check = "measure", recordings = nrow(S), max_abs_diff = signif(max(D$diff, na.rm = TRUE), 3), pass = ok, note = sprintf("%d sources, %d measures each", uniqueN(S$source), length(cols)))
  say("MEASURE: %d recordings from %d sources, %d measures each; largest difference %.3g -> %s", nrow(S), uniqueN(S$source), length(cols), max(D$diff, na.rm = TRUE), if (ok) "PASS" else "FAIL")
  print(head(worst, 6))
}

if (verb == "answers") {
  APP <- normalizePath(kv("app", file.path(ROOT, "app")), winslash = "/"); Sys.setenv(CS_LAYERS = file.path(DATA, "layers"))
  source(file.path(APP, "infer.R"))
  ptag <- kv("preds", "sound_hand_s2026"); P <- fread(file.path(DATA, "preds", paste0(ptag, ".csv")))
  P <- merge(P, I, by = "item_id")[file.exists(file)]
  set.seed(SEED); n <- as.integer(kv("n", "40")); S <- P[sample(.N, min(.N, n))]
  A <- rbindlist(lapply(seq_len(nrow(S)), function(i) { a <- tryCatch(cs_infer(S$file[i], tools::file_ext(S$file[i])), error = function(e) list(err = conditionMessage(e)))
    if (!is.null(a$err)) return(data.table(item_id = S$item_id[i], same_top = FALSE, same_verdict = FALSE, p_diff = NA_real_, secs = NA_real_, err = a$err))
    data.table(item_id = S$item_id[i], same_top = a$top == S$top[i], same_verdict = a$verdict == S$verdict[i], p_diff = abs(a$p_top - S$p_top[i]), secs = a$secs, err = "") }))
  ok <- all(A$same_top) && all(A$same_verdict) && max(A$p_diff, na.rm = TRUE) < 1e-6
  logline(check = paste("answers", ptag), recordings = nrow(A), same_top = sum(A$same_top), same_verdict = sum(A$same_verdict), max_abs_diff = signif(max(A$p_diff, na.rm = TRUE), 3),
          median_secs = round(median(A$secs, na.rm = TRUE), 2), pass = ok)
  say("ANSWERS %s: %d recordings; same answer %d, same verdict %d, largest probability difference %.3g, median %.2f s each -> %s", ptag, nrow(A), sum(A$same_top), sum(A$same_verdict),
      max(A$p_diff, na.rm = TRUE), median(A$secs, na.rm = TRUE), if (ok) "PASS" else "FAIL")
  if (!ok) print(A[!(same_top & same_verdict) | p_diff >= 1e-6 | nzchar(err)])
}

if (verb == "place") {
  APP <- normalizePath(kv("app", file.path(ROOT, "app")), winslash = "/"); lay <- kv("layers", "no"); sp <- kv("split", "val")
  Sys.setenv(CS_LAYERS = if (lay == "yes") file.path(DATA, "layers") else ""); source(file.path(APP, "infer.R"))
  if (lay != "yes" && is.null(LOOK)) stop("no habitat_lookup.rds in ", LIVE, ": run R/cs_place.R lookup, then R/cs_bundle.R build")
  ftag <- kv("fused", ""); F <- fread(file.path(DATA, "preds", paste0(ftag, ".csv")), select = c("obs_id", "s_item", "p_item", "split", "verdict", "top", "p_top"),
                                      colClasses = list(character = c("s_item", "p_item")))
  F <- merge(F[!is.na(s_item) & nzchar(s_item) & (is.na(p_item) | !nzchar(p_item)) & split == sp], I[, .(s_item = item_id, file, lat, lon, month)], by = "s_item")
  F <- F[file.exists(file) & is.finite(lat) & is.finite(lon) & is.finite(month)]
  set.seed(SEED); n <- as.integer(kv("n", "40")); S <- F[sample(.N, min(.N, n))]
  A <- rbindlist(lapply(seq_len(nrow(S)), function(i) {
    a <- tryCatch(cs_infer(S$file[i], tools::file_ext(S$file[i]), lat = S$lat[i], lon = S$lon[i], month = S$month[i]), error = function(e) list(err = conditionMessage(e)))
    if (!is.null(a$err)) return(data.table(item_id = S$s_item[i], joined = FALSE, same_top = FALSE, same_verdict = FALSE, p_diff = NA_real_, secs = NA_real_, err = a$err))
    data.table(item_id = S$s_item[i], joined = startsWith(a$model, "joined"), same_top = a$top == S$top[i], same_verdict = a$verdict == S$verdict[i],
               p_diff = abs(a$p_top - S$p_top[i]), secs = a$secs, err = "") }))
  ok <- mean(A$joined) >= 0.95 && mean(A$same_top) >= 0.95 && mean(A$same_verdict) >= 0.90
  logline(check = sprintf("place, layers %s, %s split, %s", lay, sp, ftag), recordings = nrow(A), same_top = sum(A$same_top), same_verdict = sum(A$same_verdict),
          max_abs_diff = signif(max(A$p_diff, na.rm = TRUE), 3), median_secs = round(median(A$secs, na.rm = TRUE), 2), pass = ok,
          note = sprintf("place joined for %d; median probability difference %.3g", sum(A$joined), median(A$p_diff, na.rm = TRUE)))
  say("PLACE (layers %s) %s: %d sound-only %s observations; place joined %d, same answer %d, same verdict %d, probability difference median %.3g, largest %.3g, median %.2f s each -> %s",
      lay, ftag, nrow(A), sp, sum(A$joined), sum(A$same_top), sum(A$same_verdict), median(A$p_diff, na.rm = TRUE), max(A$p_diff, na.rm = TRUE), median(A$secs, na.rm = TRUE), if (ok) "PASS" else "FAIL")
  print(A[!(joined & same_top & same_verdict) | nzchar(err)])
}

if (verb == "status") { f <- file.path(LG, "live_checks.csv"); if (file.exists(f)) print(fread(f)) else say("no live checks yet") }
