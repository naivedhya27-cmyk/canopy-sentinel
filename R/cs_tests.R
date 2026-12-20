## cs_tests.R - Canopy Sentinel automated tests in one command: the library's maths against hand-worked answers (no data needed), then the data and pipeline guarantees on the real files when they are on disk (split integrity, held-out species never known, licences, one test read per frozen model, live measures equal to the batch rows, app answers well formed, Holm never below the raw p)
## Use: Rscript R/cs_tests.R [only=maths|data|app|mission] [data=<dir>] [app=<app folder>]   exit status 1 when any test fails; each run adds a line to logs/tests.csv and writes every result to logs/tests_last.csv (a one-group run replaces only that group's rows; the mission group also writes logs/mission_checks.csv; the app group also logs logs/bad_inputs.csv and logs/latency.csv)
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
tst("Ledoit-Wolf shrinkage: near zero with many rows, positive definite with more columns than rows", "maths", function() {
  set.seed(11); A <- matrix(rnorm(25), 5); X1 <- matrix(rnorm(20000), 4000, 5) %*% A; X1 <- sweep(X1, 2, colMeans(X1)); C1 <- cs_lw_cov(X1); S1 <- crossprod(X1) / nrow(X1)
  X2 <- matrix(rnorm(20 * 50), 20, 50); X2 <- sweep(X2, 2, colMeans(X2)); C2 <- cs_lw_cov(X2); e2 <- min(eigen(C2, symmetric = TRUE, only.values = TRUE)$values)
  gap <- max(abs(C1 - S1)) / max(abs(S1))
  ok(attr(C1, "shrinkage") < 0.05 && gap < 0.05 && attr(C2, "shrinkage") > 0.3 && attr(C2, "shrinkage") <= 1 && e2 > 0,
     sprintf("shrinkage %.4f with 4,000 rows (largest relative gap to the sample covariance %.4f); %.3f with 20 rows and 50 columns, smallest eigenvalue %.3g", attr(C1, "shrinkage"), gap, attr(C2, "shrinkage"), e2)) })
tst("Mahalanobis to the nearest class mean, and relative to the training mean, equal stats::mahalanobis under the fitted covariances", "maths", function() {
  set.seed(12); E <- matrix(rnorm(600 * 6), 600, 6) + rep(c(0, 3, 6), each = 200); y <- rep(1:3, each = 200); f <- cs_maha_fit(E, y, 3L)
  N <- matrix(rnorm(60), 10, 6) * 2; s <- cs_maha_score(f, N); Z <- sweep(sweep(N, 2, f$mu), 2, f$sd, "/")
  ref <- apply(sapply(1:3, function(k) stats::mahalanobis(Z, f$means[k, ], solve(f$prec))), 1, min); ref0 <- stats::mahalanobis(Z, f$mean0, solve(f$prec0))
  g <- max(abs(s$maha - ref), abs(s$rmaha - (ref - ref0)))
  ok(g < 1e-8, sprintf("largest gap %.2g over 10 new rows and 3 classes", g)) })
tst("Energy and largest raw score: hand-worked values, and no overflow at raw scores of 1,000", "maths", function() {
  Z <- rbind(c(0, 0), c(log(3), 0), c(1000, 1000)); e <- cs_energy(Z); m <- cs_neg_maxlogit(Z)
  ok(isTRUE(all.equal(e, c(-log(2), -log(4), -1000 - log(2)))) && isTRUE(all.equal(m, c(0, -log(3), -1000))),
     sprintf("energy %s; minus the largest %s", paste(signif(e, 6), collapse = ", "), paste(signif(m, 6), collapse = ", "))) })
tst("Novelty p-value: 5% of new items from the calibration distribution fall at or below 0.05 (200 calibration draws)", "maths", function() {
  set.seed(13); r <- mean(vapply(1:200, function(i) mean(cs_novel_p(rnorm(200), rnorm(100), u = runif(200)) <= 0.05), 0))
  ok(abs(r - 0.05) < 0.006, sprintf("%.4f at or below 0.05", r)) })
