## cs_tests.R - Canopy Sentinel automated tests in one command: the library's maths against hand-worked answers (no data needed), then the data and pipeline guarantees on the real files when they are on disk (split integrity, held-out species never known, licences, one test read per frozen model, live measures equal to the batch rows, app answers well formed, Holm never below the raw p)
## Use: Rscript R/cs_tests.R [only=maths|data] [data=<dir>] [app=<app folder>]   exit status 1 when any test fails; each run adds a line to logs/tests.csv and writes every result to logs/tests_last.csv
## Not: cs_live.R - that holds the live path to the batch numbers on 20 or more recordings and the app's answers to the pipeline's; these are the quick guarantees anyone reruns after a change
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages({ library(data.table); library(torch) })
args <- commandArgs(TRUE)
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); APP <- kv("app", file.path(ROOT, "app"))
LG <- file.path(ROOT, "logs"); dir.create(LG, showWarnings = FALSE); ONLY <- kv("only", "all")
torch_set_num_threads(1L); source(file.path(here, "cs_lib.R"))
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")

RES <- list()
ok <- function(cond, detail = "") structure(isTRUE(cond), detail = detail)
skip <- function(detail) structure(NA, detail = detail)
tst <- function(name, group, f) {
  if (ONLY != "all" && ONLY != group) return(invisible())
  t0 <- Sys.time(); set.seed(2026)
  r <- tryCatch(f(), error = function(e) structure(FALSE, detail = paste("error:", conditionMessage(e))))
  st <- if (is.logical(r) && length(r) == 1 && is.na(r)) "skip" else if (isTRUE(as.vector(r))) "pass" else "fail"
  det <- attr(r, "detail"); if (is.null(det)) det <- ""
  RES[[length(RES) + 1L]] <<- data.table(test = name, group = group, status = st, detail = det, secs = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 2))
  cat(sprintf("%-4s  %-5s  %s%s\n", toupper(st), group, name, if (nzchar(det)) paste0("  [", det, "]") else "")); flush(stdout())
}
T0 <- Sys.time()

## ================================================================== the maths, against answers worked by hand (no data)
tst("AUROC: a perfect ranking gives 1, a reversed one 0, all ties 0.5", "maths", function() {
  a <- cs_auroc(1:4, c(FALSE, FALSE, TRUE, TRUE)); b <- cs_auroc(4:1, c(FALSE, FALSE, TRUE, TRUE)); d <- cs_auroc(rep(1, 4), c(FALSE, FALSE, TRUE, TRUE))
  ok(abs(a - 1) < 1e-12 && abs(b) < 1e-12 && abs(d - 0.5) < 1e-12, sprintf("%.3f, %.3f, %.3f", a, b, d)) })
tst("Macro-F1 equals the hand-worked 0.8222 on a five-item example", "maths", function() {
  v <- cs_macro_f1(c(1, 1, 2, 2, 3), c(1, 2, 2, 2, 3)); ok(abs(v - (2 / 3 + 0.8 + 1) / 3) < 1e-12, sprintf("%.4f", v)) })
tst("Macro-F1 scores a class that is never predicted as 0", "maths", function() {
  v <- cs_macro_f1(c(1, 1), c(1, 2)); ok(abs(v - (2 / 3) / 2) < 1e-12, sprintf("%.4f", v)) })
tst("Softmax rows sum to 1 and adding a constant to a row changes nothing", "maths", function() {
  Z <- matrix(rnorm(60), 20, 3); P <- cs_softmax(Z); P2 <- cs_softmax(Z + 7)
  ok(max(abs(rowSums(P) - 1)) < 1e-12 && max(abs(P - P2)) < 1e-12) })
tst("Temperature scaling recovers a known temperature of 3", "maths", function() {
  Z <- matrix(rnorm(3000), 1000, 3); y <- apply(cs_softmax(Z), 1, function(p) sample.int(3, 1, prob = p)); Tt <- cs_temperature(Z * 3, y)
  ok(Tt > 2.2 && Tt < 4, sprintf("T = %.2f", Tt)) })
