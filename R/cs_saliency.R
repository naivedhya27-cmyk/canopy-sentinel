## cs_saliency.R - Canopy Sentinel deletion test of the Grad-CAM explanations (plan 3.14): the live sound and photo models scored exactly as the app scores them (app/infer.R sourced), Grad-CAM on each encoder's last convolution stage, the 10% most salient area of the item masked against a random 10% of the same item (5 seeds), the true-class score drop per item and over the split
## Use: Rscript R/cs_saliency.R probe [mod=photo|sound|both] [n=2] [threads=2] [data=<folder>]      each network's manual forward checked against its own, then n validation items scored beside the app's own answer; nothing logged
##      Rscript R/cs_saliency.R run mod=photo|sound split=val|test [n=0] [layer=4|3] [seeds=5] [share=0.10] [grid=10] [threads=4] [note=<label>] [again=yes why="<reason>"] [data=<folder>]
##        -> logs/saliency_items.csv (one row an item, appended) and one line in logs/saliency_runs.csv; a test read is refused when that modality's frozen model files were read on test before (plan 2 and 11: one test read per frozen model)
## Not: app/infer.R - that answers one file for the app; this sources it for the very same models, finder, windows and temperatures, and adds the gradients
## Fixed before any test read (20 Dec 2026), as plan 3.14 and its section 4 bar read, with the details the plan leaves open:
##   score    the calibrated probability of the item's true species, computed as the app computes it (photo: whole frame beside the finder's
##            cut-out, crops:0.1:both, the whole frame standing in when no box reaches 0.1; sound: the fine-tuned ResNet-18 on the app's windows,
##            mean log-probability over windows, then the temperature)
##   saliency Grad-CAM of the calibrated true-class logit on the last convolution stage (photo: ConvNeXt-Tiny stage 4, 7 x 7, on the whole
##            frame and on the cut-out; sound: ResNet-18 layer 4, 4 x 16 a window)
##   area     photo: a 10 x 10 grid over the frame; each grid cell's saliency is the Grad-CAM mass that falls on it (whole-frame cells and
##            cut-out cells, each spread evenly over the part of the frame it covers); sound: the layer-4 cells of all the recording's windows
##   masking  the top 10% of cells set to the ImageNet mean colour (photo, on both decodes the app reads) or to the window's -80 dB floor
##            (sound); the random arm masks the same number of cells drawn at random, 5 seeds; the finder's box is the one found on the
##            unmasked frame
##   items    a validation read takes a fixed random 40 of the split's known-species items (seed 2026, the same items at each stage); the
##            test read takes a fixed random 150 of the test split's (seed 2026): the laptop's heat guard pauses heavy jobs at 95 C and over,
##            which puts a whole split past 10 hours (20 Dec 19:40: 10 sound items took 8.3 minutes)
##   stage    Grad-CAM stage 4 or 3, picked per modality on validation alone (the higher D salient; a tie keeps 4) by R/cs_saliency_batch.R
##   primary  D = 1 - mean(masked score) / mean(unmasked score) over the read's known-species items, for the salient and the random arm
##   bar      PASS when D(salient) is 0.30 or more and the lower end of the group bootstrap 95% interval of D(salient) - D(random) is above 0
##            (2,000 draws of recordist or observer groups, seed 2026); the items the model already names correctly are reported beside it
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else ""
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
fin <- function(code, ...) { cat("RESULT:", sprintf(...), "\n"); quit(save = "no", status = code) }
ROOT <- dirname(here); APP <- file.path(ROOT, "app"); LG <- file.path(ROOT, "logs"); dir.create(LG, showWarnings = FALSE)
DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); if (!dir.exists(DATA)) DATA <- file.path(dirname(ROOT), "data")
if (!verb %in% c("probe", "run")) fin(2L, "use: probe [mod=photo|sound|both] [n=2] | run mod=photo|sound split=val|test [n=0] [seeds=5] [share=0.10] [grid=10] [threads=4] [note=] [again=yes why=]")
if (!file.exists(file.path(DATA, "items", "items.csv"))) fin(2L, "no items table under %s (data=<folder> or CS_DATA)", DATA)
suppressPackageStartupMessages({ library(data.table); library(torch); library(torchvision) })
source("C:/Users/Minal/R/shelf/heat_lib.R")
torch_set_num_threads(heat_threads(as.integer(kv("threads", if (verb == "probe") "2" else "4"))))
source(file.path(APP, "infer.R"), local = FALSE)   # L_PHO, L_SND, pic_net, det_net, snd_net, pic_enc, finder_crop, nn_img, nn_db, cs_measure, cs_read_image, cs_image_tensor, lin_p, CS
SHARE <- as.numeric(kv("share", "0.10")); GRID <- as.integer(kv("grid", "10")); SEEDS <- as.integer(kv("seeds", "5"))