tst("Fisher's combination: minus twice the sum of the logarithms, an absent modality left out", "maths", function() {
  f <- cs_fisher(rbind(c(0.5, NA), c(0.1, 0.2)))
  ok(isTRUE(all.equal(f, c(-2 * log(0.5), -2 * (log(0.1) + log(0.2))))), paste(signif(f, 6), collapse = ", ")) })
tst("Verdict: a novelty p at or below alpha makes an item unfamiliar, and noise still comes first", "maths", function() {
  Pv <- matrix(c(0.5, 0.01), 3, 2, byrow = TRUE); P <- matrix(c(0.9, 0.1), 3, 2, byrow = TRUE)
  V <- cs_verdict(Pv, alpha = 0.05, noise_p = c(0, 0, 1), noise_thr = 0.5, classes = c("a", "b"), P = P, name_thr = 0.5, novel_p = c(0.5, 0.04, 0.01))
  ok(identical(V$verdict, c("known", "unfamiliar", "noise")), paste(V$verdict, collapse = ", ")) })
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
tst("Item join: an empty recording id (a photo-only observation) falls through to the photo id, an empty photo id to nothing", "maths", function() {
  f <- tempfile(fileext = ".csv"); fwrite(data.table(s_item = c("xc:1", "", ""), p_item = c("in:9", "in:2", "")), f); D <- fread(f, colClasses = "character"); id <- cs_first_item(D$s_item, D$p_item)
  ok(identical(id, c("xc:1", "in:2", NA_character_)), paste(id, collapse = ", ")) })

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
tst("Credit: every observation in the app carries its rights holder, the link to its own licence and its source page, and every licence in use has its whole text kept in licences/ with the hash on record", "data", function() {
  ob <- file.path(APP, "data", "obs.csv"); ix <- file.path(ROOT, "licences", "index.csv"); if (!file.exists(ob) || !file.exists(ix)) return(skip("no app bundle or no licences/index.csv"))
  B <- fread(ob, select = c("licence", "licence_url", "rightsholder", "page_url"), colClasses = "character"); X <- fread(ix, colClasses = "character")
  bad <- B[is.na(rightsholder) | !nzchar(rightsholder) | is.na(licence_url) | !grepl("^https://", licence_url) | is.na(page_url) | !grepl("^https?://", page_url), .N]
  off <- sum(B$licence_url != cs_lic_url(B$licence), na.rm = TRUE)
  lic <- c(B$licence, if (have_items) use()$licence); need <- unique(na.omit(c(cs_lic_url(lic), cs_lic_src_url(lic)))); gone <- setdiff(need, X$url)
  f <- file.path(ROOT, X$file); h <- vapply(f, function(p) if (file.exists(p)) digest::digest(paste(readLines(p, warn = FALSE, encoding = "UTF-8"), collapse = "\n"), algo = "md5", serialize = FALSE) else NA_character_, "")
  drift <- sum(is.na(h) | h != X$md5)
  ok(bad == 0 && off == 0 && !length(gone) && drift == 0, sprintf("%s observations, %d without full credit, %d licence links not their item's own; %d licences in use, %d without a kept text%s; %d kept texts missing or changed",
     format(nrow(B), big.mark = ","), bad, off, length(need), length(gone), if (length(gone)) paste0(" (", paste(head(gone, 3), collapse = ", "), ")") else "", drift)) })
