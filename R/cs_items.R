## cs_items.R - Canopy Sentinel item table: every sound, picture and record from the five sources (Xeno-canto, iNaturalist, ESC-50, LILA ENA24, LILA Snapshot Kruger) in one table with its label, GBIF Backbone key, role, split, group, place, date, quality, licence and rights holder; an audit of missing fields, duplicates and label reconciliation; a check that no group and no held-out species crosses splits
## Use: Rscript R/cs_items.R taxa | build | check | audit | ready [out=<csv>] | pool   [data=<dir>; default the CS_DATA variable, else ./data]
## Not: cs_lib.R / cs_feats.R - those turn files into numbers; this is the one table of what each file is, where it came from and where it may be used
suppressPackageStartupMessages({ library(data.table) })
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "check"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
ROOT <- dirname(here); REF <- file.path(ROOT, "ref")
DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); M <- file.path(DATA, "meta"); RAW <- file.path(DATA, "raw")
OUT <- file.path(DATA, "items"); dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
SEED <- 2026L
UA <- "canopy-sentinel/0.1 (R httr2; hackathon build)"
WG_WKT <- "POLYGON((73.0 21.0,72.9 19.0,73.6 16.5,74.5 14.5,75.4 11.8,76.2 9.8,76.9 8.1,77.6 8.1,77.8 9.5,77.4 11.5,76.0 13.0,74.9 16.0,74.6 21.0,73.0 21.0))"
NOISE <- c("rain", "wind", "thunderstorm", "sea_waves", "water_drops", "pouring_water", "crackling_fire", "chainsaw", "hand_saw", "engine", "train",
           "airplane", "helicopter", "car_horn", "siren", "church_bells", "fireworks", "footsteps", "breathing")
BIO <- c("frog", "insects", "crickets", "dog", "rooster", "cow", "pig", "cat", "hen", "sheep")
POSS <- c("crow", "chirping_birds")
say <- function(...) cat(sprintf(...), "\n", sep = "")
tab <- function(x) { t <- table(x, useNA = "ifany"); paste(names(t), t, sep = ":", collapse = " ") }
## the same seeded hash as the picking step: u in [0, 1) per group, so a group never sits in two splits
grp_u <- function(g) vapply(paste0("canopy|", SEED, "|", g), function(s)
  strtoi(substr(digest::digest(s, algo = "md5", serialize = FALSE), 1, 7), 16L) / 16^7, 0, USE.NAMES = FALSE)
split4 <- function(u) fcase(u < 0.5, "train", u < 0.6, "val", u < 0.8, "cal", default = "test")
num1 <- function(s) { m <- regmatches(as.character(s), gregexpr("[0-9]+(\\.[0-9]+)?", as.character(s)))
  vapply(m, function(v) if (length(v)) mean(as.numeric(v[seq_len(min(2, length(v)))])) else NA_real_, 0) }
ext_of <- function(u) { e <- tolower(sub("^.*\\.([A-Za-z0-9]+)(\\?.*)?$", "\\1", u)); ifelse(nchar(e) > 5 | e == tolower(u), "bin", e) }
## the manifest holds rows of 11 fields (pulled files) and 14 fields (camera frames, with a pixel hash and the size); the first 8 fields
## and the last 3 (licence, rights holder, source) sit in the same places in both; a refused pull can carry a reason over several lines
read_manifest <- function(mf) {
  e <- data.table(file = character(), status = character(), ok = logical(), bytes = numeric(), md5 = character(), licence = character(), rightsholder = character(), source = character())
  if (!file.exists(mf)) return(e)
  L <- readLines(mf, warn = FALSE, encoding = "UTF-8")[-1]
  keep <- grepl("^[A-Za-z]:/", L) & (nchar(gsub('[^"]', "", L)) %% 2L == 0L)
  if (!any(keep)) return(e)
  X <- as.matrix(fread(text = L[keep], header = FALSE, fill = TRUE, colClasses = "character", sep = ","))
  nf <- apply(!is.na(X), 1, function(r) max(which(r))); i <- seq_len(nrow(X))
  data.table(file = X[, 1], status = X[, 3], ok = X[, 4] == "TRUE", bytes = suppressWarnings(as.numeric(X[, 7])), md5 = X[, 8],
             licence = X[cbind(i, nf - 2L)], rightsholder = X[cbind(i, nf - 1L)], source = X[cbind(i, nf)])
}

