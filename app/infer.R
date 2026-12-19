## infer.R - Canopy Sentinel live path for the app: one uploaded recording or picture scored the way the pipeline scores an item (the saved head and its temperature, the conformal gate at 95%, the noise detector) and, when a place and month are given, the habitat prior (from the climate layers when they are on this machine, else from the habitat model's own answers on a grid, R/cs_place.R lookup) joined by the rule the fusion step kept on validation (weighted log-linear pooling or Dempster's rule) with the saved weights, temperature and gate
## Use: source("infer.R", local = TRUE) inside app.R once APP is set; cs_infer(path, ext, lat = NA, lon = NA, month = NA, kind = "photo"|"camera") -> list(verdict, top, p_top, plausible, reasons, spec, secs)
## Not: cs_heads.R and cs_eval.R - those fit the pieces on thousands of items and save them as models/live_*.rds; this only applies them to one file
suppressPackageStartupMessages({ library(data.table); library(torch) })
LIVE <- Sys.getenv("CS_LIVE_DIR", file.path(APP, "models")); LAYERS <- Sys.getenv("CS_LAYERS", "")
source(file.path(APP, "cs_lib.R"), local = TRUE)
ld <- function(f) { p <- file.path(LIVE, f); if (file.exists(p)) readRDS(p) else NULL }
L_SND <- ld("live_sound.rds"); L_PHO <- ld("live_photo.rds"); L_CAM <- ld("live_camera.rds"); L_FUS <- ld("live_fused.rds"); HAB <- ld("habitat_rf.rds")
## the habitat lookups (R/cs_place.R lookup), finest grid first: a fine one over South Asia, a coarser one over the world
LOOKS <- local({ L <- lapply(list.files(LIVE, "^habitat_lookup.*\\.rds$", full.names = TRUE), readRDS)
  L <- lapply(L, function(x) { x$key <- floor((x$lat - x$box[2]) / x$res) * 100000 + floor((x$lon - x$box[1]) / x$res); x }); L[order(vapply(L, function(x) x$res, 0))] })
LOOK <- if (length(LOOKS)) LOOKS[[1]] else NULL
if (file.exists(file.path(APP, "cs_nn.R"))) source(file.path(APP, "cs_nn.R"), local = TRUE)
ALPHA_LIVE <- 0.05

## ------------------------------------------------------------ shared pieces
lin_p <- function(H, x, Tm = 1) { l <- (as.numeric(H$W %*% ((x - H$mu) / H$sd)) + H$b) / Tm; p <- exp(l - max(l)); p / sum(p) }
knn_prep <- function(L) { if (is.null(L)) return(NULL); E <- L$knn$E; mu <- colMeans(E); sdv <- apply(E, 2, sd) + 1e-6
  L$knn$nz <- function(M) { M <- sweep(sweep(M, 2, mu), 2, sdv, "/"); M / sqrt(rowSums(M^2) + 1e-12) }; L$knn$Tn <- L$knn$nz(E); L }
L_SND <- knn_prep(L_SND); L_PHO <- knn_prep(L_PHO); L_CAM <- knn_prep(L_CAM)
knn_d <- function(L, x) { s <- as.numeric(L$knn$Tn %*% t(L$knn$nz(matrix(x, 1))))
  vapply(L$classes, function(c_) { v <- s[L$knn$lab == c_]; kk <- min(L$knn$k, length(v)); if (!kk) NA_real_ else 1 - sort(v, decreasing = TRUE)[kk] }, 0) }
noise_of <- function(L, x, eco = NULL) { N <- L$noise; if (is.null(N) || N$model == "none") return(list(p = 0, thr = Inf))
  xn <- if (isTRUE(N$eco)) c(x, eco) else x
  p <- if (N$model == "logistic") lin_p(N$logistic, xn)[2] else { b <- xgboost::xgb.load.raw(N$boosting); M <- matrix(xn, 1); if (length(N$names) == length(xn)) colnames(M) <- N$names
    predict(b, xgboost::xgb.DMatrix(M)) }
  list(p = as.numeric(p), thr = N$thr) }
