## cs_lib.R - Canopy Sentinel core library: audio reading and band-pass, log-mel / PCEN / MFCC, eco-acoustic indices, CFAR call detection, picture loading and blur, calibration, the conformal open-set gate, Dempster-Shafer fusion with a conflict score, fraud-alert style triage with reason codes, clustering checks and the metrics with bootstrap intervals and permutation tests
## Use: source("R/cs_lib.R") from the pipeline (R/cs_build.R) and the app; Rscript R/cs_lib.R selftest
suppressPackageStartupMessages({ library(data.table) })

## R torch on Windows finds cuDNN only when its own lib folder is on PATH ("Could not locate cudnn_graph64_9.dll", 19 Dec 2026):
## it goes on PATH before any convolution runs, which loads cuDNN at its first call
cs_cuda_path <- function() { lib <- system.file("lib", package = "torch"); if (!nzchar(lib)) return(invisible(""))
  w <- normalizePath(lib, winslash = "\\"); p <- Sys.getenv("PATH"); if (!grepl(w, p, fixed = TRUE)) Sys.setenv(PATH = paste(w, p, sep = ";")); invisible(w) }
if (.Platform$OS.type == "windows") cs_cuda_path()

## ------------------------------------------------------------------ constants
CS <- list(sr = 32000L, clip = 5, n_fft = 1024L, hop = 320L, n_mels = 128L, fmin = 150, fmax = 15000,
           img = 224L, mean = c(0.485, 0.456, 0.406), sd = c(0.229, 0.224, 0.225), alpha = 0.10)

## ------------------------------------------------------------------ audio
gcd2 <- function(a, b) { a <- as.integer(a); b <- as.integer(b); while (b) { t <- b; b <- a %% b; a <- t }; a }
cs_read_audio <- function(path, sr = CS$sr, max_sec = 60) {
  ## any format FFmpeg reads (mp3, wav, m4a, ogg, flac); mono at sr; int32 PCM to [-1, 1]
  ## a file cut short by a partial download can end in a broken packet: the read then stops earlier (20, 10, then 5 s) so the broken end is never reached
  rd <- function(t) av::read_audio_bin(path, channels = 1, sample_rate = sr, end_time = t)
  x <- tryCatch(rd(max_sec), error = function(e) e)
  if (inherits(x, "error")) { e0 <- x
    ## a high-rate WAV cut at 3 MB can hold under 5 s (192 kHz, 24-bit, stereo is 1.1 MB a second), so the ladder goes on down to 1 s
    for (t in c(20, 10, 5, 3, 2, 1)[c(20, 10, 5, 3, 2, 1) < max_sec]) { x2 <- tryCatch(rd(t), error = function(e) NULL); if (!is.null(x2) && length(x2)) { x <- x2; break } }
    ## an MP3 (also named .mpga) that FFmpeg still refuses goes to libmad (tuneR), which skips a broken frame instead of stopping; then mono, the same scale and sr
    if (inherits(x, "error") && grepl("\\.(mp3|mpga)$", tolower(path))) {
      w <- tryCatch(suppressWarnings(tuneR::readMP3(path)), error = function(e) NULL)
      if (!is.null(w) && length(w@left) && isTRUE(is.finite(w@samp.rate) && w@samp.rate > 0) && isTRUE(is.finite(w@bit)) && !is.na(w@stereo)) { m <- if (w@stereo) (w@left + w@right) / 2 else w@left
        m <- m[seq_len(min(length(m), round(max_sec * w@samp.rate)))] / 2^(w@bit - 1)
        if (w@samp.rate != sr) { g <- gcd2(sr, w@samp.rate); m <- signal::resample(m, sr / g, w@samp.rate / g) }
        return(as.numeric(m)) } }
    if (inherits(x, "error")) stop(conditionMessage(e0)) }
  y <- as.numeric(x) / 2147483648
  if (!length(y)) stop("no audio samples in ", basename(path))
  y
}
cs_bandpass <- function(y, sr = CS$sr, lo = CS$fmin, hi = CS$fmax, order = 4) {
  bf <- signal::butter(order, c(lo, hi) / (sr / 2), type = "pass")
  as.numeric(signal::filtfilt(bf, y))
}
hz2mel <- function(f) 2595 * log10(1 + f / 700)
mel2hz <- function(m) 700 * (10^(m / 2595) - 1)
cs_mel_fb <- local({ cache <- NULL; function(sr = CS$sr, n_fft = CS$n_fft, n_mels = CS$n_mels, fmin = CS$fmin, fmax = CS$fmax) {
  if (!is.null(cache)) return(cache)
  nf <- n_fft %/% 2 + 1; fr <- seq(0, sr / 2, length.out = nf)
  hp <- mel2hz(seq(hz2mel(fmin), hz2mel(fmax), length.out = n_mels + 2))
  fb <- matrix(0, n_mels, nf)
  for (m in seq_len(n_mels)) { l <- hp[m]; c0 <- hp[m + 1]; r <- hp[m + 2]
    fb[m, ] <- pmax(0, pmin((fr - l) / (c0 - l), (r - fr) / (r - c0))) * 2 / (r - l) }   # Slaney area normalisation
  cache <<- fb; fb } })