## ---------------------------------------------------------------- camera labels to the GBIF Backbone
if (verb == "taxa") {
  suppressPackageStartupMessages(library(httr2))
  g <- function(x, d = NA) if (is.null(x)) d else x
  for (nm in c("camera_taxa", "esc50_taxa")) { T <- fread(file.path(REF, paste0(nm, ".csv"))); q <- T[nzchar(scientific)]
  m <- rbindlist(lapply(seq_len(nrow(q)), function(i) {
    r <- tryCatch(request("https://api.gbif.org/v1/species/match") |> req_url_query(name = q$scientific[i], rank = toupper(q$rank[i]), kingdom = "Animalia") |>
      req_user_agent(UA) |> req_retry(max_tries = 4) |> req_perform() |> resp_body_json(), error = function(e) list())
    data.table(dataset = q$dataset[i], label = q$label[i], scientific = q$scientific[i], rank_asked = q$rank[i], g_key = as.integer(g(r$usageKey)),
               g_accepted_key = as.integer(g(r$acceptedUsageKey, g(r$usageKey))), g_name = g(r$canonicalName, NA_character_), g_rank = g(r$rank, NA_character_),
               g_status = g(r$status, NA_character_), g_match = g(r$matchType, NA_character_), g_conf = as.numeric(g(r$confidence)),
               g_class = g(r$class, NA_character_), g_order = g(r$order, NA_character_), g_family = g(r$family, NA_character_)) }))
  fwrite(m, file.path(REF, paste0(nm, "_gbif.csv")))
  ok <- m$g_match %in% c("EXACT", "FUZZY") & !is.na(m$g_key)
  say("TAXA %s labels to the GBIF Backbone: %d of %d matched (%.1f%%); match types %s; statuses %s", nm, sum(ok), nrow(m), 100 * mean(ok), tab(m$g_match), tab(m$g_status))
  odd <- m[!ok | g_status != "ACCEPTED" | toupper(rank_asked) != g_rank]
  if (nrow(odd)) print(odd[, .(dataset, label, scientific, g_name, g_rank, g_status, g_match, g_accepted_key)]) }
}

