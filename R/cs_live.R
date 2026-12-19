## cs_live.R - Canopy Sentinel live-path checks: cs_measure() against the stored batch rows for a sample of recordings (every measure within 1e-6), and the app's cs_infer() against the pipeline's own predictions for the same recordings (same answer, same verdict, probability within 1e-6), so the app and the pipeline cannot drift apart
## Use: Rscript R/cs_live.R measure [n=20] [seed=2026] | answers [n=40] [preds=<sound preds tag>] [fused=<fused tag>] [seed=2026] | status   [data=<dir>] [app=<app folder>]
## Not: app/infer.R - that is the live path itself; this only holds it to the batch numbers and logs the result in logs/live_checks.csv
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages({ library(data.table); library(torch) })
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); LG <- file.path(ROOT, "logs"); dir.create(LG, showWarnings = FALSE)
SEED <- as.integer(kv("seed", "2026")); torch_set_num_threads(2L)
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
logline <- function(...) { f <- file.path(LG, "live_checks.csv"); fwrite(data.table(time = stamp(), ...), f, append = file.exists(f)) }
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
  logline(check = "measure", recordings = nrow(S), sources = uniqueN(S$source), measures = length(cols), max_abs_diff = signif(max(D$diff, na.rm = TRUE), 3), pass = ok)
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

if (verb == "status") { f <- file.path(LG, "live_checks.csv"); if (file.exists(f)) print(fread(f)) else say("no live checks yet") }