## ---------------------------------------------------------------- the networks, cut at their last convolution stage
## LAYER: the stage Grad-CAM reads (4 = the last; 3 = the one before it, twice as fine), a choice made on validation only
LAYER <- as.integer(kv("layer", "4")); if (!LAYER %in% 3:4) fin(2L, "layer is 3 or 4")
pic_fwd_to_A <- function(m, x) { for (i in seq_len(LAYER)) { x <- m$downsample_layers[[i]](x); x <- m$stages[[i]](x) }; x }
pic_tail <- function(m, A) { for (i in setdiff(1:4, seq_len(LAYER))) { A <- m$downsample_layers[[i]](A); A <- m$stages[[i]](A) }; m$norm(A$mean(dim = c(3, 4))) }
snd_fwd_to_A <- function(net, x) { x <- net$layer3(net$layer2(net$layer1(net$maxpool(net$relu(net$bn1(net$conv1(x))))))); if (LAYER == 4L) net$layer4(x) else x }
snd_tail <- function(net, A) torch_flatten(net$avgpool(if (LAYER == 3L) net$layer4(A) else A), start_dim = 2)
gradcam <- function(A) { a <- A$grad$mean(dim = c(3, 4), keepdim = TRUE); as.array(nnf_relu((a * A)$sum(dim = 2))$detach()) }   # [items, h, w]
seed_of <- function(path, s) as.integer(1e6 * cs_unif_of(paste(path, s)))

## ---------------------------------------------------------------- photo: the finder's box, found as infer.R finder_crop finds it, kept as a window on the frame it cuts from
find_window <- function(path, base_w, base_h, tau, res = 560L, pad = 0.15) {
  im1 <- magick::image_read(path, defines = c("jpeg:size" = sprintf("%dx%d", 2L * res, 2L * res)))[1]
  im1 <- magick::image_scale(magick::image_convert(im1, colorspace = "sRGB"), sprintf("%dx%d!", res, res))
  a <- as.integer(magick::image_data(im1, channels = "rgb")); x <- torch_tensor(aperm(a, c(3, 1, 2)) / 255, dtype = torch_float())
  mu <- torch_tensor(CS$mean)$view(c(1, 3, 1, 1)); sdv <- torch_tensor(CS$sd)$view(c(1, 3, 1, 1))
  d <- with_no_grad(det_net()((x$unsqueeze(1) - mu) / sdv))$detections[[1]]
  sc <- as.numeric(d$scores$cpu()); keep <- head(which(sc >= 0.05), 30); if (!length(keep)) return(NULL)
  B <- as.matrix(d$boxes$cpu())[keep, , drop = FALSE]; sc <- sc[keep]; cl <- torchvision::coco_classes(as.integer(d$labels$cpu())[keep])
  ok <- which(cl %in% FINDER_KEEP); if (!length(ok)) return(NULL)
  j <- ok[which.max(sc[ok])]; if (sc[j] < tau) return(NULL)
  bx <- B[j, ] * c(base_w, base_h, base_w, base_h) / res
  cx <- (bx[1] + bx[3]) / 2; cy <- (bx[2] + bx[4]) / 2; s <- min(max(bx[3] - bx[1], bx[4] - bx[2]) * (1 + 2 * pad), base_w, base_h)
  x0 <- min(max(0, cx - s / 2), base_w - s); y0 <- min(max(0, cy - s / 2), base_h - s)
  list(x0 = as.integer(x0), y0 = as.integer(y0), s = max(1L, as.integer(s)), score = sc[j], cls = cl[j])
}
ov <- function(a1, a2, b1, b2) pmax(0, pmin(a2, b2) - pmax(a1, b1))
## overlap lengths of G equal grid slices of [0, 1) with the n equal feature slices of [o, o + s), all as shares of the frame side
ovm <- function(G, o, s, n = 7L) outer(seq_len(G), seq_len(n), function(g, k) ov((g - 1) / G, g / G, o + (k - 1) * s / n, o + k * s / n))
## grid cell q (column-major: q runs down the rows first) painted over an [h, w, 3] frame
paint <- function(a, cells, fill) { H <- dim(a)[1]; Wd <- dim(a)[2]
  for (q in cells) { r <- (q - 1L) %% GRID; cc <- (q - 1L) %/% GRID
    y1 <- floor(r * H / GRID) + 1L; x1 <- floor(cc * Wd / GRID) + 1L
    ys <- y1:max(y1, floor((r + 1) * H / GRID)); xs <- x1:max(x1, floor((cc + 1) * Wd / GRID))
    for (ch in 1:3) a[ys, xs, ch] <- fill[ch] }
  a }