cs_melspec <- function(y, device = "cpu") {
  ## power mel spectrogram [n_mels, frames] as a torch tensor
  w <- torch::torch_hann_window(CS$n_fft, device = device)
  t <- torch::torch_tensor(y, dtype = torch::torch_float(), device = device)
  S <- torch::torch_stft(t, n_fft = CS$n_fft, hop_length = CS$hop, win_length = CS$n_fft, window = w, center = TRUE, return_complex = TRUE)
  P <- S$abs()$pow(2)
  FB <- torch::torch_tensor(cs_mel_fb(), dtype = torch::torch_float(), device = device)
  FB$matmul(P)
}
cs_logmel <- function(M) torch::torch_log10(M + 1e-10) * 10
cs_pcen <- function(M, s = 0.025, alpha = 0.98, delta = 2, r = 0.5, eps = 1e-6, K = 200L) {
  ## per-channel energy normalisation; the first-order smoother as a causal exponential kernel (K frames)
  E <- M * 2^31
  dims <- E$shape; Tn <- dims[length(dims)]
  x <- E$reshape(c(-1, 1, Tn))
  k <- s * (1 - s)^(rev(seq_len(K)) - 1)
  kt <- torch::torch_tensor(k / sum(k), dtype = torch::torch_float(), device = E$device)$reshape(c(1, 1, K))
  xp <- torch::nnf_pad(x, c(K - 1L, 0L), mode = "replicate")
  Msm <- torch::nnf_conv1d(xp, kt)$reshape(dims)
  (E / (eps + Msm)$pow(alpha) + delta)$pow(r) - delta^r
}
cs_mfcc <- function(LM, n = 20L) {
  ## DCT-II of the log-mel [n_mels, frames]; returns the per-coefficient mean and sd over the clip
  lm <- as.matrix(LM$cpu()); nm <- nrow(lm)
  D <- outer(0:(n - 1), 0:(nm - 1), function(k, m) cos(pi * k * (m + 0.5) / nm)) * sqrt(2 / nm)
  cc <- D %*% lm
  c(setNames(rowMeans(cc), sprintf("mfcc%02d_m", 0:(n - 1))), setNames(apply(cc, 1, sd), sprintf("mfcc%02d_s", 0:(n - 1))))
}
cs_aci <- function(w, sr = CS$sr, wl = 512L) {
  ## seewave::ACI(w, f = sr, wl = 512) (Hamming window, no overlap, one time window) with every frame in one matrix FFT: the same frames, window and bins;
  ## the global scaling seewave applies cancels in each row's ratio; cs_tests.R holds this to seewave's own value on real recordings
  n <- length(w); if (n < wl) return(NA_real_)
  st <- seq(1L, n + 1L - wl, wl); M <- matrix(w[outer(seq_len(wl) - 1L, st, "+")], wl)
  Z <- Mod(stats::mvfft(M * seewave::ftwindow(wl = wl, wn = "hamming")))[2:(1 + wl / 2), , drop = FALSE]
  if (ncol(Z) < 2) return(NA_real_)
  sum(rowSums(abs(Z[, -1, drop = FALSE] - Z[, -ncol(Z), drop = FALSE])) / rowSums(Z))
}
cs_eco_indices <- function(y, sr = CS$sr) {
  ## acoustic complexity, normalised difference soundscape index, spectral and temporal entropy (seewave)
  w <- y[seq_len(min(length(y), sr * 30))]
  tk <- numeric(); t0 <- Sys.time(); lap <- function(k) { tk[[k]] <<- as.numeric(difftime(Sys.time(), t0, units = "secs")); t0 <<- Sys.time() }   # seconds per index, kept as an attribute
  aci <- tryCatch(cs_aci(w, sr, 512L), error = function(e) NA_real_); lap("ACI")
  ndsi <- tryCatch(seewave::NDSI(seewave::soundscapespec(w, f = sr, wl = 1024, plot = FALSE)), error = function(e) NA_real_); lap("NDSI")
  H <- tryCatch(seewave::H(w, f = sr, wl = 512), error = function(e) NA_real_); lap("entropy")
  rms <- sqrt(mean(w^2)); peak <- max(abs(w)); clip <- mean(abs(w) > 0.999)
  structure(c(aci = aci, ndsi = ndsi, entropy = H, rms_db = 20 * log10(rms + 1e-12), crest_db = 20 * log10(peak / (rms + 1e-12)), clipped = clip), secs = tk)
}
cs_snr_db <- function(LM) {
  ## a simple signal-to-noise figure: loudest 10% of frames against the quietest 20% in the 1 to 10 kHz band (log-mel in dB)
  ## frames of digital silence (padding, dropouts) sit at the -100 dB floor and are left out
  e <- as.numeric(LM$mean(dim = 1)$cpu()); e <- e[e > -99]; if (length(e) < 10) return(NA_real_)
  q <- quantile(e, c(0.2, 0.9), names = FALSE); q[2] - q[1]
}
cs_silent_share <- function(LM) mean(as.numeric(LM$mean(dim = 1)$cpu()) <= -99)
cs_cfar <- function(LM, guard = 3L, train = 25L, pfa = 0.01, alpha = NULL) {
  ## cell-averaging constant-false-alarm-rate detector on frame energy (linear power from the dB log-mel)
  e <- 10^(as.numeric(LM$mean(dim = 1)$cpu()) / 10); n <- length(e)
  Nt <- 2 * train; if (is.null(alpha)) alpha <- Nt * (pfa^(-1 / Nt) - 1)
  cs_e <- c(0, cumsum(e)); win <- function(a, b) { a <- max(1, a); b <- min(n, b); if (b < a) return(c(0, 0)); c(cs_e[b + 1] - cs_e[a], b - a + 1) }
  hit <- logical(n); thr <- numeric(n)
  for (t in seq_len(n)) { l <- win(t - guard - train, t - guard - 1); r <- win(t + guard + 1, t + guard + train)
    nb <- (l[1] + r[1]) / max(1, l[2] + r[2]); thr[t] <- alpha * nb; hit[t] <- e[t] > thr[t] }
  rl <- rle(hit); ends <- cumsum(rl$lengths); starts <- ends - rl$lengths + 1
  ev <- data.table(start_s = (starts[rl$values] - 1) * CS$hop / CS$sr, end_s = ends[rl$values] * CS$hop / CS$sr)
  list(events = ev, hit_rate = mean(hit), alpha = alpha)
}
cs_windows <- function(y, sr = CS$sr, clip = CS$clip, max_n = 6L, hop_s = NULL) {
  ## fixed 5 s windows (the last one padded by repeating the signal); at most max_n of them, evenly spread
  L <- as.integer(sr * clip); if (length(y) < L) y <- rep(y, length.out = L)
  starts <- seq(1L, length(y) - L + 1L, by = if (is.null(hop_s)) L else as.integer(hop_s * sr))
  if (length(starts) > max_n) starts <- starts[unique(round(seq(1, length(starts), length.out = max_n)))]
  lapply(starts, function(s) y[s:(s + L - 1L)])
}

