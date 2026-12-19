## cs_novdig.R - Canopy Sentinel novelty dig on validation only: more strangeness scores on the fine-tuned sound network's features (unit-length features before Mahalanobis, the residual off the main directions of the training features, the nearest training recording of any class, per-window scores pooled per recording), each scored by stand-in AUROC and false alarms at 95% recall, so the next plan version names what enters the gate before any test read
## Use: Rscript R/cs_novdig.R run [enc=tune:tune_resnet18_ssl_s2026] [threads=2] | status   [data=<dir>]
## Not: cs_heads.R - that fits the gate the plan names and writes every answer; this only compares candidate scores on validation (known items against the unlabelled pool's species outside the known classes, as plan 1.2 allows) and logs them in logs/novelty_dig.csv
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages({ library(data.table); library(torch) })
source(file.path(here, "cs_lib.R")); source(file.path(here, "cs_nn.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data")))
FE <- file.path(DATA, "feats"); MD <- file.path(DATA, "models"); LG <- file.path(ROOT, "logs")
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
torch_set_num_threads(as.integer(kv("threads", "2")))
source(file.path(here, "cs_reps.R"))
LOGF <- file.path(LG, "novelty_dig.csv")

if (verb == "run") {
  enc <- kv("enc", "tune:tune_resnet18_ssl_s2026"); tag <- sub("^tune:", "", enc); t0 <- Sys.time()
  ## the same items, classes and validation sets as cs_heads.R fit mod=sound
  I <- fread(file.path(DATA, "items", "items.csv"))[modality == "sound"][!(role %in% c("excluded", "unused")) & split != "pending"]
  E <- rep_emb(paste0(tag, "_emb.pt")); idx <- read_index(paste0(tag, "_emb"))
  W <- as.matrix(torch_load(file.path(MD, paste0(tag, "_emb.pt")))$to(dtype = torch_float())); wi <- idx$item_id
  I <- I[item_id %in% rownames(E)]; cls <- sort(unique(I[role == "known" & !is.na(label), label])); K <- length(cls)
  tr <- I[split == "train" & role == "known" & label %in% cls]; ytr <- match(tr$label, cls)
  vk <- I[split == "val" & role == "known" & label %in% cls, item_id]; vn <- I[split == "val" & role == "unlabelled" & !is.na(label_hidden) & !(label_hidden %in% cls), item_id]
  ev <- c(vn, vk); pos <- c(rep(TRUE, length(vn)), rep(FALSE, length(vk)))
  say("NOVELTY DIG %s: validation %d known, %d stand-ins; %d training recordings, %d classes, %d features, %d windows", tag, length(vk), length(vn), nrow(tr), K, ncol(E), nrow(W))
  out <- list(); S <- list()
  add <- function(name, s, what) { a <- cs_auroc(s, pos); f <- cs_fpr_at_tpr(s, pos)
    out[[length(out) + 1]] <<- data.table(time = stamp(), enc = enc, score = name, what = what, val_auroc = round(a, 4), val_fpr95 = round(f, 4), known = length(vk), stand_ins = length(vn))
    say("  %-14s AUROC %.4f  false alarms at 95%% recall %.3f  (%s)", name, a, f, what); S[[name]] <<- s; invisible(s) }
  Etr <- E[tr$item_id, , drop = FALSE]; Ev <- E[ev, , drop = FALSE]; l2 <- function(M) M / sqrt(rowSums(M^2) + 1e-12)
  ## 1. the plan 8.0 candidates on pooled features: Mahalanobis on standardised features with a shared shrunk covariance, and relative to the training mean
  m1 <- cs_maha_fit(Etr, ytr, K); s1 <- cs_maha_score(m1, Ev)
  add("maha", s1$maha, "pooled features standardised, nearest class mean, shared shrunk covariance"); add("rmaha", s1$rmaha, "the same minus the distance to the training mean")
  ## 2. unit-length features first (feature norms carry the recording's loudness and length, not the species), then the same two
  m2 <- cs_maha_fit(l2(Etr), ytr, K); s2 <- cs_maha_score(m2, l2(Ev))
  add("maha_l2", s2$maha, "unit-length pooled features, then as maha"); add("rmaha_l2", s2$rmaha, "unit-length pooled features, then as rmaha")
  ## 3. the residual off the main directions of the standardised training features: a new species' features leave the directions the known ones span
  mu <- colMeans(Etr); sdv <- apply(Etr, 2, sd) + 1e-6; Ztr <- sweep(sweep(Etr, 2, mu), 2, sdv, "/"); Zv <- sweep(sweep(Ev, 2, mu), 2, sdv, "/")
  pc <- prcomp(Ztr, center = TRUE, scale. = FALSE); ve <- cumsum(pc$sdev^2) / sum(pc$sdev^2); Zc <- sweep(Zv, 2, pc$center)
  for (q in c(0.5, 0.8, 0.9, 0.95)) { k <- which(ve >= q)[1]; Rk <- Zc - (Zc %*% pc$rotation[, 1:k, drop = FALSE]) %*% t(pc$rotation[, 1:k, drop = FALSE])
    add(sprintf("resid%02d", round(100 * q)), sqrt(rowSums(Rk^2)), sprintf("length off the first %d principal directions (%.0f%% of the training variance)", k, 100 * q)) }
  ## 4. the nearest training recordings of any class, cosine on standardised unit-length features; the plan's class-wise fifth neighbour for reference
  Sim <- l2(Zv) %*% t(l2(Ztr))
  add("nn1", 1 - apply(Sim, 1, max), "cosine distance to the nearest training recording of any class")
  add("nn5", 1 - apply(Sim, 1, function(r) sort(r, decreasing = TRUE)[5]), "cosine distance to the fifth nearest training recording of any class")
  Dk <- sapply(seq_len(K), function(c_) { Sc <- Sim[, ytr == c_, drop = FALSE]; kk <- min(5L, ncol(Sc)); 1 - apply(Sc, 1, function(r) sort(r, decreasing = TRUE)[kk]) })
  add("knn", apply(Dk, 1, min), "the plan's score: the smallest over classes of the fifth-neighbour cosine distance")
  ## 5. per window (each window carries its recording's label): the relative Mahalanobis of every 5-second window, pooled per recording by its smallest and its mean value
  wtr <- which(wi %in% tr$item_id); ywt <- ytr[match(wi[wtr], tr$item_id)]; wv <- which(wi %in% ev)
  m5 <- cs_maha_fit(W[wtr, , drop = FALSE], ywt, K); s5 <- cs_maha_score(m5, W[wv, , drop = FALSE])
  agg <- function(x, f) { r <- tapply(x, wi[wv], f); as.numeric(r[ev]) }
  add("w_rmaha_min", agg(s5$rmaha, min), "relative Mahalanobis per window, the most familiar window of the recording")
  add("w_rmaha_mean", agg(s5$rmaha, mean), "relative Mahalanobis per window, averaged over the recording")
  add("w_maha_min", agg(s5$maha, min), "Mahalanobis per window, the most familiar window of the recording")
  m6 <- cs_maha_fit(l2(W[wtr, , drop = FALSE]), ywt, K); s6 <- cs_maha_score(m6, l2(W[wv, , drop = FALSE]))
  add("w_rmaha_l2_mean", agg(s6$rmaha, mean), "unit-length window features, relative Mahalanobis averaged over the recording")
  ## 6. pairs and the triple of the three best, by the plan's pair rule: the mean of the percentile ranks among the validation knowns
  A <- rbindlist(out); top <- head(A[order(-val_auroc), score], 3); kn <- !pos
  rk <- function(s) stats::ecdf(S[[s]][kn])(S[[s]])
  for (pr in list(top[1:2], top[c(1, 3)], top[2:3], top)) add(paste0("rank:", paste(pr, collapse = "+")), Reduce(`+`, lapply(pr, rk)) / length(pr), "mean percentile rank among validation knowns")
  A <- rbindlist(out); cs_log_append(A, LOGF)
  say("best on validation: %s (AUROC %.4f, false alarms at 95%% recall %.3f); %.0f s", A[which.max(val_auroc), score], max(A$val_auroc), A[which.max(val_auroc), val_fpr95], as.numeric(difftime(Sys.time(), t0, units = "secs")))
}

if (verb == "status") { if (file.exists(LOGF)) print(fread(LOGF)[, .(time, score, val_auroc, val_fpr95, known, stand_ins)]) else say("no novelty dig yet") }
