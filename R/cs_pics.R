## cs_pics.R - Canopy Sentinel picture step: pretrained picture embeddings (ConvNeXt-Tiny, ImageNet-22k) for every camera-trap frame and iNaturalist photo, a blur score per picture, and the ENA24 near-duplicate groups (embedding cosine 0.95 or more, connected components) that its splits are drawn on
## Use: Rscript R/cs_pics.R probe | embed [model=convnext_tiny_22k|dinov2_s14|dinov2_b14] [threads=2] [batch=32] [device=auto] | dups [thr=0.95] | unfail   [data=<dir>]
## Not: cs_feats.R - that step reads sound; pictures need a different reader, a pretrained vision network and the duplicate grouping
suppressPackageStartupMessages({ library(data.table); library(torch); library(torchvision) })
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
source(file.path(here, "cs_lib.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "probe"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); FE <- file.path(DATA, "feats"); dir.create(FE, showWarnings = FALSE)
torch_set_num_threads(as.integer(kv("threads", "2")))
dev <- kv("device", "auto"); dev <- if (dev == "auto") (if (cuda_is_available()) "cuda" else "cpu") else dev
if (dev == "cuda") { f <- get0("cuda_set_per_process_memory_fraction", envir = asNamespace("torch"), inherits = FALSE); if (is.function(f)) f(0.6) }   # the laptop GPU is shared: 60% at most
MODEL <- kv("model", "convnext_tiny_22k")
say <- function(...) cat(sprintf(...), "\n", sep = "")

backbone <- function(name = MODEL) {
  ## DINOv2 (self-supervised, no label in its training) is read from its published safetensors by cs_vit.R; the torchvision networks come with their own weights
  if (startsWith(name, "dinov2_")) { z <- c(dinov2_s14 = "small", dinov2_b14 = "base")[[name]]; source(file.path(here, "cs_vit.R"))
    return(cs_dinov2(z, dir = file.path(DATA, "models", "hf", paste0("facebook__dinov2-", z)))) }
  m <- switch(name, convnext_tiny_22k = model_convnext_tiny_22k(pretrained = TRUE), convnext_tiny_1k = model_convnext_tiny_1k(pretrained = TRUE),
              efficientnet_b0 = model_efficientnet_b0(pretrained = TRUE), resnet50 = model_resnet50(pretrained = TRUE))
  m$eval(); m
}
## the pooled feature vector: the network's last layer before the class scores
embed_fn <- function(m) {
  if (inherits(m, "cs_dinov2")) return(function(x) m(x))   # DINOv2: the class token beside the mean patch token
  nm <- names(m$children)
  if ("head" %in% nm) { m$head <- nn_identity(); return(function(x) m(x)) }   # ConvNeXt: pooled, normalised features
  if ("classifier" %in% nm) {
    cl <- m$classifier; k <- length(cl$children)
    function(x) { h <- m$features(x); if ("avgpool" %in% nm) h <- m$avgpool(h); for (i in seq_len(k - 1)) h <- cl[[i]](h); torch_flatten(h, start_dim = 2) }
  } else if ("fc" %in% nm) { m$fc <- nn_identity(); function(x) m(x) } else stop("unknown network layout: ", paste(nm, collapse = " "))
}

if (verb == "probe") {
  t0 <- Sys.time(); m <- backbone(); say("loaded %s in %.1f s; device %s", MODEL, as.numeric(difftime(Sys.time(), t0, units = "secs")), dev)
  say("children: %s", paste(names(m$children), collapse = " "))
  if ("classifier" %in% names(m$children)) print(m$classifier)
  f <- embed_fn(m); m$to(device = dev)
  x <- torch_randn(2, 3, 224, 224, device = dev); t1 <- Sys.time()
  with_no_grad({ e <- f(x) }); say("embedding %s in %.2f s for 2 pictures", paste(e$shape, collapse = "x"), as.numeric(difftime(Sys.time(), t1, units = "secs")))
}

if (verb == "embed") {
  I <- fread(file.path(DATA, "items", "items.csv"))[modality == "picture" & on_disk == TRUE & !(role %in% c("excluded", "unused"))]
  rows_f <- file.path(FE, sprintf("pics_%s_rows.csv", MODEL)); fast <- startsWith(MODEL, "dinov2_")
  ## fresh=yes starts a network's embedding over (never the shipped ConvNeXt one): its shards and rows are set aside first
  if (kv("fresh", "no") == "yes") { if (MODEL == "convnext_tiny_22k") stop("fresh=yes is refused for the shipped network")
    old <- c(list.files(FE, sprintf("^pics_%s_\\d+\\.pt$", MODEL), full.names = TRUE), rows_f[file.exists(rows_f)]); say("FRESH: %d earlier files of %s removed", length(old), MODEL); unlink(old) }
  done <- if (file.exists(rows_f)) fread(rows_f)$item_id else character()
  I <- I[!(item_id %in% done)]; bs <- as.integer(kv("batch", "32"))
  m <- backbone(); f <- embed_fn(m); m$to(device = dev)
  sh <- length(list.files(FE, sprintf("^pics_%s_\\d+\\.pt$", MODEL))); t0 <- Sys.time()
  for (b in split(seq_len(nrow(I)), ceiling(seq_len(nrow(I)) / bs))) {
    xs <- list(); ok <- logical(length(b)); why <- character(length(b)); blur <- rep(NA_real_, length(b)); w0 <- h0 <- rep(NA_integer_, length(b))
    for (j in seq_along(b)) { p <- I$file[b[j]]
      r <- tryCatch(if (fast) {   # DINOv2: one reduced-scale decode; size and blur are already on the ConvNeXt rows
        im <- magick::image_read(p, defines = c("jpeg:size" = sprintf("%dx%d", 2L * CS$img, 2L * CS$img)))[1]; inf <- magick::image_info(im)
        if (inf$width < 32 || inf$height < 32) stop("picture smaller than 32 px")
        cs_image_tensor(magick::image_scale(magick::image_convert(im, colorspace = "sRGB"), sprintf("%dx%d!", CS$img, CS$img))) } else {
        im <- magick::image_read(p)[1]; inf <- magick::image_info(im); w0[j] <- inf$width; h0[j] <- inf$height   # the first frame of a multi-frame file
        if (inf$width < 32 || inf$height < 32) stop("picture smaller than 32 px")
        blur[j] <- cs_blur(p); cs_image_tensor(cs_read_image(p)) }, error = function(e) e)
      if (inherits(r, "error")) why[j] <- substr(conditionMessage(r), 1, 200) else { ok[j] <- TRUE; xs[[length(xs) + 1]] <- r } }
    if (length(xs)) { with_no_grad({ E <- f(torch_stack(xs)$to(device = dev))$to(device = "cpu", dtype = torch_float16()) })
      sh <- sh + 1; torch_save(E, file.path(FE, sprintf("pics_%s_%04d.pt", MODEL, sh))) }
    rr <- data.table(item_id = I$item_id[b], ok, why, blur, w = w0, h = h0, shard = fifelse(ok, sh, NA_integer_))
    rr[ok == TRUE, row := seq_len(.N)]; fwrite(rr, rows_f, append = file.exists(rows_f))
  }
  R <- fread(rows_f); say("EMBED %s: %d pictures, %d embedded, %d refused (%s); %.1f min on %s", MODEL, nrow(R), sum(R$ok), sum(!R$ok),
                         paste(head(unique(R$why[!R$ok]), 3), collapse = " | "), as.numeric(difftime(Sys.time(), t0, units = "mins")), dev)
}

## refusals set aside under a dated name, so the next embed run reads those pictures again after a reader fix; every refusal stays on file
if (verb == "unfail") { rows_f <- file.path(FE, sprintf("pics_%s_rows.csv", MODEL)); R <- fread(rows_f); bad <- R[ok != TRUE | is.na(ok)]
  if (nrow(bad)) { fwrite(bad, file.path(FE, sprintf("pics_%s_fail_%s.csv", MODEL, format(Sys.time(), "%Y%m%d_%H%M%S")))); fwrite(R[ok == TRUE], rows_f, quote = FALSE) }   # kept rows carry no reason text, so nothing is quoted
  say("UNFAIL %d refused pictures set aside; the next embed run reads them again", nrow(bad)) }

if (verb == "dups") {
  thr <- as.numeric(kv("thr", "0.95"))
  R <- fread(file.path(FE, sprintf("pics_%s_rows.csv", MODEL)))[ok == TRUE]
  E <- lapply(sort(unique(R$shard)), function(s) torch_load(file.path(FE, sprintf("pics_%s_%04d.pt", MODEL, s)))$to(dtype = torch_float()))
  R <- R[order(shard, row)]; X <- torch_cat(E, dim = 1); X <- X / X$norm(dim = 2, keepdim = TRUE)
  e <- which(startsWith(R$item_id, "ena:")); Xe <- X[e, ]; S <- as.matrix(Xe$matmul(Xe$t())$cpu())
  A <- which(S >= thr & upper.tri(S), arr.ind = TRUE)
  parent <- seq_along(e); find <- function(i) { while (parent[i] != i) { parent[i] <<- parent[parent[i]]; i <- parent[i] }; i }
  for (r in seq_len(nrow(A))) { a <- find(A[r, 1]); b <- find(A[r, 2]); if (a != b) parent[max(a, b)] <- min(a, b) }
  g <- vapply(seq_along(e), find, 1L)
  D <- data.table(image_id = sub("^ena:", "", R$item_id[e]), dup_group = g)
  fwrite(D, file.path(DATA, "meta", "ena24_groups.csv"))
  say("DUPS ENA24: %d pictures in %d groups at cosine %.2f or more; largest group %d; pairs joined %d", nrow(D), uniqueN(D$dup_group), thr, max(table(D$dup_group)), nrow(A))
}