## ------------------------------------------------------------------ pictures
cs_read_image <- function(path, size = CS$img) {
  im <- magick::image_read(path)[1]; im <- magick::image_convert(im, colorspace = "sRGB")   # the first frame of a multi-frame file
  magick::image_scale(im, sprintf("%dx%d!", size, size))
}
## the same squared picture, with libjpeg decoding a large frame at a reduced scale first (a 20-megapixel camera-trap frame reads in a fraction of the time); the DINOv2 features are made and served through this reader only
cs_read_image_fast <- function(path, size = CS$img) {
  im <- magick::image_read(path, defines = c("jpeg:size" = sprintf("%dx%d", 2L * size, 2L * size)))[1]; im <- magick::image_convert(im, colorspace = "sRGB")
  magick::image_scale(im, sprintf("%dx%d!", size, size))
}
cs_image_tensor <- function(im) {
  a <- as.integer(magick::image_data(im, channels = "rgb"))   # [h, w, 3]
  x <- torch::torch_tensor(aperm(a, c(3, 1, 2)) / 255, dtype = torch::torch_float())
  m <- torch::torch_tensor(CS$mean)$view(c(3, 1, 1)); s <- torch::torch_tensor(CS$sd)$view(c(3, 1, 1))
  (x - m) / s
}
cs_blur <- function(path) {
  ## variance of the Laplacian on a 512 px grey copy: low means blurred or obstructed
  im <- magick::image_scale(magick::image_convert(magick::image_read(path)[1], colorspace = "gray"), "512x512")
  G <- as.integer(magick::image_data(im, channels = "gray"))[, , 1]   # [height, width]
  h <- nrow(G); w <- ncol(G)
  if (h < 3 || w < 3) return(NA_real_)
  lap <- G[2:(h - 1), 2:(w - 1)] * -4 + G[1:(h - 2), 2:(w - 1)] + G[3:h, 2:(w - 1)] + G[2:(h - 1), 1:(w - 2)] + G[2:(h - 1), 3:w]
  var(as.numeric(lap))
}

## ------------------------------------------------------------------ calibration and metrics
cs_softmax <- function(Z) { Z <- Z - apply(Z, 1, max); E <- exp(Z); E / rowSums(E) }
cs_temperature <- function(Z, y) {
  ## the temperature that minimises the negative log-likelihood on held-back known-species data (y = 1..K)
  nll <- function(lt) { P <- cs_softmax(Z / exp(lt)); -mean(log(pmax(P[cbind(seq_along(y), y)], 1e-12))) }
  exp(optimize(nll, c(log(0.05), log(20)))$minimum)
}
cs_ece <- function(P, y, bins = 15) {
  conf <- apply(P, 1, max); pred <- max.col(P, ties.method = "first"); acc <- pred == y
  b <- cut(conf, seq(0, 1, length.out = bins + 1), include.lowest = TRUE)
  d <- data.table(b, conf, acc)[, .(n = .N, conf = mean(conf), acc = mean(acc)), by = b]
  sum(d$n / length(y) * abs(d$acc - d$conf))
}
## an observation's first item: its recording, else its photo; an empty id read from a CSV is no id (fread reads an empty character cell as "", and fcoalesce keeps "")
cs_first_item <- function(s, p) { nz <- function(v) { v <- as.character(v); v[!is.na(v) & !nzchar(v)] <- NA_character_; v }; fcoalesce(nz(s), nz(p)) }
## an item's licence as a link to the licence itself and as a person reads it (CC 4.0 section 3(a)(1)(C) asks for the licence's URI beside the credit;
## CDLA-Permissive 1.0 section 3.1(a) for its name and text or a link to it). The raw values: Creative Commons links (Xeno-canto); short codes such as
## cc-by-nc (iNaturalist, whose records on GBIF link the 4.0 licences); ESC-50's own licence with its Freesound source clip's code (clips of 2015,
## under the 3.0 licences); CDLA-Permissive-1.0 (LILA)
CS_ESC0 <- "CC BY-NC 3.0 (ESC-50); source clip "
cs_lic_parts <- function(x) { x <- as.character(x); esc <- !is.na(x) & startsWith(x, CS_ESC0); list(esc = esc, y = trimws(ifelse(esc, substring(x, nchar(CS_ESC0) + 1L), x))) }
cs_lic_link <- function(y, esc) { lo <- tolower(y); u <- rep(NA_character_, length(y))
  cc <- !is.na(lo) & grepl("creativecommons\\.org/(licenses|publicdomain)/", lo)
  u[cc] <- sub("^(https?:)?//(www\\.)?", "https://", sub("(/legalcode(\\.txt)?)?/?$", "/", lo[cc]))
  k <- !cc & !is.na(lo) & grepl("^cc[- ]?(0|by|sampling)", lo); kk <- sub("^cc[- ]?", "", lo[k])
  u[k] <- ifelse(kk == "0", "https://creativecommons.org/publicdomain/zero/1.0/", ifelse(kk == "sampling+", "https://creativecommons.org/licenses/sampling+/1.0/",
                 sprintf("https://creativecommons.org/licenses/%s/%s/", kk, ifelse(esc[k], "3.0", "4.0"))))
  u[!is.na(lo) & lo == "cdla-permissive-1.0"] <- "https://cdla.dev/permissive-1-0/"; u }