## ---------------------------------------------------------------- the item table
if (verb == "build") {
  S <- fread(file.path(M, "species_plan.csv"))
  xi <- ii <- ei <- ci <- NULL; he <- hk <- character(); have <- function(f) file.exists(file.path(M, f))
  ## Xeno-canto through GBIF
  ## the wider unlabelled pool (South Asia outside the strip, names hidden) joins from its own list when present
  if (have("xc_get.csv")) { X <- rbindlist(list(fread(file.path(M, "xc_get.csv")), if (have("xc_more_get.csv")) fread(file.path(M, "xc_more_get.csv"))), fill = TRUE)
  X <- X[!duplicated(xc)]; X[, xid := gsub("[^A-Za-z0-9]", "", xc)]
  xi <- X[, .(item_id = paste0("xc:", xid), obs_id = paste0("xc:", xid), modality = "sound", source = "xeno-canto",
              file = file.path(RAW, "xc", paste0(xid, fifelse(grepl("wav", tolower(format)) | grepl("\\.wav$", tolower(url)), ".wav", ".mp3"))), label = fifelse(role == "unlabelled", NA_character_, species), label_hidden = species,
              label_key = as.integer(speciesKey), role, stratum, u = grp_u(recordist), group = paste0("rec:", recordist),
              lat = as.numeric(lat), lon = as.numeric(lon), date = substr(as.character(date), 1, 10), year = as.integer(year), month = as.integer(month),
              elev_m = num1(elev), country = as.character(country), quality = as.numeric(rating), licence = as.character(licence), rightsholder = recordist, url)] }
  ## iNaturalist: one item per sound and per photo, both under the observation
  if (have("inat_get.csv")) { N <- fread(file.path(M, "inat_get.csv"))
  N <- merge(N, S[, .(inat_id, plan_key = speciesKey, plan_species = species)], by = "inat_id", all.x = TRUE)
  mk_in <- function(d, snd) d[, .(item_id = paste0("in:", obs, if (snd) ":snd" else ":img"), obs_id = paste0("in:", obs), modality = if (snd) "sound" else "picture",
      source = "inaturalist", file = file.path(RAW, if (snd) "inat_snd" else "inat_img", paste0(obs, ".", ext_of(if (snd) snd_url else ph_url))),
      label = plan_species, label_hidden = plan_species, label_key = as.integer(plan_key), role, stratum, u = grp_u(observer), group = paste0("obs:", observer),
      lat = as.numeric(lat), lon = as.numeric(lon), date = substr(as.character(date), 1, 10), year = as.integer(substr(date, 1, 4)), month = as.integer(substr(date, 6, 7)),
      elev_m = NA_real_, country = NA_character_, quality = NA_real_, licence = if (snd) snd_lic else ph_lic, rightsholder = if (snd) snd_by else ph_by,
      url = if (snd) snd_url else ph_url, inat_set = set, inat_name = name, obscured = as.logical(obscured))]
  ii <- rbind(mk_in(N[!is.na(snd_url) & nzchar(snd_url)], TRUE), mk_in(N[!is.na(ph_url) & nzchar(ph_url)], FALSE)) }
  ## ESC-50, with each clip's own source licence and author from its LICENSE file
  E <- fread(file.path(RAW, "esc50", "ESC-50-master", "meta", "esc50.csv"))
  LIC <- readLines(file.path(RAW, "esc50", "ESC-50-master", "LICENSE"), warn = FALSE, encoding = "UTF-8")
  rx <- "^- \\[([0-9]-[0-9]+-[A-Z])\\.ogg\\]:\\s*clip derived from (.*) \\((https?://[^)]*)\\) by (.*) \\[([^]]+)\\]\\s*$"
  h <- grepl(rx, LIC)
  el <- data.table(k = sub(rx, "\\1", LIC[h]), src_url = sub(rx, "\\3", LIC[h]), author = sub(rx, "\\4", LIC[h]), clip_lic = sub(rx, "\\5", LIC[h]))
  E[, k := paste(fold, src_file, take, sep = "-")]; E <- merge(E, el[!duplicated(k)], by = "k", all.x = TRUE)
  ei <- E[, .(item_id = paste0("esc:", sub("\\.wav$", "", filename)), obs_id = paste0("esc:", sub("\\.wav$", "", filename)), modality = "sound", source = "esc50",
              file = file.path(RAW, "esc50", "ESC-50-master", "audio", filename), label = category, label_hidden = category, label_key = NA_integer_,
              role = fcase(category %in% NOISE, "noise", category %in% BIO, "unfamiliar_bio", category %in% POSS, "possibly_known", default = "unused"),
              stratum = "esc50", u = NA_real_, group = paste0("esc:", src_file), lat = NA_real_, lon = NA_real_, date = NA_character_, year = NA_integer_,
              month = NA_integer_, elev_m = NA_real_, country = NA_character_, quality = NA_real_,
              licence = paste0("CC BY-NC 3.0 (ESC-50); source clip ", fcoalesce(clip_lic, "not listed")), rightsholder = author, url = src_url, esc_fold = fold)]
  ef <- file.path(REF, "esc50_taxa_gbif.csv")              # animal classes get their GBIF key as taxon_key only: they are not named classes of any head
  if (file.exists(ef)) ei <- merge(ei, fread(ef)[!duplicated(label), .(label, taxon_key = as.integer(g_accepted_key))], by = "label", all.x = TRUE, sort = FALSE)
  ## camera traps (LILA), labels mapped to the GBIF Backbone by the taxa step
  if (have("cam_get.csv")) { C <- fread(file.path(M, "cam_get.csv"), colClasses = list(character = "image_id"))
  K <- fread(file.path(M, "cam_kruger.csv"), select = c("image_id", "location", "datetime", "seq_id"), colClasses = list(character = c("image_id", "location")))
  C <- merge(C, K[!duplicated(image_id)], by = "image_id", all.x = TRUE)
  T <- fread(file.path(REF, "camera_taxa.csv")); C <- merge(C, T[, .(dataset, label, rank, role_hint)], by = c("dataset", "label"), all.x = TRUE)
  gf <- file.path(REF, "camera_taxa_gbif.csv")
  if (file.exists(gf)) C <- merge(C, fread(gf)[, .(dataset, label, g_key = g_accepted_key)], by = c("dataset", "label"), all.x = TRUE) else C[, g_key := NA_integer_]
  ## held-out camera classes: species rank only, never a species known in another modality, drawn with the seed
  known_keys <- S[role == "known", speciesKey]
  cnt <- C[rank == "species" & !(g_key %in% known_keys), .N, by = .(dataset, label)]
  set.seed(SEED); he <- sort(cnt[dataset == "ena24" & N >= 150, label]); he <- if (length(he)) sample(he, min(3, length(he))) else character()
  set.seed(SEED); hk <- sort(cnt[dataset == "kruger" & N >= 10, label]); hk <- if (length(hk)) sample(hk, min(5, length(hk))) else character()
  C[, role := fcase(role_hint == "empty", "empty", role_hint == "false_trigger", "false_trigger", role_hint == "excluded", "excluded",
                     (dataset == "ena24" & label %in% he) | (dataset == "kruger" & label %in% hk), "heldout", default = "known")]
  dg <- file.path(M, "ena24_groups.csv")                       # written by the picture step: near-duplicate groups by embedding cosine
  if (file.exists(dg)) C <- merge(C, fread(dg, colClasses = list(character = "image_id"))[, .(image_id, dup = as.character(dup_group))], by = "image_id", all.x = TRUE) else C[, dup := NA_character_]
  C[, group := fifelse(dataset == "kruger", paste0("site:", location), fifelse(is.na(dup), NA_character_, paste0("dup:", dup)))]
  ci <- C[, .(item_id = paste0(fifelse(dataset == "ena24", "ena:", "kru:"), image_id), obs_id = fifelse(dataset == "kruger", paste0("kru:", seq_id), paste0("ena:", image_id)),
              modality = "picture", source = dataset, file = local, label, label_hidden = label, label_key = as.integer(g_key), role, stratum = dataset,
              u = fifelse(is.na(group), NA_real_, grp_u(group)), group, lat = NA_real_, lon = NA_real_, date = substr(as.character(datetime), 1, 10),
              year = as.integer(substr(datetime, 1, 4)), month = as.integer(substr(datetime, 6, 7)), elev_m = NA_real_, country = fifelse(dataset == "kruger", "ZA", NA_character_),
              quality = NA_real_, licence = "CDLA-Permissive-1.0",
              rightsholder = fifelse(dataset == "ena24", "Yousif, Kays and He, University of Missouri (ENA24-detection, LILA)", "Snapshot Safari, Snapshot Kruger season 1 (LILA)"), url)] }
  I <- rbind(xi, ii, ei, ci, fill = TRUE)
  if (!"taxon_key" %in% names(I)) I[, taxon_key := NA_integer_]
  I[is.na(taxon_key), taxon_key := label_key]
  ## inside the Western Ghats strip, by the point; known species never learn from the strip (plan 1.2)
  I[, wg := FALSE]; has <- which(!is.na(I$lat) & !is.na(I$lon))
  if (length(has)) { pts <- sf::st_as_sf(I[has, .(lon, lat)], coords = c("lon", "lat"), crs = 4326); poly <- sf::st_as_sfc(WG_WKT, crs = 4326)
    set(I, has, "wg", lengths(sf::st_within(pts, poly)) > 0) }
  I[source == "inaturalist" & role == "known" & wg == TRUE, `:=`(role = "unlabelled", label = NA_character_, stratum = "western_ghats")]
  ## ESC-50 clips with digital silence in 5% or more of their frames are left out (plan 1.4)
  I[, why_out := NA_character_]
  af <- file.path(DATA, "feats", "audio", "audio_rows.csv")
  if (file.exists(af)) { A <- fread(af, select = c("item_id", "silent_share")); I <- merge(I, A[!duplicated(item_id)], by = "item_id", all.x = TRUE, sort = FALSE)
    I[source == "esc50" & !is.na(silent_share) & silent_share >= 0.05, `:=`(role = "excluded", why_out = "digital silence in 5% or more of frames")] }
  ## one recording, one outing or one person never sits in two splits (plan 2.1): groups that share a file's bytes, one species on the same day at the same place (0.01 degree),
  ## or one name written two ways (letters and digits only, 5 or more) become one set that takes the split of its first name (UTF-8 byte order);
  ## extra copies of the same bytes are left out, the first copy kept
  join_sets <- function(a, b) { lab <- unique(c(a, b)); lab <- setNames(lab, lab)
    for (i in seq_along(a)) { la <- lab[[a[i]]]; lb <- lab[[b[i]]]; if (la != lb) { two <- c(la, lb); lab[lab %in% two] <- two[order(enc2utf8(two), method = "radix")[1]] } }; lab }
  I[, md5 := NA_character_]; mf <- file.path(DATA, "manifest.csv")
  if (file.exists(mf)) { m <- read_manifest(mf)[ok == TRUE & !is.na(md5) & nzchar(md5)][!duplicated(file, fromLast = TRUE)]; I[m, on = "file", md5 := i.md5] }
  I[, group_own := group]; W <- I[source %in% c("xeno-canto", "inaturalist") & !is.na(group)]
  W[, sess := fifelse(is.na(date) | is.na(lat) | is.na(lon) | is.na(label_hidden), NA_character_, paste(label_hidden, date, round(lat, 2), round(lon, 2)))]
  W[, nm := gsub("[^a-z0-9]", "", tolower(sub("^(rec|obs):", "", group)))]          # one person under two spellings, as "Stephen Matthews" and "stephenmatthews"
  lk <- rbind(W[!is.na(sess), .(g = unique(group)), by = .(k = sess)], W[!is.na(md5), .(g = unique(group)), by = .(k = md5)],
              W[nchar(nm) >= 5, .(g = unique(group)), by = .(k = paste0("name:", nm))])[, if (.N > 1) .(a = g[-.N], b = g[-1]), by = k]
  if (nrow(lk)) { st <- join_sets(lk$a, lk$b); jn <- I$source %in% c("xeno-canto", "inaturalist") & I$group %in% names(st)
    I[jn, group := st[group]]; I[jn, u := grp_u(sub("^(rec|obs):", "", group))] }
  dd <- I[!is.na(md5) & !(role %in% c("unused", "excluded"))][order(match(source, c("xeno-canto", "inaturalist", "esc50", "ena24", "kruger")), item_id), .(item_id, keep = item_id[1]), by = md5][item_id != keep]
  if (nrow(dd)) I[dd, on = "item_id", `:=`(role = "excluded", why_out = paste("same bytes as", i.keep))]
  fwrite(I[!is.na(group) & group != group_own, .(items = .N), by = .(set = group, group = group_own)], file.path(OUT, "audit_joined_groups.csv"))
  say("JOINED %d links (shared bytes, a same-day, same-place outing of one species, or one name written two ways) into %d sets; %d items take their set's split; %d extra copies of the same bytes left out",
      nrow(lk), if (nrow(lk)) uniqueN(st) else 0L, sum(I$group != I$group_own, na.rm = TRUE), nrow(dd))
  I[, split := fcase(role == "heldout", "heldout", source == "esc50", c("train", "train", "val", "cal", "test")[esc_fold], !is.na(u), split4(u), default = "pending")]
  ## a source recording that ESC-50 put in two folds would sit in two splits: its clips are left out (plan 2.1)
  two <- I[source == "esc50", .(k = uniqueN(split)), by = group][k > 1, group]
  I[source == "esc50" & group %in% two, `:=`(role = "excluded", why_out = "source recording in two ESC-50 folds")]
  I[, on_disk := file.exists(file)]
  fwrite(I, file.path(OUT, "items.csv"))
  writeLines(c(paste("ena24", he), paste("kruger", hk)), file.path(OUT, "heldout_camera_classes.txt"))
  say("ITEMS %d: %s", nrow(I), tab(paste(I$source, I$modality)))
  say("  roles %s", tab(I$role)); say("  splits %s", tab(I$split))
  say("  held-out camera classes: ENA24 %s; Kruger %s", paste(he, collapse = ", "), paste(hk, collapse = ", "))
  say("  on disk %d of %d; inside the Western Ghats strip %d; continents of the sound records %s", sum(I$on_disk), nrow(I), sum(I$wg), if (exists("X")) tab(X$continent) else "none yet")
}

