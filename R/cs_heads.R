## cs_heads.R - Canopy Sentinel scoring per modality: species heads on frozen representations (sound: hand features, pooled window embeddings or the fine-tuned head; iNaturalist photos; camera frames), temperature scaling on calibration, the Mondrian conformal open-set gate with its nonconformity score picked on validation, the noise and false-trigger detector with its threshold set on calibration, and the four-way verdict for every item; no test label is read here
## Use: Rscript R/cs_heads.R fit mod=sound|photo|camera [enc=hand|emb:<file in models>|tune:<tag>|pics] [seed=2026] [cal_frac=0.8] [threads=2] | status   [data=<dir>]
## Not: cs_ssl.R - that trains the sound encoder and its head; this turns any frozen representation into calibrated, gated answers per item (plan 3.6 to 3.8)
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages({ library(data.table); library(torch) })
source(file.path(here, "cs_lib.R")); source(file.path(here, "cs_nn.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data")))
FE <- file.path(DATA, "feats"); MD <- file.path(DATA, "models"); PR <- file.path(DATA, "preds"); LG <- file.path(ROOT, "logs")
for (d in c(PR, LG)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
ALPHA <- 0.05
torch_set_num_threads(as.integer(kv("threads", "2")))

## ---------------------------------------------------------------- representations: one row per item, rownames item_id
rep_hand <- function() {
  R <- fread(file.path(FE, "audio", "audio_rows.csv"))[ok == TRUE][!duplicated(item_id)]
  ## acoustic measures only: length, sample rate, channels and codec describe the file, not the animal, and would let a model tell the archives apart
  cols <- grep("^(mfcc[0-9]+_[ms]|aci|ndsi|entropy|snr_db|rms_db|crest_db|silent_share|n_events|cfar_hit)$", names(R), value = TRUE)
  M <- as.matrix(R[, ..cols]); M[!is.finite(M)] <- NA
  for (j in seq_len(ncol(M))) M[is.na(M[, j]), j] <- median(M[, j], na.rm = TRUE)
  rownames(M) <- R$item_id; M
}
pool_windows <- function(E, idx) { M <- as.matrix(E$to(dtype = torch_float())); S <- rowsum(M, idx$item_id, reorder = FALSE); S / as.vector(table(idx$item_id)[rownames(S)]) }
read_index <- function(tag) { f <- file.path(MD, paste0(tag, "_index.csv")); fread(if (file.exists(f)) f else file.path(MD, "window_index.csv")) }
rep_emb <- function(file) { E <- torch_load(file.path(MD, file)); idx <- read_index(sub("\\.pt$", "", file))
  if (E$size(1) != nrow(idx)) stop(sprintf("%s holds %d windows, its index %d", file, E$size(1), nrow(idx))); pool_windows(E, idx) }
rep_pics <- function(model = "convnext_tiny_22k") {
  R <- fread(file.path(FE, sprintf("pics_%s_rows.csv", model)))[ok == TRUE][!duplicated(item_id)]
  M <- NULL
  for (s in sort(unique(R$shard))) { E <- as.matrix(torch_load(file.path(FE, sprintf("pics_%s_%04d.pt", model, s)))$to(dtype = torch_float()))
    j <- which(R$shard == s); if (is.null(M)) M <- matrix(NA_real_, nrow(R), ncol(E)); M[j, ] <- E[R$row[j], , drop = FALSE] }
  rownames(M) <- R$item_id; M
}

## ---------------------------------------------------------------- the pieces
probe <- function(E, tr_ids, ytr, K, all_ids, seed) {
  torch_manual_seed(seed)
  pr <- nn_probe(torch_tensor(E[tr_ids, , drop = FALSE], dtype = torch_float()), ytr, torch_tensor(E[all_ids, , drop = FALSE], dtype = torch_float()), K)
  Z <- as.matrix(pr$va); rownames(Z) <- all_ids; Z
}
## the cosine distance to the k-th nearest training item of each class, on features standardised by the training rows
knn_dist <- function(E, ids, tr_ids, tr_lab, cls, k = 5L) {
  mu <- colMeans(E[tr_ids, , drop = FALSE]); sdv <- apply(E[tr_ids, , drop = FALSE], 2, sd) + 1e-6
  nz <- function(M) { M <- sweep(sweep(M, 2, mu), 2, sdv, "/"); M / sqrt(rowSums(M^2) + 1e-12) }
  Z <- nz(E[ids, , drop = FALSE]); Tt <- nz(E[tr_ids, , drop = FALSE]); D <- matrix(NA_real_, nrow(Z), length(cls))
  for (c_ in seq_along(cls)) { Tk <- Tt[tr_lab == cls[c_], , drop = FALSE]; kk <- min(k, nrow(Tk)); if (!kk) next
    for (ch in split(seq_len(nrow(Z)), ceiling(seq_len(nrow(Z)) / 2000))) { S <- Z[ch, , drop = FALSE] %*% t(Tk)
      D[ch, c_] <- 1 - apply(S, 1, function(r) sort(r, decreasing = TRUE)[kk]) } }
  rownames(D) <- ids; D
}
## the lowest threshold whose precision on calibration is 0.90 or more (the most recall at that precision)
thr_at_precision <- function(score, pos, target = 0.90) {
  o <- order(-score); tp <- cumsum(pos[o]); prec <- tp / seq_along(o); ok <- which(prec >= target)
  if (!length(ok)) return(list(thr = Inf, precision = NA_real_, recall = 0))
  i <- max(ok); list(thr = score[o][i], precision = prec[i], recall = tp[i] / sum(pos))
}
macro_f1_rec <- function(P, ids, I, cls) { lab <- I[match(ids, item_id), label]; cs_macro_f1(cls[max.col(P[ids, , drop = FALSE], ties.method = "first")], lab, levels = cls) }

if (verb == "fit") {
  mod <- kv("mod", "sound"); enc <- kv("enc", if (mod == "sound") "hand" else "pics"); seed <- as.integer(kv("seed", "2026")); cal_frac <- as.numeric(kv("cal_frac", "0.8"))
  set.seed(seed); t0 <- Sys.time()
  I <- fread(file.path(DATA, "items", "items.csv"))
  I <- switch(mod, sound = I[modality == "sound"], photo = I[source == "inaturalist" & modality == "picture"], camera = I[source %in% c("ena24", "kruger")], stop("mod is sound, photo or camera"))
  I <- I[!(role %in% c("excluded", "unused")) & split != "pending"]
  ## the representation, and for the fine-tuned sound head its own window scores
  Zt <- NULL
  if (enc == "hand") E <- rep_hand() else if (enc == "pics") E <- rep_pics() else if (startsWith(enc, "emb:")) E <- rep_emb(sub("^emb:", "", enc)) else if (startsWith(enc, "tune:")) {
    tag <- sub("^tune:", "", enc); E <- rep_emb(paste0(tag, "_emb.pt")); idx <- read_index(paste0(tag, "_emb"))
    LP <- nnf_log_softmax(torch_load(file.path(MD, paste0(tag, "_logits.pt")))$to(dtype = torch_float()), dim = 2); Zt <- nn_rec(LP, idx$item_id)
    colnames(Zt) <- readLines(file.path(MD, paste0(tag, "_classes.txt"))) } else stop("unknown enc ", enc)
  I <- I[item_id %in% rownames(E)]; ids <- I$item_id
  ## classes: the known labels of this modality; camera frames add "empty" (plan 3.3)
  cls <- sort(unique(I[role == "known" & !is.na(label), label])); if (mod == "camera") cls <- sort(union(cls, I[role == "empty", unique(label)]))
  K <- length(cls); known_like <- if (mod == "camera") c("known", "empty") else "known"
  tr <- I[split == "train" & role %in% known_like & label %in% cls]
  ## calibration draw: cal_frac of the calibration groups, by seed (plan 5)
  cg <- unique(I[split == "cal", group]); cg <- if (cal_frac < 1) sample(cg, max(1, round(cal_frac * length(cg)))) else cg
  ca <- I[split == "cal" & group %in% cg & role %in% known_like & label %in% cls]
  ## head: the fine-tuned scores where given, else a class-weighted linear probe on the training items
  Z <- if (!is.null(Zt)) { stopifnot(identical(colnames(Zt), cls)); Zt[ids, , drop = FALSE] } else probe(E, tr$item_id, match(tr$label, cls), K, ids, seed)
  Tm <- cs_temperature(Z[ca$item_id, , drop = FALSE], match(ca$label, cls)); P <- cs_softmax(Z / Tm); rownames(P) <- ids
  ## two nonconformity scores (plan 3.7): 1 - calibrated probability, and the k-nearest-neighbour distance
  S1 <- 1 - P; S2 <- knn_dist(E, ids, tr$item_id, tr$label, cls)
  yc <- match(ca$label, cls); fitc <- list(prob = cs_conformal_fit(S1[ca$item_id, , drop = FALSE], yc, K), knn = cs_conformal_fit(S2[ca$item_id, , drop = FALSE], yc, K))
  ## the score is picked on validation: known items against the unlabelled pool's species outside the known classes (names used on validation alone, plan 1.2)
  vk <- I[split == "val" & role == "known" & label %in% cls, item_id]; vn <- I[split == "val" & role == "unlabelled" & !is.na(label_hidden) & !(label_hidden %in% cls), item_id]
  va_auc <- c(prob = NA_real_, knn = NA_real_)
  if (length(vk) >= 10 && length(vn) >= 10) for (s in names(fitc)) { Sm <- if (s == "prob") S1 else S2
    va_auc[s] <- cs_auroc(apply(cs_conformal_p(Sm[c(vk, vn), , drop = FALSE], fitc[[s]]), 1, max), c(rep(TRUE, length(vk)), rep(FALSE, length(vn)))) }
  pick <- if (all(is.na(va_auc))) "prob" else names(which.max(va_auc))
  CP <- cs_conformal_p((if (pick == "prob") S1 else S2)[ids, , drop = FALSE], fitc[[pick]]); rownames(CP) <- ids
  ## noise and false triggers (plan 3.8): logistic or gradient boosting, picked on validation; threshold for 0.90 precision on calibration
  noise_roles <- switch(mod, sound = "noise", camera = c("empty", "false_trigger"), photo = character())
  call_roles <- switch(mod, sound = c("known", "unfamiliar_bio", "possibly_known"), camera = "known", photo = character())
  noise_p <- rep(0, length(ids)); nz <- list(model = "none", va_auc = NA_real_, thr = Inf, precision = NA_real_, recall = NA_real_)
  if (length(noise_roles)) {
    ntr <- I[split == "train" & role %in% c(noise_roles, call_roles)]; yn <- as.integer(ntr$role %in% noise_roles)
    pl <- exp(probe(E, ntr$item_id, yn + 1L, 2L, ids, seed)[, 2])
    Xd <- E[ids, , drop = FALSE]; dtr <- xgboost::xgb.DMatrix(E[ntr$item_id, , drop = FALSE], label = yn)
    bst <- xgboost::xgb.train(params = list(objective = "binary:logistic", eta = 0.1, max_depth = 4, subsample = 0.8, colsample_bytree = 0.5,
                              scale_pos_weight = sum(yn == 0) / max(1, sum(yn == 1)), nthread = 2, seed = seed), data = dtr, nrounds = 200, verbose = 0)
    pg <- predict(bst, xgboost::xgb.DMatrix(Xd)); names(pl) <- names(pg) <- ids
    nva <- I[split == "val" & role %in% c(noise_roles, call_roles)]; yv <- nva$role %in% noise_roles
    au <- c(logistic = cs_auroc(pl[nva$item_id], yv), boosting = cs_auroc(pg[nva$item_id], yv)); nm <- names(which.max(au))
    noise_p <- if (nm == "logistic") pl else pg
    nca <- I[split == "cal" & group %in% cg & role %in% c(noise_roles, call_roles)]; th <- thr_at_precision(noise_p[nca$item_id], nca$role %in% noise_roles)
    nz <- list(model = nm, va_auc = max(au), thr = th$thr, precision = th$precision, recall = th$recall, va_auc_other = min(au))
  }
  V <- cs_verdict(CP, alpha = ALPHA, noise_p = noise_p, noise_thr = nz$thr, classes = cls)
  ## the answer is the most probable class; the gate's verdict comes from how many classes stay plausible
  ti <- max.col(P, ties.method = "first")
  if (mod == "camera") V[verdict %in% c("known", "ambiguous") & cls[ti] == "empty", verdict := "noise"]
  tag <- sprintf("%s_%s_s%d", mod, gsub("[^A-Za-z0-9_]+", "_", enc), seed)
  out <- cbind(data.table(item_id = ids, verdict = V$verdict, top = cls[ti], n_plausible = V$n_plausible, cp_top = CP[cbind(seq_along(ids), ti)], cp_max = V$p_top, p_top = apply(P, 1, max),
                          novelty = apply(S2, 1, min, na.rm = TRUE), noise_p = as.numeric(noise_p)),
               setnames(as.data.table(P), paste0("p_", seq_len(K))), setnames(as.data.table(CP), paste0("cp_", seq_len(K))))
  fwrite(out, file.path(PR, paste0(tag, ".csv"))); writeLines(cls, file.path(PR, paste0(tag, "_classes.txt")))
  va_f1 <- macro_f1_rec(P, intersect(vk, ids), I, cls)
  lg <- data.table(time = stamp(), tag, mod, enc, seed, items = length(ids), classes = K, train = nrow(tr), cal = nrow(ca), temperature = round(Tm, 4),
                   val_macro_f1 = round(va_f1, 4), score = pick, val_auc_prob = round(va_auc["prob"], 4), val_auc_knn = round(va_auc["knn"], 4), val_known = length(vk), val_new = length(vn),
                   noise_model = nz$model, noise_val_auc = round(nz$va_auc, 4), noise_thr = signif(nz$thr, 4), noise_cal_precision = round(nz$precision, 4), noise_cal_recall = round(nz$recall, 4),
                   minutes = round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 2))
  fwrite(lg, file.path(LG, "heads.csv"), append = file.exists(file.path(LG, "heads.csv")))
  say("FIT %s: %d items, %d classes, %d training, %d calibration; temperature %.3f; validation macro-F1 %.3f; open-set score %s (validation AUROC prob %.3f, knn %.3f; %d known, %d stand-ins)",
      tag, length(ids), K, nrow(tr), nrow(ca), Tm, va_f1, pick, va_auc["prob"], va_auc["knn"], length(vk), length(vn))
  say("  noise: %s, validation AUROC %.3f; threshold %.4g gives calibration precision %.3f, recall %.3f", nz$model, nz$va_auc, nz$thr, nz$precision, nz$recall)
  say("  verdicts (all splits, no label read): %s -> %s", paste(names(table(V$verdict)), table(V$verdict), sep = ":", collapse = " "), file.path(PR, paste0(tag, ".csv")))
}

if (verb == "status") { if (file.exists(file.path(LG, "heads.csv"))) print(fread(file.path(LG, "heads.csv"))[, .(time, tag, items, classes, temperature, val_macro_f1, score, noise_model, noise_val_auc)])
  for (f in list.files(PR, "\\.csv$")) say("  %s", f) }