pho_item <- function(path, tix, seeds, check = FALSE) {
  t0 <- Sys.time(); m <- pic_net(); L <- L_PHO; pe <- pic_enc(L); rgb_of <- function(im) as.integer(magick::image_data(magick::image_convert(im[1], colorspace = "sRGB"), channels = "rgb"))
  A1 <- rgb_of(magick::image_read(path))                                                                        # the whole frame as cs_read_image decodes it
  A2 <- if (pe$crops) rgb_of(magick::image_read(path, defines = c("jpeg:size" = "2048x2048"))) else NULL      # the frame finder_crop cuts from
  win <- if (pe$crops) find_window(path, dim(A2)[2], dim(A2)[1], pe$tau) else NULL
  sq <- function(im) magick::image_scale(im, sprintf("%dx%d!", CS$img, CS$img))
  views <- function(a1, a2) list(w = cs_image_tensor(sq(magick::image_read(a1 / 255))),
    c = if (!is.null(win)) cs_image_tensor(sq(magick::image_crop(magick::image_read(a2 / 255), sprintf("%dx%d+%d+%d", win$s, win$s, win$x0, win$y0)))) else NULL)
  join <- function(ew, ec) if (pe$crops && pe$mode == "both") c(ew, ec) else if (pe$crops) ec else ew
  score <- function(v) with_no_grad({ ew <- as.numeric(pic_tail(m, pic_fwd_to_A(m, v$w$unsqueeze(1))))
    ec <- if (!is.null(v$c)) as.numeric(pic_tail(m, pic_fwd_to_A(m, v$c$unsqueeze(1)))) else ew; lin_p(L$head, join(ew, ec), L$temperature) })
  fillc <- round(255 * CS$mean); masked <- function(cells) views(paint(A1, cells, fillc), if (!is.null(A2)) paint(A2, cells, fillc) else NULL)
  ## the gradient pass on the unmasked frame
  v <- views(A1, A2)
  Aw <- with_no_grad(pic_fwd_to_A(m, v$w$unsqueeze(1)))$detach()$requires_grad_(TRUE)
  Ac <- if (!is.null(v$c)) with_no_grad(pic_fwd_to_A(m, v$c$unsqueeze(1)))$detach()$requires_grad_(TRUE) else NULL
  ew <- pic_tail(m, Aw); ec <- if (!is.null(Ac)) pic_tail(m, Ac) else ew
  x <- if (pe$crops && pe$mode == "both") torch_cat(list(ew, ec), dim = 2) else if (pe$crops) ec else ew
  f32 <- function(z) torch_tensor(z, dtype = torch_float())
  lg <- (torch_matmul((x - f32(L$head$mu)) / f32(L$head$sd), f32(L$head$W)$t()) + f32(L$head$b)) / L$temperature
  p0 <- as.numeric(nnf_softmax(lg$detach(), dim = 2)); lg[1, tix]$backward()
  cw <- gradcam(Aw)[1, , ]; nf <- nrow(cw)   # 7 x 7 at stage 4, 14 x 14 at stage 3
  imp <- ovm(GRID, 0, 1, nf) %*% cw %*% t(ovm(GRID, 0, 1, nf)) * nf^2
  if (!is.null(Ac)) { hs <- win$s / dim(A2)[1]; ws <- win$s / dim(A2)[2]
    imp <- imp + ovm(GRID, win$y0 / dim(A2)[1], hs, nf) %*% gradcam(Ac)[1, , ] %*% t(ovm(GRID, win$x0 / dim(A2)[2], ws, nf)) / ((hs / nf) * (ws / nf)) }
  k <- max(1L, round(SHARE * GRID^2)); top <- order(-as.numeric(imp))[seq_len(k)]
  p_sal <- score(masked(top))[tix]
  p_rnd <- vapply(seq_len(seeds), function(s) { set.seed(seed_of(path, s)); score(masked(sample.int(GRID^2, k)))[tix] }, 0)
  out <- list(p0 = p0[tix], top1 = which.max(p0) == tix, p_sal = p_sal, p_rnd = p_rnd, cells = GRID^2, k = k,
              view = if (is.null(win)) "whole frame only" else sprintf("cut-out %s %.2f", win$cls, win$score), secs = as.numeric(difftime(Sys.time(), t0, units = "secs")))
  if (check) { out$p_plain <- score(v)[tix]
    xt <- cs_image_tensor(cs_read_image(path)); ew_a <- as.numeric(with_no_grad(m(torch_stack(list(xt)))))
    fc <- if (pe$crops) finder_crop(path, pe$tau) else NULL; ec_a <- if (!is.null(fc$x)) as.numeric(with_no_grad(m(torch_stack(list(fc$x))))) else ew_a
    out$p_app <- lin_p(L$head, join(ew_a, ec_a), L$temperature)[tix] }
  out
}