tst("Other terms: GBIF's data user agreement, WorldClim's licence and each pretrained network's licence are kept whole in licences/, and the sound network shipped in app/models carries torchvision's BSD-3 notice", "data", function() {
  f <- file.path(ROOT, "licences", c("gbif_data_user_agreement.txt", "worldclim_licence.txt", "model_torchvision_bsd3.txt", "model_convnext_mit.txt", "model_rfdetr_apache2.txt"))
  nets <- list.files(file.path(APP, "models"), pattern = "resnet18.*\\.pt$"); nf <- file.path(APP, "models", "NOTICE.txt")
  n <- if (file.exists(nf)) paste(readLines(nf, warn = FALSE, encoding = "UTF-8"), collapse = " ") else ""
  has <- grepl("Copyright (c) Soumith Chintala 2016", n, fixed = TRUE) && grepl("POSSIBILITY OF SUCH DAMAGE", n, fixed = TRUE) && all(vapply(nets, grepl, TRUE, x = n, fixed = TRUE))
  ok(all(file.exists(f)) && (has || !length(nets)), sprintf("%d of %d texts kept%s; %d network file(s) shipped, %s torchvision's notice", sum(file.exists(f)), length(f),
     if (!all(file.exists(f))) paste0(" (missing ", paste(basename(f[!file.exists(f)]), collapse = ", "), ")") else "", length(nets), if (has) "with" else "WITHOUT")) })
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
tst("Fast ACI equals seewave's ACI on 5 real recordings, band-passed and cut to 20 s as the measure step does (relative gap below 1e-9)", "data", function() {
  if (!have_items) return(skip("no items table")); x <- I[source %in% c("xeno-canto", "inaturalist") & tolower(tools::file_ext(file)) %in% c("mp3", "wav", "m4a", "flac", "ogg")]
  x <- x[sample(.N, min(.N, 60))]; x <- head(x[file.exists(file)], 5)
  g <- vapply(x$file, function(f) { y <- cs_bandpass(cs_read_audio(f, max_sec = 30)); w <- y[seq_len(min(length(y), CS$sr * 20))]
    a <- seewave::ACI(w, f = CS$sr, wl = 512); b <- cs_aci(w, CS$sr); abs(a - b) / abs(a) }, 0)
  ok(nrow(x) == 5 && all(is.finite(g)) && max(g) < 1e-9, sprintf("%d recordings, largest relative gap %.1e", nrow(x), max(g))) })
tst("App answers are well formed: one of four verdicts, probabilities in [0, 1], one row per observation", "data", function() {
  f <- file.path(APP, "data", "obs.csv"); if (!file.exists(f)) return(skip("no app bundle")); o <- fread(f)
  p <- suppressWarnings(as.numeric(o$p_top)); ok(all(o$verdict %in% c("known", "ambiguous", "unfamiliar", "noise")) && all(is.na(p) | (p >= 0 & p <= 1)) && !anyDuplicated(o$obs_id), sprintf("%s observations", format(nrow(o), big.mark = ","))) })
tst("Holm-adjusted p-values are never below the raw p in any trend family", "data", function() {
  fs <- file.path(DATA, "trends", c("cusum.csv", "mann_kendall.csv", "diversity_corr.csv", "kruger_diel.csv")); fs <- fs[file.exists(fs)]; if (!length(fs)) return(skip("no trend tables"))
  bad <- sum(vapply(fs, function(f) { x <- fread(f); if (!all(c("p", "p_holm") %in% names(x))) return(0L); sum(x$p_holm < x$p - 1e-12, na.rm = TRUE) }, 0L)); ok(bad == 0, sprintf("%d tables, %d rows below", length(fs), bad)) })

tst("Audit trail: every app answer carries the model it came from, the time that model's output was written and the file's MD5", "data", function() {
  f <- file.path(APP, "data", "obs.csv"); if (!file.exists(f)) return(skip("no app bundle")); o <- fread(f, colClasses = list(character = intersect(c("md5", "scored"), names(fread(f, nrows = 0)))))
  if (!all(c("model", "scored", "md5") %in% names(o))) return(ok(FALSE, "the bundle has no model, time or MD5 column"))
  miss <- o[is.na(model) | !nzchar(model) | is.na(scored) | !nzchar(scored) | is.na(md5) | !nzchar(md5)]
  ok(nrow(miss) == 0, sprintf("%s answers, %d without a model, time or MD5%s", format(nrow(o), big.mark = ","), nrow(miss),
                              if (nrow(miss)) paste0(" (", paste(miss[, .N, by = .(source, role)][, sprintf("%s %s %d", source, role, N)], collapse = ", "), ")") else "")) })

## ================================================================== the live path as the app runs it (app/infer.R), on real files from the test split: offline, bad inputs, speed
AUD <- c("mp3", "wav", "m4a", "flac", "ogg"); IMG <- c("jpg", "jpeg", "png"); V4 <- c("known", "ambiguous", "unfamiliar", "noise")
app_ok <- file.exists(file.path(APP, "infer.R")) && file.exists(file.path(APP, "models", "live_sound.rds"))
LV <- new.env()
live_env <- function() { if (is.null(LV$ok)) LV$ok <- tryCatch({ if (dir.exists(file.path(DATA, "layers"))) Sys.setenv(CS_LAYERS = file.path(DATA, "layers"))
    assign("APP", APP, envir = LV); sys.source(file.path(APP, "infer.R"), envir = LV); TRUE }, error = function(e) conditionMessage(e)); isTRUE(LV$ok) }