tst("Expected calibration error: 0 for sure and right, 1 for sure and wrong", "maths", function() {
  P <- diag(3)[c(1, 2, 3, 1), ]; e0 <- cs_ece(P, c(1, 2, 3, 1)); e1 <- cs_ece(P, c(2, 3, 1, 2)); ok(abs(e0) < 1e-12 && abs(e1 - 1) < 1e-12, sprintf("%.3f, %.3f", e0, e1)) })
tst("False-alarm rate at 95% recall: 0 when the scores separate, 1 when they are all equal", "maths", function() {
  a <- cs_fpr_at_tpr(c(1:10, 11:20), c(rep(FALSE, 10), rep(TRUE, 10))); b <- cs_fpr_at_tpr(rep(1, 20), rep(c(TRUE, FALSE), 10)); ok(a == 0 && b == 1, sprintf("%.2f, %.2f", a, b)) })
tst("Bootstrap interval holds its estimate, by item and by whole group", "maths", function() {
  x <- rnorm(200, 5); g <- rep(1:40, each = 5); a <- cs_boot_ci(function(i) mean(x[i]), 200, B = 300); b <- cs_boot_ci(function(i) mean(x[i]), 200, B = 300, groups = g)
  ok(a["lo"] <= a["est"] && a["est"] <= a["hi"] && b["lo"] <= b["est"] && b["est"] <= b["hi"] && (b["hi"] - b["lo"]) > 0, sprintf("%.3f [%.3f, %.3f]", a["est"], a["lo"], a["hi"])) })
tst("Paired permutation test: two identical models give p = 1", "maths", function() {
  r <- rbinom(50, 1, 0.6); p <- cs_perm_test(r, r, B = 500)["p"]; ok(abs(p - 1) < 1e-12, sprintf("p = %.3f", p)) })
tst("Paired permutation test: all right against all wrong on 30 items gives p below 0.001", "maths", function() {
  p <- cs_perm_test(rep(0, 30), rep(1, 30), B = 2000)["p"]; ok(p < 0.001, sprintf("p = %.5f", p)) })
tst("Paired permutation test on macro-F1: identical predictions give p = 1", "maths", function() {
  y <- sample(1:3, 40, TRUE); p <- cs_perm_test_f1(y, y, y, B = 200)["p"]; ok(abs(p - 1) < 1e-12) })
tst("Conformal p-value: 1 below every calibration score, 1/(n+1) above all, ties counted", "maths", function() {
  cal <- list(c(0.1, 0.2, 0.3, 0.4)); P <- cs_conformal_p(matrix(c(0.05, 0.5, 0.3), 3), cal)
  ok(max(abs(P[, 1] - c(1, 1 / 5, 3 / 5))) < 1e-12, paste(round(P[, 1], 3), collapse = ", ")) })
tst("Conformal gate keeps the true class at least 95% of the time on exchangeable scores", "maths", function() {
  K <- 3; Sc <- matrix(runif(3000 * K), ncol = K); yc <- sample(1:K, 3000, TRUE); cal <- cs_conformal_fit(Sc, yc, K)
  St <- matrix(runif(20000 * K), ncol = K); yt <- sample(1:K, 20000, TRUE); P <- cs_conformal_p(St, cal); cov <- mean(P[cbind(seq_along(yt), yt)] > 0.05)
  ok(cov >= 0.945, sprintf("coverage %.4f at alpha 0.05", cov)) })
tst("Four-way verdict: none plausible is unfamiliar, one known, two ambiguous, the noise model overrides", "maths", function() {
  Pv <- rbind(c(0.01, 0.02, 0.03), c(0.5, 0.01, 0.02), c(0.5, 0.4, 0.01), c(0.9, 0.01, 0.01)); v <- cs_verdict(Pv, 0.05, noise_p = c(0, 0, 0, 0.9), classes = c("a", "b", "c"))
  ok(identical(v$verdict, c("unfamiliar", "known", "ambiguous", "noise")) && v$top[2] == "a" && identical(v$n_plausible, c(0, 1, 2, 1)), paste(v$verdict, collapse = ", ")) })
