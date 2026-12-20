## cs_dets.R - Canopy Sentinel animal finder for camera-trap frames: RF-DETR with COCO weights (torchvision) boxes the animals, people and vehicles in every frame, the best box is cut out and embedded with the same picture network as the whole frame, the kept boxes give an animal count, and boxes and counts are checked against ENA24's own hand-drawn boxes
## Use: Rscript R/cs_dets.R probe [n=4] [device=cpu] [res=560] | run [what=all|camera|photo] [device=auto] [threads=2] [res=560] [batch=8] [flush=100] [max=<n>] | crops [what=all] [model=convnext_tiny_22k|dinov2_s14|dinov2_b14] [pad=0.15] [batch=32] | eval [split=val] [ci=yes] (ci=yes: 95% intervals for the logged reading from the same saved boxes, no new read) | status   [data=<dir>]
## Not: cs_pics.R - that embeds the whole frame, where a far or small animal fills a few percent of it; this finds the animal first and embeds it at full size
suppressPackageStartupMessages({ library(data.table); library(torch); library(torchvision) })
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
source(file.path(here, "cs_lib.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); FE <- file.path(DATA, "feats"); LG <- file.path(ROOT, "logs")
torch_set_num_threads(as.integer(kv("threads", "2")))
dev <- kv("device", if (verb == "probe") "cpu" else "auto"); dev <- if (dev == "auto") (if (cuda_is_available()) "cuda" else "cpu") else dev
if (dev == "cuda") { f <- get0("cuda_set_per_process_memory_fraction", envir = asNamespace("torch"), inherits = FALSE); if (is.function(f)) f(0.6) }   # the laptop GPU is shared: 60% at most
MODEL <- kv("model", "convnext_tiny_22k")
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
DETS <- file.path(FE, "dets_rfdetr_base.csv")

## COCO classes kept as a candidate animal, person or vehicle (ENA24 labels people and vehicles too); a box of any other class (bench, plant) is never used
KEEP <- c("person", "bicycle", "car", "motorcycle", "truck", "bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear", "zebra", "giraffe", "teddy bear")

## a frame read for the detector: libjpeg decodes a large frame at a reduced scale (a 20-megapixel Kruger frame reads in a fraction of the time),
## then it is set to the detector's square working size (RF-DETR squares every input itself), so frames of any shape batch together
load_sq <- function(p, res) {
  im <- magick::image_read(p, defines = c("jpeg:size" = sprintf("%dx%d", 2L * res, 2L * res)))[1]
  im <- magick::image_scale(magick::image_convert(im, colorspace = "sRGB"), sprintf("%dx%d!", res, res))
  a <- as.integer(magick::image_data(im, channels = "rgb"))   # [h, w, 3]
  torch_tensor(aperm(a, c(3, 1, 2)) / 255, dtype = torch_float())
}
iou <- function(a, B) { ix <- pmax(0, pmin(a[3], B[, 3]) - pmax(a[1], B[, 1])); iy <- pmax(0, pmin(a[4], B[, 4]) - pmax(a[2], B[, 2]))
  inter <- ix * iy; inter / pmax((a[3] - a[1]) * (a[4] - a[2]) + (B[, 3] - B[, 1]) * (B[, 4] - B[, 2]) - inter, 1e-9) }
detector <- function() { m <- model_rfdetr_base(pretrained = TRUE); m$eval(); m$to(device = dev); m }
## boxes for a batch of square frames, put back in each frame's original pixels; NULL for a frame with no box at 0.05 or more
detect_batch <- function(m, xs, w0, h0, res) {
  mu <- torch_tensor(CS$mean, device = dev)$view(c(1, 3, 1, 1)); sdv <- torch_tensor(CS$sd, device = dev)$view(c(1, 3, 1, 1))
  dl <- with_no_grad(m((torch_stack(xs)$to(device = dev) - mu) / sdv))$detections
  lapply(seq_along(dl), function(q) { d <- dl[[q]]; sc <- as.numeric(d$scores$cpu()); keep <- head(which(sc >= 0.05), 30); if (!length(keep)) return(NULL)
    B <- as.matrix(d$boxes$cpu())[keep, , drop = FALSE]; B[, c(1, 3)] <- B[, c(1, 3)] * (w0[q] / res); B[, c(2, 4)] <- B[, c(2, 4)] * (h0[q] / res)
    data.table(k = seq_along(keep), x1 = B[, 1], y1 = B[, 2], x2 = B[, 3], y2 = B[, 4], score = sc[keep], cls = coco_classes(as.integer(d$labels$cpu())[keep])) })
}
## the detector often gives one animal several class guesses on the same spot (cat, dog, bear); boxes overlapping at IoU 0.5 or more are one animal, the highest score kept
nms_agn <- function(D, thr = 0.5) { D <- D[order(-score)]; if (nrow(D) < 2) return(D); B <- as.matrix(D[, .(x1, y1, x2, y2)]); keep <- integer()
  for (i in seq_len(nrow(B))) if (!length(keep) || max(iou(B[i, ], B[keep, , drop = FALSE])) < thr) keep <- c(keep, i)
  D[keep] }
row0 <- function(id, k, why = NA_character_) data.table(item_id = id, k = k, x1 = NA_real_, y1 = NA_real_, x2 = NA_real_, y2 = NA_real_, score = NA_real_, cls = NA_character_, why = why)
## what = camera (ENA24 and Kruger frames), photo (iNaturalist photos, where a bird is often small in the frame too) or all
cams <- function(what = "camera") {
  src <- switch(what, camera = c("ena24", "kruger"), photo = "inaturalist", all = c("ena24", "kruger", "inaturalist"), stop("what is camera, photo or all"))
  I <- fread(file.path(DATA, "items", "items.csv"))[source %in% src & modality == "picture" & on_disk == TRUE & !(role %in% c("excluded", "unused"))]
  ## the original size, read whole by the full-decode picture step (the reduced-scale reading for DINOv2 does not keep it, so the ConvNeXt step's sizes stand in)
  pf <- file.path(FE, sprintf("pics_%s_rows.csv", unique(c(MODEL, "convnext_tiny_22k"))))
  P <- rbindlist(lapply(pf[file.exists(pf)], function(f) { x <- fread(f); x[ok == TRUE & is.finite(suppressWarnings(as.numeric(w))) & is.finite(suppressWarnings(as.numeric(h))), .(item_id, w = as.numeric(w), h = as.numeric(h))] }))[!duplicated(item_id)]
  merge(I, P, by = "item_id")
}
## ENA24's boxes are drawn on the 2048 x 1536 originals while LILA serves the frames at another size, so each box is scaled to the file's own size
gt_boxes <- function(C) { G <- fread(file.path(DATA, "meta", "cam_ena24.csv"), select = c("image_id", "label", "bbox_s", "width", "height"), colClasses = list(character = "image_id"))[!is.na(bbox_s) & nzchar(bbox_s)]
  v <- tstrsplit(G$bbox_s, " ", fixed = TRUE); G[, `:=`(item_id = paste0("ena:", image_id), x1 = as.numeric(v[[1]]), y1 = as.numeric(v[[2]]))]
  G[, `:=`(x2 = x1 + as.numeric(v[[3]]), y2 = y1 + as.numeric(v[[4]]))]
  G <- merge(G, C[, .(item_id, w, h)], by = "item_id"); G[, `:=`(x1 = x1 * w / width, x2 = x2 * w / width, y1 = y1 * h / height, y2 = y2 * h / height)]; G[] }

if (verb == "probe") {
  n <- as.integer(kv("n", "4")); C <- cams(); G <- gt_boxes(C); set.seed(2026)
  pick <- C[item_id %in% G$item_id & split == "val"][sample(.N, min(n, .N))]
  m <- detector(); say("RF-DETR base (COCO) loaded on %s", dev)
  res <- as.integer(kv("res", "560"))
  for (i in seq_len(nrow(pick))) { t1 <- Sys.time(); D <- detect_batch(m, list(load_sq(pick$file[i], res)), pick$w[i], pick$h[i], res)[[1]]
    g <- G[item_id == pick$item_id[i]]; say("%s  %s  %d x %d  %d hand box(es)  %.2f s", pick$item_id[i], g$label[1], pick$w[i], pick$h[i], nrow(g), as.numeric(difftime(Sys.time(), t1, units = "secs")))
    if (is.null(D)) { say("   no box at 0.05 or more"); next }
    gb <- as.matrix(g[, .(x1, y1, x2, y2)])
    for (j in seq_len(min(4, nrow(D)))) say("   %-10s score %.3f  IoU with the best hand box %.2f", D$cls[j], D$score[j], max(vapply(seq_len(nrow(gb)), function(r) iou(gb[r, ], as.matrix(D[j, .(x1, y1, x2, y2)])), 0))) }
}

if (verb == "run") {
  res <- as.integer(kv("res", "560")); bs <- as.integer(kv("batch", "8")); C <- cams(kv("what", "all"))
  done <- if (file.exists(DETS)) unique(fread(DETS, select = "item_id")$item_id) else character()
  C <- C[!(item_id %in% done)]; if (!is.null(kv("max"))) C <- head(C, as.integer(kv("max")))
  fl <- as.integer(kv("flush", "100"))
  m <- detector(); t0 <- Sys.time(); buf <- list(); n_done <- 0L; td <- 0; tm <- 0; say("RUN %d frames on %s, %d at a time at %d x %d", nrow(C), dev, bs, res, res)
  for (b in split(seq_len(nrow(C)), ceiling(seq_len(nrow(C)) / bs))) {
    xs <- list(); got <- integer(); t1 <- Sys.time()
    for (j in b) { r <- tryCatch(load_sq(C$file[j], res), error = function(e) e)
      if (inherits(r, "error")) buf[[length(buf) + 1]] <- row0(C$item_id[j], -1L, substr(conditionMessage(r), 1, 200)) else { xs[[length(xs) + 1]] <- r; got <- c(got, j) } }
    t2 <- Sys.time(); td <- td + as.numeric(difftime(t2, t1, units = "secs"))
    if (length(xs)) { DL <- tryCatch(detect_batch(m, xs, C$w[got], C$h[got], res), error = function(e) e)
      if (inherits(DL, "error")) { for (j in got) buf[[length(buf) + 1]] <- row0(C$item_id[j], -1L, substr(conditionMessage(DL), 1, 200)) }
      else for (q in seq_along(got)) buf[[length(buf) + 1]] <- if (is.null(DL[[q]])) row0(C$item_id[got[q]], 0L) else cbind(data.table(item_id = C$item_id[got[q]]), DL[[q]], why = NA_character_) }   # a frame with no box still gets a row (k = 0), so a rerun never reads it again
    tm <- tm + as.numeric(difftime(Sys.time(), t2, units = "secs")); n_done <- n_done + length(b)
    if (length(buf) >= fl || n_done == nrow(C)) { fwrite(rbindlist(buf, use.names = TRUE), DETS, append = file.exists(DETS)); buf <- list()
      say("  %d of %d frames, %.1f min (reading the frames %.0f s, finding %.0f s)", n_done, nrow(C), as.numeric(difftime(Sys.time(), t0, units = "mins")), td, tm) }
  }
  D <- fread(DETS); say("RUN done: %d frames, %d with a kept box at 0.30 or more, %d refused; %.1f min on %s", uniqueN(D$item_id),
                        uniqueN(D[k >= 1 & score >= 0.3 & cls %in% KEEP, item_id]), uniqueN(D[k < 0, item_id]), as.numeric(difftime(Sys.time(), t0, units = "mins")), dev)
}

if (verb == "crops") {
  pad <- as.numeric(kv("pad", "0.15")); bs <- as.integer(kv("batch", "32"))
  D <- fread(DETS)[k >= 1 & cls %in% KEEP][order(item_id, -score)][!duplicated(item_id)]   # the best kept box of each frame
  C <- merge(cams(kv("what", "all"))[, .(item_id, file, w, h)], D[, .(item_id, x1, y1, x2, y2, score, cls)], by = "item_id")
  rows_f <- file.path(FE, sprintf("crops_%s_rows.csv", MODEL))
  ## fresh=yes starts this network's crops again (its shards and rows removed first); never for the live network's crops
  if (kv("fresh", "no") == "yes") { if (MODEL == "convnext_tiny_22k") stop("fresh=yes is refused for convnext_tiny_22k: the live heads read those crops")
    old <- c(list.files(FE, sprintf("^crops_%s_\\d+\\.pt$", MODEL), full.names = TRUE), rows_f[file.exists(rows_f)]); unlink(old); say("FRESH: %d earlier files of %s crops removed", length(old), MODEL) }
  done <- if (file.exists(rows_f)) fread(rows_f)$item_id else character()
  C <- C[!(item_id %in% done)]
  m <- if (startsWith(MODEL, "dinov2_")) { z <- c(dinov2_s14 = "small", dinov2_b14 = "base")[[MODEL]]; source(file.path(here, "cs_vit.R")); cs_dinov2(z, dir = file.path(DATA, "models", "hf", paste0("facebook__dinov2-", z))) } else
    switch(MODEL, convnext_tiny_22k = { m0 <- model_convnext_tiny_22k(pretrained = TRUE); m0$head <- nn_identity(); m0 }, stop("crops use a whole-frame network: model=convnext_tiny_22k, dinov2_s14 or dinov2_b14"))
  m$eval(); m$to(device = dev)
  sh <- length(list.files(FE, sprintf("^crops_%s_\\d+\\.pt$", MODEL))); t0 <- Sys.time()
  for (b in split(seq_len(nrow(C)), ceiling(seq_len(nrow(C)) / bs))) {
    xs <- list(); ok <- logical(length(b)); why <- character(length(b))
    for (j in seq_along(b)) { q <- C[b[j]]
      r <- tryCatch({ im <- magick::image_read(q$file, defines = c("jpeg:size" = "2048x2048"))[1]; im <- magick::image_convert(im, colorspace = "sRGB")
        inf <- magick::image_info(im); s <- inf$width / q$w
        ## a square around the box centre, the box's longer side plus pad on each side, kept inside the frame
        cx <- (q$x1 + q$x2) / 2 * s; cy <- (q$y1 + q$y2) / 2 * s; sd_ <- min(max(q$x2 - q$x1, q$y2 - q$y1) * s * (1 + 2 * pad), inf$width, inf$height)
        x0 <- min(max(0, cx - sd_ / 2), inf$width - sd_); y0 <- min(max(0, cy - sd_ / 2), inf$height - sd_)
        cr <- magick::image_crop(im, sprintf("%dx%d+%d+%d", max(1L, as.integer(sd_)), max(1L, as.integer(sd_)), as.integer(x0), as.integer(y0)))
        cs_image_tensor(magick::image_scale(cr, sprintf("%dx%d!", CS$img, CS$img))) }, error = function(e) e)
      if (inherits(r, "error")) why[j] <- substr(conditionMessage(r), 1, 200) else { ok[j] <- TRUE; xs[[length(xs) + 1]] <- r } }
    if (length(xs)) { with_no_grad({ E <- m(torch_stack(xs)$to(device = dev))$to(device = "cpu", dtype = torch_float16()) })
      sh <- sh + 1; torch_save(E, file.path(FE, sprintf("crops_%s_%04d.pt", MODEL, sh))) }
    rr <- data.table(item_id = C$item_id[b], ok, why, score = C$score[b], cls = C$cls[b], shard = fifelse(ok, sh, NA_integer_))
    rr[ok == TRUE, row := seq_len(.N)]; fwrite(rr, rows_f, append = file.exists(rows_f))
  }
  R <- fread(rows_f); say("CROPS %s: %d frames with a kept box, %d embedded, %d refused; %.1f min on %s", MODEL, nrow(R), sum(R$ok), sum(!R$ok), as.numeric(difftime(Sys.time(), t0, units = "mins")), dev)
}

## average precision at IoU 0.5 with one class for every box (the finder's COCO classes do not name ENA24's species): every kept box at 0.05 or more after joining,
## taken by score and matched to the unmatched hand box it overlaps most at IoU 0.5 or more; all-point interpolation of the precision-recall curve
ap50 <- function(Dall, G) {
  Dall <- Dall[order(-score)]; Gs <- split(G, by = "item_id"); used <- new.env(); tpv <- logical(nrow(Dall))
  for (i in seq_len(nrow(Dall))) { id <- Dall$item_id[i]; g <- Gs[[id]]; if (is.null(g)) next
    ov <- iou(c(Dall$x1[i], Dall$y1[i], Dall$x2[i], Dall$y2[i]), as.matrix(g[, .(x1, y1, x2, y2)])); u <- used[[id]]; if (is.null(u)) u <- logical(nrow(g))
    ov[u] <- -1; j <- which.max(ov); if (length(j) && ov[j] >= 0.5) { tpv[i] <- TRUE; u[j] <- TRUE; assign(id, u, envir = used) } }
  tp <- cumsum(tpv); rec <- tp / nrow(G); prec <- tp / seq_along(tpv)
  mpre <- c(0, prec, 0); mrec <- c(0, rec, 1); for (i in rev(seq_len(length(mpre) - 1))) mpre[i] <- max(mpre[i], mpre[i + 1])
  ix <- which(mrec[-1] != mrec[-length(mrec)]); sum((mrec[ix + 1] - mrec[ix]) * mpre[ix + 1])
}

## boxes and counts against ENA24's hand-drawn boxes, and empty against animal frames in Kruger; the threshold is chosen on validation, a test read is logged by cs_eval.R
if (verb == "eval") {
  sp <- kv("split", "val"); tr_f <- file.path(LG, "test_reads.csv"); mh <- unname(digest::digest(file = DETS, algo = "md5"))
  ## a test read happens once for the frozen boxes (plan 5): refused when the same detections were already scored on test, and logged when made
  ## ci=yes recomputes the logged reading from the same saved boxes and gives the box AP and the Kruger AUROC their 95% intervals; nothing is chosen, so no new read is logged
  CIM <- kv("ci", "no") == "yes"
  if (!CIM && sp == "test" && file.exists(tr_f) && kv("again", "no") != "yes" && any(fread(tr_f)$model_md5 == mh)) stop("these boxes were already scored on test; a frozen output is scored on test once (plan 5)")
  C <- cams(); G <- gt_boxes(C); D <- fread(DETS)[k >= 1 & cls %in% KEEP]
  ids <- C[item_id %in% G$item_id & split == sp, item_id]; G <- G[item_id %in% ids]; gn <- G[, .N, by = item_id]
  K <- C[source == "kruger" & split == sp]; out <- list()
  ap <- ap50(D[item_id %in% ids][, nms_agn(.SD), by = item_id], G); say("box average precision at IoU 0.5 (%s, %d frames, %d hand boxes): %.4f", sp, length(ids), nrow(G), ap)
  if (CIM) { I <- fread(file.path(DATA, "items", "items.csv"), select = c("item_id", "group"))
    gof <- function(g) { g <- as.character(g); k <- is.na(g) | !nzchar(g); g[k] <- paste0("item", which(k)); g }
    Dn <- D[item_id %in% ids][, nms_agn(.SD), by = item_id]; Gi <- split(G, by = "item_id"); Di <- split(Dn, by = "item_id")
    ## a box only ever matches a hand box of its own frame, taken in score order inside that frame, so each frame's hits are worked out once (as ap50 does);
    ## a resample stacks its frames' scores, hits and hand-box counts, a frame drawn twice counted twice; frames sit in the saved boxes' order, so ties break as in ap50
    ids <- c(intersect(unique(Dn$item_id), ids), setdiff(ids, Dn$item_id))
    PF <- lapply(ids, function(id) { d <- Di[[id]]; g <- Gi[[id]]; n <- if (is.null(g)) 0L else nrow(g)
      if (is.null(d) || !nrow(d)) return(list(s = numeric(), h = logical(), n = n))
      d <- d[order(-score)]; h <- logical(nrow(d))
      if (n) { gm <- as.matrix(g[, .(x1, y1, x2, y2)]); u <- logical(n)
        for (i in seq_len(nrow(d))) { ov <- iou(c(d$x1[i], d$y1[i], d$x2[i], d$y2[i]), gm); ov[u] <- -1; j <- which.max(ov); if (length(j) && ov[j] >= 0.5) { h[i] <- TRUE; u[j] <- TRUE } } }
      list(s = d$score, h = h, n = n) })
    ap_from <- function(s, h, n) { o <- order(-s); tp <- cumsum(h[o]); rec <- tp / n; prec <- tp / seq_along(o)
      mpre <- rev(cummax(rev(c(0, prec, 0)))); mrec <- c(0, rec, 1); ix <- which(mrec[-1] != mrec[-length(mrec)]); sum((mrec[ix + 1] - mrec[ix]) * mpre[ix + 1]) }
    apb <- function(ix) { s <- unlist(lapply(PF[ix], `[[`, "s")); if (!length(s)) return(0)
      ap_from(s, unlist(lapply(PF[ix], `[[`, "h")), sum(vapply(PF[ix], `[[`, 0L, "n"))) }
    say("  per-frame matching again gives box AP %.4f (ap50 above %.4f)", apb(seq_along(ids)), ap)
    ca <- cs_boot_ci(apb, length(ids), B = 1000, seed = 2026, groups = gof(I$group[match(ids, I$item_id)]))
    mx <- D[item_id %in% K$item_id, .(mx = max(score)), by = item_id]; K2 <- merge(K[, .(item_id, empty = role == "empty")], mx, by = "item_id", all.x = TRUE); K2[is.na(mx), mx := 0]
    ck <- cs_boot_ci(function(ix) cs_auroc(-K2$mx[ix], K2$empty[ix]), nrow(K2), B = 1000, seed = 2026, groups = gof(I$group[match(K2$item_id, I$item_id)]))
    L0 <- fread(file.path(LG, "dets_eval.csv"))[split == sp][.N]
    CI <- data.table(metric = c("animal finder, box AP at IoU 0.5", "Kruger frames with no animal told apart from frames with one, AUROC"), est_logged = c(L0$box_ap50, L0$kruger_empty_auroc),
                     est_again = round(c(ca[["est"]], ck[["est"]]), 4), lo = round(c(ca[["lo"]], ck[["lo"]]), 4), hi = round(c(ca[["hi"]], ck[["hi"]]), 4))
    CI[, `:=`(same = abs(est_logged - est_again) < 1e-4, n = c(length(ids), nrow(K2)), time = stamp(), split = sp, B = 1000L, seed = 2026L,
              how = "recomputed from the same saved boxes (feats/dets_rfdetr_base.csv) and hand boxes; 1,000 resamples of whole site groups, a frame drawn twice matched twice; nothing is chosen, so no new read is logged")]
    fwrite(CI, file.path(LG, "dets_eval_ci.csv")); print(CI[, .(metric, est_logged, est_again, lo, hi, same, n)]); quit(save = "no") }
  for (tau in c(0.1, 0.2, 0.3, 0.4, 0.5, 0.6)) { Dt <- D[score >= tau & item_id %in% ids]; Dt <- Dt[, nms_agn(.SD), by = item_id]
    hit <- G[, { db <- as.matrix(Dt[item_id == .BY$item_id, .(x1, y1, x2, y2)])
      .(hit = if (!nrow(db)) rep(FALSE, .N) else vapply(seq_len(.N), function(r) max(iou(c(x1[r], y1[r], x2[r], y2[r]), db)) >= 0.5, TRUE)) }, by = item_id]
    tp <- Dt[, { gb <- as.matrix(G[item_id == .BY$item_id, .(x1, y1, x2, y2)])
      .(tp = if (!nrow(gb)) rep(FALSE, .N) else vapply(seq_len(.N), function(r) max(iou(c(x1[r], y1[r], x2[r], y2[r]), gb)) >= 0.5, TRUE)) }, by = item_id]
    pn <- Dt[, .(pred = .N), by = item_id]; cn <- merge(gn, pn, by = "item_id", all.x = TRUE); cn[is.na(pred), pred := 0L]
    mx <- D[item_id %in% K$item_id, .(mx = max(score)), by = item_id]; K2 <- merge(K[, .(item_id, empty = role == "empty")], mx, by = "item_id", all.x = TRUE); K2[is.na(mx), mx := 0]
    out[[length(out) + 1]] <- data.table(time = stamp(), split = sp, threshold = tau, frames = length(ids), hand_boxes = nrow(G),
      box_recall = round(mean(hit$hit), 4), box_precision = round(if (nrow(tp)) mean(tp$tp) else NA_real_, 4),
      count_exact = round(mean(cn$pred == cn$N), 4), count_mae = round(mean(abs(cn$pred - cn$N)), 4),
      multi_frames = sum(cn$N >= 2), multi_count_exact = round(if (any(cn$N >= 2)) mean(cn[N >= 2, pred == N]) else NA_real_, 4),
      frames_found = round(mean(cn$pred >= 1), 4), kruger_frames = nrow(K2), kruger_empty_auroc = round(cs_auroc(-K2$mx, K2$empty), 4), box_ap50 = round(ap, 4)) }
  E <- rbindlist(out); cs_log_append(E, file.path(LG, "dets_eval.csv")); print(E[, !"time"])
  if (sp == "test") fwrite(data.table(time = stamp(), what = "animal finder boxes and counts test", model_md5 = mh, data_md5 = unname(digest::digest(file = file.path(DATA, "items", "items.csv"), algo = "md5")),
                                      n = length(ids), plan = "9.0"), tr_f, append = file.exists(tr_f))
}

if (verb == "status") { if (file.exists(DETS)) { D <- fread(DETS); say("DETS %d frames; %d boxes kept at 0.30 or more", uniqueN(D$item_id), nrow(D[k >= 1 & score >= 0.3 & cls %in% KEEP])) } else say("no detections yet")
  f <- file.path(FE, sprintf("crops_%s_rows.csv", MODEL)); if (file.exists(f)) { R <- fread(f); say("CROPS %d rows, %d embedded", nrow(R), sum(R$ok)) } }