## the licence the item came to us under: ESC-50's own for its clips, else the item's own
cs_lic_url <- function(x) { p <- cs_lic_parts(x); u <- cs_lic_link(p$y, p$esc); u[p$esc] <- "https://creativecommons.org/licenses/by-nc/3.0/"; u }
## an ESC-50 clip's own Freesound licence (missing for every other item)
cs_lic_src_url <- function(x) { p <- cs_lic_parts(x); u <- cs_lic_link(p$y, p$esc); u[!p$esc] <- NA_character_; u }
## a licence link's name: https://creativecommons.org/licenses/by-nc-sa/4.0/ is CC BY-NC-SA 4.0
cs_lic_label <- function(u) { y <- u; cc <- !is.na(u) & grepl("/licenses/", u); y[cc] <- sub("^.*/licenses/([a-z+-]+)/([0-9.]+)/$", "CC \\U\\1\\E \\2", u[cc], perl = TRUE)
  y[!is.na(u) & grepl("/publicdomain/zero/", u)] <- "CC0 1.0"; y[!is.na(u) & grepl("cdla.dev/permissive-1-0", u)] <- "CDLA-Permissive-1.0"; sub("SAMPLING+", "Sampling+", y, fixed = TRUE) }
## the credit's licence words: ESC-50's licence named first over its clips, the clip's own after it
cs_lic_name <- function(x) { p <- cs_lic_parts(x); n <- cs_lic_label(cs_lic_link(p$y, p$esc)); n[is.na(n)] <- p$y[is.na(n)]; ifelse(p$esc, paste0("CC BY-NC 3.0 (ESC-50); source clip ", n), n) }
cs_macro_f1 <- function(pred, truth, levels = NULL) {
  if (is.null(levels)) levels <- sort(unique(truth))
  f <- vapply(levels, function(k) { tp <- sum(pred == k & truth == k); fp <- sum(pred == k & truth != k); fn <- sum(pred != k & truth == k)
    if (tp == 0) return(0); p <- tp / (tp + fp); r <- tp / (tp + fn); 2 * p * r / (p + r) }, 0)
  mean(f)
}
cs_auroc <- function(score, pos) {
  ## probability a positive outranks a negative (Mann-Whitney), ties half
  r <- rank(score); n1 <- sum(pos); n0 <- sum(!pos)
  (sum(r[pos]) - n1 * (n1 + 1) / 2) / (n1 * n0)
}
cs_fpr_at_tpr <- function(score, pos, tpr = 0.95) {
  thr <- quantile(score[pos], 1 - tpr, names = FALSE, type = 1); mean(score[!pos] >= thr)
}
cs_boot_ci <- function(f, n, B = 1000, seed = 1, groups = NULL) {
  ## percentile bootstrap of a statistic f(idx); resampling whole groups when given (recordists, sites)
  set.seed(seed)
  v <- if (is.null(groups)) replicate(B, f(sample.int(n, n, replace = TRUE))) else {
    ug <- unique(groups); ix <- split(seq_len(n), groups)
    replicate(B, f(unlist(ix[sample(as.character(ug), length(ug), replace = TRUE)], use.names = FALSE))) }
  c(est = f(seq_len(n)), lo = quantile(v, 0.025, names = FALSE, na.rm = TRUE), hi = quantile(v, 0.975, names = FALSE, na.rm = TRUE))
}
cs_ci_fill <- function(R, lf, how, B = 1000, seed = 2026, key = "metric") {
  ## intervals for a reading already logged: R holds the recomputed rows (key, est, lo, hi); only a row whose recomputed estimate equals the logged one to 4 decimals gets its interval written into the log; every row goes to <log>_ci.csv
  L0 <- fread(lf); for (k in c("lo", "hi")) set(L0, j = k, value = if (k %in% names(L0)) suppressWarnings(as.numeric(L0[[k]])) else rep(NA_real_, nrow(L0)))
  setcolorder(L0, c(names(L0)[seq_len(match("est", names(L0)))], "lo", "hi"))
  m <- match(R[[key]], L0[[key]]); el <- suppressWarnings(as.numeric(L0$est[m])); er <- as.numeric(R$est)
  same <- !is.na(m) & is.finite(el) & is.finite(er) & abs(el - er) < 1e-4
  for (j in which(same & is.finite(R$lo) & is.finite(R$hi))) { set(L0, i = m[j], j = "lo", value = as.numeric(R$lo[j])); set(L0, i = m[j], j = "hi", value = as.numeric(R$hi[j])) }
  fwrite(L0, lf)
  CI <- data.table(metric = R[[key]], est_logged = el, est_again = er, lo = as.numeric(R$lo), hi = as.numeric(R$hi), same, time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), B = B, seed = seed, how = how)
  fwrite(CI, sub("\\.csv$", "_ci.csv", lf))
  cat(sprintf("CI %s: %d numbers, %d recomputed equal to the log and given an interval -> %s\n", basename(lf), nrow(CI), sum(same & is.finite(CI$lo)), sub("\\.csv$", "_ci.csv", lf))); CI
}
cs_perm_test <- function(a_correct, b_correct, metric = mean, B = 10000, seed = 1) {
  ## paired permutation test of a gain of model b over model a: swap the two models' outputs item by item
  set.seed(seed); d0 <- metric(b_correct) - metric(a_correct); n <- length(a_correct)
  cnt <- 0
  for (i in seq_len(B)) { s <- runif(n) < 0.5; A <- ifelse(s, b_correct, a_correct); Bv <- ifelse(s, a_correct, b_correct)
    if (metric(Bv) - metric(A) >= d0) cnt <- cnt + 1 }
  c(gain = d0, p = (cnt + 1) / (B + 1))
}
cs_perm_test_f1 <- function(pred_a, pred_b, truth, B = 2000, seed = 1) {
  set.seed(seed); lv <- sort(unique(truth)); d0 <- cs_macro_f1(pred_b, truth, lv) - cs_macro_f1(pred_a, truth, lv)
  n <- length(truth); cnt <- 0
  for (i in seq_len(B)) { s <- runif(n) < 0.5; A <- ifelse(s, pred_b, pred_a); Bv <- ifelse(s, pred_a, pred_b)
    if (cs_macro_f1(Bv, truth, lv) - cs_macro_f1(A, truth, lv) >= d0) cnt <- cnt + 1 }
  c(gain = d0, p = (cnt + 1) / (B + 1))
}