## ---------------------------------------------------------------- the leak check (no group across splits, no held-out label in training)
if (verb == "check") {
  I <- fread(file.path(OUT, "items.csv")); U <- I[!(role %in% c("unused", "excluded"))]
  tr <- unique(na.omit(U[split %in% c("train", "val"), group])); ca <- unique(na.omit(U[split == "cal", group])); te <- unique(na.omit(U[split == "test", group]))
  tn <- unique(na.omit(U[split == "train", group])); va <- unique(na.omit(U[split == "val", group])); s0 <- length(intersect(tn, va))
  s1 <- length(intersect(tr, te)); s2 <- length(intersect(ca, te)); s3 <- length(intersect(tr, ca))
  shared <- unique(c(intersect(tn, va), intersect(tr, te), intersect(ca, te), intersect(tr, ca)))
  if (length(shared)) print(U[group %in% shared, .(n = .N, splits = paste(sort(unique(split)), collapse = " "), labels = paste(unique(label), collapse = "; "),
                                                   items = paste(head(item_id, 6), collapse = " ")), by = .(source, group)])
  hkey <- unique(na.omit(U[role == "heldout", label_key])); hlab <- unique(U[role == "heldout", paste(source, label)])
  fit <- U[split %in% c("train", "val", "cal")]
  l1 <- fit[label_key %in% hkey]; l2 <- fit[paste(source, label) %in% hlab]
  l3 <- U[role == "unlabelled" & label_key %in% hkey]
  pend <- sum(U$split == "pending")
  say("CHECK groups shared: train with val %d, train/val with test %d, calibration with test %d, train/val with calibration %d", s0, s1, s2, s3)
  say("CHECK held-out species %d (keys) and camera classes in train, val or calibration: %d items by key, %d by label; in the unlabelled pool: %d", length(hkey), nrow(l1), nrow(l2), nrow(l3))
  say("CHECK items still waiting for a split: %d (%s)", pend, tab(U[split == "pending", source]))
  same <- if ("md5" %in% names(U)) U[!is.na(md5) & nzchar(as.character(md5)), .N, by = md5][N > 1] else data.table()
  say("CHECK file contents used twice (same bytes): %d", nrow(same))
  say(if (s0 + s1 + s2 + s3 + nrow(l1) + nrow(l2) + nrow(l3) + nrow(same) == 0) "CHECK PASS: 0 shared groups, 0 held-out leaks, 0 repeated contents" else "CHECK FAIL")
}