tst("Naming threshold: a plausible top species at or above it is known, below it ambiguous, none plausible unfamiliar", "maths", function() {
  Pv <- rbind(c(0.5, 0.4, 0.01), c(0.5, 0.4, 0.01), c(0.01, 0.02, 0.03)); P <- rbind(c(0.8, 0.15, 0.05), c(0.5, 0.45, 0.05), c(0.6, 0.3, 0.1))
  v <- cs_verdict(Pv, 0.05, classes = c("a", "b", "c"), P = P, name_thr = 0.7)
  ok(identical(v$verdict, c("known", "ambiguous", "unfamiliar")), paste(v$verdict, collapse = ", ")) })
tst("Threshold at 90% precision: the lowest score whose names at or above it are right 90% of the time", "maths", function() {
  r <- cs_thr_at_precision(seq(1, 0.1, by = -0.1), c(TRUE, TRUE, FALSE, TRUE, TRUE, TRUE, TRUE, TRUE, TRUE, TRUE), 0.90)
  ok(abs(r$thr - 0.1) < 1e-12 && abs(r$precision - 0.9) < 1e-12 && abs(r$recall - 1) < 1e-12, sprintf("thr %.2f, precision %.3f, recall %.3f", r$thr, r$precision, r$recall)) })
tst("Smoothed conformal p-value: coverage 0.95 with 10 calibration items, where the plain one never rules the class out", "maths", function() {
  ## coverage is a promise over fresh calibration draws, so each of 6,000 rounds draws its own 10 calibration scores and one new item
  r <- vapply(seq_len(6000), function(i) { cal <- cs_conformal_fit(matrix(rnorm(10), 10, 1), rep(1L, 10), 1L); s <- matrix(rnorm(1), 1, 1)
    c(cs_conformal_p(s, cal, u = runif(1))[1, 1] > 0.05, cs_conformal_p(s, cal)[1, 1] > 0.05) }, c(0, 0))
  c_s <- mean(r[1, ]); c_p <- mean(r[2, ]); ok(abs(c_s - 0.95) < 0.012 && c_p == 1, sprintf("smoothed %.3f, plain %.3f", c_s, c_p)) })
tst("Smoothed conformal p-value at u = 1 equals the plain one, and the fixed uniform numbers are in [0, 1) and repeat", "maths", function() {
  cal <- cs_conformal_fit(matrix(c(0.1, 0.2, 0.2, 0.4, 0.9), 5, 1), rep(1L, 5), 1L); s <- matrix(c(0, 0.2, 0.5, 1), 4, 1)
  a <- cs_conformal_p(s, cal, u = rep(1, 4)); b <- cs_conformal_p(s, cal); uu <- cs_unif_of(c("a", "b", "a"))
  ok(max(abs(a - b)) < 1e-12 && all(uu >= 0 & uu < 1) && uu[1] == uu[3] && uu[1] != uu[2], sprintf("%s | %s", paste(round(a, 3), collapse = " "), paste(round(uu, 3), collapse = " "))) })
tst("Evidence masses sum to 1 for any reliability", "maths", function() {
  P <- cs_softmax(matrix(rnorm(30), 10, 3)); m <- cs_bba(P, 0.7); ok(max(abs(rowSums(m) - 1)) < 1e-12) })
tst("Dempster's rule: a silent second source leaves the first unchanged", "maths", function() {
  m1 <- cs_bba(matrix(c(0.6, 0.3, 0.1), 1), 0.8); m0 <- cs_bba(matrix(c(1 / 3, 1 / 3, 1 / 3), 1), 0); r <- cs_ds_combine(m1, m0)
  ok(max(abs(r$m - m1)) < 1e-12 && abs(r$conflict) < 1e-12) })
