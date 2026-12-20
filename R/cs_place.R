## cs_place.R - Canopy Sentinel place layers: pulls WorldClim 2.1 elevation (2.5 arc-minutes) and its 19 bioclimatic variables (5 arc-minutes) once, with their manifest rows, and joins elevation and four climate values (annual mean temperature, temperature seasonality, annual precipitation, precipitation seasonality) to every item and every pooled record that has a place
## Also the place prior (plan 3.4): one class-balanced probability forest over the 40 known species and "other", learnt on training and validation groups, read on test groups once
## Use: Rscript R/cs_place.R layers | join | habitat [threads=2] | habitat_test | grid [res=1] [top=300] [threads=2] | lookup [box=66,6,98,36] [res=0.1] [threads=2] [name=habitat_lookup.rds]   [data=<dir>; default the CS_DATA variable, else ./data]
## Not: o26_data.R / o26_get.R - those pull the sound and picture records; this pulls the two raster layers and joins them to the records by place
suppressPackageStartupMessages({ library(data.table); library(terra); library(httr2) })
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "join"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); LY <- file.path(DATA, "layers"); M <- file.path(DATA, "meta")
dir.create(LY, recursive = TRUE, showWarnings = FALSE)
UA <- "canopy-sentinel/0.1 (R httr2; hackathon build)"
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S %z")
URLS <- c(elev = "https://geodata.ucdavis.edu/climate/worldclim/2_1/base/wc2.1_2.5m_elev.zip",
          bio = "https://geodata.ucdavis.edu/climate/worldclim/2_1/base/wc2.1_5m_bio.zip")
LIC <- "WorldClim 2.1: free for academic and other non-commercial use; redistribution or commercial use not allowed without prior permission (worldclim.org/about.html, read whole); the rasters stay out of the repository and the app"
BIO <- c(bio1 = "annual mean temperature (C)", bio4 = "temperature seasonality (SD x 100)", bio12 = "annual precipitation (mm)", bio15 = "precipitation seasonality (CV)")

if (verb == "layers") {
  for (k in names(URLS)) {
    z <- file.path(LY, basename(URLS[[k]]))
    if (!file.exists(z)) {
      t0 <- Sys.time(); tmp <- paste0(z, ".part")
      r <- request(URLS[[k]]) |> req_user_agent(UA) |> req_timeout(3600) |> req_retry(max_tries = 3) |> req_perform(path = tmp)
      file.rename(tmp, z)
      fwrite(data.table(file = z, url = URLS[[k]], status = resp_status(r), ok = TRUE, why = "", fetched = stamp(), bytes = file.size(z), md5 = unname(tools::md5sum(z)),
                        licence = LIC, rightsholder = "Fick S.E. and Hijmans R.J. (2017) WorldClim 2", source = "WorldClim 2.1 (1970-2000)"),
             file.path(DATA, "manifest.csv"), append = file.exists(file.path(DATA, "manifest.csv")))
      say("LAYER %s: %.1f MB in %.1f min", basename(z), file.size(z) / 1e6, as.numeric(difftime(Sys.time(), t0, units = "mins")))
    }
    utils::unzip(z, exdir = file.path(LY, k), overwrite = FALSE)
  }
  say("LAYERS: %s", paste(basename(list.files(LY, "\\.tif$", recursive = TRUE)), collapse = " "))
}