qfac1 <- function(x, ref) { ref <- ref[is.finite(ref)]; if (!is.finite(x) || length(ref) < 10) return(0.75); 0.5 + 0.5 * stats::ecdf(ref)(x) }

## ------------------------------------------------------------ encoders, loaded once
enc_spec <- function(enc) {
  if (enc %in% c("hand", "pics")) return(list(kind = enc))
  if (startsWith(enc, "emb:")) { f <- sub("\\.pt$", "", sub("^emb:", "", enc)); m <- regmatches(f, regexec("^(.*?)emb_([a-z]+)_(.+)_s([0-9]+)$", f))[[1]]
    return(list(kind = "emb", from = m[3], bb = m[4], seed = as.integer(m[5]), net = if (m[3] == "ssl") sprintf("%sssl_%s_s%s.pt", m[2], m[4], m[5]) else NULL)) }
  ## five fine-tuned networks answering together (plan 14.2): their files are listed in the members table R/cs_ens.R wrote
  if (startsWith(enc, "tune:") && file.exists(file.path(LIVE, paste0(sub("^tune:", "", enc), "_members.csv")))) { tag <- sub("^tune:", "", enc)
    M <- fread(file.path(LIVE, paste0(tag, "_members.csv"))); m <- regmatches(tag, regexec("^(.*?)tune_(.+)_([a-z]+)_ens([0-9]+)$", tag))[[1]]
    return(list(kind = "tune", ens = TRUE, bb = m[3], from = m[4], nets = M$net, heads = M$head)) }
  if (startsWith(enc, "tune:")) { tag <- sub("^tune:", "", enc); m <- regmatches(tag, regexec("^(.*?)tune_(.+)_([a-z]+)_s([0-9]+)$", tag))[[1]]
    return(list(kind = "tune", bb = m[3], from = m[4], net = paste0(tag, "_net.pt"), head = paste0(tag, "_head.pt"))) }
  stop("unknown encoder ", enc)
}
NETS <- new.env()
snd_net <- function(L) {
  if (!is.null(NETS$snd)) return(NETS$snd); sp <- enc_spec(L$enc)
  if (isTRUE(sp$ens)) { one <- function(nf, hf) { bb <- nn_backbone(sp$bb, pretrained = FALSE); net <- bb$net; net$load_state_dict(torch_load(file.path(LIVE, nf))); net$eval()
      head <- nn_linear(bb$dim, length(L$classes)); head$load_state_dict(torch_load(file.path(LIVE, hf))); head$eval(); list(net = net, head = head) }
    NETS$snd <- list(members = unname(Map(one, sp$nets, sp$heads))); return(NETS$snd) }
  if (sp$kind == "emb" && sp$from == "random") torch_manual_seed(sp$seed)
  ## a saved network (self-supervised or fine-tuned) replaces every weight, so the ImageNet start is fetched only when the encoder is ImageNet itself: nothing is downloaded at answer time
  bb <- nn_backbone(sp$bb, pretrained = is.null(sp$net) && !identical(sp$from, "random")); net <- bb$net
  if (!is.null(sp$net)) net$load_state_dict(torch_load(file.path(LIVE, sp$net)))
  head <- NULL; if (sp$kind == "tune") { head <- nn_linear(bb$dim, length(L$classes)); head$load_state_dict(torch_load(file.path(LIVE, sp$head))); head$eval() }
  net$eval(); NETS$snd <- list(net = net, head = head); NETS$snd }
pic_net <- function() {
  if (!is.null(NETS$pic)) return(NETS$pic)
  m <- torchvision::model_convnext_tiny_22k(pretrained = TRUE); m$head <- nn_identity(); m$eval(); NETS$pic <- m; m }
det_net <- function() { if (!is.null(NETS$det)) return(NETS$det); m <- torchvision::model_rfdetr_base(pretrained = TRUE); m$eval(); NETS$det <- m; m }