## ------------------------------------------------------------------ the conformal open-set gate
cs_conformal_fit <- function(S_cal, y_cal, K) {
  ## class-wise (Mondrian) calibration scores: S_cal is a nonconformity matrix [n, K] (higher = stranger), y_cal in 1..K
  lapply(seq_len(K), function(k) sort(S_cal[y_cal == k, k]))
}
cs_conformal_p <- function(S, cal, u = NULL) {
  ## p-value of each test item for each known class: (1 + #cal scores >= its score) / (n_k + 1)
  ## with u (one uniform number per item, plan 3.7, version 6.0) the smoothed p-value (#cal > score + u * (#cal = score + 1)) / (n_k + 1), whose coverage is 1 - alpha for every class size;
  ## the plain one never falls below 1 / (n_k + 1), so at alpha 0.05 a class with fewer than 19 calibration items is never ruled out
  P <- matrix(NA_real_, nrow(S), length(cal))
  for (k in seq_along(cal)) { s <- cal[[k]]; n <- length(s)
    if (!n) { P[, k] <- 1; next }
    le <- findInterval(S[, k], s); lt <- findInterval(S[, k], s, left.open = TRUE)
    P[, k] <- if (is.null(u)) (1 + n - lt) / (n + 1) else (n - le + u * (le - lt + 1)) / (n + 1) }
  P
}
## a fixed uniform number in [0, 1) for each key (an item id, or a file's md5 in the app), so the smoothed gate gives the same answer every time it sees the same item
cs_unif_of <- function(keys) vapply(as.character(keys), function(k) strtoi(substr(digest::digest(k, algo = "md5", serialize = FALSE), 1, 7), 16L) / 16^7, 0, USE.NAMES = FALSE)
## ------------------------------------------------------------------ the novelty gate (plan 3.7, version 7.0): every score is turned so that higher = stranger
## Ledoit-Wolf shrinkage towards a scaled identity (the rule was first built for the covariance of asset returns): X holds centred rows; the weight given to the identity rides along
cs_lw_cov <- function(X) {
  n <- nrow(X); p <- ncol(X); S <- crossprod(X) / n; m <- sum(diag(S)) / p
  d2 <- (sum(S^2) - 2 * m * sum(diag(S)) + m^2 * p) / p
  b2 <- min((sum(rowSums(X^2)^2) - 2 * sum(rowSums((X %*% S) * X)) + n * sum(S^2)) / (n^2 * p), d2)
  dl <- if (d2 > 0) b2 / d2 else 1
  structure(dl * m * diag(p) + (1 - dl) * S, shrinkage = dl)
}
## Mahalanobis distances on features standardised by the training rows: to each class mean under one shared shrunk covariance, and to the mean of all training rows (for the relative distance)
cs_maha_fit <- function(E, y, K) {
  mu <- colMeans(E); sdv <- apply(E, 2, sd) + 1e-6; Z <- sweep(sweep(E, 2, mu), 2, sdv, "/")
  M <- matrix(NA_real_, K, ncol(Z)); for (k in which(tabulate(y, K) > 0)) M[k, ] <- colMeans(Z[y == k, , drop = FALSE])
  C <- cs_lw_cov(Z - M[y, , drop = FALSE]); m0 <- colMeans(Z); C0 <- cs_lw_cov(sweep(Z, 2, m0))
  list(mu = mu, sd = sdv, means = M, prec = solve(C), mean0 = m0, prec0 = solve(C0), shrinkage = c(class = attr(C, "shrinkage"), all = attr(C0, "shrinkage")))
}
cs_maha_score <- function(fit, E) {
  if (is.null(dim(E))) E <- matrix(E, 1)
  Z <- sweep(sweep(E, 2, fit$mu), 2, fit$sd, "/"); Mk <- fit$means[!is.na(fit$means[, 1]), , drop = FALSE]
  ZP <- Z %*% fit$prec; D <- sweep(rowSums(ZP * Z) - 2 * ZP %*% t(Mk), 2, rowSums((Mk %*% fit$prec) * Mk), "+")
  md <- apply(D, 1, min); Z0 <- sweep(Z, 2, fit$mean0)
  list(maha = md, rmaha = md - rowSums((Z0 %*% fit$prec0) * Z0))
}
## the energy (minus the log-sum-exp) and minus the largest raw score, from a matrix of raw scores
cs_energy <- function(Z) { if (is.null(dim(Z))) Z <- matrix(Z, 1); m <- apply(Z, 1, max); -(m + log(rowSums(exp(Z - m)))) }
cs_neg_maxlogit <- function(Z) { if (is.null(dim(Z))) Z <- matrix(Z, 1); -apply(Z, 1, max) }
## a one-class split conformal p-value against the calibration items' scores, smoothed with u as in cs_conformal_p
cs_novel_p <- function(s, cal, u = NULL) as.numeric(cs_conformal_p(matrix(s, ncol = 1), list(sort(cal[is.finite(cal)])), u = u))
## the chosen novelty score from the candidates (columns prob, energy, maxlogit, knn, maha, rmaha): one of them, or "pair:a+b", the mean of the two's percentiles among the validation known items (nv$refs)
cs_novel_score <- function(NS, nv) {
  if (is.null(dim(NS))) NS <- matrix(NS, 1, dimnames = list(NULL, names(NS)))
  if (!startsWith(nv$score, "pair:")) return(as.numeric(NS[, nv$score]))
  m <- strsplit(sub("^pair:", "", nv$score), "+", fixed = TRUE)[[1]]
  (stats::ecdf(nv$refs[[1]])(NS[, m[1]]) + stats::ecdf(nv$refs[[2]])(NS[, m[2]])) / 2
}
## Fisher's combination of p-values per row, an absent modality (NA) left out: minus twice the sum of their logarithms
cs_fisher <- function(Pm) { if (is.null(dim(Pm))) Pm <- matrix(Pm, 1); L <- -2 * log(pmax(Pm, 1e-300)); L[is.na(L)] <- 0; rowSums(L) }

