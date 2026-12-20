## cs_heads.R - Canopy Sentinel scoring per modality: species heads on frozen representations (sound: hand features, pooled window embeddings or the fine-tuned head; iNaturalist photos; camera frames), temperature scaling on calibration, the Mondrian conformal open-set gate with its nonconformity score picked on validation, the noise and false-trigger detector with its threshold set on calibration, and the four-way verdict for every item; no test label is read here
## Use: Rscript R/cs_heads.R fit mod=sound|photo|camera [enc=hand|emb:<file in models>|tune:<tag>|pics] [seed=2026] [cal_frac=0.8] [threads=2] [ens=1] [save=<dir>] | status   [data=<dir>]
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
source(file.path(here, "cs_reps.R"))

## ---------------------------------------------------------------- the pieces
probe <- function(E, tr_ids, ytr, K, all_ids, seed, wd = 1e-3) {
  torch_manual_seed(seed)
  pr <- nn_probe(torch_tensor(E[tr_ids, , drop = FALSE], dtype = torch_float()), ytr, torch_tensor(E[all_ids, , drop = FALSE], dtype = torch_float()), K, wd = wd)
  Z <- as.matrix(pr$va); rownames(Z) <- all_ids
  ## the probe's own weights and standardisation ride along, so the app scores a new item with the very same head
  attr(Z, "live") <- with_no_grad(list(W = as.matrix(pr$lin$weight$cpu()), b = as.numeric(pr$lin$bias$cpu()), mu = as.numeric(pr$mu$cpu()), sd = as.numeric(pr$sd$cpu())))
  Z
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
thr_at_precision <- cs_thr_at_precision
macro_f1_rec <- function(P, ids, I, cls) { lab <- I[match(ids, item_id), label]; cs_macro_f1(cls[max.col(P[ids, , drop = FALSE], ties.method = "first")], lab, levels = cls) }

if (verb == "fit") {
  mod <- kv("mod", "sound"); enc <- kv("enc", if (mod == "sound") "hand" else "pics"); seed <- as.integer(kv("seed", "2026")); cal_frac <- as.numeric(kv("cal_frac", "0.8"))
  set.seed(seed); t0 <- Sys.time()
  ## ens= averages that many probes (seeds seed, seed+1, ...) at the weight decay picked on validation; save= keeps the fit's files in that folder
  ## instead of the pipeline's own models, preds and logs (the Ask tab's improvement runs, app/ask.R)
  ens <- as.integer(kv("ens", "1")); save <- kv("save", ""); MD_OUT <- MD
  if (nzchar(save)) { dir.create(save, recursive = TRUE, showWarnings = FALSE); MD_OUT <- save; PR <- save; LG <- save }
  I <- fread(file.path(DATA, "items", "items.csv"))
  I <- switch(mod, sound = I[modality == "sound"], photo = I[source == "inaturalist" & modality == "picture"], camera = I[source %in% c("ena24", "kruger")], stop("mod is sound, photo or camera"))
  I <- I[!(role %in% c("excluded", "unused")) & split != "pending"]
  ## the representation, and for the fine-tuned sound head its own window scores
  Zt <- NULL
  if (enc == "hand") E <- rep_hand() else if (enc == "pics") E <- rep_pics() else if (startsWith(enc, "crops")) E <- rep_get(enc) else if (startsWith(enc, "emb:")) E <- rep_emb(sub("^emb:", "", enc)) else if (startsWith(enc, "tune:")) {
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
  ## the probe's weight decay is picked on validation macro-F1 from a fixed grid (plan 3: every choice on validation); each grid point is logged
  Z <- if (!is.null(Zt)) { stopifnot(identical(colnames(Zt), cls)); Zt[ids, , drop = FALSE] } else {
    va_pick <- intersect(I[split == "val" & role %in% known_like & label %in% cls, item_id], ids); bf <- -1; Z <- NULL; grid <- list(); bwd <- NA_real_
    for (wd in c(1e-3, 1e-2, 0.1, 1)) { Zc <- probe(E, tr$item_id, match(tr$label, cls), K, ids, seed, wd = wd); f <- macro_f1_rec(Zc, va_pick, I, cls)
      grid[[length(grid) + 1]] <- data.table(time = stamp(), mod, enc, seed, weight_decay = wd, val_macro_f1 = round(f, 4), val_items = length(va_pick))
      if (is.finite(f) && f > bf) { bf <- f; Z <- Zc; bwd <- wd } }
    G <- rbindlist(grid); G[, picked := val_macro_f1 == max(val_macro_f1)]; fwrite(G, file.path(LG, "probe_choice.csv"), append = file.exists(file.path(LG, "probe_choice.csv")))
    say("  probe weight decay picked on validation: %s (macro-F1 %s)", paste(G$weight_decay, collapse = " / "), paste(sprintf("%.3f", G$val_macro_f1), collapse = " / "))
    ## ens_base= the number of seeds in the head the app holds now, so the run reports the very head it would replace
    if (ens > 1L) { H <- list(attr(Z, "live")); base <- min(max(1L, as.integer(kv("ens_base", "1"))), ens)
      for (s2 in seed + seq_len(ens - 1L)) { H[[length(H) + 1L]] <- attr(probe(E, tr$item_id, match(tr$label, cls), K, ids, s2, wd = bwd), "live"); say("  seed %d of %d trained", length(H), ens) }
      avg <- function(h) list(W = Reduce(`+`, lapply(h, `[[`, "W")) / length(h), b = Reduce(`+`, lapply(h, `[[`, "b")) / length(h), mu = h[[1]]$mu, sd = h[[1]]$sd)
      zof <- function(hl) { z <- sweep(sweep(sweep(E[ids, , drop = FALSE], 2, hl$mu), 2, hl$sd, "/") %*% t(hl$W), 2, hl$b, "+"); rownames(z) <- ids; attr(z, "live") <- hl; z }
      Z <- zof(avg(H)); fb <- if (base > 1L) macro_f1_rec(zof(avg(H[seq_len(base)])), va_pick, I, cls) else bf
      say("  %d-seed head at weight decay %g: validation macro-F1 %.4f (%d seed head %.4f)", ens, bwd, macro_f1_rec(Z, va_pick, I, cls), base, fb) }
    Z }
  Tm <- cs_temperature(Z[ca$item_id, , drop = FALSE], match(ca$label, cls)); P <- cs_softmax(Z / Tm); rownames(P) <- ids
  ## two nonconformity scores (plan 3.7): 1 - calibrated probability, and the k-nearest-neighbour distance
  S1 <- 1 - P; S2 <- knn_dist(E, ids, tr$item_id, tr$label, cls)
  yc <- match(ca$label, cls); fitc <- list(prob = cs_conformal_fit(S1[ca$item_id, , drop = FALSE], yc, K), knn = cs_conformal_fit(S2[ca$item_id, , drop = FALSE], yc, K))
  ## the score is picked on validation: known items against the unlabelled pool's species outside the known classes (names used on validation alone, plan 1.2)
  vk <- I[split == "val" & role == "known" & label %in% cls, item_id]; vn <- I[split == "val" & role == "unlabelled" & !is.na(label_hidden) & !(label_hidden %in% cls), item_id]
  va_auc <- c(prob = NA_real_, knn = NA_real_)
  if (length(vk) >= 10 && length(vn) >= 10) for (s in names(fitc)) { Sm <- if (s == "prob") S1 else S2
    va_auc[s] <- cs_auroc(apply(cs_conformal_p(Sm[c(vk, vn), , drop = FALSE], fitc[[s]], u = cs_unif_of(c(vk, vn))), 1, max), c(rep(TRUE, length(vk)), rep(FALSE, length(vn)))) }
  pick <- if (all(is.na(va_auc))) "prob" else names(which.max(va_auc))
  CP <- cs_conformal_p((if (pick == "prob") S1 else S2)[ids, , drop = FALSE], fitc[[pick]], u = cs_unif_of(ids)); rownames(CP) <- ids
  ## noise and false triggers (plan 3.8): logistic or gradient boosting, picked on validation; threshold for 0.90 precision on calibration
  noise_roles <- switch(mod, sound = "noise", camera = c("empty", "false_trigger"), photo = character())
  call_roles <- switch(mod, sound = c("known", "unfamiliar_bio", "possibly_known"), camera = "known", photo = character())
  noise_p <- rep(0, length(ids)); nz <- list(model = "none", va_auc = NA_real_, thr = Inf, precision = NA_real_, recall = NA_real_)
  if (length(noise_roles)) {
    ntr <- I[split == "train" & role %in% c(noise_roles, call_roles)]; yn <- as.integer(ntr$role %in% noise_roles)
    ## plan 3.8: encoder embeddings plus the eco-acoustic indices (the hand measures already hold them)
    En <- E; if (mod == "sound" && enc != "hand") { Hm <- rep_hand(); eco <- Hm[match(rownames(E), rownames(Hm)), c("aci", "ndsi", "entropy"), drop = FALSE]
      for (j in seq_len(ncol(eco))) eco[is.na(eco[, j]), j] <- median(eco[, j], na.rm = TRUE); En <- cbind(E, eco) }
    pz <- probe(En, ntr$item_id, yn + 1L, 2L, ids, seed); pl <- exp(pz[, 2])
    Xd <- En[ids, , drop = FALSE]; dtr <- xgboost::xgb.DMatrix(En[ntr$item_id, , drop = FALSE], label = yn)
    bst <- xgboost::xgb.train(params = list(objective = "binary:logistic", eta = 0.1, max_depth = 4, subsample = 0.8, colsample_bytree = 0.5,
                              scale_pos_weight = sum(yn == 0) / max(1, sum(yn == 1)), nthread = 2, seed = seed), data = dtr, nrounds = 200, verbose = 0)
    pg <- predict(bst, xgboost::xgb.DMatrix(Xd)); names(pl) <- names(pg) <- ids
    nva <- I[split == "val" & role %in% c(noise_roles, call_roles)]; yv <- nva$role %in% noise_roles
    au <- c(logistic = cs_auroc(pl[nva$item_id], yv), boosting = cs_auroc(pg[nva$item_id], yv)); nm <- names(which.max(au))
    noise_p <- if (nm == "logistic") pl else pg
    nca <- I[split == "cal" & group %in% cg & role %in% c(noise_roles, call_roles)]; th <- thr_at_precision(noise_p[nca$item_id], nca$role %in% noise_roles)
    ## the same check inside one archive (ESC-50 noise against ESC-50 animals), so a detector that only tells archives apart shows up
    ne <- nva[source == "esc50"]; au_same <- if (nrow(ne) && length(unique(ne$role %in% noise_roles)) == 2) cs_auroc(noise_p[ne$item_id], ne$role %in% noise_roles) else NA_real_
    nz <- list(model = nm, va_auc = max(au), thr = th$thr, precision = th$precision, recall = th$recall, va_auc_other = min(au), va_auc_same_archive = au_same)
  }
  ## naming threshold (plan 3.7, version 6.0): the lowest calibrated top probability at which the names given on calibration are right 90% of the time or more
  pc <- P[ca$item_id, , drop = FALSE]; tc <- max.col(pc, ties.method = "first"); ptc <- pc[cbind(seq_len(nrow(pc)), tc)]
  nt <- thr_at_precision(ptc, cls[tc] == ca$label, 0.90); nt$named <- mean(ptc >= nt$thr)
  ## the novelty gate (plan 3.7, version 8.0): six scores, higher = stranger; the best is picked on validation by AUROC for the stand-ins against known items, then the pair of the best two;
  ## a modality with no stand-ins on validation (photos, camera frames) uses minus the largest raw score
  if (!is.null(Zt)) { Lw <- as.matrix(torch_load(file.path(MD, paste0(sub("^tune:", "", enc), "_logits.pt")))$to(dtype = torch_float()))
    ew <- nn_rec(cbind(energy = cs_energy(Lw), maxlogit = cs_neg_maxlogit(Lw)), idx$item_id)[ids, , drop = FALSE]
  } else { hl <- attr(Z, "live"); RL <- sweep(sweep(sweep(E[ids, , drop = FALSE], 2, hl$mu), 2, hl$sd, "/") %*% t(hl$W), 2, hl$b, "+")
    ew <- cbind(energy = cs_energy(RL), maxlogit = cs_neg_maxlogit(RL)) }
  mfit <- cs_maha_fit(E[tr$item_id, , drop = FALSE], match(tr$label, cls), K); msc <- cs_maha_score(mfit, E[ids, , drop = FALSE])
  ## the same two on features scaled to unit length first (plan 14.1)
  l2r <- function(M) M / sqrt(rowSums(M^2) + 1e-12)
  mfit2 <- cs_maha_fit(l2r(E[tr$item_id, , drop = FALSE]), match(tr$label, cls), K); msc2 <- cs_maha_score(mfit2, l2r(E[ids, , drop = FALSE]))
  NS <- cbind(prob = 1 - apply(P, 1, max), energy = ew[, "energy"], maxlogit = ew[, "maxlogit"], knn = apply(S2, 1, min, na.rm = TRUE), maha = msc$maha, rmaha = msc$rmaha,
              maha_l2 = msc2$maha, rmaha_l2 = msc2$rmaha); rownames(NS) <- ids
  vi <- match(c(vn, vk), ids); vpos <- c(rep(TRUE, length(vn)), rep(FALSE, length(vk)))
  nov_auc <- setNames(rep(NA_real_, ncol(NS) + 1), c(colnames(NS), "pair")); nv <- list(score = "maxlogit", refs = NULL)
  if (length(vk) >= 10 && length(vn) >= 10) {
    for (s in colnames(NS)) nov_auc[s] <- cs_auroc(NS[vi, s], vpos)
    b2 <- names(sort(nov_auc[colnames(NS)], decreasing = TRUE))[1:2]
    pr2 <- list(score = paste0("pair:", b2[1], "+", b2[2]), refs = list(NS[match(vk, ids), b2[1]], NS[match(vk, ids), b2[2]]))
    nov_auc["pair"] <- cs_auroc(cs_novel_score(NS[vi, , drop = FALSE], pr2), vpos)
    nv <- if (isTRUE(nov_auc[["pair"]] > max(nov_auc[b2]))) pr2 else list(score = b2[1], refs = NULL) }
  nov_s <- cs_novel_score(NS, nv); nov_cal <- sort(nov_s[match(ca$item_id, ids)]); nov_p <- cs_novel_p(nov_s, nov_cal, u = cs_unif_of(ids))
  nv_parts <- strsplit(sub("^pair:", "", nv$score), "+", fixed = TRUE)[[1]]   # the candidate scores the gate uses, so the app carries the fits they need
  V <- cs_verdict(CP, alpha = ALPHA, noise_p = noise_p, noise_thr = nz$thr, classes = cls, P = P, name_thr = nt$thr, novel_p = nov_p)
  ## the answer is the most probable class; the gate's verdict comes from how many classes stay plausible
  ti <- max.col(P, ties.method = "first")
  if (mod == "camera") V[verdict %in% c("known", "ambiguous") & cls[ti] == "empty", verdict := "noise"]
  tag <- sprintf("%s_%s_s%d%s", mod, gsub("[^A-Za-z0-9_]+", "_", enc), seed, if (ens > 1L) paste0("_e", ens) else "")
  out <- cbind(data.table(item_id = ids, verdict = V$verdict, top = cls[ti], n_plausible = V$n_plausible, cp_top = CP[cbind(seq_along(ids), ti)], cp_max = V$p_top, p_top = apply(P, 1, max),
                          novelty = apply(S2, 1, min, na.rm = TRUE), nov_score = nov_s, nov_p = nov_p, noise_p = as.numeric(noise_p)),
               setnames(as.data.table(P), paste0("p_", seq_len(K))), setnames(as.data.table(CP), paste0("cp_", seq_len(K))))
  fwrite(out, file.path(PR, paste0(tag, ".csv"))); writeLines(cls, file.path(PR, paste0(tag, "_classes.txt")))
  ## everything needed to score one new item the same way: the app's live path (app/infer.R) reads this and nothing else from the fit
  live <- list(mod = mod, enc = enc, seed = seed, ens = ens, classes = cls, feat_names = colnames(E), feat_median = apply(E, 2, median),
               head = if (is.null(Zt)) attr(Z, "live") else NULL, temperature = Tm, score = pick, conformal = fitc[[pick]], alpha = ALPHA, name_thr = nt$thr,
               novel = c(nv, list(cal = nov_cal, maha = if (any(nv_parts %in% c("maha", "rmaha"))) mfit else NULL, maha_l2 = if (any(nv_parts %in% c("maha_l2", "rmaha_l2"))) mfit2 else NULL)),
               knn = list(E = E[tr$item_id, , drop = FALSE], lab = tr$label, k = 5L),
               noise = if (length(noise_roles)) list(model = nz$model, thr = nz$thr, logistic = attr(pz, "live"), eco = mod == "sound" && enc != "hand", names = colnames(En),
                                                     boosting = if (nz$model == "boosting") xgboost::xgb.save.raw(bst) else NULL) else NULL,
               made = stamp())
  saveRDS(live, file.path(MD_OUT, paste0("live_", tag, ".rds")))
  va_f1 <- macro_f1_rec(P, intersect(vk, ids), I, cls)
  lg <- data.table(time = stamp(), tag, mod, enc, seed, items = length(ids), classes = K, train = nrow(tr), cal = nrow(ca), temperature = round(Tm, 4),
                   val_macro_f1 = round(va_f1, 4), score = pick, val_auc_prob = round(va_auc["prob"], 4), val_auc_knn = round(va_auc["knn"], 4), val_known = length(vk), val_new = length(vn),
                   noise_model = nz$model, noise_val_auc = round(nz$va_auc, 4), noise_val_auc_esc = round(if (is.null(nz$va_auc_same_archive)) NA_real_ else nz$va_auc_same_archive, 4), noise_thr = signif(nz$thr, 4), noise_cal_precision = round(nz$precision, 4), noise_cal_recall = round(nz$recall, 4),
                   name_thr = signif(nt$thr, 4), name_cal_precision = round(nt$precision, 4), name_cal_named = round(nt$named, 4),
                   val_named = round(mean(V$verdict[match(vk, ids)] == "known"), 4), val_named_right = round(mean((cls[ti] == I$label[match(ids, I$item_id)])[match(vk, ids)][V$verdict[match(vk, ids)] == "known"]), 4),
                   minutes = round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 2))
  lg <- cbind(lg, data.table(nov_score = nv$score, val_unfam_known = round(mean(V$verdict[match(vk, ids)] == "unfamiliar"), 4),
                             val_unfam_new = round(if (length(vn)) mean(V$verdict[match(vn, ids)] == "unfamiliar") else NA_real_, 4)),
              as.data.table(setNames(as.list(round(nov_auc, 4)), paste0("nov_auc_", names(nov_auc)))))
  cs_log_append(lg, file.path(LG, "heads.csv"))
  say("FIT %s: %d items, %d classes, %d training, %d calibration; temperature %.3f; validation macro-F1 %.3f; open-set score %s (validation AUROC prob %.3f, knn %.3f; %d known, %d stand-ins)",
      tag, length(ids), K, nrow(tr), nrow(ca), Tm, va_f1, pick, va_auc["prob"], va_auc["knn"], length(vk), length(vn))
  say("  noise: %s, validation AUROC %.3f (inside ESC-50 alone %.3f); threshold %.4g gives calibration precision %.3f, recall %.3f", nz$model, nz$va_auc, if (is.null(nz$va_auc_same_archive)) NA_real_ else nz$va_auc_same_archive, nz$thr, nz$precision, nz$recall)
  say("  naming threshold %.4g (calibration: %.0f%% named, %.3f right); validation known items named %.0f%%, of them right %.3f", nt$thr, 100 * nt$named, nt$precision, 100 * lg$val_named, lg$val_named_right)
  say("  novelty gate: %s (validation AUROC %s); called unfamiliar on validation: known %.3f, stand-ins %.3f", nv$score,
      paste(sprintf("%s %.3f", names(nov_auc), nov_auc), collapse = ", "), lg$val_unfam_known, lg$val_unfam_new)
  say("  verdicts (all splits, no label read): %s -> %s", paste(names(table(V$verdict)), table(V$verdict), sep = ":", collapse = " "), file.path(PR, paste0(tag, ".csv")))
}

if (verb == "status") { if (file.exists(file.path(LG, "heads.csv"))) print(fread(file.path(LG, "heads.csv"))[, .(time, tag, items, classes, temperature, val_macro_f1, score, noise_model, noise_val_auc)])
  for (f in list.files(PR, "\\.csv$")) say("  %s", f) }