## ------------------------------------------------------------ the animal finder (plan 3.3), as R/cs_dets.R runs it: the best box of an animal, person or vehicle class, cut out as a square
FINDER_KEEP <- c("person", "bicycle", "car", "motorcycle", "truck", "bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear", "zebra", "giraffe", "teddy bear")
## a picture head's reading: the whole frame ("pics"), or "crops:<tau>:<crop|both>"
pic_enc <- function(L) { p <- strsplit(L$enc, ":", fixed = TRUE)[[1]]; list(crops = p[1] == "crops", tau = if (length(p) > 1) as.numeric(p[2]) else 0.3, mode = if (length(p) > 2) p[3] else "crop") }
finder_crop <- function(path, tau, res = 560L, pad = 0.15) {
  ## the finder's input: the frame decoded near twice the working size, then set to res x res
  im1 <- magick::image_read(path, defines = c("jpeg:size" = sprintf("%dx%d", 2L * res, 2L * res)))[1]
  im1 <- magick::image_scale(magick::image_convert(im1, colorspace = "sRGB"), sprintf("%dx%d!", res, res))
  a <- as.integer(magick::image_data(im1, channels = "rgb")); x <- torch_tensor(aperm(a, c(3, 1, 2)) / 255, dtype = torch_float())
  mu <- torch_tensor(CS$mean)$view(c(1, 3, 1, 1)); sdv <- torch_tensor(CS$sd)$view(c(1, 3, 1, 1))
  d <- with_no_grad(det_net()((x$unsqueeze(1) - mu) / sdv))$detections[[1]]
  sc <- as.numeric(d$scores$cpu()); keep <- head(which(sc >= 0.05), 30); if (!length(keep)) return(list(score = NA_real_, cls = NA_character_, x = NULL))
  B <- as.matrix(d$boxes$cpu())[keep, , drop = FALSE]; sc <- sc[keep]; cl <- torchvision::coco_classes(as.integer(d$labels$cpu())[keep])
  ok <- which(cl %in% FINDER_KEEP); if (!length(ok)) return(list(score = NA_real_, cls = NA_character_, x = NULL))
  j <- ok[which.max(sc[ok])]; if (sc[j] < tau) return(list(score = sc[j], cls = cl[j], x = NULL))
  ## the cut-out: a square around the box centre, its longer side plus pad on each side, kept inside the frame decoded near 2,048 pixels
  im <- magick::image_convert(magick::image_read(path, defines = c("jpeg:size" = "2048x2048"))[1], colorspace = "sRGB"); inf <- magick::image_info(im)
  bx <- B[j, ] * c(inf$width, inf$height, inf$width, inf$height) / res
  cx <- (bx[1] + bx[3]) / 2; cy <- (bx[2] + bx[4]) / 2; sd_ <- min(max(bx[3] - bx[1], bx[4] - bx[2]) * (1 + 2 * pad), inf$width, inf$height)
  x0 <- min(max(0, cx - sd_ / 2), inf$width - sd_); y0 <- min(max(0, cy - sd_ / 2), inf$height - sd_)
  cr <- magick::image_crop(im, sprintf("%dx%d+%d+%d", max(1L, as.integer(sd_)), max(1L, as.integer(sd_)), as.integer(x0), as.integer(y0)))
  list(score = sc[j], cls = cl[j], x = cs_image_tensor(magick::image_scale(cr, sprintf("%dx%d!", CS$img, CS$img))), rel = as.numeric(B[j, ]) / res)
}

