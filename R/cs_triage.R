## cs_triage.R - Canopy Sentinel review queue and clusters: UMAP and HDBSCAN on the encoder space of the observations the gate calls unfamiliar (plan 3.10), the triage score on six signals fitted on calibration with three reason codes per observation (plan 3.9, the way banks rank fraud alerts), and a test reader for the queue and the clusters, logged once in logs/test_reads.csv
## Use: Rscript R/cs_triage.R cluster fused=<fused tag> enc=hand|emb:<file>|tune:<tag>|pics [min_size=8] [B=30] [seed=2026] [ci=yes] | queue fused=<fused tag> [clusters=<clusters tag>] [budget=0.05] | test queue=<queue tag> [clusters=<clusters tag>] [again=no] [ci=yes] (ci=yes: 95% intervals for the logged run or reading from its own saved output, no new read) | status   [data=<dir>]
## Not: cs_eval.R - that joins the modalities and reads the species numbers; this orders the expert's review and groups what no known species explains
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages(library(data.table))
source(file.path(here, "cs_lib.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data")))
FE <- file.path(DATA, "feats"); MD <- file.path(DATA, "models"); PR <- file.path(DATA, "preds"); LG <- file.path(ROOT, "logs"); ITEMS <- file.path(DATA, "items", "items.csv")
for (d in c(PR, LG)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
ARTEFACT <- c("noise", "false_trigger", "empty")
## a column that is empty in every row comes back from fread as logical; give the item and score columns their own types
read_fused <- function(f) { F <- fread(f)
  for (c in intersect(c("s_item", "p_item", "item"), names(F))) set(F, j = c, value = as.character(F[[c]]))
  for (c in intersect(c("q_s", "q_p", "novelty", "conflict", "implaus", "cp_max", "cp_top", "score"), names(F))) set(F, j = c, value = as.numeric(F[[c]])); F }

if (verb == "cluster") {
  source(file.path(here, "cs_reps.R"))
  ftag <- kv("fused"); enc <- kv("enc", "hand"); ms <- as.integer(kv("min_size", "8")); B <- as.integer(kv("B", "30")); seed <- as.integer(kv("seed", "2026")); t0 <- Sys.time()
  F <- read_fused(file.path(PR, paste0(ftag, ".csv"))); E <- rep_get(enc)
  ## the item behind each unfamiliar observation in this representation: its sound item, else its photo item; no name is read here
  U <- F[verdict == "unfamiliar"]
  U[, item := fifelse(!is.na(s_item) & s_item %in% rownames(E), s_item, fifelse(!is.na(p_item) & p_item %in% rownames(E), p_item, NA_character_))]
  U <- U[!is.na(item)]; if (nrow(U) < 3 * ms) stop(sprintf("only %d unfamiliar observations carry this representation; clusters need %d or more", nrow(U), 3 * ms))
  X <- E[U$item, , drop = FALSE]; sdv <- apply(X, 2, sd); X <- scale(X[, sdv > 0, drop = FALSE])
  fitf <- function(X) { set.seed(seed); Y <- uwot::umap(X, n_neighbors = min(15, nrow(X) - 1), n_components = 10, metric = "cosine", n_threads = 2, n_sgd_threads = 1, verbose = FALSE)
    dbscan::hdbscan(Y, minPts = ms)$cluster }
  cl <- fitf(X); stab <- cs_cluster_stability(X, fitf, B = B, seed = seed)
  U[, cluster := cl]; U[, cluster_size := fifelse(cluster > 0, .N, 0L), by = cluster]
  tag <- sprintf("clusters_%s_%s", ftag, gsub("[^A-Za-z0-9_]+", "_", enc))
  ## each cluster's own Jaccard mean beside the log, for the stability's interval; ci=yes writes it only when this run gives the logged stability again, and changes nothing else
  pc <- attr(stab, "per_cluster"); pcf <- file.path(LG, paste0(tag, "_stability.csv")); stab <- as.numeric(stab)
  if (kv("ci", "no") == "yes") { tg <- tag; L0 <- fread(file.path(LG, "clusters.csv")); s0 <- tail(L0$stability[L0$tag == tg], 1)
    same <- length(s0) == 1 && isTRUE(abs(s0 - round(stab, 4)) < 1e-4)
    if (same && length(pc)) fwrite(data.table(cluster = as.integer(names(pc)), jaccard = round(unname(pc), 4)), pcf)
    say("CLUSTER ci %s: stability %.4f again against %.4f logged; %s", tag, stab, if (length(s0)) s0 else NA_real_, if (same) sprintf("the %d clusters' own values -> %s", length(pc), pcf) else "not the same, nothing written")
    quit(save = "no", status = if (same) 0L else 1L) }
  if (length(pc)) fwrite(data.table(cluster = as.integer(names(pc)), jaccard = round(unname(pc), 4)), pcf)
  ## a 2-D layout of the same space for the app's picture; the clusters themselves come from the 10-D layout above
  set.seed(seed); Y2 <- uwot::umap(X, n_neighbors = min(15, nrow(X) - 1), n_components = 2, metric = "cosine", n_threads = 2, n_sgd_threads = 1, verbose = FALSE)
  U[, `:=`(ux = round(Y2[, 1], 4), uy = round(Y2[, 2], 4))]
  fwrite(U[, .(obs_id, item, split, cluster, cluster_size, ux, uy)], file.path(PR, paste0(tag, ".csv")))
  lg <- data.table(time = stamp(), tag, fused = ftag, enc, observations = nrow(U), clusters = length(setdiff(unique(cl), 0)), unclustered = round(mean(cl == 0), 4),
                   stability = round(stab, 4), min_size = ms, B, minutes = round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 2))
  fwrite(lg, file.path(LG, "clusters.csv"), append = file.exists(file.path(LG, "clusters.csv")))
  say("CLUSTER %s: %d unfamiliar observations, %d clusters, %.0f%% left unclustered, bootstrap Jaccard stability %.3f (%d resamples), %.1f min",
      tag, nrow(U), lg$clusters, 100 * lg$unclustered, stab, B, lg$minutes)
}