if (verb == "join") {
  el <- rast(list.files(file.path(LY, "elev"), "\\.tif$", full.names = TRUE)[1])
  bf <- list.files(file.path(LY, "bio"), "\\.tif$", full.names = TRUE)
  ## each layer by the exact end of its file name ("_bio_1.tif" never takes "_bio_11.tif"); the pairing is printed
  want <- paste0("_", sub("bio", "bio_", names(BIO)), ".tif"); ix <- vapply(want, function(w) which(endsWith(basename(bf), w))[1], 1L)
  if (anyNA(ix)) stop("climate layer missing: ", paste(want[is.na(ix)], collapse = ", "))
  bi <- rast(bf[ix]); names(bi) <- names(BIO); cat(sprintf("LAYER %s <- %s\n", names(BIO), basename(bf[ix])), sep = "")
  one <- function(P) {
    v <- vect(as.data.frame(P[, .(lon, lat)]), geom = c("lon", "lat"), crs = "EPSG:4326")
    X <- data.table(elev_wc = as.numeric(extract(el, v, ID = FALSE)[[1]]), as.data.table(extract(bi, v, ID = FALSE)))
    ## a point in a sea or lake cell takes the mean of the land cells within 20 km; the rule is counted
    na <- which(is.na(X$elev_wc) | is.na(X$bio1)); X[, filled := FALSE]
    if (length(na)) { b <- buffer(v[na], 20000)
      X[na, elev_wc := extract(el, b, fun = mean, na.rm = TRUE, ID = FALSE)[[1]]]
      B <- as.data.table(extract(bi, b, fun = mean, na.rm = TRUE, ID = FALSE)); for (n in names(BIO)) set(X, na, n, B[[n]])
      X[na, filled := TRUE] }
    X
  }
  I <- fread(file.path(DATA, "items", "items.csv"))
  P <- I[!is.na(lat) & !is.na(lon) & abs(lat) <= 90 & abs(lon) <= 180, .(item_id, lat, lon)]
  out <- cbind(P[, .(item_id)], one(P)); fwrite(out, file.path(DATA, "items", "place.csv"))
  J <- merge(I[, .(item_id, source, date, elev_m)], out, by = "item_id", all.x = TRUE)
  S <- J[, .(items = .N, place = sum(!is.na(elev_wc) | item_id %in% P$item_id), date = sum(!is.na(date) & nzchar(date)),
             elevation = sum(!is.na(elev_wc) | !is.na(elev_m)), climate = sum(!is.na(bio1)), all_four = sum(item_id %in% P$item_id & !is.na(date) & nzchar(date) & !is.na(elev_wc) & !is.na(bio1)),
             filled_from_20km = sum(filled, na.rm = TRUE)), by = source]
  S[, share := round(all_four / items, 4)]; print(S)
  ## the pooled records behind the habitat model
  for (f in c("xc_meta.csv", "inat_meta.csv")) { p <- file.path(M, f); if (!file.exists(p)) next
    R <- fread(p, select = intersect(c("xc", "obs", "lat", "lon"), names(fread(p, nrows = 1))))
    id <- if ("xc" %in% names(R)) "xc" else "obs"; R <- R[!is.na(lat) & !is.na(lon) & abs(lat) <= 90 & abs(lon) <= 180]
    O <- cbind(R[, .(id = as.character(get(id)))], one(R)); fwrite(O, file.path(DATA, "items", sub("_meta", "_place", f)))
    say("POOL %s: %d records with a place, climate joined for %d (%.2f%%), %d filled from land within 20 km", f, nrow(R), sum(!is.na(O$bio1)), 100 * mean(!is.na(O$bio1)), sum(O$filled)) }
  say("JOIN written %s", stamp())
}

## ---------------------------------------------------------------- the place prior (plan 3.4)
## weights of 1 / class size make the forest say how well each species fits a place and month, whatever its number of records; held-out species and every
## record inside the Western Ghats strip stay out (plan 1.2, 2.4); records take the same recordist and observer hash as the items (plan 2.1)
SEED <- 2026L
WG_WKT <- "POLYGON((73.0 21.0,72.9 19.0,73.6 16.5,74.5 14.5,75.4 11.8,76.2 9.8,76.9 8.1,77.6 8.1,77.8 9.5,77.4 11.5,76.0 13.0,74.9 16.0,74.6 21.0,73.0 21.0))"
FE <- c("lat", "lon", "elev_wc", "bio1", "bio4", "bio12", "bio15", "msin", "mcos")
MD <- file.path(DATA, "models"); LG <- file.path(ROOT, "logs")
grp_u <- function(g) { k <- unique(g); u <- vapply(paste0("canopy|", SEED, "|", k), function(s)
  strtoi(substr(digest::digest(s, algo = "md5", serialize = FALSE), 1, 7), 16L) / 16^7, 0, USE.NAMES = FALSE); u[match(g, k)] }
split4 <- function(u) fcase(u < 0.5, "train", u < 0.6, "val", u < 0.8, "cal", default = "test")
auc1 <- function(s, y) { y <- as.logical(y); ok <- !is.na(s); s <- s[ok]; y <- y[ok]; n1 <- sum(y); n0 <- sum(!y)
  if (!n1 || !n0) return(NA_real_); r <- rank(s); (sum(r[y]) - n1 * (n1 + 1) / 2) / (n1 * n0) }