## ---------------------------------------------------------------- audit: missing fields, duplicates, label reconciliation
if (verb == "audit") {
  I <- fread(file.path(OUT, "items.csv"))
  cols <- c("label", "label_key", "group", "lat", "lon", "date", "elev_m", "quality", "licence", "rightsholder", "url")
  miss <- I[, lapply(.SD, function(v) sum(is.na(v) | (is.character(v) & !nzchar(v)))), by = source, .SDcols = cols]
  fwrite(miss, file.path(OUT, "audit_missing.csv"))
  dup_id <- I[duplicated(item_id)]
  mf <- file.path(DATA, "manifest.csv"); md <- data.table()
  if (file.exists(mf)) { m <- read_manifest(mf); m <- m[ok == TRUE & !is.na(md5) & nzchar(md5)][!duplicated(file, fromLast = TRUE)]
    md <- m[, .(n = .N, files = paste(basename(file), collapse = " ")), by = md5][n > 1] }
  rec <- I[source == "inaturalist" & !is.na(inat_name) & inat_name != label, .N, by = .(inat_name, label)]
  fwrite(rec, file.path(OUT, "audit_names_reconciled.csv")); fwrite(md, file.path(OUT, "audit_same_content.csv"))
  say("AUDIT missing values by source written (%s)", file.path(OUT, "audit_missing.csv")); print(miss)
  say("AUDIT duplicate item keys %d; files with the same content hash %d groups; iNaturalist names merged into the GBIF Backbone name %d pairs", nrow(dup_id), nrow(md), nrow(rec))
  if (nrow(rec)) print(rec)
}