tst("Dempster's rule: fused masses sum to 1 and the order of the sources does not matter", "maths", function() {
  a <- cs_bba(cs_softmax(matrix(rnorm(15), 5, 3)), 0.7); b <- cs_bba(cs_softmax(matrix(rnorm(15), 5, 3)), 0.5); r1 <- cs_ds_combine(a, b); r2 <- cs_ds_combine(b, a)
  ok(max(abs(rowSums(r1$m) - 1)) < 1e-12 && max(abs(r1$m - r2$m)) < 1e-12 && max(abs(r1$conflict - r2$conflict)) < 1e-12) })
tst("Dempster's rule: two sure sources naming different species conflict by more than 0.5", "maths", function() {
  r <- cs_ds_combine(cs_bba(matrix(c(0.9, 0.1), 1), 0.8), cs_bba(matrix(c(0.1, 0.9), 1), 0.8)); ok(abs(r$conflict - 0.5248) < 1e-9, sprintf("conflict %.4f", r$conflict)) })
tst("Reason codes name the features that raise the score most, largest first", "maths", function() {
  rc <- cs_reason_codes(matrix(c(1, 2, 3, 0, -1, 5), 2, byrow = TRUE), c(1, 1, 1), c("a", "b", "c"), top = 2)
  ok(identical(rc[1, ], c("c", "b")) && identical(rc[2, ], c("c", "a")), paste(rc[1, ], collapse = ">")) })
tst("Queue lift: a perfect ranking puts only targets on top, lift = 1 / base rate", "maths", function() {
  y <- c(rep(TRUE, 10), rep(FALSE, 90)); q <- cs_queue_lift(c(100:91, 1:90), y, frac = 0.05); ok(q["top_rate"] == 1 && abs(q["lift"] - 10) < 1e-9, sprintf("lift %.1f", q["lift"])) })
tst("Cluster scores: matching partitions score 1, noise points are left out of coverage", "maths", function() {
  cl <- c(1, 1, 2, 2, 0, 3, 3); tr <- c("x", "x", "y", "y", "z", "w", "w"); s <- cs_cluster_scores(cl, tr)
  ok(abs(s["nmi"] - 1) < 1e-9 && abs(s["ari"] - 1) < 1e-9 && abs(s["covered"] - 6 / 7) < 1e-12) })
tst("Split hash: the same group always gets the same fraction, spread evenly in [0, 1)", "maths", function() {
  g <- paste0("rec:", 1:20000); u1 <- cs_group_u(g); u2 <- cs_group_u(rev(g)); ok(identical(u1, rev(u2)) && min(u1) >= 0 && max(u1) < 1 && abs(mean(u1) - 0.5) < 0.01, sprintf("mean %.4f", mean(u1))) })
tst("Split shares: train 50%, validation 10%, calibration 20%, test 20% within 1 point", "maths", function() {
  s <- prop.table(table(cs_split4(cs_group_u(paste0("obs:", 1:20000))))); want <- c(cal = 0.2, test = 0.2, train = 0.5, val = 0.1)
  ok(max(abs(s[names(want)] - want)) < 0.01, paste(sprintf("%s %.3f", names(s), s), collapse = ", ")) })
tst("CUSUM: a flat series never alarms, a two-sd step after 50 months reaches 75", "maths", function() {
  a <- cs_cusum(rep(0, 100)); b <- cs_cusum(c(rep(0, 50), rep(2, 50))); ok(a$stat == 0 && abs(b$stat - 75) < 1e-9 && all(b$path[1:50] == 0), sprintf("%.1f", b$stat)) })
tst("Rayleigh test: hours spread evenly give p = 1, hours bunched at 22:00 give a tiny p and a 22:00 peak", "maths", function() {
  a <- cs_rayleigh(0:23); h <- (22 + rnorm(200, 0, 0.7)) %% 24; b <- cs_rayleigh(h); dp <- abs(((b$peak - 22 + 12) %% 24) - 12)
  ok(a$p > 0.99 && a$R < 1e-9 && b$p < 1e-10 && dp < 0.3, sprintf("p %.3g, peak %.2f h", b$p, b$peak)) })
tst("Mel filter bank: 128 bands over 513 bins, never negative, every band in use", "maths", function() {
  fb <- cs_mel_fb(); ok(all(dim(fb) == c(128, 513)) && min(fb) >= 0 && all(apply(fb, 1, max) > 0)) })