real <- function(kind, n) { x <- I[split == "test" & role == "known" & !is.na(file) & nzchar(file)]; e <- tolower(tools::file_ext(x$file))
  x <- switch(kind, sound = x[e %in% AUD], camera = x[e %in% IMG & source %in% c("ena24", "kruger")], photo = x[e %in% IMG & source == "inaturalist"])
  x <- x[sample(.N)]; x <- x[file.exists(file)]; head(x, n) }
plain <- function(m) is.character(m) && length(m) == 1 && grepl("^(The file|A \\.|A file with no type|This recording cannot|This picture cannot|The recording is silent|The recording lasts only)", m) &&
  !grepl("FFmpeg|magick|[Ee]rror|NULL", m)

tst("Offline: a real recording given its place, a real camera frame and a real field photo are each answered with every web request sent to a dead address, the models loading from disk", "app", function() {
  if (!app_ok || !have_items) return(skip("no live models or items"))
  pv <- c("http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY", "no_proxy", "NO_PROXY"); old <- Sys.getenv(pv, unset = NA); dead <- "http://127.0.0.1:9"
  Sys.setenv(http_proxy = dead, https_proxy = dead, HTTP_PROXY = dead, HTTPS_PROXY = dead, no_proxy = "", NO_PROXY = ""); op <- options(timeout = 5)
  on.exit({ options(op); for (k in pv) if (is.na(old[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, setNames(list(old[[k]]), k)) })
  blocked <- inherits(tryCatch(suppressWarnings(utils::download.file("https://example.com/", tempfile(), quiet = TRUE, method = "libcurl")), error = function(e) e), "error")
  if (!live_env()) return(ok(FALSE, paste("the live path did not load:", LV$ok)))
  ## the recording goes in with its own place, so the place step (the plausibility layers on disk) runs offline too
  s <- real("sound", 50); s <- head(s[is.finite(suppressWarnings(as.numeric(lat))) & is.finite(suppressWarnings(as.numeric(lon)))], 1); p <- real("camera", 1); q <- real("photo", 1)
  la <- suppressWarnings(as.numeric(s$lat)); lo <- suppressWarnings(as.numeric(s$lon)); if (!length(la)) { la <- NA_real_; lo <- NA_real_ }
  a <- tryCatch(LV$cs_infer(s$file, tools::file_ext(s$file), lat = la, lon = lo), error = function(e) list(err = conditionMessage(e)))
  b <- tryCatch(LV$cs_infer(p$file, tools::file_ext(p$file), kind = "camera"), error = function(e) list(err = conditionMessage(e)))
  d <- tryCatch(LV$cs_infer(q$file, tools::file_ext(q$file), kind = "photo"), error = function(e) list(err = conditionMessage(e)))
  ok(blocked && is.finite(la) && is.finite(lo) && is.null(a$err) && is.null(b$err) && is.null(d$err) && isTRUE(a$verdict %in% V4) && isTRUE(b$verdict %in% V4) && isTRUE(d$verdict %in% V4),
     sprintf("web blocked %s; recording %s with its place: %s; frame %s: %s; photo %s: %s", blocked, s$item_id, a$verdict %||% a$err, p$item_id, b$verdict %||% b$err, q$item_id, d$verdict %||% d$err)) })

tst("Bad inputs: empty, oversized, odd-format, mislabelled, damaged, cut-short, too-short and silent files each get a plain message or a flagged answer, never a crash", "app", function() {
  if (!app_ok || !have_items) return(skip("no live models or items")); if (!live_env()) return(ok(FALSE, paste("the live path did not load:", LV$ok)))
  td <- file.path(tempdir(), "bad_inputs"); dir.create(td, showWarnings = FALSE); s <- real("sound", 1); p <- real("camera", 1); fp <- function(n) file.path(td, n)
  y <- cs_read_audio(s$file, max_sec = 20)
  wav <- function(v, n) { tuneR::writeWave(tuneR::Wave(left = as.integer(round(32767 * pmax(-1, pmin(1, v)))), samp.rate = CS$sr, bit = 16), fp(n)); fp(n) }
  rawf <- function(f) readBin(f, "raw", file.size(f)); put <- function(b, n) { writeBin(b, fp(n)); fp(n) }
  w <- wav(y, "recording.wav"); jb <- rawf(p$file); wb <- rawf(w)
  im <- magick::image_read(p$file); magick::image_write(im, fp("frame.gif"), format = "gif"); magick::image_write(im, fp("frame.tif"), format = "tiff")
  fwrite(I[1:20, .(item_id, source, licence)], fp("items.csv")); file.copy(s$file, fp("recording_no_ending"))
  zb <- jb; zb[1:16] <- as.raw(0); hb <- wb; hb[1:44] <- as.raw(0)
  ## what each case is and what it must get: a plain message, or an answer that says the file is damaged
  C <- list(
    list("empty recording (0 bytes)", put(raw(0), "empty.wav"), "message"),
    list("empty picture (0 bytes)", put(raw(0), "empty.jpg"), "message"),
    list("oversized: the real recording looped to 7 minutes as a WAV", wav(rep(y, length.out = 420 * CS$sr), "long.wav"), "message"),
    list("odd format: the real frame as a GIF", fp("frame.gif"), "message"),
    list("odd format: the real frame as a TIFF", fp("frame.tif"), "message"),
    list("odd format: a table of the real items as CSV", fp("items.csv"), "message"),
    list("odd format: the real recording with no type ending", fp("recording_no_ending"), "message"),
    list("mislabelled: the real recording named .jpg", put(wb, "recording.jpg"), "message"),
    list("mislabelled: the real frame named .mp3", put(jb, "frame.mp3"), "message"),
    list("mislabelled: the real table named .wav", put(rawf(fp("items.csv")), "table.wav"), "message"),
    list("damaged: the real frame with its first 16 bytes zeroed", put(zb, "damaged.jpg"), "message"),
    list("damaged: the real recording's WAV header zeroed", put(hb, "damaged.wav"), "message or flagged"),
    list("cut short: the real frame's first half only", put(jb[seq_len(length(jb) %/% 2)], "cut.jpg"), "flagged"),
    list("cut short: the real recording's WAV, first 40% of its bytes", put(wb[seq_len(floor(length(wb) * 0.4))], "cut.wav"), "flagged"),
    list("too short: the real recording's first 0.3 s", wav(y[seq_len(0.3 * CS$sr)], "short.wav"), "message"),
    list("silent: a 5 s WAV of digital silence, as a recorder with no microphone gives", wav(numeric(5 * CS$sr), "silent.wav"), "message"))
  R <- rbindlist(lapply(C, function(cc) { f <- cc[[2]]; e <- tools::file_ext(f); t0 <- Sys.time()
    a <- tryCatch(LV$cs_infer(f, e, kind = if (e %in% IMG) "camera" else "photo"), error = function(err) list(crash = paste0(conditionMessage(err), " [in ", paste(deparse(conditionCall(err)), collapse = " "), "]")))
    msg <- a$err %||% NA_character_; ans <- isTRUE(a$verdict %in% V4); dmg <- isTRUE(a$damaged)
    pass <- is.null(a$crash) && switch(cc[[3]], message = plain(msg), flagged = (ans && dmg) || plain(msg), "message or flagged" = plain(msg) || (ans && dmg))
    data.table(time = stamp(), case = cc[[1]], file = basename(f), bytes = file.size(f), expect = cc[[3]], crash = a$crash %||% "", message = msg,
               verdict = a$verdict %||% NA_character_, damaged = dmg, reason1 = if (ans) a$reasons[1] else NA_character_,
               secs = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 2), pass = pass) }))
  fl <- file.path(LG, "bad_inputs.csv"); fwrite(R, fl, append = file.exists(fl))
  ok(all(R$pass), sprintf("%d cases, %d pass, %d crashes%s", nrow(R), sum(R$pass), sum(nzchar(R$crash)), if (any(!R$pass)) paste0("; not passed: ", paste(R$file[!R$pass], collapse = ", ")) else "")) })

tst("Audit trail: the app's own answer path (app/app.R under shiny::testServer) keeps each live answer with its time, the input file's MD5 and the model version, for a real test-split recording and a real camera frame", "app", function() {
  if (!app_ok || !have_items) return(skip("no live models or items")); if (!requireNamespace("shiny", quietly = TRUE)) return(skip("shiny is not installed"))
  rv <- tempfile("reviews_"); dir.create(rv); old <- Sys.getenv("CS_REVIEW_DIR", NA_character_); Sys.setenv(CS_REVIEW_DIR = rv)
  on.exit(if (is.na(old)) Sys.unsetenv("CS_REVIEW_DIR") else Sys.setenv(CS_REVIEW_DIR = old), add = TRUE)
  if (dir.exists(file.path(DATA, "layers"))) Sys.setenv(CS_LAYERS = file.path(DATA, "layers"))
  ## the app names its files from its own folder, so each input is hashed inside the app's session
  want <- character(); shiny::testServer(APP, { want["snd"] <<- digest::digest(file = job()$f, algo = "md5"); res(); session$setInputs(demo_cam = 1); want["cam"] <<- digest::digest(file = job()$f, algo = "md5"); res() })
  pf <- file.path(rv, "predictions.csv"); if (!file.exists(pf)) return(ok(FALSE, "no predictions.csv was written"))
  P <- fread(pf, colClasses = "character")
  tm <- !is.na(as.POSIXct(P$time, format = "%Y-%m-%d %H:%M:%S"))
  ok(nrow(P) == 2 && all(tm) && identical(unname(P$md5), unname(want)) && all(nzchar(P$model)),
     sprintf("%d rows (%s); MD5 matches the input file %d of %d; model %s", nrow(P), paste(P$kind, P$verdict, collapse = ", "), sum(P$md5 == want[seq_len(nrow(P))]), length(want), paste(unique(P$model), collapse = " | "))) })
tst("Credit on screen: the app's own answer (app/app.R under shiny::testServer) shows, for a real test-split recording and a real camera frame, the rights holder, a link to that item's licence, what was changed and the source page", "app", function() {
  if (!app_ok || !have_items) return(skip("no live models or items")); if (!requireNamespace("shiny", quietly = TRUE)) return(skip("shiny is not installed"))
  rv <- tempfile("reviews_"); dir.create(rv); old <- Sys.getenv("CS_REVIEW_DIR", NA_character_); Sys.setenv(CS_REVIEW_DIR = rv)
  on.exit(if (is.na(old)) Sys.unsetenv("CS_REVIEW_DIR") else Sys.setenv(CS_REVIEW_DIR = old), add = TRUE)
  h <- character(); e <- list(); shiny::testServer(APP, { e$snd <<- res()$ex; h["snd"] <<- as.character(output$answer$html); session$setInputs(demo_cam = 1); e$cam <<- res()$ex; h["cam"] <<- as.character(output$answer$html) })
  seen <- function(k, change) { o <- e[[k]]; !is.null(o) && !is.na(o$licence_url) && all(vapply(c(sprintf('href="%s"', o$licence_url), htmltools::htmlEscape(o$rightsholder), change, "Source page"), grepl, TRUE, x = h[[k]], fixed = TRUE)) }
  s <- c(snd = seen("snd", "cut from the original recording"), cam = seen("cam", "resized from the original")); nm <- function(o) if (is.null(o)) "no example" else o$licence_name
  ok(all(s), sprintf("recording %s (%s), camera frame %s (%s)", if (s[["snd"]]) "credited" else "NOT credited", nm(e$snd), if (s[["cam"]]) "credited" else "NOT credited", nm(e$cam))) })
tst("Speed: real recordings, camera frames and photos from the test split each answered in 2 s or less on the CPU (CS_SPEED_THREADS threads, one when unset, as on the free host's one CPU), after one warm-up per kind", "app", function() {
  if (!app_ok || !have_items) return(skip("no live models or items")); if (!live_env()) return(ok(FALSE, paste("the live path did not load:", LV$ok)))
  th <- max(1L, as.integer(Sys.getenv("CS_SPEED_THREADS", "1"))); torch_set_num_threads(th); n <- as.integer(Sys.getenv("CS_SPEED_N", "10"))
  R <- rbindlist(lapply(c("sound", "camera", "photo"), function(k) { x <- real(k, n + 1L)
    rbindlist(lapply(seq_len(nrow(x)), function(i) { f <- x$file[i]; mo <- suppressWarnings(as.integer(substr(as.character(x$date[i]), 6, 7))); t0 <- Sys.time()
      a <- tryCatch(LV$cs_infer(f, tools::file_ext(f), lat = x$lat[i], lon = x$lon[i], month = mo, kind = if (k == "sound") "photo" else k), error = function(e) list(err = conditionMessage(e)))
      data.table(kind = k, item_id = x$item_id[i], warm_up = i == 1L, mb = round(file.size(f) / 1024^2, 2), secs = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 3),
                 verdict = a$verdict %||% NA_character_, err = a$err %||% "", steps = if (length(a$steps)) paste(sprintf("%s %.3f", names(a$steps), a$steps), collapse = "; ") else NA_character_) })) }))
  R[, `:=`(time = stamp(), threads = th, cpu = Sys.getenv("PROCESSOR_IDENTIFIER", R.version$platform))]
  fl <- file.path(LG, "latency.csv")
  ## one header for every row: a log begun before the steps column is read by position and written again whole with it
  if (file.exists(fl) && !identical(names(fread(fl, nrows = 0L)), names(R))) { rl <- readLines(fl, warn = FALSE)[-1]; tm <- function(v) grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$", v)
    O <- as.data.table(read.csv(text = rl, header = FALSE, fill = TRUE, col.names = paste0("V", 1:14), colClasses = "character")); nw <- tm(O$V9)
    O <- O[, .(kind = V1, item_id = V2, warm_up = V3 == "TRUE", mb = as.numeric(V4), secs = as.numeric(V5), verdict = V6, err = V7, steps = fifelse(nw, V8, NA_character_),
               time = fifelse(nw, V9, V8), threads = as.integer(fifelse(nw, V10, V9)), cpu = fifelse(nw, V11, V10))]
    fwrite(rbind(O, R, fill = TRUE), fl) } else fwrite(R, fl, append = file.exists(fl))
  W <- R[warm_up == FALSE]
  q <- W[, .(n = .N, median = median(secs), p95 = quantile(secs, 0.95, names = FALSE), max = max(secs)), by = kind]
  ok(nrow(W) > 0 && all(W$err == "") && max(W$secs) <= 2, paste(sprintf("%s %d: median %.2f s, 95th %.2f s, max %.2f s", q$kind, q$n, q$median, q$p95, q$max), collapse = "; ")) })