records <- function() {
  S <- fread(file.path(M, "species_plan.csv"))
  X <- fread(file.path(M, "xc_meta.csv"), select = c("xc", "speciesKey", "recordist", "month", "lat", "lon"))
  X <- merge(X[, .(id = as.character(xc), rid = paste0("xc:", gsub("[^A-Za-z0-9]", "", xc)), key = as.integer(speciesKey), gu = as.character(recordist),
                   month = as.integer(month), lat, lon, obscured = FALSE)], fread(file.path(DATA, "items", "xc_place.csv"), colClasses = list(character = "id")), by = "id")
  N <- fread(file.path(M, "inat_meta.csv"), select = c("obs", "inat_id", "observer", "date", "lat", "lon", "obscured"))
  N <- merge(N, unique(fread(file.path(M, "pool_inat.csv"), select = c("inat_id", "speciesKey")), by = "inat_id"), by = "inat_id", all.x = TRUE)
  N <- merge(N[, .(id = as.character(obs), rid = paste0("in:", obs), key = as.integer(speciesKey), gu = as.character(observer), month = as.integer(substr(date, 6, 7)),
                   lat, lon, obscured = as.logical(obscured))], fread(file.path(DATA, "items", "inat_place.csv"), colClasses = list(character = "id")), by = "id")
  R <- rbind(X, N, fill = TRUE)[!is.na(key)]
  pts <- sf::st_as_sf(R[, .(lon, lat)], coords = c("lon", "lat"), crs = 4326)
  R[, strip := lengths(sf::st_within(pts, sf::st_as_sfc(WG_WKT, crs = 4326))) > 0]
  R[, `:=`(msin = sin(2 * pi * month / 12), mcos = cos(2 * pi * month / 12), split = split4(grp_u(gu)))]
  R[, cls := fifelse(key %in% S[role == "known", speciesKey], paste0("k", key), "other")]
  okf <- complete.cases(R[, ..FE]); R[, use := !(key %in% S[role == "heldout", speciesKey]) & !strip & okf]
  list(R = R, S = S)
}

