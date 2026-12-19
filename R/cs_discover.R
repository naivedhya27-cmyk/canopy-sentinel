## cs_discover.R - Canopy Sentinel, the 12th-hour mission (The Uncharted Signal, docs/PLAN_12TH_HOUR.md): unknown candidates told from noise and from unusual variants of known species; a registry of potential discoveries (UNKNOWN-001 ...) clustered without names for sounds, field photos and camera frames, each ranked by novelty, recurrence and reliability with its evidence; the registry added to the system as prototypes without retraining; and the before-and-after read once on test
## Use: Rscript R/cs_discover.R run fused=<fused tag> [sound=tune:<tag>] [photo=crops:0.1:both] [camera=<camera preds tag>] [camera_rep=crops:0.3:both] [min_size=8] [min_size_<sound|photo|camera>=] [radius_q_<sound|photo|camera>=0.95] [B=20] [seed=2026] [version=1] [again=no] | dev fused=<tag> camera=<tag> [sound_reps=a;b] [camera_reps=a;b] [min_sizes=5;8;15] [radius_qs=0.5;0.75;0.95] | report | status   [data=<dir>]
## Not: cs_triage.R - that ranks single observations and fits the first clusters; this builds the registry, matches new observations to it and scores the update
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages(library(data.table))
source(file.path(here, "cs_lib.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data")))
FE <- file.path(DATA, "feats"); MD <- file.path(DATA, "models"); PR <- file.path(DATA, "preds"); LG <- file.path(ROOT, "logs"); ITEMS <- file.path(DATA, "items", "items.csv")
APPD <- file.path(ROOT, "app", "data"); DOCS <- file.path(ROOT, "docs")
for (d in c(PR, LG, APPD, DOCS)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
ARTEFACT <- c("noise", "false_trigger", "empty")
l2 <- function(X) { n <- sqrt(rowSums(X^2)); n[!is.finite(n) | n == 0] <- 1; X / n }
umapk <- function(X, seed, k) { set.seed(seed); uwot::umap(X, n_neighbors = min(15, nrow(X) - 1), n_components = k, metric = "cosine", n_threads = 2, n_sgd_threads = 1, verbose = FALSE) }
fit_cl <- function(X, ms, seed) { h <- dbscan::hdbscan(umapk(X, seed, 10), minPts = ms); list(cl = h$cluster, prob = h$membership_prob) }
## each cluster's own stability: its best Jaccard match in refits on 80% of the rows, averaged over B refits (Hennig's clusterboot idea, per cluster)
stab_by_cluster <- function(X, cl, ms, seed, B) {
  K <- setdiff(sort(unique(cl)), 0); if (!length(K)) return(numeric(0)); if (B < 1) return(setNames(rep(NA_real_, length(K)), K))
  S <- matrix(NA_real_, B, length(K)); n <- nrow(X)
  for (b in seq_len(B)) { set.seed(seed + b); ix <- sort(sample(n, floor(0.8 * n))); cb <- fit_cl(X[ix, , drop = FALSE], ms, seed + b)$cl
    for (j in seq_along(K)) { a <- ix[cl[ix] == K[j]]; if (!length(a)) next
      S[b, j] <- max(c(0, vapply(setdiff(unique(cb), 0), function(q) { bs <- ix[cb == q]; length(intersect(a, bs)) / length(union(a, bs)) }, 0))) } }
  setNames(colMeans(S, na.rm = TRUE), K)
}
pct_rank <- function(x) { x[!is.finite(x)] <- NA; r <- rank(x, na.last = "keep", ties.method = "average"); (r - 0.5) / sum(!is.na(x)) }
## the variant cut (plan, amendment 1): set on the validation and calibration splits alone from whether each unfamiliar observation there is a known species (never which one);
## the largest cut on distance over radius below which precision stays at or above 0.80 (5 flags at least); else the most precise cut if it reaches 0.60; else no variants
cut_fit <- function(ratio, pos) {
  grid <- seq(0.20, 1.20, by = 0.02)
  st <- rbindlist(lapply(grid, function(t) { f <- ratio <= t; data.table(t, flags = sum(f), prec = if (any(f)) mean(pos[f]) else NA_real_, rec = if (any(pos)) sum(f & pos) / sum(pos) else NA_real_) }))
  good <- st$flags < 5 | st$prec >= 0.80; lead <- cumprod(good) == 1 & st$flags >= 5
  i <- if (any(lead)) max(which(lead)) else { v <- which(st$flags >= 5 & st$prec >= 0.60); if (length(v)) v[which.max(st$prec[v])] else NA_integer_ }
  if (is.na(i)) return(list(t = 0, prec = NA_real_, rec = NA_real_, n = length(pos), npos = sum(pos)))
  list(t = st$t[i], prec = st$prec[i], rec = st$rec[i], n = length(pos), npos = sum(pos)) }

if (verb %in% c("run", "dev")) {
  source(file.path(here, "cs_reps.R"))
  ftag <- kv("fused"); if (is.null(ftag)) stop("give fused=<fused tag>"); ctag <- kv("camera", "")
  ms <- as.integer(kv("min_size", "8")); B <- as.integer(kv("B", "20")); seed <- as.integer(kv("seed", "2026")); t0 <- Sys.time()
  ver <- kv("version", "1"); ms_of <- function(m) as.integer(kv(paste0("min_size_", m), ms)); rq_of <- function(m) as.numeric(kv(paste0("radius_q_", m), "0.95"))   # amendment 4: each kind of evidence may keep its own minimum cluster size and matching radius
  I <- fread(ITEMS); gi <- function(ids, col) if (col %in% names(I)) I[[col]][match(ids, I$item_id)] else rep(NA, length(ids))
  month_of <- function(ids) { if ("month" %in% names(I)) return(as.integer(gi(ids, "month"))); if ("date" %in% names(I)) return(suppressWarnings(as.integer(substr(as.character(gi(ids, "date")), 6, 7)))); rep(NA_integer_, length(ids)) }
  truth_of <- function(ids, role) fifelse(role %in% ARTEFACT, role, fcoalesce(as.character(gi(ids, "label_hidden")), as.character(gi(ids, "label"))))
  F <- fread(file.path(PR, paste0(ftag, ".csv"))); for (c in c("s_item", "p_item")) set(F, j = c, value = as.character(F[[c]]))
  cls <- readLines(file.path(PR, paste0(ftag, "_classes.txt")))
  mk <- function(obs_id, item, split, role, group, stratum, verdict, nov_p, qual) data.table(obs_id, item, split, role, group, stratum, verdict, nov_p = as.numeric(nov_p), qual = as.numeric(qual),
                     lat = as.numeric(gi(item, "lat")), lon = as.numeric(gi(item, "lon")), month = month_of(item))
  has <- function(x) !is.na(x) & nzchar(x)
  MODS <- list(sound = list(O = F[has(s_item), mk(obs_id, s_item, split, role, group, stratum, verdict, nov_p, q_s)], rep = kv("sound", "tune:tune_resnet18_ssl_s2026"), cls = cls),
               photo = list(O = F[has(p_item), mk(obs_id, p_item, split, role, group, stratum, verdict, nov_p, q_p)], rep = kv("photo", "crops:0.1:both"), cls = cls))   # every observation with a photo (amendment 1)
  if (nzchar(ctag)) { Cm <- fread(file.path(PR, paste0(ctag, ".csv"))); ccls <- readLines(file.path(PR, paste0(ctag, "_classes.txt")))
    Cm[, `:=`(obs_id = fcoalesce(as.character(gi(item_id, "obs_id")), item_id), split = as.character(gi(item_id, "split")), role = as.character(gi(item_id, "role")),
              group = as.character(gi(item_id, "group")), stratum = as.character(gi(item_id, "stratum")))]
    MODS$camera <- list(O = Cm[!is.na(split), mk(obs_id, item_id, split, role, group, stratum, verdict, nov_p, 1 - noise_p)], rep = kv("camera_rep", "crops:0.3:both"), cls = ccls) }
  ## each known species' centre (mean of its training items, unit length) and radius (95th percentile of its calibration items' distances)
  geo_fit <- function(O, E, classes) {
    lab <- as.character(gi(O$item, "label")); ok <- O$role == "known" & lab %in% classes & O$item %in% rownames(E)
    tr <- ok & O$split == "train"; C <- l2(rowsum(l2(E[O$item[tr], , drop = FALSE]), lab[tr]))
    ca <- ok & O$split == "cal" & lab %in% rownames(C); if (!any(ca)) ca <- tr
    dc <-1 - rowSums(l2(E[O$item[ca], , drop = FALSE]) * C[lab[ca], , drop = FALSE])
    r <- setNames(rep(quantile(dc, 0.95, names = FALSE), nrow(C)), rownames(C))
    q <- tapply(dc, lab[ca], function(v) if (length(v) >= 5) quantile(v, 0.95, names = FALSE) else NA_real_); q <- q[!is.na(q) & names(q) %in% names(r)]; r[names(q)] <- q
    list(C = C, r = r) }
  ## the nearest species is the one with the smallest distance over its own radius
  nearest <- function(X, g) { Dm <- 1 - X %*% t(g$C); Rm <- sweep(Dm, 2, g$r[rownames(g$C)], "/"); k <- max.col(-Rm, ties.method = "first"); ix <- cbind(seq_len(nrow(Dm)), k)
    list(sp = rownames(g$C)[k], d = Dm[ix], ratio = Rm[ix], Rm = Rm) }
  ## a feature choice: one of cs_reps.R's, or two joined with "+" (each part at unit length, equal weight); the hand-made measures are first put on one scale from the training split's items (no names)
  rep_x <- function(enc, O) { parts <- strsplit(enc, "+", fixed = TRUE)[[1]]
    Es <- lapply(parts, function(p) { E <- rep_get(p); if (p != "hand") return(E); tr <- intersect(O$item[O$split == "train"], rownames(E))
      mu <- colMeans(E[tr, , drop = FALSE]); s <- apply(E[tr, , drop = FALSE], 2, sd); s[!is.finite(s) | s == 0] <- 1; sweep(sweep(E, 2, mu), 2, s, "/") })
    if (length(Es) == 1) return(Es[[1]])
    ids <- Reduce(intersect, lapply(Es, rownames)); E <- do.call(cbind, lapply(Es, function(e) l2(e[ids, , drop = FALSE]))); rownames(E) <- ids; E }
  ## the variant cut for one kind of evidence (amendments 1 and 2), from the validation and calibration candidates alone
  var_cut <- function(U, nn, M) {
    vc <- U$split %in% c("val", "cal"); tv <- truth_of(U$item[vc], U$role[vc]); okv <- !is.na(tv); KN <- setdiff(M$cls, ARTEFACT)
    rv <- nn$ratio[vc][okv]; pv <- tv[okv] %in% KN; stand <- 0L
    ## stand-ins (amendment 2): with fewer than 5 outside-species observations in these splits, each known one also plays an unknown species, its own species taken out of the reference set
    if (sum(!pv) < 5 && any(pv)) { own <- match(tv[okv][pv], colnames(nn$Rm)); Rk <- nn$Rm[which(vc)[okv][pv], , drop = FALSE]
      loo <- vapply(seq_len(nrow(Rk)), function(i) if (is.na(own[i]) || ncol(Rk) < 2) NA_real_ else min(Rk[i, -own[i]]), 0); loo <- loo[!is.na(loo)]
      rv <- c(rv, loo); pv <- c(pv, rep(FALSE, length(loo))); stand <- length(loo) }
    cf <- if (sum(pv) >= 5 && sum(!pv) >= 5) cut_fit(rv, pv) else list(t = 0, prec = NA_real_, rec = NA_real_, n = length(pv), npos = sum(pv)); cf$stand <- stand; cf }
  if (verb == "dev") {
    ## amendment 4: every choice scored inside batch 1 alone; the training split's candidates found the entries, the validation and calibration candidates play the new observations; no test or held-out item is read
    spl <- function(k, d) strsplit(kv(k, d), ";", fixed = TRUE)[[1]]
    ch <- list(sound = spl("sound_reps", "tune:tune_resnet18_ssl_s2026;tune:tune_resnet18_ssl_ens5;hand;tune:tune_resnet18_ssl_s2026+hand"), photo = MODS$photo$rep,
               camera = if (!is.null(MODS$camera)) spl("camera_reps", "crops:0.3:both;pics") else character(0))
    mss <- as.integer(spl("min_sizes", "5;8;15")); qs <- as.numeric(spl("radius_qs", "0.5;0.75;0.95"))
    maj_of <- function(t) { t <- t[!is.na(t)]; if (length(t)) names(sort(table(t), decreasing = TRUE))[1] else NA_character_ }
    pur_of <- function(t) { t <- t[!is.na(t)]; if (length(t)) max(table(t)) / length(t) else NA_real_ }
    out <- list()
    for (mod in names(ch)) for (rp in ch[[mod]]) { M <- MODS[[mod]]
      E <- tryCatch(rep_x(rp, M$O), error = function(e) { say("DEV %s %s: features failed: %s", mod, rp, conditionMessage(e)); NULL }); if (is.null(E)) next
      O <- M$O[item %in% rownames(E)]; g <- geo_fit(if (is.null(M$K)) O else M$K[item %in% rownames(E)], E, M$cls)
      U <- O[verdict == "unfamiliar" & split %in% c("train", "val", "cal")]; X <- l2(E[U$item, , drop = FALSE]); nn <- nearest(X, g); cf <- var_cut(U, nn, M)
      U[, `:=`(variant = nn$ratio <= cf$t, truth = truth_of(item, role))]
      old <- which(U$split == "train" & !U$variant); new <- which(U$split %in% c("val", "cal") & !U$variant)
      say("DEV %s %s: variant cut %.2f; %d old candidates (training split), %d new (validation and calibration)", mod, rp, cf$t, length(old), length(new))
      for (msz in mss) { if (length(old) < 3 * msz || !length(new)) next
        f <- fit_cl(X[old, , drop = FALSE], msz, seed); K <- setdiff(sort(unique(f$cl)), 0); if (!length(K)) next
        P <- l2(do.call(rbind, lapply(K, function(k) colMeans(X[old[f$cl == k], , drop = FALSE]))))
        dm <- lapply(seq_along(K), function(j) 1 - as.vector(X[old[f$cl == K[j]], , drop = FALSE] %*% P[j, ]))
        mj <- vapply(K, function(k) maj_of(U$truth[old[f$cl == k]]), ""); pu <- vapply(K, function(k) pur_of(U$truth[old[f$cl == k]]), 0)
        S <- X[new, , drop = FALSE] %*% t(P); k <- max.col(S, ties.method = "first"); d <- 1 - S[cbind(seq_along(new), k)]
        for (q in qs) { rho <- vapply(dm, function(v) quantile(v, q, names = FALSE), 0); hit <- d <= rho[k]
          tn <- U$truth[new][hit]; mm <- mj[k[hit]]; okm <- !is.na(tn) & !is.na(mm)
          out[[length(out) + 1]] <- data.table(modality = mod, rep = rp, min_size = msz, radius_q = q, cut = cf$t, entries = length(K), coverage = round(mean(f$cl > 0), 4),
            matches = sum(okm), reid = if (any(okm)) round(mean(tn[okm] == mm[okm]), 4) else NA_real_, pure70 = if (any(!is.na(pu))) round(mean(pu[!is.na(pu)] >= 0.7), 4) else NA_real_,
            v1 = rp == MODS[[mod]]$rep && msz == ms && q == 0.95) } } }
    DV <- rbindlist(out); DV[, eligible := as.integer(matches >= 10 & coverage >= 0.30 & entries >= 3)]; DV[, `:=`(rk = fcoalesce(reid, -1), pk = fcoalesce(pure70, -1))]
    setorder(DV, modality, -eligible, -rk, -pk); DV[, pick := eligible == 1L & seq_len(.N) == 1L, by = modality]; DV[, c("rk", "pk") := NULL]
    DV[, time := stamp()]; fwrite(DV, file.path(LG, "discover_dev.csv")); print(DV[, !"time"], nrows = 500)
    for (m in unique(DV$modality)) { p <- DV[modality == m & pick == TRUE]
      say("DEV %s: %s", m, if (nrow(p)) sprintf("pick %s, min size %d, radius at the %.0fth percentile: re-identification %.3f on %d matches, %.0f%% of entries 70%% one name, %d entries, %.0f%% of old candidates in entries%s",
        p$rep, p$min_size, 100 * p$radius_q, p$reid, p$matches, 100 * p$pure70, p$entries, 100 * p$coverage, if (p$v1) "; version 1's own choice, so no version 2 here" else "") else "no choice qualified; version 1 stays") }
    quit(save = "no") }
  ALL <- list(); PROTO <- list(); ENT <- list(); CUT <- list(); nid <- 0L
  for (mod in names(MODS)) {
    M <- MODS[[mod]]; E <- rep_x(M$rep, M$O); O <- M$O[item %in% rownames(E)]; msm <- ms_of(mod); rq <- rq_of(mod)
    g <- geo_fit(if (is.null(M$K)) O else M$K[item %in% rownames(E)], E, M$cls); U <- O[verdict == "unfamiliar"]
    if (nrow(U) < 3 * msm) { say("%s: %d unfamiliar observations, too few to cluster; skipped", mod, nrow(U)); next }
    X <- l2(E[U$item, , drop = FALSE]); nn <- nearest(X, g)
    cf <- var_cut(U, nn, M); stand <- cf$stand; CUT[[mod]] <- cf
    say("%s: variant cut %.2f, set on %d validation and calibration observations (%d known species, %d stand-ins for unknown ones): precision %.3f, recall %.3f there", mod, cf$t, cf$n, cf$npos, stand, cf$prec, cf$rec)
    U[, `:=`(modality = mod, near = nn$sp, near_d = round(nn$d, 5), ratio = round(nn$ratio, 4), variant = nn$ratio <= cf$t, batch = fifelse(split %in% c("test", "heldout"), 2L, 1L),
             reg = NA_character_, how = fifelse(nn$ratio <= cf$t, "possible variant of a known species", "unknown candidate, not grouped"), dist = NA_real_, memb = NA_real_, found = NA_integer_)]
    P <- NULL; rho <- numeric(0)
    ## fb, never "found": inside U[...] a column named found would hide the argument (amendment 3)
    add_entries <- function(rows, cl, prob, fb, st) {
      for (k in setdiff(sort(unique(cl)), 0)) { m <- rows[cl == k]; Xm <- X[m, , drop = FALSE]; p <- l2(matrix(colMeans(Xm), 1)); dm <- 1 - as.vector(Xm %*% t(p))
        nid <<- nid + 1L; id <- sprintf("UNKNOWN-%03d", nid); hw <- sprintf("registry entry, found in batch %d", fb); mb <- round(prob[cl == k], 4)
        U[m, `:=`(reg = id, how = hw, dist = round(dm, 5), memb = mb, found = fb)]
        P <<- rbind(P, p); rownames(P)[nrow(P)] <<- id; rho <<- c(rho, setNames(quantile(dm, rq, names = FALSE), id))
        ENT[[id]] <<- data.table(id, modality = mod, found_in = fb, stability = round(unname(st[as.character(k)]), 4)) } }
    ## batch 1: discovery on the train, validation and calibration splits alone; no name is read
    r1 <- which(U$batch == 1L & !U$variant)
    if (length(r1) >= 3 * msm) { f1 <- fit_cl(X[r1, , drop = FALSE], msm, seed); add_entries(r1, f1$cl, f1$prob, 1L, stab_by_cluster(X[r1, , drop = FALSE], f1$cl, msm, seed, B)) }
    PROTO[[mod]] <- list(P = P, rho = rho)
    ALL[[mod]] <- list(U = U, X = X)
    say("%s: %d unfamiliar (%d possible variants), batch 1 found %d registry entries", mod, nrow(U), sum(U$variant), if (is.null(P)) 0L else nrow(P))
  }
  ## the frozen batch-1 registry: its prototypes and radii are the model the test reading belongs to
  v1 <- rbindlist(lapply(names(PROTO), function(m) if (!is.null(PROTO[[m]]$P)) data.table(id = rownames(PROTO[[m]]$P), modality = m, rho = round(PROTO[[m]]$rho, 6), PROTO[[m]]$P)), fill = TRUE)   # sound and camera features differ in width
  v1f <- file.path(PR, paste0("registry_v", ver, "_", ftag, ".csv")); fwrite(v1, v1f)
  mh <- unname(digest::digest(file = v1f, algo = "md5")); dh <- unname(digest::digest(file = ITEMS, algo = "md5")); tr_f <- file.path(LG, "test_reads.csv")
  if (file.exists(tr_f) && kv("again", "no") != "yes") { R0 <- fread(tr_f); if (any(R0$model_md5 == mh)) stop("this frozen registry was already scored on test (", basename(v1f), ")") }
  ## batch 2: the test split arrives as the new observations; each candidate is matched to the registry or stays new, and the new ones form later entries
  reassessed <- 0L
  for (mod in names(ALL)) {
    U <- ALL[[mod]]$U; X <- ALL[[mod]]$X; P <- PROTO[[mod]]$P; rho <- PROTO[[mod]]$rho; msm <- ms_of(mod); rq <- rq_of(mod)
    add_entries <- function(rows, cl, prob, fb, st) {
      for (k in setdiff(sort(unique(cl)), 0)) { m <- rows[cl == k]; Xm <- X[m, , drop = FALSE]; p <- l2(matrix(colMeans(Xm), 1)); dm <- 1 - as.vector(Xm %*% t(p))
        nid <<- nid + 1L; id <- sprintf("UNKNOWN-%03d", nid); hw <- sprintf("registry entry, found in batch %d", fb); mb <- round(prob[cl == k], 4)
        U[m, `:=`(reg = id, how = hw, dist = round(dm, 5), memb = mb, found = fb)]
        P <<- rbind(P, p); rownames(P)[nrow(P)] <<- id; rho <<- c(rho, setNames(quantile(dm, rq, names = FALSE), id))
        ENT[[id]] <<- data.table(id, modality = mod, found_in = fb, stability = round(unname(st[as.character(k)]), 4)) } }
    r2 <-which(U$batch == 2L & !U$variant)
    if (length(r2) && !is.null(P)) { S <- X[r2, , drop = FALSE] %*% t(P); k <- max.col(S, ties.method = "first"); d <- 1 - S[cbind(seq_along(r2), k)]; hit <- d <= rho[k]
      U[r2[hit], `:=`(reg = rownames(P)[k[hit]], how = "matched to a registry entry (recurring)", dist = round(d[hit], 5))] }
    n2 <- r2[is.na(U$reg[r2])]; nb1 <- if (is.null(P)) 0L else nrow(P)
    if (length(n2) >= 3 * msm) { f2 <- fit_cl(X[n2, , drop = FALSE], msm, seed); add_entries(n2, f2$cl, f2$prob, 2L, stab_by_cluster(X[n2, , drop = FALSE], f2$cl, msm, seed, B)) }
    ## reassessment: batch-1 candidates no entry took are checked again once batch 2 has added entries
    if (!is.null(P) && nrow(P) > nb1) { new_ids <- rownames(P)[(nb1 + 1):nrow(P)]; l1 <- which(U$batch == 1L & !U$variant & is.na(U$reg))
      if (length(l1)) { S <- X[l1, , drop = FALSE] %*% t(P[new_ids, , drop = FALSE]); k <- max.col(S, ties.method = "first"); d <- 1 - S[cbind(seq_along(l1), k)]; hit <- d <= rho[new_ids][k]
        U[l1[hit], `:=`(reg = new_ids[k[hit]], how = "reassessed: joined an entry found in batch 2", dist = round(d[hit], 5))]; reassessed <- reassessed + sum(hit) } }
    ## a 2-D layout of every unfamiliar observation of this modality, for the app's picture only
    Y2 <- umapk(X, seed, 2); U[, `:=`(ux = round(Y2[, 1], 4), uy = round(Y2[, 2], 4))]
    ALL[[mod]]$U <- U; PROTO[[mod]] <- list(P = P, rho = rho)
  }
  D <- rbindlist(lapply(ALL, `[[`, "U"), fill = TRUE)
  ## the registry: one row an entry, its evidence in numbers, and its priority (equal weights on novelty, recurrence and reliability, fixed in the plan)
  site <- function(lat, lon) uniqueN(paste(round(lat, 1), round(lon, 1))[is.finite(lat) & is.finite(lon)])
  R <- D[!is.na(reg), .(members = .N, found_members = sum(!is.na(found)), test_matches = sum(how == "matched to a registry (recurring)" | how == "matched to a registry entry (recurring)"),
                         reassessed = sum(grepl("^reassessed", how)), recordists = uniqueN(group), sites = site(lat, lon), regions = uniqueN(stratum[!is.na(stratum)]),
                         months = uniqueN(month[!is.na(month)]), novelty = round(median(1 - nov_p, na.rm = TRUE), 4), quality = round(median(qual, na.rm = TRUE), 4),
                         membership = round(median(memb, na.rm = TRUE), 4), nearest_known = names(sort(table(near), decreasing = TRUE))[1], nearest_ratio = round(median(ratio), 3),
                         exemplars = paste(head(obs_id[order(-fcoalesce(memb, 0))], 3), collapse = " ")), by = .(id = reg)]
  R <- merge(rbindlist(ENT), R, by = "id"); R[, reliability := round(fcoalesce(stability, 0) * fcoalesce(quality, 0.75), 4)]
  ## cross-modal evidence (amendment 1): an observation with a recording and a photo is seen by both; how often an entry's members share one entry in the other sense (no names read)
  XM <- NULL; xw <- D[modality %in% c("sound", "photo") & !is.na(reg), .(obs_id, modality, reg)]
  if (nrow(xw) && all(c("sound", "photo") %in% xw$modality)) { xm <- dcast(xw, obs_id ~ modality, value.var = "reg", fun.aggregate = function(v) v[1])[!is.na(sound) & !is.na(photo)]
    if (nrow(xm)) { XM <- xm; cx <- rbind(xm[, .(cross_n = .N, cross_agree = round(max(table(photo)) / .N, 4)), by = .(id = sound)], xm[, .(cross_n = .N, cross_agree = round(max(table(sound)) / .N, 4)), by = .(id = photo)])
      R <- merge(R, cx, by = "id", all.x = TRUE) } }
  if (!"cross_n" %in% names(R)) R[, `:=`(cross_n = NA_integer_, cross_agree = NA_real_)]
  R[, recurrence := recordists]; R[, priority := round((pct_rank(novelty) + pct_rank(recurrence) + pct_rank(reliability)) / 3, 4)]; setorder(R, -priority); R[, rank := seq_len(.N)]
  R[, status := "potential discovery, not a confirmed species"]
  ## ---- scoring: names are read from here on, for scoring alone
  D[, truth := truth_of(item, role)]
  ## each entry's majority name over its named founding members (a pool recording may carry no name at all; it is left out of the check, never guessed)
  maj_of <- function(t) { t <- t[!is.na(t)]; if (length(t)) names(sort(table(t), decreasing = TRUE))[1] else NA_character_ }
  maj <- D[!is.na(found), .(maj = maj_of(truth), purity = if (any(!is.na(truth))) max(table(truth[!is.na(truth)])) / sum(!is.na(truth)) else NA_real_, n = .N, named = sum(!is.na(truth))), by = .(id = reg)]
  known_of <- function(mod) MODS[[mod]]$cls
  D[, in_known := mapply(function(t, m) t %in% setdiff(known_of(m), ARTEFACT), truth, modality)]
  res <- list(); add <- function(metric, est, bar = "", pass = NA, n = NA_integer_) res[[length(res) + 1]] <<- data.table(metric, est = round(as.numeric(est), 4), bar, pass, n = as.integer(n))
  for (m in names(CUT)) { add(sprintf("%s: variant cut on distance over radius, set on validation and calibration", m), CUT[[m]]$t, "", NA, CUT[[m]]$n)
    add(sprintf("%s: variant precision at that cut, validation and calibration", m), CUT[[m]]$prec, "", NA, CUT[[m]]$n) }
  if (!is.null(XM)) { ag <- XM[, .(a = max(table(photo)), n = .N), by = sound]
    add("cross-modal: observations with a sound entry and a photo entry whose photo entry is their sound entry's most common one (no names)", sum(ag$a) / sum(ag$n), "", NA, nrow(XM)) }
  v1ids <- R[found_in == 1L, id]; mt <- D[batch == 2L & reg %in% v1ids & grepl("^matched", how)]
  mt[, maj := maj$maj[match(reg, maj$id)]]; mt <- mt[!is.na(truth) & !is.na(maj)]
  add("re-identification precision: test observations given a batch-1 registry id whose members' majority name matches theirs", mean(mt$truth == mt$maj), ">= 0.80", mean(mt$truth == mt$maj) >= 0.80, nrow(mt))
  out_maj <- maj[id %in% v1ids & !(maj %in% ARTEFACT)]; cand2 <- D[batch == 2L & !variant & truth %in% out_maj$maj & !in_known]
  rc <- if (nrow(cand2)) mean(mapply(function(r, t) !is.na(r) && isTRUE(maj$maj[match(r, maj$id)] == t), cand2$reg, cand2$truth)) else NA_real_
  add("re-identification recall: test candidates of a name some batch-1 entry is mostly made of, given that entry", rc, "", NA, nrow(cand2))
  pu <- maj[id %in% v1ids & !is.na(purity)]; add("batch-1 entries whose members are at least 70% one name", mean(pu$purity >= 0.7), ">= 0.60", mean(pu$purity >= 0.7) >= 0.6, nrow(pu))
  nb <- D[batch == 2L & !variant & !is.na(truth) & (is.na(reg) | !(reg %in% v1ids))]; nb[, cl :=fifelse(is.na(reg), 0L, as.integer(factor(reg)))]
  if (nrow(nb[cl > 0]) >= 2 && uniqueN(nb[cl > 0, cl]) >= 2) { s <- cs_cluster_scores(nb$cl, nb$truth); add("entries found in batch 2: NMI against the hidden names", s["nmi"], ">= 0.50", s["nmi"] >= 0.50, sum(nb$cl > 0)) }
  te <- D[batch == 2L & !is.na(truth) & !(truth %in% ARTEFACT)]
  add("variant flag precision: flagged test observations that are a known species", mean(te[variant == TRUE, in_known]), ">= 0.60", mean(te[variant == TRUE, in_known]) >= 0.60, sum(te$variant))
  add("variant flag recall: known-species test observations the gate called unfamiliar that are flagged as a variant", mean(te[in_known == TRUE, variant]), "", NA, sum(te$in_known))
  add("variant flag names the right species", mean(te[variant == TRUE & in_known == TRUE, near == truth]), "", NA, sum(te$variant & te$in_known))
  if (any(te$in_known) && any(!te$in_known)) add("nearness to a known species (distance over its radius) tells known from outside species, AUROC", cs_auroc(-te$ratio, te$in_known), "", NA, nrow(te))
  ## known species before and after: the fused answer on test (named only when the verdict is known or ambiguous); the update answers only what the gate called unfamiliar
  Ft <- F[split == "test" & role == "known"]; Ft[, truth := as.character(gi(cs_first_item(s_item, p_item), "label"))]; Ft <- Ft[truth %in% cls]
  before <- fifelse(Ft$verdict %in% c("known", "ambiguous"), Ft$top, "none"); after <- before
  f_b <- cs_macro_f1(before, Ft$truth, sort(unique(Ft$truth))); f_a <- cs_macro_f1(after, Ft$truth, sort(unique(Ft$truth)))
  add("known species, named-species macro-F1 before the update (fused, test)", f_b, "", NA, nrow(Ft)); add("known species, named-species macro-F1 after the update", f_a, "drop <= 0.005", (f_b - f_a) <= 0.005, nrow(Ft))
  vv <- D[modality %in% c("sound", "photo") & batch == 2L & variant == TRUE, .(obs_id, near)]; after2 <- before; j <- match(Ft$obs_id, vv$obs_id); after2[!is.na(j)] <- vv$near[j[!is.na(j)]]
  add("known species macro-F1 if a possible variant's species is taken as its name", cs_macro_f1(after2, Ft$truth, sort(unique(Ft$truth))), "", NA, nrow(Ft))
  ## interference: ESC-50's own classes (the class number ends each clip's name): wind 16; rain and thunderstorm 10, 19; human-made 18 and 20 to 49; animals 0 to 9, 13, 14
  Es <- F[source == "esc50" & split == "test"]; Es[, k := suppressWarnings(as.integer(sub("^.*-", "", obs_id)))]
  grp <- function(k) fcase(k == 16L, "wind", k %in% c(10L, 19L), "rain and storms", k == 18L | (k >= 20L & k <= 49L), "human-made", k <= 9L | k %in% c(13L, 14L), "animals", default = "other water and fire")
  Es[, g := grp(k)]
  for (gg in c("wind", "rain and storms", "human-made")) { x <- Es[g == gg]; if (nrow(x)) add(sprintf("%s routed to noise (test)", gg), mean(x$verdict == "noise"), ">= 0.80", mean(x$verdict == "noise") >= 0.80, nrow(x)) }
  xa <- Es[g == "animals"]; if (nrow(xa)) add("animal sounds kept out of noise (test)", mean(xa$verdict != "noise"), ">= 0.80", mean(xa$verdict != "noise") >= 0.80, nrow(xa))
  xo <- Es[g == "other water and fire"]; if (nrow(xo)) add("other water and fire sounds routed to noise (test)", mean(xo$verdict == "noise"), "", NA, nrow(xo))
  ## missing modalities and new evidence, from the joined model's own answers with one source left out (test, known species with sound, photo and place)
  Fm <- Ft[has(s_item) & has(p_item) & !is.na(implaus)]
  if (nrow(Fm)) {
    for (cc in c("ll_top", "nophoto_top", "nosound_top", "noplace_top", "s_top", "p_top_mod", "h_top")) add(sprintf("top-1 accuracy with %s", c(ll_top = "every source", nophoto_top = "the photo missing", nosound_top = "the sound missing",
      noplace_top = "the place missing", s_top = "the sound alone", p_top_mod = "the photo alone", h_top = "the place alone")[[cc]]), mean(Fm[[cc]] == Fm$truth), "", NA, nrow(Fm))
    add("new evidence: sound-only answers corrected once the photo and place arrive", mean(Fm$s_top != Fm$truth & Fm$ll_top == Fm$truth), "", NA, nrow(Fm))
    add("new evidence: sound-only answers made wrong once the photo and place arrive", mean(Fm$s_top == Fm$truth & Fm$ll_top != Fm$truth), "", NA, nrow(Fm)) }
  add("batch-1 candidates reassessed into an entry found in batch 2", reassessed, "", NA, D[batch == 1L & !variant & grepl("^reassessed|not grouped", how), .N])
  RES <- rbindlist(res); RES[, `:=`(time = stamp(), fused = ftag)]
  ## ---- outputs
  vs <- if (ver == "1") "" else paste0("v", ver, "_"); tag <- paste0("discover_", vs, ftag)
  fwrite(D[, .(obs_id, item, modality, split, batch, verdict, near, near_d, ratio, variant, how, reg, dist, memb, nov_p, qual, group, stratum, lat, lon, month, ux, uy)], file.path(PR, paste0(tag, ".csv")))
  fwrite(R, file.path(PR, paste0("registry_", vs, ftag, ".csv"))); fwrite(maj, file.path(LG, paste0("discover_entries_check", if (ver == "1") "" else paste0("_v", ver), ".csv"))); fwrite(RES, file.path(LG, paste0("test_", tag, ".csv")))
  if (ver != "1") for (f in c(file.path(APPD, c("registry.csv", "discover.csv", "discover_metrics.csv", "discover_check.csv")), file.path(DOCS, "UNKNOWN_REGISTRY.csv"))) {
    b <- sub("[.]csv$", "_v1.csv", f); if (file.exists(f) && !file.exists(b)) file.copy(f, b) }   # version 1 kept beside the new version
  fwrite(RES[, .(metric, est, bar, pass, n)], file.path(APPD, sprintf("discover_metrics_v%s.csv", ver)))
  fwrite(R, file.path(APPD, "registry.csv")); fwrite(D[, .(obs_id, modality, batch, verdict, near, ratio, variant, how, reg, memb, ux, uy)], file.path(APPD, "discover.csv"))
  fwrite(RES[, .(metric, est, bar, pass, n)], file.path(APPD, "discover_metrics.csv")); fwrite(maj, file.path(APPD, "discover_check.csv"))
  fwrite(R, file.path(DOCS, "UNKNOWN_REGISTRY.csv"))
  fwrite(data.table(time = stamp(), what = paste(if (kv("again", "no") == "yes") "12th-hour discovery test, the same registry scored again after the scoring-code fix (plan, amendment 3)," else if (ver != "1") sprintf("12th-hour discovery test, version %s chosen on batch 1 alone (plan, amendment 4),", ver) else "12th-hour discovery test", ftag), model_md5 = mh, data_md5 = dh, n = D[batch == 2L, .N], plan = "12th hour 1.0"), tr_f, append = file.exists(tr_f))
  cs_log_append(data.table(time = stamp(), fused = ftag, camera = ctag, min_size = ms, version = ver,
                           settings = paste(sprintf("%s %s, min size %d, radius q %.2f", names(ALL), vapply(names(ALL), function(m) MODS[[m]]$rep, ""), vapply(names(ALL), ms_of, 0L), vapply(names(ALL), rq_of, 0)), collapse = "; "), B, seed, entries = nrow(R), batch1_entries = sum(R$found_in == 1L), batch2_entries = sum(R$found_in == 2L),
                           unfamiliar = nrow(D), variants = sum(D$variant), reassessed, minutes = round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 2)), file.path(LG, "discover.csv"))
  say("DISCOVER %s: %d unfamiliar observations (%d possible variants of known species); registry %d entries (%d found in batch 1, %d in batch 2); %d reassessed; %.1f min",
      ftag, nrow(D), sum(D$variant), nrow(R), sum(R$found_in == 1L), sum(R$found_in == 2L), reassessed, as.numeric(difftime(Sys.time(), t0, units = "mins")))
  print(RES[, .(metric = substr(metric, 1, 95), est, bar, pass, n)])
}

