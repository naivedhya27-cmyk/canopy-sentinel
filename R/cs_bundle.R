## cs_bundle.R - Canopy Sentinel app bundle: packs one frozen run into app/ (every observation with its verdict, answer, queue rank, reasons and cluster; the species, trend, cluster and evidence tables, each number with its source log; short sound clips with spectrograms and picture thumbnails for a stratified sample; the live models and the two library files the live path sources), and serves the app
## Use: Rscript R/cs_bundle.R build fused=<tag> [queue=<tag>] [clusters=<tag>] [camera=<camera preds tag>] | media [n=500] [seed=2026] | serve [port=8080] | status   [data=<dir>]
## Not: app/app.R - that shows what this packs; cs_eval.R, cs_triage.R and cs_trends.R compute every number, this only copies them beside their sources
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); M <- file.path(DATA, "meta"); PR <- file.path(DATA, "preds"); MD <- file.path(DATA, "models")
LG <- file.path(ROOT, "logs"); APP <- file.path(ROOT, "app"); AD <- file.path(APP, "data"); AM <- file.path(APP, "models"); WM <- file.path(APP, "www", "media")
for (d in c(AD, AM, WM)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
## the clips, spectrograms and pictures are changed from the originals (CC 4.0 section 3(a)(1)(B), CDLA-Permissive 1.0 section 3.1(b)), so the media folder says so wherever it goes
notice <- function() writeLines(c("Canopy Sentinel media", "", "The sound clips here are cut from the original recordings, each spectrogram is drawn from its clip, and the pictures and camera-trap frames are resized from the originals.",
  "Each item's rights holder, licence and source page are in app/data/obs.csv (columns rightsholder, licence_name, licence_url and page_url) and are shown beside the item in the app.",
  "Each licence's whole text is kept in the repository's licences folder, and docs/LICENCES.md lists them."), file.path(WM, "NOTICE.txt"))
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
safe <- function(x) gsub("[^A-Za-z0-9_-]+", "_", x)
## character columns from fread: an empty cell is a missing value (a photo-only observation has no sound item, and an empty id must never join to an item)
chr <- function(D, cols) { for (c in intersect(cols, names(D))) { v <- as.character(D[[c]]); v[!is.na(v) & !nzchar(v)] <- NA_character_; set(D, j = c, value = v) }; D }
page_of <- function(source, s_item, p_item, obs_id) fcase(source == "xeno-canto", paste0("https://xeno-canto.org/", sub("^xc:XC", "", s_item)),
  source == "inaturalist", paste0("https://www.inaturalist.org/observations/", sub("^in:", "", obs_id)), source == "esc50", "https://doi.org/10.1145/2733373.2806390",
  source == "ena24", "https://lila.science/datasets/ena24detection", source == "kruger", "https://lila.science/datasets/snapshot-kruger", default = NA_character_)

if (verb == "build") {
  ftag <- kv("fused"); if (is.null(ftag)) stop("give fused=<fused tag>"); qtag <- kv("queue", ""); ctag <- kv("clusters", ""); mtag <- kv("camera", "")
  source(file.path(here, "cs_lib.R"))   # cs_lic_name and cs_lic_url for the credit beside every observation
  I <- fread(file.path(DATA, "items", "items.csv"))
  F <- chr(fread(file.path(PR, paste0(ftag, ".csv"))), c("s_item", "p_item", "top"))
  ## audit trail: each answer carries the frozen output it came from and when that output was written
  when <- function(tag) format(file.mtime(file.path(PR, paste0(tag, ".csv"))), "%Y-%m-%d %H:%M:%S")
  O <- F[, .(obs_id, s_item, p_item, source, split, role, verdict, top, p_top = round(p_top, 4), n_plausible, model = ftag, scored = when(ftag))]
  if (nzchar(mtag)) { Cm <- chr(fread(file.path(PR, paste0(mtag, ".csv"))), "top"); ci <- I[match(Cm$item_id, item_id)]
    O <- rbind(O, data.table(obs_id = Cm$item_id, s_item = NA_character_, p_item = Cm$item_id, source = ci$source, split = ci$split, role = ci$role, verdict = Cm$verdict,
                             top = Cm$top, p_top = round(Cm$p_top, 4), n_plausible = Cm$n_plausible, model = mtag, scored = when(mtag))) }
  it <- I[match(fcoalesce(O$s_item, O$p_item), item_id)]
  O[, `:=`(date = it$date, country = it$country, rightsholder = it$rightsholder, licence = it$licence, licence_name = cs_lic_name(it$licence), licence_url = cs_lic_url(it$licence),
           lat = it$lat, lon = it$lon, page_url = page_of(source, s_item, p_item, obs_id),
           label = it$label)]
  ## the input hash: the recording's stored MD5, else the picture's; an item with none stored (clips unpacked from one archive) gets its own file's MD5 here, so every answer names the exact bytes it came from
  ip <- I[match(O$p_item, item_id)]; hs <- function(m) { m <- as.character(m); m[!is.na(m) & !nzchar(m)] <- NA_character_; m }
  fh <- function(f) vapply(f, function(x) if (!is.na(x) && file.exists(x)) digest::digest(file = x, algo = "md5") else NA_character_, "", USE.NAMES = FALSE)
  O[, md5 := fcoalesce(hs(it$md5), hs(ip$md5))]; nm <- which(is.na(O$md5)); if (length(nm)) O[nm, md5 := fcoalesce(fh(it$file[nm]), fh(ip$file[nm]))]
  ## the game's answer: the name the recordist or observer gave, for field recordings the gate did not place; its group is the archive's family
  X <- fread(file.path(M, "xc_meta.csv"), select = c("xc", "speciesKey", "species", "vernacular", "family"))[, item := paste0("xc:", gsub("[^A-Za-z0-9]", "", xc))]
  O[, answer := fifelse(role %in% c("heldout", "unlabelled", "unfamiliar_bio") & source == "xeno-canto", fcoalesce(fifelse(nzchar(it$label_hidden), it$label_hidden, NA_character_), it$label), NA_character_)]
  O[, answer_group := X$family[match(s_item, X$item)]][is.na(answer), answer_group := NA_character_]
  if (nzchar(qtag)) { Q <- chr(fread(file.path(PR, paste0(qtag, ".csv"))), c("reason1", "reason2", "reason3")); O <- merge(O, Q[, .(obs_id, queue = round(score, 6), reason1, reason2, reason3)], by = "obs_id", all.x = TRUE) }
  else O[, `:=`(queue = NA_real_, reason1 = NA_character_, reason2 = NA_character_, reason3 = NA_character_)]
  if (nzchar(ctag)) { C <- fread(file.path(PR, paste0(ctag, ".csv"))); O <- merge(O, C[, .(obs_id, cluster, ux, uy)], by = "obs_id", all.x = TRUE)
    CL <- O[!is.na(cluster) & cluster > 0, .(size = .N, nearest_known = names(sort(table(top), decreasing = TRUE))[1]), by = cluster][order(-size)]; fwrite(CL, file.path(AD, "clusters.csv")) }
  else O[, `:=`(cluster = NA_integer_, ux = NA_real_, uy = NA_real_)]
  ## threatened species' points rounded before anything is written (R/cs_protect.R, after GBIF's guidance), so the public bundle never holds them finer than 10 km
  source(file.path(here, "cs_protect.R")); O <- cs_protect_obs(O, cs_protect_cats(DATA))
  ## the last build's obs.csv is kept in data/bundle_prev and every changed cell is counted by column, so a rebuild shows exactly what it changed
  of <- file.path(AD, "obs.csv")
  if (file.exists(of)) { bk <- file.path(DATA, "bundle_prev"); dir.create(bk, showWarnings = FALSE); file.copy(of, file.path(bk, "obs.csv"), overwrite = TRUE)
    P0 <- fread(of, colClasses = "character"); fwrite(O, of); P1 <- fread(of, colClasses = "character")
    dif <- function(a, b) sum(xor(is.na(a), is.na(b)) | (!is.na(a) & !is.na(b) & a != b))
    if (nrow(P0) == nrow(P1) && identical(P0$obs_id, P1$obs_id)) { ch <- vapply(intersect(names(P0), names(P1)), function(c) dif(P0[[c]], P1[[c]]), 0L); ch <- ch[ch > 0]
      say("  obs.csv against the last build (kept in %s): %d rows; changed cells by column: %s", bk, nrow(P1), if (length(ch)) paste(sprintf("%s %d", names(ch), ch), collapse = ", ") else "none")
    } else say("  obs.csv against the last build (kept in %s): %d rows before, %d now", bk, nrow(P0), nrow(P1))
  } else fwrite(O, of)
  notice()
  ## species: common name from the archive, test recall and F1 from the single logged test read when it exists
  cls <- readLines(file.path(PR, paste0(ftag, "_classes.txt")))
  SP <- data.table(species = cls, common = X$vernacular[match(cls, X$species)])
  tf <- file.path(LG, paste0("test_", ftag, "_species.csv")); if (file.exists(tf)) { T1 <- fread(tf); SP <- merge(SP, T1[, .(species, test_recall = recall, test_f1 = f1, n_test)], by = "species", all.x = TRUE) }
  fwrite(SP, file.path(AD, "species.csv"))
  ## evidence: every test row with its bar and the log it came from
  ev <- list(); addf <- function(f, src) if (file.exists(f)) { D <- fread(f); if (all(c("metric", "est") %in% names(D))) ev[[length(ev) + 1]] <<- D[, .(metric, est, lo = if ("lo" %in% names(D)) lo else NA_real_, hi = if ("hi" %in% names(D)) hi else NA_real_, bar, pass, source = src)] }
  addf(file.path(LG, paste0("test_", ftag, ".csv")), paste0("logs/test_", ftag, ".csv")); if (nzchar(qtag)) addf(file.path(LG, paste0("test_", qtag, ".csv")), paste0("logs/test_", qtag, ".csv"))
  if (nzchar(mtag)) addf(file.path(LG, paste0("test_", mtag, ".csv")), paste0("logs/test_", mtag, ".csv"))
  for (f in c("test_temporal.csv", "test_geo.csv")) addf(file.path(LG, f), file.path("logs", f))
  ## the animal finder's one test read: box AP and the empty-frame AUROC, from its log
  de <- file.path(LG, "dets_eval.csv"); if (file.exists(de)) { Dd <- fread(de)[split == "test" & !is.na(box_ap50)]
    ## its 95% intervals come from R/cs_dets.R eval ci=yes (logs/dets_eval_ci.csv), kept only where the recomputation gave the logged estimate again
    m2 <- c("animal finder, box AP at IoU 0.5", "Kruger frames with no animal told apart from frames with one, AUROC")
    cf <- file.path(LG, "dets_eval_ci.csv"); DC <- if (file.exists(cf)) fread(cf)[split == "test" & same %in% TRUE] else data.table(metric = character(), lo = numeric(), hi = numeric())
    cv <- function(k) vapply(m2, function(m) { r <- DC[metric == m]; if (nrow(r)) as.numeric(r[[k]][nrow(r)]) else NA_real_ }, 0, USE.NAMES = FALSE)
    if (nrow(Dd)) { d <- Dd[.N]; ev[[length(ev) + 1]] <- data.table(metric = paste(m2, "(test frames)"),
                                                                     est = c(d$box_ap50, d$kruger_empty_auroc), lo = cv("lo"), hi = cv("hi"), bar = c(">= 0.50", ""), pass = c(d$box_ap50 >= 0.50, NA), source = "logs/dets_eval.csv") } }
  ## the habitat forest's one test read is logged per species: its mean AUC with a 95% interval from resampling the species
  hf <- file.path(LG, "habitat_test.csv"); if (file.exists(hf)) { H <- fread(hf)[is.finite(test_auc)]; set.seed(2026); bs <- replicate(1000, mean(sample(H$test_auc, nrow(H), replace = TRUE)))
    ev[[length(ev) + 1]] <- data.table(metric = sprintf("habitat model AUC on held-out records (mean of %d species)", nrow(H)), est = mean(H$test_auc), lo = quantile(bs, 0.025, names = FALSE), hi = quantile(bs, 0.975, names = FALSE), bar = ">= 0.80", pass = mean(H$test_auc) >= 0.80, source = "logs/habitat_test.csv") }
  MET <- if (length(ev)) rbindlist(ev, fill = TRUE) else data.table(metric = character(), est = numeric(), lo = numeric(), hi = numeric(), bar = character(), pass = logical(), source = character())
  fwrite(MET, file.path(AD, "metrics.csv"))
  ## trends
  ## trends: each species' tests, every family of tests with its false-alarm rule and corrected count, the monthly activity series and the diversity and day-night tables
  TD <- file.path(DATA, "trends"); tr <- list(); fam <- list()
  famrow <- function(family, x, rule, alarms) data.table(family = family, tests = nrow(x), `alarm rule (false alarms when nothing is there)` = rule, alarms = alarms,
    `corrected` = if ("p_holm" %in% names(x)) sprintf("%d below 0.05 after Holm", sum(x$p_holm < 0.05, na.rm = TRUE)) else if ("q_bh" %in% names(x)) sprintf("%d below 0.05 after Benjamini-Hochberg", sum(x$q_bh < 0.05, na.rm = TRUE)) else "")
  if (file.exists(file.path(TD, "cusum.csv"))) { cu <- fread(file.path(TD, "cusum.csv")); cu[, change_month := as.character(change_month)]
    tr[[1]] <- cu[, .(species, test = paste0("CUSUM change point", fifelse(is.na(change_month) | !nzchar(change_month), "", paste0(" from ", change_month))), stat, p, p_holm)]
    fam[[1]] <- famrow("CUSUM change point in monthly activity, per species", cu, "above the 95th percentile of its own permuted series: 5% per series", sum(cu$flagged)) }
  if (file.exists(file.path(TD, "mann_kendall.csv"))) { mk <- fread(file.path(TD, "mann_kendall.csv")); tr[[2]] <- mk[, .(species, test = "Mann-Kendall trend (Kendall tau)", stat = tau, p, p_holm)]
    fam[[2]] <- famrow("Mann-Kendall trend in yearly activity, per species", mk, "p below 0.05: 5% per test", sum(mk$p < 0.05)) }
  if (file.exists(file.path(TD, "diversity_cells.csv"))) { dc <- fread(file.path(TD, "diversity_cells.csv"))
    fam[[3]] <- famrow("Unusual richness in a 1-degree cell and month", dc[, intersect(c("cell", "month", "outside", "q_bh"), names(dc)), with = FALSE], "outside the 95% band of month-shuffled records: 5% per cell-month", sum(dc$outside, na.rm = TRUE)) }
  if (file.exists(file.path(TD, "diversity_corr.csv"))) { dv <- fread(file.path(TD, "diversity_corr.csv")); fwrite(dv, file.path(AD, "diversity.csv"))
    fam[[4]] <- famrow("Rarefied richness against elevation and climate", dv, "permutation p below 0.05: 5% per test", sum(dv$p < 0.05)) }
  if (file.exists(file.path(TD, "kruger_diel.csv"))) { dl <- fread(file.path(TD, "kruger_diel.csv")); fwrite(dl, file.path(AD, "diel.csv"))
    fam[[5]] <- famrow("Day-night activity (Rayleigh), per camera-trap species", dl, "p below 0.05: 5% per test", sum(dl$p < 0.05)) }
  if (length(tr)) fwrite(rbindlist(tr), file.path(AD, "trends.csv")); if (length(fam)) fwrite(rbindlist(fam), file.path(AD, "trend_families.csv"))
  if (file.exists(file.path(TD, "monthly.csv"))) { mo <- fread(file.path(TD, "monthly.csv")); fwrite(mo[, intersect(c("species", "year", "month", "n", "all", "share"), names(mo)), with = FALSE], file.path(AD, "monthly.csv")) }
  ## the map's plausibility layer: derived suitability values only (cs_place.R grid); the climate rasters never enter the app
  gf <- file.path(DATA, "items", "place_grid.csv"); if (file.exists(gf)) file.copy(gf, file.path(AD, "grid.csv"), overwrite = TRUE)
  ## live models under fixed names, and the library files the live path sources
  cp <- function(from, to) if (file.exists(from)) file.copy(from, file.path(AM, to), overwrite = TRUE) else FALSE
  stag <- sub("^fused_(.+?)_(nophoto|photo_.+?)(_noplace)?_s[0-9]+$", "\\1", ftag)
  got <- c(sound = cp(file.path(MD, paste0("live_", stag, ".rds")), "live_sound.rds"), fused = cp(file.path(MD, paste0("live_", ftag, ".rds")), "live_fused.rds"),
           camera = if (nzchar(mtag)) cp(file.path(MD, paste0("live_", mtag, ".rds")), "live_camera.rds") else FALSE, habitat = cp(file.path(MD, "habitat_rf.rds"), "habitat_rf.rds"),
           lookup = cp(file.path(MD, "habitat_lookup.rds"), "habitat_lookup.rds"), world = cp(file.path(MD, "habitat_lookup_world.rds"), "habitat_lookup_world.rds"))
  ph <- regmatches(ftag, regexpr("photo_[A-Za-z0-9_]+?_s[0-9]+(?=(_noplace)?_s[0-9]+$)", ftag, perl = TRUE)); if (length(ph)) got["photo"] <- cp(file.path(MD, paste0("live_", ph, ".rds")), "live_photo.rds")
  ## the sound network's own weights (fine-tuned net and head, or the self-supervised net), named as app/infer.R's enc_spec() looks for them
  if (isTRUE(got[["sound"]])) { e <- readRDS(file.path(AM, "live_sound.rds"))$enc; nf <- character()
    if (startsWith(e, "tune:")) { tg <- sub("^tune:", "", e); mf <- file.path(MD, paste0(tg, "_members.csv"))
      ## five networks together (plan 14.2): the members table and every member's net and head
      nf <- if (file.exists(mf)) c(paste0(tg, "_members.csv"), unlist(fread(mf)[, .(net, head)], use.names = FALSE)) else paste0(tg, c("_net.pt", "_head.pt")) }
    if (startsWith(e, "emb:")) { f <- basename(sub("\\.pt$", "", sub("^emb:", "", e))); m <- regmatches(f, regexec("^(.*?)emb_([a-z]+)_(.+)_s([0-9]+)$", f))[[1]]
      if (length(m) == 5 && m[3] == "ssl") nf <- sprintf("%sssl_%s_s%s.pt", m[2], m[4], m[5]) }
    if (length(nf)) { got["sound_net"] <- all(vapply(nf, function(f) isTRUE(cp(file.path(MD, f), f)), TRUE))
      ## networks an earlier build copied and this one does not run leave the app
      old <- setdiff(list.files(AM, "(\\.pt|_members\\.csv)$"), nf); if (length(old)) file.remove(file.path(AM, old)) } }
  file.copy(file.path(here, c("cs_lib.R", "cs_nn.R")), APP, overwrite = TRUE)
  writeLines(c(sprintf("built %s from %s", stamp(), ftag), sprintf("queue %s; clusters %s; camera %s", qtag, ctag, mtag), sprintf("live %s: %s", names(got), got)), file.path(AD, "about.txt"))
  say("BUILD %s: %d observations (%s); %d species; %d evidence rows; live models %s -> %s", ftag, nrow(O), paste(names(table(O$verdict)), table(O$verdict), sep = " ", collapse = ", "), nrow(SP), nrow(MET),
      paste(names(got)[got], collapse = ", "), AD)
}

if (verb == "media") {
  suppressPackageStartupMessages(library(torch)); source(file.path(here, "cs_lib.R")); torch_set_num_threads(1L)
  O <- chr(fread(file.path(AD, "obs.csv")), c("s_item", "p_item", "top", "answer")); I <- fread(file.path(DATA, "items", "items.csv"), select = c("item_id", "file"))
  n <- as.integer(kv("n", "500")); set.seed(as.integer(kv("seed", "2026")))
  pick_n <- function(D, k) if (nrow(D) <= k) D else D[sample(.N, k)]
  snd <- O[!is.na(s_item)]; cam <- O[source %in% c("ena24", "kruger")]
  S <- unique(rbind(pick_n(snd[verdict == "unfamiliar" & source %in% c("xeno-canto", "inaturalist")], round(0.30 * n)),
                    if ("queue" %in% names(snd)) snd[verdict != "noise" & !is.na(queue)][order(-queue)][seq_len(min(.N, round(0.20 * n)))] else NULL,
                    snd[verdict == "known"][, .SD[sample(.N, min(.N, 2))], by = top], pick_n(snd[verdict == "noise"], 10), pick_n(snd[verdict == "ambiguous"], round(0.05 * n)), fill = TRUE), by = "obs_id")
  Cm <- if (nrow(cam)) cam[, .SD[sample(.N, min(.N, ceiling(0.25 * n / uniqueN(cam$verdict))))], by = verdict] else cam
  med <- list(); t0 <- Sys.time()
  for (i in seq_len(nrow(S))) { o <- S[i]; f <- I$file[match(o$s_item, I$item_id)]; if (is.na(f) || !file.exists(f)) next
    r <- tryCatch({ m <- cs_measure(f); st <- max(0, m$win_start_s[1] - 2.5); clip <- file.path(WM, paste0(safe(o$obs_id), ".mp3"))
      av::av_audio_convert(f, clip, channels = 1, sample_rate = 32000L, start_time = st, total_time = 10, verbose = FALSE)
      sp <- cs_spec_png(cs_measure(clip, max_sec = 10), file.path(WM, paste0(safe(o$obs_id), "_spec.png")), width = 900, height = 280)
      data.table(obs_id = o$obs_id, clip = paste0("media/", basename(clip)), spec = paste0("media/", basename(sp))) }, error = function(e) NULL)
    if (!is.null(r)) med[[length(med) + 1]] <- r; if (i %% 50 == 0) say("  sound %d of %d, %.1f min", i, nrow(S), as.numeric(difftime(Sys.time(), t0, units = "mins"))) }
  thumb <- function(f, id) { im <- magick::image_read(f); im <- magick::image_scale(im, "480x"); out <- file.path(WM, paste0(safe(id), ".jpg")); magick::image_write(im, out, format = "jpeg", quality = 80)
    a <- as.integer(magick::image_data(magick::image_scale(im, "64x"), channels = "rgb")); list(file = paste0("media/", basename(out)), colour = mean(abs(a[, , 1] - a[, , 2]) + abs(a[, , 2] - a[, , 3]))) }
  ## camera frames: a thumbnail each; infrared night frames carry no colour, so colour tells night from day where the frame has no clock
  for (i in seq_len(nrow(Cm))) { o <- Cm[i]; f <- I$file[match(o$p_item, I$item_id)]; if (is.na(f) || !file.exists(f)) next
    r <- tryCatch(thumb(f, o$obs_id), error = function(e) NULL); if (!is.null(r)) med[[length(med) + 1]] <- data.table(obs_id = o$obs_id, thumb = r$file, colour = round(r$colour, 2)) }
  ## field photos paired with a picked sound
  P2 <- S[!is.na(p_item)]; for (i in seq_len(nrow(P2))) { o <- P2[i]; f <- I$file[match(o$p_item, I$item_id)]; if (is.na(f) || !file.exists(f)) next
    r <- tryCatch(thumb(f, paste0(o$obs_id, "_ph")), error = function(e) NULL); if (!is.null(r)) med[[length(med) + 1]] <- data.table(obs_id = o$obs_id, thumb = r$file) }
  MED <- rbindlist(med, fill = TRUE)[, lapply(.SD, function(v) v[!is.na(v)][1]), by = obs_id]
  if ("colour" %in% names(MED)) MED[, day_night := fifelse(is.na(colour), NA_character_, fifelse(colour < 6, "night", "day"))]
  fwrite(MED, file.path(AD, "media.csv")); notice()
  say("MEDIA: %d sound clips with spectrograms, %d thumbnails in %.1f min -> %s", sum(!is.na(MED$clip)), sum(!is.na(MED$thumb)), as.numeric(difftime(Sys.time(), t0, units = "mins")), WM)
}

if (verb == "serve") { Sys.setenv(CS_LAYERS = file.path(DATA, "layers")); shiny::runApp(APP, port = as.integer(kv("port", "8080")), launch.browser = FALSE, host = "127.0.0.1") }

if (verb == "status") { for (f in list.files(AD, full.names = TRUE)) say("  %-22s %8.1f KB", basename(f), file.size(f) / 1024); say("  media files: %d", length(list.files(WM))); say("  live models: %s", paste(list.files(AM), collapse = ", ")) }