## ---------------------------------------------------------------- sound: the recording's windows as the app takes them (cs_measure)
snd_item <- function(path, tix, seeds, check = FALSE) {
  t0 <- Sys.time(); nn <- snd_net(L_SND); if (!is.null(nn$members)) stop("an ensemble sound model is live; this test reads one network")
  W <- suppressWarnings(cs_measure(path))$W; arr <- as.array(W$to(dtype = torch_int()))   # [windows, 128 mel, 501 frames]
  Bn <- dim(arr)[1]; Fq <- dim(arr)[2]; Tn <- dim(arr)[3]
  score <- function(a) with_no_grad({ img <- nn_img(nn_db(torch_tensor(a, dtype = torch_uint8())))
    z <- nnf_log_softmax(nn$head(nn$net(img)), dim = 2)$mean(dim = 1); as.numeric(nnf_softmax(z / L_SND$temperature, dim = 1)) })
  A <- with_no_grad(snd_fwd_to_A(nn$net, nn_img(nn_db(W))))$detach()$requires_grad_(TRUE)
  z <- nnf_log_softmax(nn$head(snd_tail(nn$net, A)), dim = 2)$mean(dim = 1) / L_SND$temperature
  p0 <- as.numeric(nnf_softmax(z$detach(), dim = 1)); z[tix]$backward()
  cam <- gradcam(A); h <- dim(cam)[2]; w <- dim(cam)[3]; n <- Bn * h * w; k <- max(1L, round(SHARE * n))
  rows <- lapply(seq_len(h), function(i) (floor((i - 1) * Fq / h) + 1L):floor(i * Fq / h)); cols <- lapply(seq_len(w), function(j) (floor((j - 1) * Tn / w) + 1L):floor(j * Tn / w))
  mask <- function(cells) { a <- arr; for (q in cells) { ix <- arrayInd(q, c(Bn, h, w)); a[ix[1], rows[[ix[2]]], cols[[ix[3]]]] <- 0L }; a }   # 0 = the -80 dB floor
  top <- order(-as.numeric(cam))[seq_len(k)]
  p_sal <- score(mask(top))[tix]
  p_rnd <- vapply(seq_len(seeds), function(s) { set.seed(seed_of(path, s)); score(mask(sample.int(n, k)))[tix] }, 0)
  out <- list(p0 = p0[tix], top1 = which.max(p0) == tix, p_sal = p_sal, p_rnd = p_rnd, cells = n, k = k, view = sprintf("%d windows", Bn),
              secs = as.numeric(difftime(Sys.time(), t0, units = "secs")))
  if (check) { out$p_plain <- score(arr)[tix]; out$p_app <- out$p_plain }   # the app's own sound path is this score() on the unmasked windows
  out
}

## the items each live head was built on (R/cs_heads.R): photo = iNaturalist pictures, sound = every sound item; known species of the split, on disk
items_of <- function(mod, sp) {
  I <- fread(file.path(DATA, "items", "items.csv"))
  I <- if (mod == "photo") I[source == "inaturalist" & modality == "picture" & label %in% L_PHO$classes] else I[modality == "sound" & label %in% L_SND$classes]
  I <- I[role == "known" & split == sp & on_disk %in% TRUE]; I[file.exists(file)]
}
model_md5 <- function(mod) { f <- if (mod == "photo") file.path(LIVE, "live_photo.rds") else c(file.path(LIVE, "live_sound.rds"), file.path(LIVE, list.files(LIVE, "^tune_.*\\.pt$")))
  paste(substr(unname(tools::md5sum(f)), 1, 8), collapse = "+") }