if (verb == "queue") {
  ftag <- kv("fused"); ctag <- kv("clusters", ""); budget <- as.numeric(kv("budget", "0.05"))
  F <- read_fused(file.path(PR, paste0(ftag, ".csv"))); cls <- readLines(file.path(PR, paste0(ftag, "_classes.txt")))
  F[, csize := 0]; if (nzchar(ctag)) { C <- fread(file.path(PR, paste0(ctag, ".csv"))); F[, csize := fcoalesce(as.numeric(C$cluster_size[match(obs_id, C$obs_id)]), 0)] }
  lab6 <- c(top_p = "no known species fits well", novelty = "far from every known species", conflict = "sound, photo and place disagree",
            implaus = "out of the species' range for the place and month", quality = "poor recording or photo", csize = "part of a recurring unfamiliar group")
  X <- F[, .(top_p = 1 - cp_max, novelty = fcoalesce(novelty, 0), conflict = fcoalesce(conflict, 0), implaus = fcoalesce(implaus, 0), quality = 1 - fcoalesce(q_s, q_p, 0.75), csize = log1p(csize))]
  ## target "not a known species", on calibration observations only (plan 1.2 and 3.9); the pool's hidden names are read for calibration rows alone
  I <- fread(ITEMS, select = c("item_id", "label_hidden")); hid <- I$label_hidden[match(cs_first_item(F$s_item, F$p_item), I$item_id)]
  ## field observations only (Xeno-canto, iNaturalist): ESC-50 clips carry no place, so conflict and implausibility would tell the archive apart instead of the animal
  field <- F$source %in% c("xeno-canto", "inaturalist"); ca <- F$split == "cal" & F$verdict != "noise" & field
  tgt <- rep(NA_integer_, nrow(F)); tgt[ca] <- fcase(F$role[ca] == "known", 0L, F$role[ca] %in% c("heldout", "unfamiliar_bio"), 1L,
                                                    F$role[ca] == "unlabelled" & !is.na(hid[ca]), as.integer(!(hid[ca] %in% cls)), default = NA_integer_)
  fit_rows <- which(ca & !is.na(tgt)); Xm <- as.matrix(X); mu <- colMeans(Xm[fit_rows, , drop = FALSE]); sdv <- apply(Xm[fit_rows, , drop = FALSE], 2, sd); sdv[!is.finite(sdv) | sdv == 0] <- 1
  Z <- sweep(sweep(Xm, 2, mu), 2, sdv, "/"); keep <- apply(Z[fit_rows, , drop = FALSE], 2, function(v) length(unique(v)) > 1)
  d <- data.frame(y = tgt[fit_rows], Z[fit_rows, keep, drop = FALSE]); fit <- glm(y ~ ., data = d, family = binomial())
  b <- setNames(rep(0, ncol(Z)), colnames(Z)); cf <- coef(fit)[-1]; cf[is.na(cf)] <- 0; b[names(cf)] <- cf
  sc <- plogis(coef(fit)[1] + as.vector(Z %*% b)); rc <- cs_reason_codes(Z, b, unname(lab6[colnames(Z)]), 3)
  out <- F[, .(obs_id, s_item, p_item, split, role, source, verdict, top)][, `:=`(score = sc, reason1 = rc[, 1], reason2 = rc[, 2], reason3 = rc[, 3])]
  out[verdict == "noise", `:=`(score = NA_real_, reason1 = NA, reason2 = NA, reason3 = NA)]   # noise is routed apart and never queued
  tag <- sub("^fused_", "queue_", ftag); if (nzchar(ctag)) tag <- paste0(tag, "_cl")
  fwrite(out, file.path(PR, paste0(tag, ".csv")))
  ## validation lift on the design roles only (held-out species and the ESC-50 animals against known species); the pool's names are not read for validation here
  va <- which(F$split == "val" & F$verdict != "noise" & field & F$role %in% c("known", "heldout", "unfamiliar_bio"))
  ql <- if (length(va) && any(F$role[va] != "known")) cs_queue_lift(sc[va], F$role[va] != "known", budget) else c(top_rate = NA, base_rate = NA, lift = NA)
  ## the held-out species sit in test alone, so validation also reads the pool's species outside the known classes, whose hidden names plan 1.2 lets validation read (a report; nothing is chosen on it)
  vb <- which(F$split == "val" & F$verdict != "noise" & field & (F$role %in% c("known", "heldout", "unfamiliar_bio") | (F$role == "unlabelled" & !is.na(hid))))
  tb <- F$role[vb] %in% c("heldout", "unfamiliar_bio") | (F$role[vb] == "unlabelled" & !(hid[vb] %in% cls))
  ql2 <- if (length(vb) && any(tb)) cs_queue_lift(sc[vb], tb, budget) else c(top_rate = NA, base_rate = NA, lift = NA)
  lg <- data.table(time = stamp(), tag, fused = ftag, clusters = ctag, fit_rows = length(fit_rows), fit_pos = sum(tgt[fit_rows]), budget,
                   t(round(b, 4)), val_n = length(va), val_top_rate = round(ql["top_rate"], 4), val_base_rate = round(ql["base_rate"], 4), val_lift = round(ql["lift"], 3),
                   val_pool_n = length(vb), val_pool_top_rate = round(ql2["top_rate"], 4), val_pool_base_rate = round(ql2["base_rate"], 4), val_pool_lift = round(ql2["lift"], 3))
  cs_log_append(lg, file.path(LG, "queue.csv"))
  say("QUEUE %s: fitted on %d calibration observations (%d not a known species); weights %s", tag, length(fit_rows), sum(tgt[fit_rows]), paste(names(b), round(b, 2), sep = " ", collapse = ", "))
  say("  validation, design roles: top %.0f%% of the queue %.3f unfamiliar against %.3f overall, lift %.2f (%d observations)", 100 * budget, ql["top_rate"], ql["base_rate"], ql["lift"], length(va))
  say("  validation, with the pool's other species: top %.0f%% of the queue %.3f unfamiliar against %.3f overall, lift %.2f (%d observations)", 100 * budget, ql2["top_rate"], ql2["base_rate"], ql2["lift"], length(vb))
}