## ================================================================== the 12th-hour mission's three constraints, measured on the code that finds the discoveries and on what it wrote
tst("Mission constraint 1, no hardcoded predictions: no species name, known or held out, is written in the discovery or clustering code", "mission", function() {
  if (is.null(I)) return(skip("no item table"))
  spf <- file.path(DATA, "meta", "species_plan.csv"); sp <- if (file.exists(spf)) fread(spf) else data.table(species = character(), common = character())
  nm <- unique(trimws(c(sp$species, sp$common, I[source %in% c("ena24", "kruger"), label])))
  nm <- nm[!is.na(nm) & nchar(nm) >= 4 & !tolower(nm) %in% c("empty", "human", "humans", "vehicle", "person", "other", "unknown", "noise", "rain", "wind", "fire", "water")]
  fs <- file.path(ROOT, "R", c("cs_discover.R", "cs_triage.R")); fs <- fs[file.exists(fs)]
  code <- unlist(lapply(fs, function(f) { x <- readLines(f, warn = FALSE, encoding = "UTF-8"); x <- x[!grepl("^\\s*#", x)]; sub("\\s#.*$", "", x) }))
  hit <- nm[vapply(nm, function(s) any(grepl(paste0("\\b\\Q", s, "\\E\\b"), code, perl = TRUE)), TRUE)]
  ok(length(fs) == 2 && length(nm) > 0 && !length(hit), sprintf("%d species names looked for in %d lines of code in R/cs_discover.R and R/cs_triage.R: %d found%s", length(nm), length(code), length(hit),
                                                                 if (length(hit)) paste0(" (", paste(head(hit, 5), collapse = ", "), ")") else "")) })