tst("Hertz to mel and back returns the same frequency", "maths", function() {
  f <- c(150, 1000, 4000, 15000); ok(max(abs(mel2hz(hz2mel(f)) - f)) < 1e-6) })
tst("Band-pass keeps a 3 kHz call and removes a 50 Hz hum", "maths", function() {
  t <- seq(0, 1, length.out = 32000); keep <- 8001:24000; rms <- function(x) sqrt(mean(x[keep]^2))
  a <- rms(cs_bandpass(sin(2 * pi * 3000 * t))) / rms(sin(2 * pi * 3000 * t)); b <- rms(cs_bandpass(sin(2 * pi * 50 * t))) / rms(sin(2 * pi * 50 * t))
  ok(a > 0.95 && b < 0.01, sprintf("3 kHz kept %.3f, 50 Hz kept %.5f", a, b)) })
tst("Call detector finds a 0.1 s call at 2.0 s that is 40 dB above steady noise, and stays quiet on the noise alone", "maths", function() {
  n <- 5 * CS$sr; y <- rnorm(n, 0, 0.003); i <- (2 * CS$sr + 1):(2.1 * CS$sr); y[i] <- y[i] + rnorm(length(i), 0, 0.3)
  e <- cs_cfar(cs_logmel(cs_melspec(y))); q <- cs_cfar(cs_logmel(cs_melspec(rnorm(n, 0, 0.003))))
  hit <- any(e$events$start_s < 2.15 & e$events$end_s > 1.95); ok(hit && q$hit_rate < 0.02, sprintf("%d events, quiet hit rate %.3f", nrow(e$events), q$hit_rate)) })
tst("Five-second windows: a short sound is repeated to 5 s, a long one gives at most the cap", "maths", function() {
  w1 <- cs_windows(rnorm(CS$sr)); w2 <- cs_windows(rnorm(60 * CS$sr), max_n = 4L); ok(length(w1) == 1 && length(w1[[1]]) == 5 * CS$sr && length(w2) == 4 && all(lengths(w2) == 5 * CS$sr)) })
tst("Blur measure falls by more than half on a blurred copy of the same picture", "maths", function() {
  f1 <- tempfile(fileext = ".png"); f2 <- tempfile(fileext = ".png"); lg <- magick::image_read("logo:"); magick::image_write(lg, f1); magick::image_write(magick::image_blur(lg, 0, 4), f2)
  b1 <- cs_blur(f1); b2 <- cs_blur(f2); ok(b2 < b1 / 2, sprintf("%.0f vs %.0f", b1, b2)) })
tst("Picture tensor: 3 x 224 x 224, scaled with the ImageNet mean and spread", "maths", function() {
  f <- tempfile(fileext = ".png"); magick::image_write(magick::image_blank(300, 200, "white"), f); x <- cs_image_tensor(cs_read_image(f)); v <- as.array(x)
  ok(all(dim(v) == c(3, 224, 224)) && max(abs(v[, 1, 1] - (1 - CS$mean) / CS$sd)) < 1e-5) })

## ================================================================== the data and pipeline guarantees, on the real files
IT <- file.path(DATA, "items", "items.csv"); have_items <- file.exists(IT)
I <- if (have_items) { hd <- names(fread(IT, nrows = 0)); fread(IT, select = intersect(c("item_id", "source", "file", "label", "label_hidden", "role", "u", "group", "split", "licence", "md5", "date", "lat", "lon"), hd),
                                                              colClasses = list(character = intersect(c("md5", "date"), hd))) } else NULL
use <- function() I[!role %in% c("excluded", "unused")]
tst("Splits: every recordist, observer, site or source recording sits in one split only", "data", function() {
  if (!have_items) return(skip("no items table")); x <- use()[!is.na(group) & nzchar(group) & split %in% c("train", "val", "cal", "test")]
  b <- x[, .(k = uniqueN(split)), by = group][k > 1]; ok(nrow(b) == 0, sprintf("%s groups, %d in two splits", format(uniqueN(x$group), big.mark = ","), nrow(b))) })