if (verb == "habitat") {
  suppressPackageStartupMessages(library(ranger))
  hl <- file.path(Sys.getenv("USERPROFILE"), "R", "shelf", "heat_lib.R")   # the build laptop's heat cap; on any other machine a plain cap of 8 threads
  if (nzchar(Sys.getenv("USERPROFILE")) && file.exists(hl)) source(hl) else heat_threads <- function(n) max(1L, min(as.integer(n), 8L))
  L <- records(); R <- L$R; S <- L$S; dir.create(MD, showWarnings = FALSE); dir.create(LG, showWarnings = FALSE)
  Tr <- R[use & !obscured & split %in% c("train", "val")][, cls := factor(cls)]
  w <- as.numeric(1 / table(Tr$cls)[as.character(Tr$cls)]); nt <- heat_threads(kv("threads", "2")); t0 <- Sys.time()
  fit <- ranger(x = as.data.frame(Tr[, ..FE]), y = Tr$cls, probability = TRUE, num.trees = 200, min.node.size = 20, sample.fraction = 0.3, case.weights = w,
                num.threads = nt, seed = SEED, verbose = FALSE)
  saveRDS(fit, file.path(MD, "habitat_rf.rds"))
  oob <- fit$predictions; colnames(oob) <- levels(Tr$cls); ks <- setdiff(levels(Tr$cls), "other")
  H <- rbindlist(lapply(ks, function(k) { y <- Tr$cls == k; p <- oob[, k]
    data.table(cls = k, sk = as.integer(sub("^k", "", k)), n_train = sum(y), oob_auc = auc1(p, y), q05 = as.numeric(quantile(p[y], 0.05, na.rm = TRUE, names = FALSE))) }))
  H <- merge(H, S[, .(sk = speciesKey, species, stratum)], by = "sk", all.x = TRUE); fwrite(H, file.path(LG, "habitat_oob.csv"))
  ## the prior for every item with a place: out-of-bag where the item's own record trained the forest, the whole forest otherwise; a missing month averages the twelve
  I <- fread(file.path(DATA, "items", "items.csv"), select = c("item_id", "obs_id", "month", "lat", "lon"))
  J <- merge(I, fread(file.path(DATA, "items", "place.csv")), by = "item_id")[, `:=`(msin = sin(2 * pi * month / 12), mcos = cos(2 * pi * month / 12))]
  J <- J[complete.cases(J[, .(lat, lon, elev_wc, bio1, bio4, bio12, bio15)])]
  pr <- function(D) predict(fit, as.data.frame(D[, ..FE]), num.threads = nt)$predictions
  Pm <- matrix(NA_real_, nrow(J), length(levels(Tr$cls)), dimnames = list(NULL, levels(Tr$cls)))
  hm <- !is.na(J$month); if (any(hm)) Pm[hm, ] <- pr(J[hm])
  if (any(!hm)) { acc <- 0; for (m in 1:12) acc <- acc + pr(copy(J[!hm])[, `:=`(msin = sin(2 * pi * m / 12), mcos = cos(2 * pi * m / 12))]); Pm[!hm, ] <- acc / 12 }
  io <- match(J$obs_id, Tr$rid); hit <- which(!is.na(io)); hit <- hit[!is.na(oob[io[hit], 1])]; Pm[hit, ] <- oob[io[hit], ]
  out <- cbind(J[, .(item_id)], prior_oob = seq_len(nrow(J)) %in% hit, as.data.table(Pm)); setnames(out, levels(Tr$cls), paste0("hp_", levels(Tr$cls)))
  fwrite(out, file.path(DATA, "items", "place_prior.csv"))
  say("HABITAT forest: %d training records (%d known species, other %d), %d threads, %.1f min; out-of-bag AUC median %.3f, lowest %.3f (%s); prior for %d items (%d out-of-bag)",
      nrow(Tr), length(ks), sum(Tr$cls == "other"), nt, as.numeric(difftime(Sys.time(), t0, units = "mins")), median(H$oob_auc, na.rm = TRUE), min(H$oob_auc, na.rm = TRUE),
      H$species[which.min(H$oob_auc)], nrow(out), length(hit))
  say("  records left out: held-out species %d, inside the strip %d, a missing value %d, obscured %d", R[key %in% S[role == "heldout", speciesKey], .N], R[(strip), .N],
      sum(!complete.cases(R[, ..FE])), R[use & obscured & split %in% c("train", "val"), .N])
  print(H[order(oob_auc)][1:8, .(species, stratum, n_train, oob_auc = round(oob_auc, 3), q05 = signif(q05, 3))])
}

## the plausibility layer for the app's map: the forest's suitability for each known species and month on a land grid, kept where it reaches the species' own
## 5th-percentile training suitability (q05, the out-of-range line of plan 3.4), the top cells only; these derived values are all that leaves this machine (WorldClim's terms)
if (verb == "grid") {
  suppressPackageStartupMessages(library(ranger)); t0 <- Sys.time()
  fit <- readRDS(file.path(MD, "habitat_rf.rds")); H <- fread(file.path(LG, "habitat_oob.csv")); S <- fread(file.path(M, "species_plan.csv"))
  rs <- as.numeric(kv("res", "1")); top <- as.integer(kv("top", "300")); nt <- as.integer(kv("threads", "2"))
  el <- rast(list.files(file.path(LY, "elev"), "\\.tif$", full.names = TRUE)[1]); bf <- list.files(file.path(LY, "bio"), "\\.tif$", full.names = TRUE)
  want <- paste0("_", sub("bio", "bio_", names(BIO)), ".tif"); ix <- vapply(want, function(w) which(endsWith(basename(bf), w))[1], 1L)
  if (anyNA(ix)) stop("climate layer missing: ", paste(want[is.na(ix)], collapse = ", ")); bi <- rast(bf[ix]); names(bi) <- names(BIO)
  G <- CJ(lat = seq(-60 + rs / 2, 75 - rs / 2, by = rs), lon = seq(-180 + rs / 2, 180 - rs / 2, by = rs))
  v <- vect(as.data.frame(G[, .(lon, lat)]), geom = c("lon", "lat"), crs = "EPSG:4326")
  G <- cbind(G, elev_wc = as.numeric(extract(el, v, ID = FALSE)[[1]]), as.data.table(extract(bi, v, ID = FALSE))); G <- G[complete.cases(G)]
  out <- list()
  for (m in 1:12) { Gm <- copy(G)[, `:=`(msin = sin(2 * pi * m / 12), mcos = cos(2 * pi * m / 12))]
    P <- predict(fit, as.data.frame(Gm[, ..FE]), num.threads = nt)$predictions; colnames(P) <- fit$forest$levels
    for (k in intersect(colnames(P), H$cls)) { q <- H$q05[H$cls == k][1]; keep <- which(P[, k] >= q & P[, k] > 0); keep <- head(keep[order(-P[keep, k])], top)
      if (length(keep)) out[[length(out) + 1]] <- data.table(cls = k, month = m, lat = G$lat[keep], lon = G$lon[keep], suit = round(P[keep, k], 4)) } }
  O <- rbindlist(out); O[, species := S$species[match(as.integer(sub("^k", "", cls)), S$speciesKey)]]; O[, res := rs]
  fwrite(O[, .(species, month, lat, lon, res, suit)], file.path(DATA, "items", "place_grid.csv"))
  say("GRID %g-degree: %d land cells; %d species-month-cell rows (at most %d per species and month, each at or above its species' 5th-percentile training suitability) in %.1f min",
      rs, nrow(G), nrow(O), top, as.numeric(difftime(Sys.time(), t0, units = "mins")))
}