if (verb == "report") {
  R <- fread(file.path(APPD, "registry.csv")); M <- fread(file.path(APPD, "discover_metrics.csv")); K <- fread(file.path(APPD, "discover_check.csv")); D <- fread(file.path(APPD, "discover.csv"))
  OB <- if (file.exists(file.path(APPD, "obs.csv"))) fread(file.path(APPD, "obs.csv"), select = c("obs_id", "page_url", "rightsholder", "licence")) else NULL
  f4 <- function(x) ifelse(is.na(x), "", ifelse(abs(x - round(x)) < 1e-9 & abs(x) > 1, formatC(round(x), format = "d", big.mark = ","), formatC(x, format = "f", digits = 3)))
  row <- function(...) paste0("| ", paste(..., sep = " | "), " |")
  ## version 1 beside a later version (plan, amendment 4); the same file twice means version 1 alone
  M1 <- if (file.exists(file.path(APPD, "discover_metrics_v1.csv"))) fread(file.path(APPD, "discover_metrics_v1.csv")) else NULL
  if (!is.null(M1) && isTRUE(all.equal(M1$est, M$est))) M1 <- NULL
  yn <- function(p) fifelse(is.na(p), "", fifelse(p, "yes", "no"))
  mtab <- function(first) if (is.null(M1)) c(row(first, "Result", "Bar", "Met", "n"), row("---", "---", "---", "---", "---"), M[, row(metric, f4(est), bar, yn(pass), n)]) else {
    j <- match(M$metric, M1$metric)
    c(row(first, "Version 1", "Version 2", "Bar", "Met, version 1", "Met, version 2", "n, version 1", "n, version 2"), row("---", "---", "---", "---", "---", "---", "---", "---"),
      M[, row(metric, f4(M1$est[j]), f4(est), bar, yn(M1$pass[j]), yn(pass), fcoalesce(as.character(M1$n[j]), ""), n)]) }
  gm <- function(T, pat) { v <- T[grepl(pat, metric)]; if (nrow(v)) v[1] else data.table(est = NA_real_, pass = NA) }
  a1 <- gm(if (is.null(M1)) M else M1, "^re-identification precision"); a2 <- gm(M, "^re-identification precision")
  vsec <- if (is.null(M1)) NULL else {
    p1 <- gm(M1, "at least 70% one name"); p2 <- gm(M, "at least 70% one name"); n1 <- gm(M1, "NMI"); n2 <- gm(M, "NMI")
    DV <- if (file.exists(file.path(LG, "discover_dev.csv"))) fread(file.path(LG, "discover_dev.csv")) else NULL
    d1 <- if (!is.null(DV)) DV[modality == "sound" & v1 == TRUE] else NULL; d2 <- if (!is.null(DV)) DV[modality == "sound" & pick == TRUE] else NULL
    c("## Version 1 and version 2", "",
      "- Version 1 used one setting for every kind of evidence: minimum cluster size 8, and a matching radius at the 95th percentile of an entry's own member distances.",
      "- Version 2 was chosen on batch 1 alone, by a rule fixed beforehand (plan, amendment 4). The training split's candidates founded the entries; the validation and calibration candidates played the new observations. Only sounds had enough candidates there to choose. Version 2 sets sounds to minimum cluster size 5 and a radius at the 50th percentile; field photos and camera frames keep version 1's settings.",
      if (!is.null(d1) && nrow(d1) && !is.null(d2) && nrow(d2)) sprintf("- On batch 1, sound re-identification was %s on %d matches with version 1's settings and %s on %d with version 2's.", f4(d1$reid[1]), d1$matches[1], f4(d2$reid[1]), d2$matches[1]) else NULL,
      sprintf("- On the test split, read once for each version: re-identification precision %s and %s (bar 0.80); entries at least 70%% one name %s and %s (bar 0.60); NMI of the entries found in batch 2 %s and %s (bar 0.50).", f4(a1$est), f4(a2$est), f4(p1$est), f4(p2$est), f4(n1$est), f4(n2$est)),
      sprintf("- The app shows version 2, because the rule chose it before the test reading. On test, its re-identification %s version 1's.", if (isTRUE(a2$est < a1$est)) "fell below" else "came out at or above"), "") }
  L <- c("# Automated investigation report: The Uncharted Signal", "",
         sprintf("Written by `R/cs_discover.R report` on %s from the files the run wrote (app/data/registry.csv, discover.csv, discover_metrics.csv). The steps and bars were fixed first in docs/PLAN_12TH_HOUR.md.", format(Sys.time(), "%d %b %Y, %H:%M")), "",
         "Every pattern below is a **potential discovery**, not a confirmed new species. Names from the archives were read only after discovery, to check the groups.", "",
         "## What was examined", "",
         sprintf("- %s observations the novelty gate called unfamiliar, seen through %s. An observation with both a recording and a photo is seen by both.", format(uniqueN(D$obs_id), big.mark = ","),
                 paste(D[, .N, by = modality][, sprintf("%d %s items", N, modality)], collapse = ", ")),
         sprintf("- %d of these items sit close enough to a known species to be a possible unusual variant of it. The cut was set on the validation and calibration splits alone. The rest are unknown candidates.", sum(D$variant)),
         sprintf("- Batch 1 (train, validation and calibration splits) gave %d registry entries; batch 2 (the test split, as the new observations) added %d.", sum(R$found_in == 1L), sum(R$found_in == 2L)), "",
         "## Before and after the update", "", mtab("Measure (test split, read once for each version)"), "", vsec,
         "## The registry, by priority", "",
         "Priority is the mean of three percentile ranks with equal weights: novelty (1 minus the novelty p-value, median), recurrence (distinct recordists, observers or sites) and reliability (bootstrap stability times median quality).", "",
         row("Rank", "Id", "Kind", "Found in batch", "Members", "Recordists", "Regions", "Novelty", "Reliability", "Nearest known species (distance over its radius)"), row("---", "---", "---", "---", "---", "---", "---", "---", "---", "---"),
         R[, row(rank, id, modality, found_in, members, recordists, regions, f4(novelty), f4(reliability), sprintf("%s (%.2f)", nearest_known, nearest_ratio))], "",
         "## Recommended for expert investigation", "",
         "The five entries with the highest priority, each with its evidence and its three most typical members.", "")
  for (i in seq_len(min(5, nrow(R)))) { e <- R[i]; ex <- strsplit(e$exemplars, " ", fixed = TRUE)[[1]]
    lk <- vapply(ex, function(o) { u <- if (!is.null(OB)) OB$page_url[match(o, OB$obs_id)] else NA; if (!is.na(u) && nzchar(u)) sprintf("[%s](%s)", o, u) else o }, "")
    k <- K[id == e$id]
    L <- c(L, sprintf("### %s (%s, priority rank %d)", e$id, e$modality, e$rank), "",
           sprintf("- Novelty: median %.3f; the nearest known species, %s, is %.2f times its own radius away.", e$novelty, e$nearest_known, e$nearest_ratio),
           sprintf("- Recurrence: %d members from %d recordists or sites, %d regions and %d months.", e$members, e$recordists, e$regions, e$months),
           sprintf("- Reliability: stability %.3f over bootstrap refits; median quality %.3f; median membership %.3f.", fcoalesce(e$stability, NA_real_), fcoalesce(e$quality, NA_real_), fcoalesce(e$membership, NA_real_)),
           sprintf("- Most typical members: %s.", paste(lk, collapse = ", ")),
           if (isTRUE(e$cross_n == 1)) sprintf("- Across the senses: 1 of its members also has a %s entry.", if (e$modality == "sound") "photo" else "sound") else
           if (isTRUE(e$cross_n > 1)) sprintf("- Across the senses: %d of its members also have a %s entry, and %.0f%% of them point to the same one.", e$cross_n, if (e$modality == "sound") "photo" else "sound", 100 * e$cross_agree) else NULL,
           if (nrow(k)) sprintf("- Checked afterwards against the archives' own names (never used to find it): %.0f%% of its %d founding members carry one name, %s.", 100 * k$purity, k$n, k$maj) else NULL, "") }
  L <- c(L, "## Limits", "",
         "- The test split stands in for new observations from unexplored regions; no data from the organisers was used.",
         "- Overlapping calls are handled by the call detector's separate events and windows; a recording with two species is answered by its most active windows.",
         "- A registry entry is a group of observations that look and sound alike to the networks. An expert decides what it is.",
         if (!isTRUE(a2$pass)) "- Re-identification stays below its bar. The sound entries mix farm-animal, pet and insect sounds from ESC-50, so a new observation matched to an entry seldom shares the entry's most common name. The sound features were tuned to tell known bird species apart, not to group unknown sounds." else NULL, "")
  writeLines(enc2utf8(L), file.path(DOCS, "INVESTIGATION_REPORT.md"), useBytes = TRUE)
  file.copy(file.path(DOCS, "INVESTIGATION_REPORT.md"), file.path(APPD, "INVESTIGATION_REPORT.md"), overwrite = TRUE)
  ## the README's marked block: the six deliverables and the before-and-after table, from the same files; the words around it are written by hand
  rf <- file.path(ROOT, "README.md")
  if (file.exists(rf)) { R0 <- readLines(rf, warn = FALSE, encoding = "UTF-8"); a <- grep("<!-- discover:start -->", R0, fixed = TRUE); b <- grep("<!-- discover:end -->", R0, fixed = TRUE)
    if (length(a) == 1 && length(b) == 1 && b > a) {
      blk <- c("", row("Deliverable", "Where"), row("---", "---"),
               row("Updated platform", "the app's Discoveries tab; R/cs_discover.R"),
               row("Unknown biological signature registry", sprintf("docs/UNKNOWN_REGISTRY.csv: %d entries (%d from the first batch, %d from the new observations)", nrow(R), sum(R$found_in == 1L), sum(R$found_in == 2L))),
               row("Interactive visualisation of the discovered clusters", "Discoveries tab: every unfamiliar item in feature space; click a point to open its entry"),
               row("Confidence and uncertainty analysis", "each entry's novelty, stability and membership; the distance-over-radius histogram with its cut"),
               row("Before-and-after performance comparison", if (is.null(M1)) "the table below" else "the table below, version 1 and version 2 side by side"),
               row("Automated scientific investigation report", "docs/INVESTIGATION_REPORT.md"), "",
               mtab("Measure (test split, read once for each version)"), "", vsec)
      writeLines(enc2utf8(c(R0[1:a], blk, R0[b:length(R0)])), rf, useBytes = TRUE); say("README.md: the 12th-hour block filled, %d lines", length(blk)) } }
  say("REPORT %s: %d entries, %d measures", file.path(DOCS, "INVESTIGATION_REPORT.md"), nrow(R), nrow(M))
}

if (verb == "status") for (f in c("discover.csv")) if (file.exists(file.path(LG, f))) { say("%s:", f); print(tail(fread(file.path(LG, f)), 5)) }
