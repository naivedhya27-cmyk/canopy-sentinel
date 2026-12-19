## cs_feats.R - Canopy Sentinel sound features: decodes every recording (mp3, wav, m4a, ogg, flac) at 32 kHz mono, band-passes it, finds call events with a CFAR detector, keeps the most active 5 s windows as 8-bit log-mel shards for training, and writes one feature row per recording (MFCC, eco-acoustic indices, SNR, events, decode status and reason)
## Use: Rscript R/cs_feats.R audio in=<items.csv with item_id,file> out=<dir> [max_win=4] [threads=2] [every=2000] | check file=<one audio file>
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

if (verb == "audio") {
  I <- fread(kv("in")); out <- kv("out"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
  max_win <- as.integer(kv("max_win", "4")); every <- as.integer(kv("every", "2000"))
  done_f <- file.path(out, "audio_rows.csv"); idx_f <- file.path(out, "audio_windows.csv")
  done <- if (file.exists(done_f)) fread(done_f, select = "item_id")$item_id else character()
  if ("modality" %in% names(I)) I <- I[modality == "sound"]
  if ("role" %in% names(I)) I <- I[role != "unused"]
  I <- I[!(item_id %in% done) & file.exists(file)]
  sh <- length(list.files(out, "^shard_\\d+\\.pt$")); buf <- list(); bidx <- list(); nbuf <- 0L
  flush <- function() {
    if (!nbuf) return(invisible())
    sh <<- sh + 1L; X <- torch_cat(buf, dim = 1); torch_save(X, file.path(out, sprintf("shard_%04d.pt", sh)))
    ix <- rbindlist(bidx); ix[, `:=`(shard = sh, row = seq_len(.N))]; fwrite(ix, idx_f, append = file.exists(idx_f))
    buf <<- list(); bidx <<- list(); nbuf <<- 0L }
  t0 <- Sys.time()
  for (i in seq_len(nrow(I))) {
    r <- tryCatch(one(I$file[i], max_win), error = function(e) e)
    if (inherits(r, "error")) { row <- data.table(item_id = I$item_id[i], ok = FALSE, why = substr(conditionMessage(r), 1, 200)) }
    else { row <- cbind(data.table(item_id = I$item_id[i], ok = TRUE, why = ""), r$row)
      buf[[length(buf) + 1]] <- r$W; bidx[[length(bidx) + 1]] <- data.table(item_id = I$item_id[i], win = seq_along(r$win_start_s), start_s = r$win_start_s, act = r$act)
      nbuf <- nbuf + r$W$shape[1]; if (nbuf >= every) flush() }
    fwrite(row, done_f, append = file.exists(done_f))
    if (i %% 250 == 0) cat(sprintf("%d of %d, %.1f min\n", i, nrow(I), as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  }
  flush()
  R <- fread(done_f)
  cat(sprintf("AUDIO features: %d recordings, %d read, %d refused (%s); %d windows in %d shards; %.1f min\n", nrow(R), sum(R$ok), sum(!R$ok),
      paste(head(names(sort(-table(R$why[!R$ok]))), 3), collapse = " | "), nrow(fread(idx_f)), sh, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}