tst("Splits: rehashing each recordist, observer or site gives its stored fraction and split", "data", function() {
  if (!have_items) return(skip("no items table")); x <- use()[!is.na(u) & split %in% c("train", "val", "cal", "test")]; x <- x[sample(.N, min(.N, 3000))]
  ## sounds and photos hash the recordist's or observer's own name (a joined set hashes its first name); camera frames hash their site group as stored
  key <- fifelse(x$source %in% c("xeno-canto", "inaturalist"), sub("^(rec|obs):", "", x$group), x$group)
  du <- max(abs(cs_group_u(key) - x$u)); ds <- sum(cs_split4(x$u) != x$split); ok(du < 1e-12 && ds == 0, sprintf("%d items, largest gap %.1e, %d splits differ", nrow(x), du, ds)) })
tst("Same bytes: no recording or picture file is used twice", "data", function() {
  if (!have_items) return(skip("no items table")); x <- use(); if (!"md5" %in% names(x)) return(skip("no content hashes in the items table"))
  h <- x[!is.na(md5) & nzchar(as.character(md5))]; d <- h[, .N, by = md5][N > 1]
  ok(nrow(d) == 0, sprintf("%s hashed items, %d contents used twice", format(nrow(h), big.mark = ","), nrow(d))) })
tst("Same outing: one species on the same day at the same place (0.01 degree) never sits in two splits", "data", function() {
  if (!have_items) return(skip("no items table"))
  x <- use()[source %in% c("xeno-canto", "inaturalist") & split %in% c("train", "val", "cal", "test") & !is.na(date) & nzchar(as.character(date)) & !is.na(lat) & !is.na(lon) & !is.na(label_hidden)]
  x[, sess := paste(label_hidden, as.character(date), round(lat, 2), round(lon, 2))]; b <- x[, .(k = uniqueN(split)), by = sess][k > 1]
  ok(nrow(b) == 0, sprintf("%s outings, %d in two splits", format(uniqueN(x$sess), big.mark = ","), nrow(b))) })
tst("Held-out species are never among the known species", "data", function() {
  if (!have_items) return(skip("no items table")); h <- unique(na.omit(I[role == "heldout", label_hidden])); k <- unique(na.omit(I[role == "known", label]))
  ok(length(h) > 0 && !length(intersect(h, k)), sprintf("%d held out, %d known, %d shared", length(h), length(k), length(intersect(h, k)))) })
tst("Held-out species sit in the held-out split only, never in training, validation, calibration or test", "data", function() {
  if (!have_items) return(skip("no items table")); x <- I[role == "heldout"]; ok(nrow(x) > 0 && all(x$split == "heldout"), sprintf("%s held-out items, %d elsewhere", format(nrow(x), big.mark = ","), sum(x$split != "heldout"))) })
tst("Unlabelled field recordings and photos carry no label the models could read", "data", function() {
  if (!have_items) return(skip("no items table")); x <- I[role == "unlabelled"]; ok(nrow(x) > 0 && all(is.na(x$label) | !nzchar(x$label)), sprintf("%s unlabelled items", format(nrow(x), big.mark = ","))) })
tst("Licences: every item has one and none forbids derivative works", "data", function() {
  if (!have_items) return(skip("no items table")); x <- use(); nd <- sum(grepl("(^|[-/])nd([-/]|$)", tolower(x$licence))); miss <- sum(is.na(x$licence) | !nzchar(x$licence))
  ok(nd == 0 && miss == 0, sprintf("%s items, %d no-derivatives, %d without", format(nrow(x), big.mark = ","), nd, miss)) })