if (verb == "test") {
  qtag <- kv("queue"); ctag <- kv("clusters", ""); qf <- file.path(PR, paste0(qtag, ".csv")); Q <- read_fused(qf)
  ftag <- sub("_cl$", "", sub("^queue_", "fused_", qtag)); cls <- readLines(file.path(PR, paste0(ftag, "_classes.txt"))); budget <- 0.05
  mh <- unname(digest::digest(file = qf, algo = "md5")); dh <- unname(digest::digest(file = ITEMS, algo = "md5")); tr_f <- file.path(LG, "test_reads.csv")
  ## ci=yes recomputes the logged reading from the same saved queue and clusters and gives every number its 95% interval; nothing is chosen, so no new read is logged
  CIM <- kv("ci", "no") == "yes"
  if (!CIM && file.exists(tr_f) && kv("again", "no") != "yes") { R0 <- fread(tr_f); if (any(R0$model_md5 == mh)) stop("this frozen queue was already scored on test (", qtag, ")") }
  I <- fread(ITEMS, select = c("item_id", "label_hidden", "role", "group")); qi <- match(cs_first_item(Q$s_item, Q$p_item), I$item_id); hid <- I$label_hidden[qi]
  te <- which(Q$split == "test" & !is.na(Q$score) & Q$source %in% c("xeno-canto", "inaturalist")); res <- list(); how_join <- ""
  ## the logged reading may predate the photo-only fix, when hidden names were joined through the recording id alone: ci=yes takes the join that gives the logged count again
  if (CIM) { L0 <- fread(file.path(LG, paste0("test_", qtag, ".csv"))); n2 <- L0$n[grepl("pool's other species", L0$metric, fixed = TRUE)][1]; hid_old <- I$label_hidden[match(Q$s_item, I$item_id)]
    kk <- function(h) sum(Q$role[te] %in% c("known", "heldout", "unfamiliar_bio") | (Q$role[te] == "unlabelled" & !is.na(h[te])))
    if (isTRUE(kk(hid) != n2) && isTRUE(kk(hid_old) == n2)) { hid <- hid_old; how_join <- "; hidden names joined through the recording id alone, as the logged reading did" } }
  add <- function(metric, est, bar = "", pass = NA, n = NA_integer_, ci = c(lo = NA_real_, hi = NA_real_))
    res[[length(res) + 1]] <<- data.table(metric, est = round(est, 4), lo = round(unname(ci["lo"]), 4), hi = round(unname(ci["hi"]), 4), bar, pass, n)
  ## whole recordist or site groups are resampled, as for every other test number; an item with no group stands alone
  gof <- function(g) { g <- as.character(g); k <- is.na(g) | !nzchar(g); g[k] <- paste0("item", which(k)); g }
  bci <- function(f, n, g) cs_boot_ci(f, n, B = 1000, seed = 2026, groups = gof(g))
  ## two readings of "unfamiliar": the design roles alone, and with the pool's species outside the known 40 (hidden names read for scoring only)
  t1 <- Q$role[te] %in% c("heldout", "unfamiliar_bio"); k1 <- Q$role[te] %in% c("known", "heldout", "unfamiliar_bio")
  s1 <- Q$score[te][k1]; y1 <- t1[k1]; l1 <- cs_queue_lift(s1, y1, budget)
  add("queue top 5% unfamiliar rate / base rate (design roles)", l1["lift"], ">= 3", l1["lift"] >= 3, sum(k1), bci(function(ix) cs_queue_lift(s1[ix], y1[ix], budget)[["lift"]], length(s1), I$group[qi][te][k1]))
  t2 <- t1 | (Q$role[te] == "unlabelled" & !is.na(hid[te]) & !(hid[te] %in% cls)); k2 <- k1 | (Q$role[te] == "unlabelled" & !is.na(hid[te]))
  s2 <- Q$score[te][k2]; y2 <- t2[k2]; l2 <- cs_queue_lift(s2, y2, budget)
  add("queue top 5% unfamiliar rate / base rate (with the pool's other species)", l2["lift"], ">= 3", l2["lift"] >= 3, sum(k2), bci(function(ix) cs_queue_lift(s2[ix], y2[ix], budget)[["lift"]], length(s2), I$group[qi][te][k2]))
  if (nzchar(ctag)) { C <- fread(file.path(PR, paste0(ctag, ".csv"))); C <- C[split == "test"]
    C[, truth := fcoalesce(I$label_hidden[match(item, I$item_id)], I$role[match(item, I$item_id)])]; C[, kind := fifelse(I$role[match(item, I$item_id)] %in% ARTEFACT, "artefact", "biological")]
    gcl <- I$group[match(C$item, I$item_id)]; s <- cs_cluster_scores(C$cluster, C$truth)
    ## NMI and ARI count pairs, and an item drawn twice always pairs with itself, so each resample keeps its distinct items (as Hennig's clusterboot does); these two intervals are the wider for it
    pr2 <- function(k) function(ix) { u <- unique(ix); cs_cluster_scores(C$cluster[u], C$truth[u])[[k]] }
    ## NMI also rises as fewer distinct items are seen, so every resample reads it above the whole set and its percentiles miss the estimate; its interval is the standard one, the estimate plus or minus 1.96 bootstrap standard errors
    nse <- local({ g <- gof(gcl); ug <- unique(g); ixs <- split(seq_len(nrow(C)), g); set.seed(2026)
      sd(replicate(1000, pr2("nmi")(unlist(ixs[sample(as.character(ug), length(ug), replace = TRUE)], use.names = FALSE))), na.rm = TRUE) })
    add("clusters NMI (test)", s["nmi"], ">= 0.60", s["nmi"] >= 0.60, nrow(C), c(lo = s[["nmi"]] - 1.96 * nse, hi = s[["nmi"]] + 1.96 * nse))
    add("clusters ARI (test)", s["ari"], ">= 0.50", s["ari"] >= 0.50, nrow(C), bci(pr2("ari"), nrow(C), gcl))
    purf <- function(ix) { cc <- data.table(cluster = C$cluster[ix], kind = C$kind[ix])[cluster > 0, .N, by = .(cluster, kind)][, .(m = max(N), n = sum(N)), by = cluster]; sum(cc$m) / sum(cc$n) }
    cc <- C[cluster > 0, .N, by = .(cluster, kind)][, .(m = max(N), n = sum(N)), by = cluster]; pur <- sum(cc$m) / sum(cc$n)
    add("artefact against biological clusters, purity", pur, ">= 0.90", pur >= 0.90, sum(cc$n), bci(purf, nrow(C), gcl))
    ## the stability's interval resamples the clusters' own Jaccard means, which the cluster step writes beside clusters.csv
    st <- fread(file.path(LG, "clusters.csv"))[tag == ctag][.N, stability]; sf <- file.path(LG, paste0(ctag, "_stability.csv"))
    sci <- if (file.exists(sf)) { pc <- fread(sf)$jaccard; cs_boot_ci(function(ix) mean(pc[ix], na.rm = TRUE), length(pc), B = 1000, seed = 2026) } else c(lo = NA_real_, hi = NA_real_)
    add("cluster stability (bootstrap Jaccard)", st, ">= 0.75", st >= 0.75, ci = sci) }
  R <- rbindlist(res); R[, `:=`(time = stamp(), queue = qtag)]
  if (CIM) { CI <- cs_ci_fill(R, file.path(LG, paste0("test_", qtag, ".csv")), paste0("recomputed from the same saved queue and clusters (data/preds) and hidden names; 1,000 resamples of whole recordist or site groups (distinct items kept for NMI and ARI; NMI's interval the estimate plus or minus 1.96 bootstrap standard errors, as it reads higher on fewer items), and of the clusters for the stability; nothing is chosen, so no new read is logged", how_join))
    print(CI[, .(metric, est_logged, est_again, lo, hi, same)]) } else {
    fwrite(R, file.path(LG, paste0("test_", qtag, ".csv")))
    fwrite(data.table(time = stamp(), what = paste("queue test", qtag, ctag), model_md5 = mh, data_md5 = dh, n = length(te), plan = "9.0"), tr_f, append = file.exists(tr_f))
    print(R[, .(metric, est, lo, hi, bar, pass, n)]) }
}

if (verb == "status") for (f in c("queue.csv", "clusters.csv")) if (file.exists(file.path(LG, f))) { say("%s:", f); print(tail(fread(file.path(LG, f)), 5)) }