cs_verdict <- function(Pv, alpha = CS$alpha, noise_p = NULL, noise_thr = 0.5, classes = NULL, P = NULL, name_thr = NULL, novel_p = NULL) {
  ## four-way answer: noise (the noise model says so), unfamiliar (no known species plausible at level alpha), and for the rest known or ambiguous:
  ## with no naming threshold, known means exactly one species plausible; with one (set on calibration so the names given are right 90% of the time),
  ## known means the most probable species is plausible and its calibrated probability reaches the threshold (plan 3.7, version 6.0)
  ## with novel_p (version 7.0), an item whose novelty p is at or below alpha is unfamiliar too; noise still comes first
  n_in <- rowSums(Pv > alpha); top <- max.col(Pv, ties.method = "first")
  if (is.null(P) || is.null(name_thr)) v <- ifelse(n_in == 0, "unfamiliar", ifelse(n_in == 1, "known", "ambiguous")) else {
    tp <- max.col(P, ties.method = "first"); ok <- Pv[cbind(seq_len(nrow(Pv)), tp)] > alpha & P[cbind(seq_len(nrow(P)), tp)] >= name_thr
    v <- ifelse(n_in == 0, "unfamiliar", ifelse(ok, "known", "ambiguous")) }
  if (!is.null(novel_p)) v[!is.na(novel_p) & novel_p <= alpha] <- "unfamiliar"
  if (!is.null(noise_p)) v[noise_p >= noise_thr] <- "noise"
  data.table(verdict = v, top = if (is.null(classes)) top else classes[top], n_plausible = n_in, p_top = Pv[cbind(seq_len(nrow(Pv)), top)])
}
## the lowest threshold whose precision on calibration is target or more (the most recall at that precision); Inf when none reaches it
cs_thr_at_precision <- function(score, pos, target = 0.90) {
  o <- order(-score); tp <- cumsum(pos[o]); prec <- tp / seq_along(o); ok <- which(prec >= target)
  if (!length(ok)) return(list(thr = Inf, precision = NA_real_, recall = 0))
  i <- max(ok); list(thr = score[o][i], precision = prec[i], recall = tp[i] / sum(pos))
}
## a log row appended; when the columns changed, the old rows are kept and the new columns left empty for them
cs_log_append <- function(lg, f) {
  if (file.exists(f)) { old <- fread(f); if (!identical(names(old), names(lg))) { fwrite(rbind(old, lg, fill = TRUE), f); return(invisible(f)) } }
  fwrite(lg, f, append = file.exists(f)); invisible(f)
}

## ------------------------------------------------------------------ evidence fusion (Dempster-Shafer, singletons plus the whole frame)
cs_bba <- function(P, w) {
  ## a calibrated probability row and a reliability w in [0,1] -> mass on each known class and on Theta (ignorance)
  cbind(P * w, theta = 1 - w)
}
cs_ds_combine <- function(m1, m2) {
  ## Dempster's rule on singleton + Theta masses, row by row; returns fused masses and the conflict K
  K <- ncol(m1) - 1; a <- m1[, 1:K, drop = FALSE]; b <- m2[, 1:K, drop = FALSE]; ta <- m1[, K + 1]; tb <- m2[, K + 1]
  agree <- a * b + a * tb + ta * b
  conflict <- rowSums(a) * rowSums(b) - rowSums(a * b)
  norm <- pmax(1 - conflict, 1e-9)
  list(m = cbind(agree, theta = ta * tb) / norm, conflict = conflict)
}