## the place prior for a server without the climate rasters: the forest's own answer for every class and month on a land grid over South Asia (box = lon0,lat0,lon1,lat1),
## kept as log-probabilities in 256 steps between log(1e-6) and 0; model output only, so no climate value leaves this machine (WorldClim's terms); app/infer.R reads it when the rasters are absent
if (verb == "lookup") {
  suppressPackageStartupMessages(library(ranger)); t0 <- Sys.time()
  mf <- file.path(MD, "habitat_rf.rds"); fit <- readRDS(mf); rs <- as.numeric(kv("res", "0.1")); nt <- as.integer(kv("threads", "2"))
  bx <- as.numeric(strsplit(kv("box", "66,6,98,36"), ",", fixed = TRUE)[[1]]); if (length(bx) != 4 || anyNA(bx)) stop("box=lon0,lat0,lon1,lat1")
  el <- rast(list.files(file.path(LY, "elev"), "\\.tif$", full.names = TRUE)[1]); bf <- list.files(file.path(LY, "bio"), "\\.tif$", full.names = TRUE)
  want <- paste0("_", sub("bio", "bio_", names(BIO)), ".tif"); ix <- vapply(want, function(w) which(endsWith(basename(bf), w))[1], 1L)
  if (anyNA(ix)) stop("climate layer missing: ", paste(want[is.na(ix)], collapse = ", ")); bi <- rast(bf[ix]); names(bi) <- names(BIO)
  G <- CJ(lat = seq(bx[2] + rs / 2, bx[4] - rs / 2, by = rs), lon = seq(bx[1] + rs / 2, bx[3] - rs / 2, by = rs))
  v <- vect(as.data.frame(G[, .(lon, lat)]), geom = c("lon", "lat"), crs = "EPSG:4326")
  G <- cbind(G, elev_wc = as.numeric(extract(el, v, ID = FALSE)[[1]]), as.data.table(extract(bi, v, ID = FALSE))); G <- G[complete.cases(G)]
  lv <- fit$forest$levels; LO <- log(1e-6); Q <- array(as.raw(0L), dim = c(nrow(G), 12L, length(lv)))
  for (m in 1:12) { Gm <- copy(G)[, `:=`(msin = sin(2 * pi * m / 12), mcos = cos(2 * pi * m / 12))]
    P <- predict(fit, as.data.frame(Gm[, ..FE]), num.threads = nt)$predictions; cn <- colnames(P); if (!is.null(cn) && !identical(cn, lv)) P <- P[, lv, drop = FALSE]
    Q[, m, ] <- as.raw(pmin(255, pmax(0, round(255 * (log(pmax(P, 1e-6)) - LO) / -LO)))) }
  out <- list(what = "habitat forest log-probabilities on a land grid, in 256 steps between log(1e-6) and 0; model output only", res = rs, box = bx,
              lat = G$lat, lon = G$lon, classes = lv, q = Q, lo = LO, forest_md5 = unname(tools::md5sum(mf)), made = stamp())
  f <- file.path(MD, kv("name", "habitat_lookup.rds")); if (!grepl("^habitat_lookup.*\\.rds$", basename(f))) stop("name= must start habitat_lookup and end .rds (app/infer.R reads those)")
  saveRDS(out, f, compress = "xz")
  say("LOOKUP %g-degree, lon %g to %g, lat %g to %g: %d land cells x 12 months x %d classes, %.1f MB, %.1f min", rs, bx[1], bx[3], bx[2], bx[4], nrow(G), length(lv),
      file.size(f) / 1e6, as.numeric(difftime(Sys.time(), t0, units = "mins")))
}