## ------------------------------------------------------------ the place prior at one place and month (climate layers stay on this machine: WorldClim's terms bar redistribution)
## without the layers, the habitat forest's own answer for the grid cell holding the place (R/cs_place.R lookup: model output only, no climate value)
## a coast can put the place in a cell with no land value: then the nearest land cell among its eight neighbours answers
look_H <- function(lat, lon, month, keys) {
  why <- "the place is outside the area the habitat answers cover, so place was not used"
  for (L in LOOKS) {
    if (lon < L$box[1] || lon >= L$box[3] || lat < L$box[2] || lat >= L$box[4]) next
    i <- floor((lat - L$box[2]) / L$res); j <- floor((lon - L$box[1]) / L$res); r <- match(i * 100000 + j, L$key); near <- FALSE
    if (is.na(r)) { nb <- expand.grid(di = -1:1, dj = -1:1); hit <- match((i + nb$di) * 100000 + (j + nb$dj), L$key); hit <- hit[!is.na(hit)]
      if (length(hit)) { r <- hit[which.min((L$lat[hit] - lat)^2 + ((L$lon[hit] - lon) * cos(lat * pi / 180))^2)]; near <- TRUE } }
    if (is.na(r)) { why <- "the place has no climate value (sea or the edge of the map), so place was not used"; next }
    ci <- match(paste0("k", keys), L$classes); if (anyNA(ci)) return(list(H = NULL, why = "the habitat model does not cover every class, so place was not used"))
    H <- exp(L$lo * (1 - as.integer(L$q[r, ((as.integer(round(month)) - 1L) %% 12L) + 1L, ci]) / 255))
    return(list(H = H / sum(H), why = NULL, how = sprintf("the habitat model's answer for the %s %g-degree land cell", if (near) "nearest" else "surrounding", L$res)))
  }
  list(H = NULL, why = why)
}
place_H <- function(lat, lon, month, keys) {
  rasters <- !is.null(HAB) && nzchar(LAYERS) && dir.exists(LAYERS)
  if (is.null(keys) || (!rasters && !length(LOOKS))) return(list(H = NULL, why = "the climate layers are not on this server, so place was not used"))
  if (!is.finite(lat) || !is.finite(lon) || !is.finite(month)) return(list(H = NULL, why = "no latitude, longitude and month were given, so place was not used"))
  if (!rasters) return(look_H(lat, lon, month, keys))
  el <- terra::rast(list.files(file.path(LAYERS, "elev"), "\\.tif$", full.names = TRUE)[1]); bf <- list.files(file.path(LAYERS, "bio"), "\\.tif$", full.names = TRUE)
  bi <- terra::rast(bf[vapply(c("_bio_1.tif", "_bio_4.tif", "_bio_12.tif", "_bio_15.tif"), function(w) which(endsWith(basename(bf), w))[1], 1L)])
  v <- terra::vect(data.frame(lon = lon, lat = lat), geom = c("lon", "lat"), crs = "EPSG:4326")
  b <- as.numeric(terra::extract(bi, v)[1, -1]); D <- data.frame(lat = lat, lon = lon, elev_wc = as.numeric(terra::extract(el, v)[1, 2]), bio1 = b[1], bio4 = b[2], bio12 = b[3], bio15 = b[4],
                                                                msin = sin(2 * pi * month / 12), mcos = cos(2 * pi * month / 12))
  if (anyNA(D)) return(list(H = NULL, why = "the place has no climate value (sea or the edge of the map), so place was not used"))
  if (!requireNamespace("ranger", quietly = TRUE)) return(list(H = NULL, why = "the habitat model's package is not installed on this server, so place was not used"))
  P <- stats::predict(HAB, D, num.threads = 1L)$predictions; colnames(P) <- HAB$forest$levels; hk <- paste0("k", keys)
  if (!all(hk %in% colnames(P))) return(list(H = NULL, why = "the habitat model does not cover every class, so place was not used"))
  H <- P[1, hk]; if (sum(H) <= 0) return(list(H = NULL, why = "no known species fits this place at all, so place was not used"))
  list(H = H / sum(H), why = NULL)
}

## ------------------------------------------------------------ spectrogram with the call events boxed
spec_png <- function(m) cs_spec_png(m, tempfile(fileext = ".png"))