## ------------------------------------------------------------------ triage with reason codes (the way banks rank fraud alerts)
cs_reason_codes <- function(Z, w, labels, top = 3) {
  ## Z: standardised features [n, j]; w: score weights; each item's top reasons are the features that raise its score most
  C <- sweep(Z, 2, w, `*`)
  t(apply(C, 1, function(r) { o <- order(-r)[seq_len(top)]; labels[o] }))
}
cs_queue_lift <- function(score, is_target, frac = 0.05) {
  ## the share of true targets in the top frac of the queue, against their share in the whole pool
  n <- max(1, floor(length(score) * frac)); top <- order(-score)[seq_len(n)]
  c(top_rate = mean(is_target[top]), base_rate = mean(is_target), lift = mean(is_target[top]) / max(mean(is_target), 1e-12))
}

## ------------------------------------------------------------------ clusters
cs_cluster_scores <- function(cl, truth) {
  ## both sides as whole-number codes: the scores do not depend on the names, and aricode reads text labels as missing
  ok <- cl > 0; a <- as.integer(factor(cl[ok])); b <- as.integer(factor(truth[ok]))
  c(nmi = aricode::NMI(a, b), ari = aricode::ARI(a, b), covered = mean(ok))
}
cs_cluster_stability <- function(X, fit_fun, B = 30, seed = 1) {
  ## bootstrap Jaccard: each original cluster against its best match in a refit on a resample (Hennig's clusterboot idea)
  set.seed(seed); c0 <- fit_fun(X); ids <- setdiff(unique(c0), 0)
  if (!length(ids)) return(NA_real_)
  J <- matrix(NA_real_, B, length(ids))
  for (b in seq_len(B)) { ix <- sample(nrow(X), nrow(X), replace = TRUE); u <- unique(ix); cb <- fit_fun(X[u, , drop = FALSE])
    for (j in seq_along(ids)) { a <- u[c0[u] == ids[j]]; if (!length(a)) next
      best <- 0; for (k in setdiff(unique(cb), 0)) { bb <- u[cb == k]; jac <- length(intersect(a, bb)) / length(union(a, bb)); if (jac > best) best <- jac }
      J[b, j] <- best } }
  ## each cluster's own mean rides along (named by cluster), so an interval can resample the clusters; the value itself is unchanged
  pc <- colMeans(J, na.rm = TRUE); names(pc) <- ids; out <- mean(pc, na.rm = TRUE); attr(out, "per_cluster") <- pc; out
}

## ------------------------------------------------------------------ one recording, measured as the batch step measures it
## the same steps in the same order as cs_feats.R one(): decode, band-pass, log-mel, CFAR events, the most active 5 s windows stored 80 dB deep as 8 bits,
## MFCC and SNR on the (tiled when short) log-mel, eco-acoustic indices on the first 20 s; the app's live path calls this, and cs_live.R check holds it to the stored rows
cs_measure <- function(path, max_win = 4L, top_db = 80, max_sec = 30) {
  tk <- numeric(); t0 <- Sys.time(); lap <- function(k) { tk[[k]] <<- as.numeric(difftime(Sys.time(), t0, units = "secs")); t0 <<- Sys.time() }   # seconds per step, for the timing log
  info <- tryCatch(av::av_media_info(path), error = function(e) NULL)
  if (is.null(info) || is.null(info$audio) || !nrow(info$audio)) stop("no audio stream FFmpeg can read")
  y <- cs_read_audio(path, max_sec = max_sec); lap("decode")
  if (length(y) < CS$sr * 0.5) stop(sprintf("only %.2f s of audio", length(y) / CS$sr))
  if (max(abs(y)) < 1e-5) stop("silent: the peak is below -100 dBFS")
  yb <- cs_bandpass(y); lap("band-pass"); LM <- cs_logmel(cs_melspec(yb)); sil <- cs_silent_share(LM); lap("log-mel"); cf <- cs_cfar(LM); lap("call events")
  wfr <- as.integer(CS$sr * CS$clip / CS$hop) + 1L; nfr <- LM$shape[2]; hits <- numeric(nfr)
  for (i in seq_len(nrow(cf$events))) { a <- floor(cf$events$start_s[i] * CS$sr / CS$hop) + 1; b <- min(nfr, ceiling(cf$events$end_s[i] * CS$sr / CS$hop)); hits[a:b] <- 1 }
  if (nfr < wfr) { LM <- torch::torch_cat(rep(list(LM), ceiling(wfr / nfr)), dim = 2)[, 1:wfr]; hits <- rep(hits, length.out = wfr); starts <- 1L
  } else starts <- unique(c(seq(1L, nfr - wfr + 1L, by = wfr %/% 2L), nfr - wfr + 1L))
  act <- vapply(starts, function(s) mean(hits[s:(s + wfr - 1L)]), 0)
  pick <- integer(); for (s in starts[order(-act)]) { if (length(pick) >= max_win) break; if (all(abs(s - pick) >= wfr)) pick <- c(pick, s) }
  W <- torch::torch_stack(lapply(pick, function(s) { w <- LM[, s:(s + wfr - 1L)]; w <- (w - w$max())$clamp(min = -top_db); ((w + top_db) / top_db * 255)$round()$to(dtype = torch::torch_uint8()) }))
  lap("windows"); mf <- cs_mfcc(LM); lap("MFCC"); eco <- cs_eco_indices(yb[seq_len(min(length(yb), CS$sr * 20))]); lap("eco-acoustic indices")
  tk <- c(tk, setNames(attr(eco, "secs"), paste("  of which", names(attr(eco, "secs")))))
  list(W = W, LM = LM, events = cf$events, win_start_s = (pick - 1) * CS$hop / CS$sr, codec = info$audio$codec[1],
       row = c(list(dur_s = length(y) / CS$sr, snr_db = cs_snr_db(LM), silent_share = sil, cfar_hit = cf$hit_rate, n_events = nrow(cf$events)), as.list(eco), as.list(mf)), secs = tk)
}