if (verb == "probe") {
  mods <- switch(kv("mod", "both"), both = c("photo", "sound"), kv("mod")); n <- as.integer(kv("n", "2"))
  if ("photo" %in% mods) { m <- pic_net(); x <- torch_randn(1, 3, CS$img, CS$img)
    d <- tryCatch(with_no_grad(as.numeric((m(x) - pic_tail(m, pic_fwd_to_A(m, x)))$abs()$max())), error = function(e) { say("photo cut failed: %s", conditionMessage(e)); say("children: %s", paste(names(m$children), collapse = ", ")); NA })
    say("photo network: manual forward against its own, largest difference %s; stage 4 shape %s", format(d), paste(dim(with_no_grad(pic_fwd_to_A(m, x))), collapse = " x ")) }
  if ("sound" %in% mods) { nn <- snd_net(L_SND); x <- torch_randn(1, 3, CS$n_mels, 501L)
    d <- with_no_grad(as.numeric((nn$net(x) - snd_tail(nn$net, snd_fwd_to_A(nn$net, x)))$abs()$max()))
    say("sound network: manual forward against its own, largest difference %s; layer 4 shape %s", format(d), paste(dim(with_no_grad(snd_fwd_to_A(nn$net, x))), collapse = " x ")) }
  for (mod in mods) { I <- items_of(mod, "val"); say("%s: %d known-species validation items", mod, nrow(I)); set.seed(7); I <- I[sample.int(nrow(I), min(n, nrow(I)))]; cls <- if (mod == "photo") L_PHO$classes else L_SND$classes
    for (i in seq_len(nrow(I))) { r <- tryCatch((if (mod == "photo") pho_item else snd_item)(I$file[i], match(I$label[i], cls), SEEDS, check = TRUE), error = function(e) e)
      if (inherits(r, "error")) say("%s %s: ERROR %s", mod, I$item_id[i], conditionMessage(r))
      else say("%s %s: p0 %.4f (unmasked again %.4f, the app %.4f; top-1 %s) | salient %.3f | random %s | %d of %d cells | %s | %.1f s", mod, I$item_id[i], r$p0, r$p_plain, r$p_app, r$top1, r$p_sal, paste(sprintf("%.3f", r$p_rnd), collapse = " "), r$k, r$cells, r$view, r$secs) } }
  fin(0L, "probe done (nothing logged)")
}

## ---------------------------------------------------------------- run
mod <- kv("mod", ""); sp <- kv("split", ""); if (!mod %in% c("photo", "sound") || !sp %in% c("val", "test")) fin(2L, "run needs mod=photo|sound and split=val|test")
RUNS <- file.path(LG, "saliency_runs.csv"); ITEMS <- file.path(LG, "saliency_items.csv"); md5 <- model_md5(mod); again <- identical(kv("again"), "yes")
if (again && !nzchar(kv("why", ""))) fin(2L, "again=yes needs why=")
if (sp == "test" && file.exists(RUNS) && !again) { R0 <- fread(RUNS, colClasses = "character")
  if (sum(R0$mod == mod & R0$split == "test" & R0$model_md5 == md5)) fin(3L, "the %s model files (%s) were already read on test; one test read per frozen model (again=yes why=\"<reason>\" only with a logged reason)", mod, md5) }