## ------------------------------------------------------------ input checks: an empty, oversized, odd-format, damaged or silent file gets a plain message, never a crash
CS_MAX_MB <- as.numeric(Sys.getenv("CS_MAX_MB", "25")); SND_EXT <- c("mp3", "wav", "m4a", "flac", "ogg"); PIC_EXT <- c("jpg", "jpeg", "png")
cs_check_input <- function(path, ext) {
  sz <- file.size(path)
  if (is.na(sz)) return("The file did not arrive; please send it again.")
  if (sz == 0) return("The file is empty (0 bytes), so there is nothing to analyse.")
  if (sz > CS_MAX_MB * 1024^2) return(sprintf("The file is %.0f MB, above the %.0f MB limit; please send a shorter recording or a smaller picture.", sz / 1024^2, CS_MAX_MB))
  if (!ext %in% c(SND_EXT, PIC_EXT)) return(sprintf("%s is not read here; please send a recording (MP3, WAV, M4A, FLAC or OGG) or a picture (JPEG or PNG).",
                                                     if (nzchar(ext)) sprintf("A .%s file", ext) else "A file with no type ending"))
  if (ext %in% PIC_EXT) { b <- readBin(path, "raw", 8L)
    jpg <- length(b) >= 3 && identical(b[1:3], as.raw(c(0xFF, 0xD8, 0xFF))); png <- length(b) >= 8 && identical(b[1:8], as.raw(c(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)))
    if (!jpg && !png) return(plain_read("", "picture")) }
  NULL
}
plain_read <- function(m, what) {
  if (grepl("^silent", m)) return("The recording is silent (its loudest point is below -100 dB), so there is no call to name.")
  if (grepl("^only [0-9.]+ s of audio", m)) return(sprintf("The recording lasts only %s; at least half a second is needed to hear a call.", sub("^only ([0-9.]+ s).*$", "\\1", m)))
  if (what == "sound") "This recording cannot be read: the file is damaged, cut short or not a sound file inside." else "This picture cannot be read: the file is damaged, cut short or not a JPEG or PNG inside."
}

## ------------------------------------------------------------ the answer
answer_of <- function(P, CP, cls, np, thr, nt = NULL, novp = NULL) {
  V <- cs_verdict(matrix(CP, 1), alpha = ALPHA_LIVE, noise_p = np, noise_thr = thr, classes = cls, P = if (is.null(nt)) NULL else matrix(P, 1), name_thr = nt,
                  novel_p = if (is.null(novp) || !is.finite(novp)) NULL else novp); o <- order(-P)
  list(verdict = V$verdict, top = cls[o[1]], p_top = P[o[1]], plausible = cls[o][CP[o] > ALPHA_LIVE], n_plausible = V$n_plausible)
}
pct <- function(x) sprintf("%.0f%%", 100 * x)
## the novelty gate (plan 3.7, version 9.0) for one item: the eight candidate scores, the one the fit picked, and its conformal p against the calibration items of known species
novel_of <- function(L, P, raw, D, x, u) {
  nv <- L$novel; if (is.null(nv)) return(list(s = NA_real_, p = NA_real_))
  ms <- if (!is.null(nv$maha)) cs_maha_score(nv$maha, x) else list(maha = NA_real_, rmaha = NA_real_)
  m2 <- if (!is.null(nv$maha_l2)) cs_maha_score(nv$maha_l2, x / sqrt(sum(x^2) + 1e-12)) else list(maha = NA_real_, rmaha = NA_real_)
  NS <- c(prob = 1 - max(P), energy = mean(cs_energy(raw)), maxlogit = mean(cs_neg_maxlogit(raw)), knn = min(D, na.rm = TRUE), maha = ms$maha, rmaha = ms$rmaha,
          maha_l2 = m2$maha, rmaha_l2 = m2$rmaha)
  s <- cs_novel_score(NS, nv); list(s = s, p = cs_novel_p(s, nv$cal, u = u))
}
novel_line <- function(p, what) if (is.finite(p)) sprintf("Novelty: %s of the known %s set aside for calibration look stranger than this one (p = %.3f; 0.05 or less means unfamiliar).", pct(p), what, p)