## ------------------------------------------------------------------ splits and pattern tests shared by the pipeline and the tests
## the split: md5 of "canopy|2026|<group>" (recordist, observer, site), first 7 hex digits as a fraction; train below 0.5, validation below 0.6, calibration below 0.8, test the rest
cs_group_u <- function(g, seed = 2026L) { k <- unique(g); u <- vapply(paste0("canopy|", seed, "|", k), function(s) strtoi(substr(digest::digest(s, algo = "md5", serialize = FALSE), 1, 7), 16L) / 16^7, 0, USE.NAMES = FALSE); u[match(g, k)] }
cs_split4 <- function(u) data.table::fcase(u < 0.5, "train", u < 0.6, "val", u < 0.8, "cal", default = "test")
## two-sided CUSUM on a standardised series (slack k): the largest excursion and its path
cs_cusum <- function(z, k = 0.5) { sp <- 0; sm <- 0; path <- numeric(length(z))
  for (t in seq_along(z)) { sp <- max(0, sp + z[t] - k); sm <- max(0, sm - z[t] - k); path[t] <- max(sp, sm) }
  list(stat = max(path), path = path) }
## Rayleigh test of times of day against a uniform day (hours 0-24): mean resultant length, p (Zar's correction) and the peak hour
cs_rayleigh <- function(h) { th <- 2 * pi * h / 24; n <- length(th); C1 <- mean(cos(th)); S1 <- mean(sin(th)); Rb <- sqrt(C1^2 + S1^2); Z <- n * Rb^2
  p <- exp(-Z) * (1 + (2 * Z - Z^2) / (4 * n) - (24 * Z - 132 * Z^2 + 76 * Z^3 - 9 * Z^4) / (288 * n^2))
  list(n = n, R = Rb, p = min(1, max(p, 0)), peak = (atan2(S1, C1) %% (2 * pi)) * 24 / (2 * pi)) }

## the log-mel picture of a measured recording with its call events boxed (Okabe-Ito orange on viridis), for the app and the bundle
cs_spec_png <- function(m, file, width = 1000, height = 320) {
  M <- as.matrix(m$LM$cpu()); tt <- seq(0, by = CS$hop / CS$sr, length.out = ncol(M))
  grDevices::png(file, width = width, height = height, res = 110); op <- graphics::par(mar = c(3, 3.2, 0.6, 0.6), mgp = c(1.9, 0.6, 0))
  graphics::image(tt, seq_len(nrow(M)), t(M), col = grDevices::hcl.colors(64, "viridis"), xlab = "Seconds", ylab = "Mel band (low to high)", useRaster = TRUE)
  if (nrow(m$events)) graphics::rect(m$events$start_s, 1, m$events$end_s, nrow(M), border = "#E69F00", lwd = 1.6)
  graphics::par(op); grDevices::dev.off(); file
}

## ------------------------------------------------------------------ self test on the library's own maths (no data)
if (sys.nframe() == 0L && length(commandArgs(TRUE)) && commandArgs(TRUE)[1] == "selftest") {
  set.seed(7)
  stopifnot(abs(cs_auroc(c(1, 2, 3, 4), c(FALSE, FALSE, TRUE, TRUE)) - 1) < 1e-12)
  stopifnot(abs(cs_macro_f1(c(1, 1, 2, 2), c(1, 1, 2, 2)) - 1) < 1e-12)
  Z <- matrix(rnorm(3000), 1000, 3); y <- apply(cs_softmax(Z), 1, function(p) sample.int(3, 1, prob = p)); Tt <- cs_temperature(Z * 3, y); stopifnot(Tt > 2, Tt < 4.5)
  f1 <- tempfile(fileext = ".png"); f2 <- tempfile(fileext = ".png"); lg <- magick::image_read("logo:")
  magick::image_write(lg, f1); magick::image_write(magick::image_blur(lg, 0, 4), f2); b1 <- cs_blur(f1); b2 <- cs_blur(f2); stopifnot(b2 < b1 / 2)
  cal <- cs_conformal_fit(matrix(runif(3000), 1000, 3), sample(1:3, 1000, TRUE), 3)
  P <- cs_conformal_p(matrix(runif(300), 100, 3), cal); stopifnot(all(P > 0 & P <= 1))
  m <- cs_ds_combine(cs_bba(matrix(c(0.9, 0.1), 1), 0.8), cs_bba(matrix(c(0.1, 0.9), 1), 0.8)); stopifnot(m$conflict > 0.5)
  fb <- cs_mel_fb(); stopifnot(nrow(fb) == CS$n_mels, ncol(fb) == CS$n_fft / 2 + 1)
  cat("SELFTEST cs_lib.R: auroc, macro-F1, temperature", round(Tt, 2), "(true 3), blur sharp", round(b1), "vs blurred", round(b2), ", conformal p, Dempster-Shafer conflict", round(m$conflict, 3), ", mel bank", paste(dim(fb), collapse = "x"), ": all pass\n")
}