## ---------------------------------------------------------------- ready: items whose file is whole on disk (a pulled file counts once the manifest holds it at the same size)
if (verb == "ready") {
  I <- fread(file.path(OUT, "items.csv")); np <- function(p) tolower(normalizePath(p, winslash = "/", mustWork = FALSE))
  mf <- file.path(DATA, "manifest.csv")
  Mf <- read_manifest(mf)[ok == TRUE][, file := np(file)][, .(bytes = bytes[.N]), by = file]
  I[, f_ := np(file)][, sz_ := file.size(file)]
  pulled <- I$source %in% c("xeno-canto", "inaturalist")
  I[, ready := !is.na(sz_) & (!pulled | (f_ %in% Mf$file & sz_ == Mf$bytes[match(f_, Mf$file)]))]
  out <- kv("out", file.path(OUT, "items_ready.csv")); R <- I[ready == TRUE]; R[, c("f_", "sz_", "ready") := NULL]; fwrite(R, out)
  say("READY %d of %d items whole on disk: %s -> %s", nrow(R), nrow(I), tab(paste(R$source, R$modality)), out)
}

## ---------------------------------------------------------------- the self-supervised pool (plan 2.5): sound items of the training and validation splits; held-out species and left-out items never in it
if (verb == "pool") {
  I <- fread(file.path(OUT, "items.csv"))[modality == "sound" & split %in% c("train", "val") & !(role %in% c("heldout", "excluded", "unused"))]
  wf <- file.path(DATA, "feats", "audio", "audio_rows.csv")
  if (file.exists(wf)) I <- merge(I, fread(wf, select = c("item_id", "n_win")), by = "item_id", all.x = TRUE) else I[, n_win := NA_integer_]
  print(I[, .(items = .N, read = sum(!is.na(n_win)), windows = sum(n_win, na.rm = TRUE)), by = .(role, source)][order(role, source)])
  u <- I[role == "unlabelled"]; w_all <- sum(I$n_win, na.rm = TRUE); w_u <- sum(u$n_win, na.rm = TRUE)
  say("POOL %d sound items, %d of them unlabelled (%.1f%%); windows read so far %d, %d of them unlabelled (%.1f%%)",
      nrow(I), nrow(u), 100 * nrow(u) / max(1, nrow(I)), w_all, w_u, 100 * w_u / max(1, w_all))
}