cs_infer <- function(path, ext, lat = NA, lon = NA, month = NA, kind = "photo") {
  t0 <- Sys.time(); ext <- tolower(ext); lat <- suppressWarnings(as.numeric(lat)); lon <- suppressWarnings(as.numeric(lon)); month <- suppressWarnings(as.numeric(month))
  bad <- cs_check_input(path, ext); if (!is.null(bad)) return(list(err = bad, secs = as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  md5 <- digest::digest(file = path, algo = "md5"); u1 <- cs_unif_of(md5)   # the smoothed gate's number for this file: the same file always gets the same answer
  mver <- function(L) sprintf("%s %s, seed %s, fitted %s", L$mod, L$enc, L$seed, L$made)
  if (ext %in% PIC_EXT) {
    L <- if (kind == "camera") L_CAM else L_PHO; if (is.null(L)) stop("The picture model is not in this build yet.")
    ## a picture that ends early still decodes (the missing part reads grey): it is answered, with the decoder's finding said plainly
    wn <- character(); hw <- function(w) { wn <<- c(wn, conditionMessage(w)); invokeRestart("muffleWarning") }
    keep <- function(expr) withCallingHandlers(tryCatch(expr, error = function(e) { wn <<- c(wn, conditionMessage(e)); NULL }), warning = hw)
    xt <- keep(cs_image_tensor(cs_read_image(path)))
    ## ImageMagick refuses a JPEG that ends early; libjpeg on its own keeps the rows it could read and greys the rest
    if (is.null(xt) && identical(readBin(path, "raw", 3L), as.raw(c(0xFF, 0xD8, 0xFF)))) xt <- keep(cs_image_tensor(cs_read_image(jpeg::readJPEG(path))))
    if (is.null(xt)) return(list(err = plain_read("", "picture"), secs = as.numeric(difftime(Sys.time(), t0, units = "secs"))))
    cut <- any(grepl("premature end|truncat|corrupt|insufficient image data", wn, ignore.case = TRUE)); tw <- Sys.time()
    x <- with_no_grad(as.numeric(pic_net()(torch_stack(list(xt)))$to(dtype = torch_float()))); t_whole <- as.numeric(difftime(Sys.time(), tw, units = "secs"))
    ## the head's own reading (plan 3.3): the finder's cut-out alone or beside the whole frame; with no box at tau or more, the whole frame stands in for the cut-out
    pe <- pic_enc(L); fc <- NULL; t_find <- 0; t_cut <- 0
    if (pe$crops) { tf <- Sys.time(); fc <- tryCatch(finder_crop(path, pe$tau), error = function(e) list(score = NA_real_, cls = NA_character_, x = NULL)); t_find <- as.numeric(difftime(Sys.time(), tf, units = "secs"))
      tc <- Sys.time(); xc <- if (!is.null(fc$x)) with_no_grad(as.numeric(pic_net()(torch_stack(list(fc$x)))$to(dtype = torch_float()))) else x; t_cut <- as.numeric(difftime(Sys.time(), tc, units = "secs"))
      x <- if (pe$mode == "both") c(x, xc) else xc }
    P <- lin_p(L$head, x, L$temperature); Dk <- knn_d(L, x); S <- if (L$score == "prob") 1 - P else Dk; CP <- as.numeric(cs_conformal_p(matrix(S, 1), L$conformal, u = u1))
    nvp <- novel_of(L, P, as.numeric(L$head$W %*% ((x - L$head$mu) / L$head$sd)) + L$head$b, Dk, x, u1)
    nz <- noise_of(L, x); a <- answer_of(P, CP, L$classes, nz$p, nz$thr, L$name_thr, nvp$p)
    if (kind == "camera" && a$verdict %in% c("known", "ambiguous") && a$top == "empty") a$verdict <- "noise"
    bl <- suppressWarnings(tryCatch(cs_blur(path), error = function(e) NA_real_))
    a$reasons <- c(if (cut) "The picture file is damaged or cut short, so part of it reads as grey; this answer is less sure than usual.",
                   sprintf("Picture: the closest known species is %s, with probability %.2f after calibration.", a$top, a$p_top),
                   if (pe$crops) { if (!is.null(fc$x)) sprintf("Animal finder: a box of class %s at score %.2f; its cut-out is read %s.", fc$cls, fc$score, if (pe$mode == "both") "beside the whole picture" else "in place of the whole picture")
                     else sprintf("Animal finder: no animal, person or vehicle boxed at score %.2f or more, so the whole picture is read.", pe$tau) },
                   if (a$verdict == "noise") sprintf("The empty-frame detector scores this %.2f, at or above its threshold of %.2f.", nz$p, nz$thr),
                   sprintf("%d known species stay plausible at 95%% coverage.", a$n_plausible), novel_line(nvp$p, if (kind == "camera") "frames" else "photos"),
                   if (is.finite(bl)) sprintf("Sharpness (variance of the Laplacian) %.0f.", bl)); a$damaged <- cut; a$nov_p <- nvp$p
    a$steps <- round(c("whole picture network" = t_whole, "animal finder" = t_find, "cut-out network" = t_cut), 3)
    ## the finder's box as shares of the frame's width and height (left, top, right, bottom), for the app to draw over the picture
    a$spec <- NULL; a$pic <- path; a$box <- if (!is.null(fc$x)) list(rel = fc$rel, cls = fc$cls, score = fc$score, mode = pe$mode)
    a$md5 <- md5; a$model <- mver(L); a$secs <- as.numeric(difftime(Sys.time(), t0, units = "secs")); return(a)
  }
  if (is.null(L_SND)) stop("The sound model is not in this build yet.")
  m <- tryCatch(suppressWarnings(cs_measure(path)), error = function(e) e)
  if (inherits(m, "error")) return(list(err = plain_read(conditionMessage(m), "sound"), secs = as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  ## a file that stops before the length it declares (a broken download, a damaged card) is answered on what was heard, and said so
  dec <- tryCatch(as.numeric(av::av_media_info(path)$duration), error = function(e) NA_real_); cut <- isTRUE(is.finite(dec) && m$row$dur_s < min(dec, 30) - 1)
  sp <- enc_spec(L_SND$enc); eco <- unlist(m$row[c("aci", "ndsi", "entropy")]); tn <- Sys.time()
  if (sp$kind == "hand") { x <- vapply(L_SND$feat_names, function(n) { v <- m$row[[n]]; if (is.null(v) || !is.finite(v)) NA_real_ else as.numeric(v) }, 0)
    x[is.na(x)] <- L_SND$feat_median[is.na(x)]; Ps <- lin_p(L_SND$head, x, L_SND$temperature)
  } else { nn <- snd_net(L_SND)
    with_no_grad({ img <- nn_img(nn_db(m$W))
      if (!is.null(nn$members)) {
        ## the five networks as R/cs_ens.R joins them: per window, the mean of their features and of their log-probabilities; the recording as for one network
        es <- lapply(nn$members, function(k) k$net(img)); lps <- Map(function(k, e) nnf_log_softmax(k$head(e), dim = 2), nn$members, es)
        e <- Reduce(`+`, es) / length(es); lpe <- Reduce(`+`, lps) / length(lps); x <- colMeans(as.matrix(e$to(dtype = torch_float())))
        rw <- as.matrix(lpe$to(dtype = torch_float())); z <- colMeans(as.matrix(nnf_log_softmax(lpe, dim = 2)$to(dtype = torch_float())))
        l <- z / L_SND$temperature; Ps <- exp(l - max(l)); Ps <- Ps / sum(Ps)
      } else { e <- nn$net(img); x <- colMeans(as.matrix(e$to(dtype = torch_float())))
        if (sp$kind == "tune") { rw <- as.matrix(nn$head(e)$to(dtype = torch_float())); z <- colMeans(as.matrix(nnf_log_softmax(nn$head(e), dim = 2)$to(dtype = torch_float())))
          l <- z / L_SND$temperature; Ps <- exp(l - max(l)); Ps <- Ps / sum(Ps) }
        else Ps <- lin_p(L_SND$head, x, L_SND$temperature) } }) }
  ## raw scores for the novelty gate: the fine-tuned head's, window by window; else the linear head's
  if (sp$kind != "tune") rw <- as.numeric(L_SND$head$W %*% ((x - L_SND$head$mu) / L_SND$head$sd)) + L_SND$head$b
  D <- knn_d(L_SND, x); CPs <- as.numeric(cs_conformal_p(matrix(if (L_SND$score == "prob") 1 - Ps else D, 1), L_SND$conformal, u = u1)); nz <- noise_of(L_SND, x, eco)
  nvs <- novel_of(L_SND, Ps, rw, D, x, u1)
  t_net <- as.numeric(difftime(Sys.time(), tn, units = "secs")); tp <- Sys.time()
  q_s <- if (!is.null(L_FUS)) qfac1(m$row$snr_db, L_FUS$snr_ref) else NA_real_
  pl <- place_H(lat, lon, month, if (is.null(L_FUS)) NULL else L_FUS$label_key)
  if (!is.null(pl$H) && !is.null(L_FUS) && identical(L_FUS$classes, L_SND$classes)) {
    K <- length(L_FUS$classes); b1 <- function(P, wv) matrix(c(P * wv, 1 - wv), 1)
    c1 <- cs_ds_combine(b1(Ps, L_FUS$w[["sound"]] * q_s), matrix(c(rep(0, K), 1), 1)); c2 <- cs_ds_combine(c1$m, b1(pl$H, L_FUS$w[["place"]]))
    ## the joining rule the fusion step kept on validation: weighted log-linear pooling or Dempster's rule; the conflict is Dempster's either way
    if (identical(L_FUS$rule, "loglinear")) { z <- L_FUS$wl[["sound"]] * log(pmax(Ps, 1e-6)) + L_FUS$wl[["place"]] * log(pmax(pl$H, 1e-6)); P <- exp(z - max(z)); P <- P / sum(P) }
    else { B <- c2$m[1, 1:K] + c2$m[1, K + 1] / K; B <- B / sum(B); l <- log(pmax(B, 1e-9)) / L_FUS$temperature; P <- exp(l - max(l)); P <- P / sum(P) }
    CP <- as.numeric(cs_conformal_p(matrix(1 - P, 1), L_FUS$conformal, u = u1)); joined <- TRUE; conflict <- c2$conflict
  } else { P <- Ps; CP <- CPs; joined <- FALSE; conflict <- NA_real_ }
  ## the joined answer's novelty (plan 3.5, version 7.0): Fisher's combination of the sound's novelty p, calibrated on sound-only observations; place does not enter it
  nvp <- if (joined && is.finite(nvs$p) && !is.null(L_FUS$nov_cal[["s"]])) cs_novel_p(cs_fisher(nvs$p), L_FUS$nov_cal[["s"]], u = u1) else nvs$p
  t_place <- as.numeric(difftime(Sys.time(), tp, units = "secs"))
  a <- answer_of(P, CP, L_SND$classes, nz$p, nz$thr, if (joined) L_FUS$name_thr else L_SND$name_thr, nvp); s_top <- L_SND$classes[which.max(Ps)]
  a$reasons <- c(if (cut) sprintf("The file stops at %.1f s though it declares %.1f s: it is damaged or cut short, so the answer rests on the first %.1f s only.", m$row$dur_s, dec, m$row$dur_s),
                 sprintf("Sound: the closest known species is %s, with probability %.2f after calibration.", s_top, max(Ps)),
                 if (joined) sprintf("Place and month%s: %s ranks %d of %d known species here; joined with the sound, %s leads with %.2f (disagreement between the two: %.2f).",
                                     if (is.null(pl$how)) "" else paste0(" (", pl$how, ")"), s_top, match(s_top, L_SND$classes[order(-pl$H)]), length(pl$H), a$top, a$p_top, conflict)
                 else paste0("Place: ", pl$why, "."),
                 if (a$verdict == "noise") sprintf("The noise detector scores this %.2f, at or above its threshold of %.2f (rain, wind, engines, insects and the like).", nz$p, nz$thr)
                 else if (a$n_plausible == 0) sprintf("No known species stays plausible at 95%% coverage; the nearest known species is %.2f away in sound space.", min(D, na.rm = TRUE))
                 else sprintf("%d known species stay plausible at 95%% coverage.", a$n_plausible),
                 novel_line(nvp, "recordings"),
                 sprintf("Recording: %.1f s, signal-to-noise %.1f dB%s, %d call events found.", m$row$dur_s, m$row$snr_db,
                         if (is.finite(q_s)) sprintf(" (better than %s of training recordings)", pct(2 * q_s - 1)) else "", m$row$n_events))
  tg <- Sys.time(); a$spec <- spec_png(m)
  a$steps <- round(c(m$secs, "network, neighbours and noise" = t_net, "place and joining" = t_place, "spectrogram picture" = as.numeric(difftime(Sys.time(), tg, units = "secs"))), 3)
  a$damaged <- cut; a$nov_p <- nvp; a$md5 <- md5; a$model <- if (joined) sprintf("joined %s (%s), fitted %s", L_FUS$tag, L_FUS$rule, L_FUS$made) else mver(L_SND)
  a$secs <- as.numeric(difftime(Sys.time(), t0, units = "secs")); a
}
