## cs_cfar_check.R - the call detector's false-alarm rate measured on real noise-only recordings (ESC-50 wind, rain and sea waves), at its set rate and at three noise levels
## Use: Rscript R/cs_cfar_check.R [pfa=0.01] [classes=16,10,11] [gains=-20,0,20] [boot=1000]   writes logs/cfar_noise.csv (one row a noise and level) and adds one line to logs/cfar_noise_runs.csv; CS_DATA names the data folder
## Not: R/cs_tests.R, the pass or fail checks of the data, maths, app and mission; this measures the detector alone, the way a radar's false-alarm rate is measured on noise with no target in it
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(TRUE); kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); LG <- file.path(ROOT, "logs"); source(file.path(ROOT, "R", "cs_lib.R"))
torch::torch_set_num_threads(as.integer(Sys.getenv("CS_THREADS", "2")))
PFA <- as.numeric(kv("pfa", "0.01")); KS <- as.integer(strsplit(kv("classes", "16,10,11"), ",")[[1]])
GAINS <- as.numeric(strsplit(kv("gains", "-20,0,20"), ",")[[1]]); NB <- as.integer(kv("boot", "1000"))
ESC <- file.path(Sys.getenv("CS_DATA", file.path(ROOT, "data")), "raw", "esc50", "ESC-50-master")
if (!file.exists(file.path(ESC, "meta", "esc50.csv"))) stop("ESC-50 not found under ", ESC, " (set CS_DATA to the data folder)")
M <- fread(file.path(ESC, "meta", "esc50.csv"))[target %in% KS]
if (!nrow(M)) stop("no ESC-50 clips of classes ", paste(KS, collapse = ","))
W <- 3L + 25L   # the detector's guard plus training cells on each side, as R/cs_feats.R calls it (cs_cfar's defaults)
fps <- CS$sr / CS$hop

## the rule, set before the run: the false-alarm rate on noise with no call in it stays at or under the set rate for every noise kind (the 95% interval's top end),
## and moves by no more than 0.001 when the same noise is 20 dB quieter or louder (the constant in constant false-alarm rate)
one <- function(f, k, nm) {
  yb <- cs_bandpass(cs_read_audio(file.path(ESC, "audio", f))); out <- vector("list", length(GAINS))
  for (i in seq_along(GAINS)) { g <- GAINS[i]
    LM <- cs_logmel(cs_melspec(yb * 10^(g / 20))); e <- as.numeric(LM$mean(dim = 1)$cpu()); n <- length(e)
    cf <- cs_cfar(LM, pfa = PFA); hit <- logical(n); ev <- cf$events
    if (nrow(ev)) for (j in seq_len(nrow(ev))) { s <- as.integer(round(ev$start_s[j] * fps)) + 1L; t <- as.integer(round(ev$end_s[j] * fps)); hit[s:t] <- TRUE }
    if (abs(mean(hit) - cf$hit_rate) > 1e-9) stop("frame hits rebuilt from the events do not match the detector's own rate in ", f)
    ## frames of digital silence (a clip padded to 5 s) are not noise; they and every frame whose training cells reach one are left out
    keep <- rep(TRUE, n); for (z in which(e <= -99)) keep[max(1L, z - W):min(n, z + W)] <- FALSE
    h <- hit & keep; r <- rle(h)
    out[[i]] <- data.table(file = f, class = k, noise = nm, gain_db = g, frames = sum(keep), alarms = sum(h), events = sum(r$values)) }
  rbindlist(out)
}
t0 <- Sys.time()
D <- rbindlist(lapply(seq_len(nrow(M)), function(i) one(M$filename[i], M$target[i], gsub("_", " ", M$category[i]))))
D <- D[frames > 0]
set.seed(2026)
ci <- function(a, f) { if (length(a) < 2) return(c(NA_real_, NA_real_)); b <- replicate(NB, { i <- sample.int(length(a), replace = TRUE); sum(a[i]) / sum(f[i]) }); quantile(b, c(0.025, 0.975), names = FALSE) }
summ <- function(X) X[, { q <- ci(alarms, frames); .(clips = .N, frames = sum(frames), false_alarms = sum(alarms), rate = sum(alarms) / sum(frames), lo = q[1], hi = q[2],
  events_per_min = sum(events) / (sum(frames) / fps / 60), clips_with_alarm = sum(alarms > 0)) }, by = gain_db]
S <- rbind(rbindlist(lapply(split(D, by = "noise"), function(X) cbind(noise = X$noise[1], class = as.character(X$class[1]), summ(X)))),
           cbind(noise = "all three", class = paste(KS, collapse = " "), summ(D)))
S[, set_rate := PFA]
S0 <- S[gain_db == 0]; S[, shift := abs(rate - S0$rate[match(noise, S0$noise)])]
ok_rate <- S0[noise != "all three", all(hi <= PFA)]; ok_level <- S[, max(shift)] <= 0.001
S[, at_or_under := hi <= PFA]
fwrite(S, file.path(LG, "cfar_noise.csv"))
res <- if (ok_rate && ok_level) "PASS" else "FAIL"
a0 <- S0[noise == "all three"]
run <- data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), set_rate = PFA, classes = paste(KS, collapse = " "), clips = a0$clips, frames = a0$frames,
  rate = a0$rate, lo = a0$lo, hi = a0$hi, worst_noise = S0[noise != "all three"][which.max(hi), noise], worst_hi = S0[noise != "all three", max(hi)],
  max_level_shift = S[, max(shift)], result = res, secs = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 1))
fwrite(run, file.path(LG, "cfar_noise_runs.csv"), append = file.exists(file.path(LG, "cfar_noise_runs.csv")))
for (j in seq_len(nrow(S0))) cat(sprintf("%-14s %3d clips, %6d frames: false-alarm rate %.4f (95%% CI %.4f to %.4f), %.2f events a minute, %d clips with any alarm\n",
  S0$noise[j], S0$clips[j], S0$frames[j], S0$rate[j], S0$lo[j], S0$hi[j], S0$events_per_min[j], S0$clips_with_alarm[j]))
cat(sprintf("levels %s dB: largest change in rate %.5f\n", paste(GAINS, collapse = ", "), S[, max(shift)]))
cat(sprintf("CFAR ON REAL NOISE: set rate %.3f; measured %.4f (95%% CI %.4f to %.4f) over %d frames of %d clips; worst kind %s at %.4f; %s, %.1f s\n",
  PFA, a0$rate, a0$lo, a0$hi, a0$frames, a0$clips, run$worst_noise, run$worst_hi, res, run$secs))