tst("Provenance: every item file traces to a manifest row with its URL, licence, fetch time and md5", "data", function() {
  mf <- file.path(DATA, "manifest.csv"); if (!have_items || !file.exists(mf)) return(skip("no manifest"))
  M <- fread(mf, sep = ",", fill = TRUE); M <- M[as.character(ok) == "TRUE" & nzchar(url) & nzchar(md5) & nzchar(as.character(fetched)) & nzchar(licence)]
  x <- use()[file.exists(file)]
  ## ESC-50 clips come out of one archive, whose own row carries the URL, licence and hash
  via <- x$source == "esc50" & any(grepl("esc50_master\\.zip$", M$file)); tr <- x$file %in% M$file | via
  miss <- x[!tr, .N, by = source]; ok(all(tr), sprintf("%s item files, %.2f%% traced%s", format(nrow(x), big.mark = ","), 100 * mean(tr), if (nrow(miss)) paste0("; not traced: ", paste(miss$source, miss$N, collapse = ", ")) else "")) })
tst("The test split is read once per frozen model", "data", function() {
  f <- file.path(LG, "test_reads.csv"); if (!file.exists(f)) return(skip("no test reads yet")); r <- fread(f); d <- r[duplicated(r[, .(what, model_md5)])]
  ok(nrow(d) == 0, sprintf("%d reads, %d repeated", nrow(r), nrow(d))) })
tst("Live measures equal the batch rows on 3 real recordings (within 1e-6)", "data", function() {
  rf <- file.path(DATA, "feats", "audio", "audio_rows.csv"); if (!have_items || !file.exists(rf)) return(skip("no batch rows"))
  R <- fread(rf)[ok == TRUE][!duplicated(item_id)]; R <- merge(R, I[, .(item_id, file)], by = "item_id")[file.exists(file)]; S <- R[sample(.N, min(.N, 3))]
  cols <- grep("^(mfcc[0-9]+_[ms]|aci|ndsi|entropy|snr_db|rms_db|crest_db|silent_share|n_events|cfar_hit|dur_s)$", names(R), value = TRUE)
  d <- unlist(lapply(seq_len(nrow(S)), function(i) { m <- suppressWarnings(cs_measure(S$file[i])); vapply(cols, function(cc) abs(as.numeric(m$row[[cc]]) - as.numeric(S[[cc]][i])), 0) }))
  ok(all(is.finite(d)) && max(d) < 1e-6, sprintf("%d measures, largest gap %.1e", length(d), max(d))) })
tst("App answers are well formed: one of four verdicts, probabilities in [0, 1], one row per observation", "data", function() {
  f <- file.path(APP, "data", "obs.csv"); if (!file.exists(f)) return(skip("no app bundle")); o <- fread(f)
  p <- suppressWarnings(as.numeric(o$p_top)); ok(all(o$verdict %in% c("known", "ambiguous", "unfamiliar", "noise")) && all(is.na(p) | (p >= 0 & p <= 1)) && !anyDuplicated(o$obs_id), sprintf("%s observations", format(nrow(o), big.mark = ","))) })
tst("Holm-adjusted p-values are never below the raw p in any trend family", "data", function() {
  fs <- file.path(DATA, "trends", c("cusum.csv", "mann_kendall.csv", "diversity_corr.csv", "kruger_diel.csv")); fs <- fs[file.exists(fs)]; if (!length(fs)) return(skip("no trend tables"))
  bad <- sum(vapply(fs, function(f) { x <- fread(f); if (!all(c("p", "p_holm") %in% names(x))) return(0L); sum(x$p_holm < x$p - 1e-12, na.rm = TRUE) }, 0L)); ok(bad == 0, sprintf("%d tables, %d rows below", length(fs), bad)) })

## ------------------------------------------------------------------ result
X <- rbindlist(RES); fwrite(X, file.path(LG, "tests_last.csv"))
np <- sum(X$status == "pass"); nf <- sum(X$status == "fail"); ns <- sum(X$status == "skip"); secs <- round(as.numeric(difftime(Sys.time(), T0, units = "secs")), 1)
fl <- file.path(LG, "tests.csv"); fwrite(data.table(time = stamp(), only = ONLY, tests = nrow(X), pass = np, fail = nf, skip = ns, secs = secs), fl, append = file.exists(fl))
cat(sprintf("\nTESTS: %d run, %d pass, %d fail, %d skipped, %.1f s\n", nrow(X), np, nf, ns, secs))
if (nf > 0) quit(status = 1)