## the test read (once, logged): per-species AUC on test-group records with a group bootstrap CI of the mean, and out-of-range precision on a half-swapped label set
if (verb == "habitat_test") {
  suppressPackageStartupMessages(library(ranger))
  mf <- file.path(MD, "habitat_rf.rds"); fit <- readRDS(mf); H <- fread(file.path(LG, "habitat_oob.csv")); L <- records(); R <- L$R; S <- L$S
  Te <- R[use & split == "test"]; P <- predict(fit, as.data.frame(Te[, ..FE]), num.threads = 2)$predictions; colnames(P) <- fit$forest$levels
  A <- H[, .(species, stratum, cls, n_train)][, `:=`(n_test = vapply(cls, function(k) sum(Te$cls == k), 1L), test_auc = vapply(cls, function(k) auc1(P[, k], Te$cls == k), 0))]
  set.seed(SEED); g <- unique(Te$gu); bt <- replicate(1000, { d <- sample(g, length(g), TRUE); ix <- unlist(split(seq_len(nrow(Te)), Te$gu)[d], use.names = FALSE)
    mean(vapply(A$cls, function(k) auc1(P[ix, k], Te$cls[ix] == k), 0), na.rm = TRUE) })
  kr <- which(Te$cls != "other"); set.seed(SEED); sw <- runif(length(kr)) < 0.5
  oor <- function(pool_of) { claim <- Te$cls[kr]
    claim[sw] <- vapply(which(sw), function(i) { o <- setdiff(pool_of(claim[i]), claim[i]); if (length(o)) o[sample.int(length(o), 1)] else claim[i] }, "")
    sw2 <- claim != Te$cls[kr]; flag <- P[cbind(kr, match(claim, colnames(P)))] < H$q05[match(claim, H$cls)]
    c(flags = sum(flag), precision = sum(flag & sw2) / max(1, sum(flag)), recall = sum(flag & sw2) / max(1, sum(sw2)), false_flag_rate = sum(flag & !sw2) / max(1, sum(!sw2))) }
  o_any <- oor(function(k) H$cls); o_same <- oor(function(k) H[stratum == H$stratum[H$cls == k], cls])
  fwrite(A, file.path(LG, "habitat_test.csv"))
  tr <- data.table(time = stamp(), what = "habitat forest, test-group records (plan 3.4)", model_md5 = unname(tools::md5sum(mf)),
                   data_md5 = digest::digest(paste(sort(Te$rid), collapse = "|"), algo = "md5", serialize = FALSE), n = nrow(Te), plan = "3.0")
  fwrite(tr, file.path(LG, "test_reads.csv"), append = file.exists(file.path(LG, "test_reads.csv")))
  say("HABITAT test: %d records of %d groups; AUC mean %.3f (95%% CI %.3f to %.3f), median %.3f, lowest %.3f (%s), species below 0.80: %d of %d",
      nrow(Te), length(g), mean(A$test_auc, na.rm = TRUE), quantile(bt, .025), quantile(bt, .975), median(A$test_auc, na.rm = TRUE), min(A$test_auc, na.rm = TRUE),
      A$species[which.min(A$test_auc)], sum(A$test_auc < 0.80, na.rm = TRUE), sum(!is.na(A$test_auc)))
  say("OUT-OF-RANGE, swap to any known species: %d flags, precision %.3f, recall %.3f, false-flag rate %.3f", o_any[1], o_any[2], o_any[3], o_any[4])
  say("OUT-OF-RANGE, swap within the same stratum: %d flags, precision %.3f, recall %.3f, false-flag rate %.3f", o_same[1], o_same[2], o_same[3], o_same[4])
}
