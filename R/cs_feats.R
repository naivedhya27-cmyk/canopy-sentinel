## cs_feats.R - Canopy Sentinel sound features: decodes every recording (mp3, wav, m4a, ogg, flac) at 32 kHz mono, band-passes it, finds call events with a CFAR detector, keeps the most active 5 s windows as 8-bit log-mel shards for training, and writes one feature row per recording (MFCC, eco-acoustic indices, SNR, events, decode status and reason)
## Use: Rscript R/cs_feats.R audio in=<items.csv with item_id,file> out=<dir> [part=i/n] [max_win=4] [threads=2] [every=400] | merge out=<dir> | check file=<one audio file> | prof files=<f1,f2> | summary out=<dir> | unfail out=<dir>
## Not: cs_lib.R - that file is the function library the pipeline and the app source; this is the batch step that runs those functions over thousands of files with shards, resume after a stop, and a refusal reason per file
suppressPackageStartupMessages({ library(data.table); library(torch) })
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
source(file.path(here, "cs_lib.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "check"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
torch_set_num_threads(as.integer(kv("threads", "2")))
TOP_DB <- 80                                         # each window is stored relative to its own peak, 80 dB deep, in 0.31 dB steps
WIN_FR <- as.integer(CS$sr * CS$clip / CS$hop) + 1L  # 501 frames per 5 s window

one <- function(path, max_win = 4L) {
  t0 <- Sys.time()
  info <- tryCatch(av::av_media_info(path), error = function(e) NULL)
  if (is.null(info) || is.null(info$audio) || !nrow(info$audio)) stop("no audio stream FFmpeg can read")
  y <- cs_read_audio(path, max_sec = 30)
  if (length(y) < CS$sr * 0.5) stop(sprintf("only %.2f s of audio", length(y) / CS$sr))
  if (max(abs(y)) < 1e-5) stop("silent: the peak is below -100 dBFS")
  yb <- cs_bandpass(y)
  M <- cs_melspec(yb); LM <- cs_logmel(M)            # [128, frames] in dB
  sil <- cs_silent_share(LM)
  cf <- cs_cfar(LM)
  ## windows: 5 s, 2.5 s hop, ranked by call activity (CFAR hits), the best max_win that do not overlap
  nfr <- LM$shape[2]; hits <- numeric(nfr)
  for (i in seq_len(nrow(cf$events))) { a <- floor(cf$events$start_s[i] * CS$sr / CS$hop) + 1; b <- min(nfr, ceiling(cf$events$end_s[i] * CS$sr / CS$hop)); hits[a:b] <- 1 }
  if (nfr < WIN_FR) { LM <- torch_cat(rep(list(LM), ceiling(WIN_FR / nfr)), dim = 2)[, 1:WIN_FR]; hits <- rep(hits, length.out = WIN_FR); starts <- 1L
  } else starts <- unique(c(seq(1L, nfr - WIN_FR + 1L, by = WIN_FR %/% 2L), nfr - WIN_FR + 1L))
  act <- vapply(starts, function(s) mean(hits[s:(s + WIN_FR - 1L)]), 0)
  pick <- integer(); for (s in starts[order(-act)]) { if (length(pick) >= max_win) break; if (all(abs(s - pick) >= WIN_FR)) pick <- c(pick, s) }
  W <- torch_stack(lapply(pick, function(s) { w <- LM[, s:(s + WIN_FR - 1L)]; w <- (w - w$max())$clamp(min = -TOP_DB); ((w + TOP_DB) / TOP_DB * 255)$round()$to(dtype = torch_uint8()) }))
  mf <- cs_mfcc(LM); eco <- cs_eco_indices(yb[seq_len(min(length(yb), CS$sr * 20))])
  list(W = W, win_start_s = (pick - 1) * CS$hop / CS$sr, act = act[match(pick, starts)],
       row = as.data.table(c(list(dur_s = length(y) / CS$sr, dur_file = info$duration, codec = info$audio$codec[1], sr_orig = info$audio$sample_rate[1],
                        ch_orig = info$audio$channels[1], n_win = length(pick), snr_db = cs_snr_db(LM), silent_share = sil, cfar_hit = cf$hit_rate, n_events = nrow(cf$events)),
                        as.list(eco), as.list(mf), list(sec = as.numeric(difftime(Sys.time(), t0, units = "secs"))))))
}

if (verb == "check") {
  f <- kv("file"); r <- one(f, 4L)
  cat(sprintf("CHECK %s: decoded %.4f s of %.4f s in the file, codec %s at %s Hz x%s, windows %d at %s s (activity %s), SNR %.1f dB, CFAR hit rate %.3f, events %d, ACI %.1f, NDSI %.2f, H %.2f, %.2f s\n",
      basename(f), r$row$dur_s, r$row$dur_file, r$row$codec, r$row$sr_orig, r$row$ch_orig, r$row$n_win, paste(round(r$win_start_s, 1), collapse = ","),
      paste(round(r$act, 2), collapse = ","), r$row$snr_db, r$row$cfar_hit, r$row$n_events, r$row$aci, r$row$ndsi, r$row$entropy, r$row$sec))
  cat("window tensor", paste(r$W$shape, collapse = "x"), "range", as.numeric(r$W$min()), "to", as.numeric(r$W$max()), "\n")
}

## the item ids already done in the main folder and in every part folder (rows and refusals), so no recording is read twice
done_ids <- function(out) { fs <- c(list.files(out, "^audio_(rows|fail)\\.csv$", full.names = TRUE), list.files(list.dirs(out, recursive = FALSE), "^audio_(rows|fail)\\.csv$", full.names = TRUE))
  unique(unlist(lapply(fs, function(f) fread(f, select = "item_id")$item_id))) }
if (verb == "audio") {
  ## part=i/n: this process takes the items whose stable hash falls in slice i of n and writes to <out>/p<i>; merge joins the parts
  I <- fread(kv("in")); out <- kv("out"); part <- kv("part", "1/1"); pi_ <- as.integer(sub("/.*$", "", part)); pn <- as.integer(sub("^.*/", "", part))
  dir.create(out, recursive = TRUE, showWarnings = FALSE); od <- if (pn > 1) file.path(out, sprintf("p%d", pi_)) else out; dir.create(od, showWarnings = FALSE)
  max_win <- as.integer(kv("max_win", "4")); every <- as.integer(kv("every", "400"))
  rows_f <- file.path(od, "audio_rows.csv"); fail_f <- file.path(od, "audio_fail.csv"); idx_f <- file.path(od, "audio_windows.csv")
  if ("modality" %in% names(I)) I <- I[modality == "sound"]
  if ("role" %in% names(I)) I <- I[role != "unused"]
  I <- I[!(item_id %in% done_ids(out)) & file.exists(file)]
  if (pn > 1) I <- I[vapply(item_id, function(s) strtoi(substr(digest::digest(s, algo = "md5", serialize = FALSE), 1, 7), 16L) %% pn, 0) == pi_ - 1]
  sh <- length(list.files(od, "^shard_\\d+\\.pt$")); buf <- list(); bidx <- list(); brow <- list(); nbuf <- 0L
  flush <- function() {
    ## rows and windows land together, so a stop loses only the batch in hand, and those items are read again on the next run
    if (length(buf)) { sh <<- sh + 1L; torch_save(torch_cat(buf, dim = 1), file.path(od, sprintf("shard_%04d.pt", sh)))
      ix <- rbindlist(bidx); ix[, `:=`(shard = sh, row = seq_len(.N))]; fwrite(ix, idx_f, append = file.exists(idx_f)) }
    if (length(brow)) fwrite(rbindlist(brow), rows_f, append = file.exists(rows_f))
    buf <<- list(); bidx <<- list(); brow <<- list(); nbuf <<- 0L }
  t0 <- Sys.time(); nf <- 0L
  cat(sprintf("AUDIO part %s: %d recordings to read into %s, %s\n", part, nrow(I), od, format(Sys.time(), "%H:%M:%S")))
  for (i in seq_len(nrow(I))) {
    r <- tryCatch(one(I$file[i], max_win), error = function(e) e)
    if (inherits(r, "error")) { nf <- nf + 1L
      fwrite(data.table(item_id = I$item_id[i], ok = FALSE, why = substr(gsub("[\r\n]+", " ", conditionMessage(r)), 1, 200)), fail_f, append = file.exists(fail_f)) }
    else { brow[[length(brow) + 1]] <- cbind(data.table(item_id = I$item_id[i], ok = TRUE, why = ""), r$row)
      buf[[length(buf) + 1]] <- r$W; bidx[[length(bidx) + 1]] <- data.table(item_id = I$item_id[i], win = seq_along(r$win_start_s), start_s = r$win_start_s, act = r$act)
      nbuf <- nbuf + r$W$shape[1]; if (nbuf >= every) flush() }
    if (i %% 250 == 0) cat(sprintf("%d of %d, %d refused, %.1f min\n", i, nrow(I), nf, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  }
  flush()
  cat(sprintf("AUDIO part %s done: %d read, %d refused, %d shards in %s; %.1f min\n", part, nrow(I) - nf, nf, sh, od, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}

if (verb == "merge") {
  ## the part folders into the main one: shards renumbered after the main folder's own, windows re-pointed, rows and refusals appended
  out <- kv("out"); parts <- list.dirs(out, recursive = FALSE); parts <- parts[grepl("[/\\\\]p\\d+$", parts)]
  sh <- length(list.files(out, "^shard_\\d+\\.pt$")); main_cols <- if (file.exists(file.path(out, "audio_rows.csv"))) names(fread(file.path(out, "audio_rows.csv"), nrows = 0)) else NULL
  for (p in parts) {
    shards <- sort(list.files(p, "^shard_\\d+\\.pt$")); map <- integer()
    for (s in shards) { sh <- sh + 1L; file.rename(file.path(p, s), file.path(out, sprintf("shard_%04d.pt", sh))); map[as.integer(gsub("\\D", "", s))] <- sh }
    if (file.exists(file.path(p, "audio_windows.csv"))) { W <- fread(file.path(p, "audio_windows.csv")); W[, shard := map[shard]]
      fwrite(W, file.path(out, "audio_windows.csv"), append = file.exists(file.path(out, "audio_windows.csv"))) }
    if (file.exists(file.path(p, "audio_rows.csv"))) { R <- fread(file.path(p, "audio_rows.csv"))
      if (!is.null(main_cols)) { stopifnot(setequal(names(R), main_cols)); setcolorder(R, main_cols) }
      fwrite(R, file.path(out, "audio_rows.csv"), append = file.exists(file.path(out, "audio_rows.csv"))); main_cols <- names(R) }
    if (file.exists(file.path(p, "audio_fail.csv"))) fwrite(fread(file.path(p, "audio_fail.csv")), file.path(out, "audio_fail.csv"), append = file.exists(file.path(out, "audio_fail.csv")))
    unlink(p, recursive = TRUE); cat(sprintf("MERGED %s: %d shards\n", basename(p), length(shards)))
  }
  cat(sprintf("MERGE done: %d shards, %d recordings with windows, %d refused\n", sh, nrow(fread(file.path(out, "audio_rows.csv"), select = 1L)),
      if (file.exists(file.path(out, "audio_fail.csv"))) nrow(fread(file.path(out, "audio_fail.csv"))) else 0L))
}

if (verb == "prof") {
  ## the seconds each front-end step takes on real files, so a long run is sized before it starts
  for (f in strsplit(kv("files"), ",")[[1]]) {
    tm <- list(); tt <- function(k, expr) { t0 <- Sys.time(); v <- force(expr); tm[[k]] <<- as.numeric(difftime(Sys.time(), t0, units = "secs")); v }
    y <- tt("decode", cs_read_audio(f, max_sec = 30)); yb <- tt("bandpass", cs_bandpass(y))
    M <- tt("mel", cs_melspec(yb)); LM <- tt("logmel", cs_logmel(M)); s <- tt("silent", cs_silent_share(LM)); cf <- tt("cfar", cs_cfar(LM))
    mf <- tt("mfcc", cs_mfcc(LM)); eco <- tt("eco", cs_eco_indices(yb[seq_len(min(length(yb), CS$sr * 20))])); sn <- tt("snr", cs_snr_db(LM))
    cat(sprintf("%s: %.1f s of audio; %s; total %.2f s\n", basename(f), length(y) / CS$sr, paste(sprintf("%s %.2f", names(tm), unlist(tm)), collapse = ", "), sum(unlist(tm))))
  }
}

## refusals set aside under a dated name, so the next audio run reads those recordings again after a reader fix; every refusal stays on file
if (verb == "unfail") { out <- kv("out"); f <- file.path(out, "audio_fail.csv")
  if (file.exists(f)) { to <- file.path(out, sprintf("audio_fail_%s.csv", format(Sys.time(), "%Y%m%d_%H%M%S"))); file.rename(f, to)
    cat(sprintf("UNFAIL %d refusals kept in %s; the next audio run reads them again\n", nrow(fread(to)), basename(to))) } else cat("UNFAIL nothing to set aside\n") }

if (verb == "summary") {
  out <- kv("out"); R <- fread(file.path(out, "audio_rows.csv")); W <- fread(file.path(out, "audio_windows.csv"))
  if (file.exists(file.path(out, "audio_fail.csv"))) R <- rbind(R, fread(file.path(out, "audio_fail.csv")), fill = TRUE)
  R[, src := sub(":.*$", "", item_id)]; q <- function(x, p = c(.05, .5, .95)) paste(round(quantile(x, p, na.rm = TRUE), 2), collapse = " / ")
  for (s in unique(R$src)) { r <- R[src == s]; ok <- r[ok == TRUE]; w <- W[item_id %in% ok$item_id]
    cat(sprintf("%s: %d recordings, %d read, %d refused; codecs %s; sample rates %s\n", s, nrow(r), nrow(ok), sum(!r$ok),
        paste(names(table(ok$codec)), table(ok$codec), sep = ":", collapse = " "), paste(names(table(ok$sr_orig)), table(ok$sr_orig), sep = ":", collapse = " ")))
    if (any(!r$ok)) print(r[ok == FALSE, .N, by = why][order(-N)][seq_len(min(.N, 5))])
    sh <- ok[dur_s < pmin(dur_file, 30) - 0.05]
    cat(sprintf("  decoded seconds (5%%/50%%/95%%) %s; file header seconds %s; read shorter than the header allows: %d (median gap %.2f s)\n",
        q(ok$dur_s), q(ok$dur_file), nrow(sh), if (nrow(sh)) median(pmin(sh$dur_file, 30) - sh$dur_s) else 0))
    cat(sprintf("  windows per recording %s; SNR dB %s; silent share %s (%d at 5%% or more); CFAR events %s\n",
        paste(names(table(ok$n_win)), table(ok$n_win), sep = ":", collapse = " "), q(ok$snr_db), q(ok$silent_share), sum(ok$silent_share >= 0.05), q(ok$n_events)))
  }
}