tst("Mission constraint 2, every discovery backed by measurable evidence: each registry entry carries its novelty, stability, quality, membership, distance to the nearest known species, recurrence, reliability, priority, size and typical members", "mission", function() {
  f <- file.path(ROOT, "docs", "UNKNOWN_REGISTRY.csv"); if (!file.exists(f)) return(skip("no registry"))
  R <- fread(f, colClasses = list(character = "exemplars")); need <- c("novelty", "stability", "quality", "membership", "nearest_ratio", "recurrence", "reliability", "priority", "members")
  miss <- setdiff(need, names(R)); if (length(miss)) return(ok(FALSE, paste("columns missing:", paste(miss, collapse = ", "))))
  full <- Reduce(`&`, lapply(need, function(k) !is.na(R[[k]]))) & nzchar(trimws(R$exemplars))
  ok(nrow(R) > 0 && all(full), sprintf("%d of %d registry entries carry all %d measures and their typical members", sum(full), nrow(R), length(need))) })
tst("Mission constraint 3, potential and not confirmed: every registry entry is labelled a potential discovery, and no page, report or app text calls an unknown a new or confirmed species", "mission", function() {
  f <- file.path(ROOT, "docs", "UNKNOWN_REGISTRY.csv"); if (!file.exists(f)) return(skip("no registry"))
  R <- fread(f); lab <- R$status == "potential discovery, not a confirmed species"
  pg <- c(file.path(ROOT, c("README.md", "docs/INVESTIGATION_REPORT.md", "docs/JUDGE_QA.md", "docs/RESULTS.md", "docs/MODEL_CARDS.md")), list.files(APP, "\\.R$", full.names = TRUE)); pg <- pg[file.exists(pg)]
  L <- unlist(lapply(pg, readLines, warn = FALSE, encoding = "UTF-8"))
  ## a pattern that matches a spoken question (the Ask tab's cue words, joined by |) is what a person says, not what the system shows, and is counted apart
  cue <- grepl("cue\\s*=|\\|(new|confirmed|novel) species\\||\\|(new|confirmed|novel) species\"", L, perl = TRUE)
  claim <- grepl("(?i)\\b(new|confirmed|novel) species\\b", L, perl = TRUE) & !cue
  hedge <- grepl("(?i)potential|not (a |scientifically )?confirmed|unconfirmed|never|candidate|no new species|not .{0,40}new species", L, perl = TRUE)
  ok(nrow(R) > 0 && all(lab) && !any(claim & !hedge), sprintf("%d of %d entries labelled a potential discovery; %d lines in %d pages and app files name a new or confirmed species, %d of them without saying potential or not confirmed (%d question-matching cue line left apart)",
                                                         sum(lab), nrow(R), sum(claim), length(pg), sum(claim & !hedge), sum(cue & grepl("(?i)\\b(new|confirmed|novel) species\\b", L, perl = TRUE)))) })

## ------------------------------------------------------------------ result
X <- rbindlist(RES)
## a one-group run replaces only that group's rows in tests_last.csv, so the file always holds the latest result of every test
tl <- file.path(LG, "tests_last.csv"); XL <- if (ONLY != "all" && file.exists(tl)) rbind(fread(tl)[group != ONLY], X, fill = TRUE) else X; fwrite(XL, tl)
if (any(X$group == "mission")) fwrite(X[group == "mission"], file.path(LG, "mission_checks.csv"))
np <- sum(X$status == "pass"); nf <- sum(X$status == "fail"); ns <- sum(X$status == "skip"); secs <- round(as.numeric(difftime(Sys.time(), T0, units = "secs")), 1)
fl <- file.path(LG, "tests.csv"); fwrite(data.table(time = stamp(), only = ONLY, tests = nrow(X), pass = np, fail = nf, skip = ns, secs = secs), fl, append = file.exists(fl))
cat(sprintf("\nTESTS: %d run, %d pass, %d fail, %d skipped, %.1f s\n", nrow(X), np, nf, ns, secs))
if (nf > 0) quit(status = 1)