I <- items_of(mod, sp); n <- as.integer(kv("n", "0")); if (n > 0 && n < nrow(I)) { set.seed(2026); I <- I[sort(sample.int(nrow(I), n))] }
cls <- if (mod == "photo") L_PHO$classes else L_SND$classes; run_id <- format(Sys.time(), "%Y%m%d_%H%M%S")
say("deletion test %s | %s on %s: %d known-species items, %d classes, share %.2f, Grad-CAM stage %d, %d random seeds, threads %d, models %s", run_id, mod, sp, nrow(I), length(cls), SHARE, LAYER, SEEDS, torch_get_num_threads(), md5)
out <- vector("list", nrow(I)); t0 <- Sys.time()
for (i in seq_len(nrow(I))) {
  r <- tryCatch((if (mod == "photo") pho_item else snd_item)(I$file[i], match(I$label[i], cls), SEEDS), error = function(e) e)
  out[[i]] <- if (inherits(r, "error")) data.table(run_id, item_id = I$item_id[i], label = I$label[i], group = I$group[i], err = gsub("[\"\r\n]", " ", substr(conditionMessage(r), 1, 200)))
    else data.table(run_id, item_id = I$item_id[i], label = I$label[i], group = I$group[i], err = "", p0 = r$p0, top1 = r$top1, p_sal = r$p_sal,
                    p_rnd = mean(r$p_rnd), p_rnd_sd = sd(r$p_rnd), k = r$k, cells = r$cells, view = r$view, secs = round(r$secs, 2))
  if (i %% 10 == 0 || i == nrow(I)) say("  %d of %d items, %.1f min", i, nrow(I), as.numeric(difftime(Sys.time(), t0, units = "mins")))
}
X <- rbindlist(out, fill = TRUE); X[, `:=`(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), mod = mod, split = sp, layer = LAYER)]
COLS <- c("run_id", "time", "mod", "split", "layer", "item_id", "label", "group", "err", "p0", "top1", "p_sal", "p_rnd", "p_rnd_sd", "k", "cells", "view", "secs")
for (cn in setdiff(COLS, names(X))) set(X, j = cn, value = NA)
fwrite(X[, ..COLS], ITEMS, append = file.exists(ITEMS))   # appended, never read back and written whole
G <- X[err == ""]; if (!nrow(G)) fin(1L, "no item scored (%d errors) -> %s", nrow(X), ITEMS)
Dof <- function(d) c(sal = 1 - mean(d$p_sal) / mean(d$p0), rnd = 1 - mean(d$p_rnd) / mean(d$p0))
pt <- Dof(G); gr <- unique(G$group); set.seed(2026)
bs <- t(replicate(2000, { g <- sample(gr, length(gr), replace = TRUE); d <- G[data.table(group = g), on = "group", allow.cartesian = TRUE]; v <- Dof(d); c(v, diff = v[["sal"]] - v[["rnd"]]) }))
ci <- function(v) sprintf("%.3f to %.3f", quantile(v, 0.025), quantile(v, 0.975))
C <- G[top1 == TRUE]; pc <- if (nrow(C)) Dof(C) else c(sal = NA_real_, rnd = NA_real_)
pass <- pt[["sal"]] >= 0.30 && quantile(bs[, "diff"], 0.025) > 0
row <- data.table(run_id, time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), mod, split = sp, items = nrow(G), errors = nrow(X) - nrow(G), groups = length(gr),
                  mean_p0 = round(mean(G$p0), 4), mean_p_sal = round(mean(G$p_sal), 4), mean_p_rnd = round(mean(G$p_rnd), 4),
                  D_sal = round(pt[["sal"]], 4), D_sal_ci = ci(bs[, "sal"]), D_rnd = round(pt[["rnd"]], 4), D_rnd_ci = ci(bs[, "rnd"]),
                  D_diff = round(pt[["sal"]] - pt[["rnd"]], 4), D_diff_ci = ci(bs[, "diff"]),
                  item_drop_sal_median = round(median(1 - G$p_sal / G$p0), 4), item_drop_rnd_median = round(median(1 - G$p_rnd / G$p0), 4),
                  salient_beats_random_items = sprintf("%d of %d", sum(G$p_sal < G$p_rnd), nrow(G)),
                  correct_items = nrow(C), D_sal_correct = round(pc[["sal"]], 4), D_rnd_correct = round(pc[["rnd"]], 4),
                  share = SHARE, layer = LAYER, grid = if (mod == "photo") GRID else NA_integer_, seeds = SEEDS, threads = torch_get_num_threads(),
                  minutes = round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 1), model_md5 = md5, verdict = if (pass) "PASS" else "FAIL",
                  note = gsub("\"", "'", paste(c(kv("note", ""), if (again) paste("again:", kv("why", ""))), collapse = " ")))
fwrite(row, RUNS, append = file.exists(RUNS))
say("salient 10%%: D %.3f (95%% CI %s) | random 10%%: D %.3f (%s) | difference %.3f (%s) | per-item median drop %.3f against %.3f | salient below random on %s items",
    pt[["sal"]], row$D_sal_ci, pt[["rnd"]], row$D_rnd_ci, row$D_diff, row$D_diff_ci, row$item_drop_sal_median, row$item_drop_rnd_median, row$salient_beats_random_items)
say("items the model names correctly (%d): D %.3f salient against %.3f random", nrow(C), pc[["sal"]], pc[["rnd"]])
fin(if (pass) 0L else 1L, "%s | %s %s, %d items (%d errors), D salient %.3f against random %.3f, bar 0.30 and difference above 0 -> %s and %s", row$verdict, mod, sp, nrow(G), row$errors, pt[["sal"]], pt[["rnd"]], RUNS, ITEMS)
