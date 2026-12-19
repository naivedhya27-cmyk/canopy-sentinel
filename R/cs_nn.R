## cs_nn.R - Canopy Sentinel network pieces: loads the stored 5 s sound windows, turns them into three-channel pictures (log-mel, PCEN, change over time), makes training views (crop, frequency and time masks, a raised background floor), builds the sound encoders (EfficientNet-B0 or ResNet-18, ImageNet weights or untrained), the contrastive loss (NT-Xent), embeddings, and a linear probe scored per recording
## Use: source("R/cs_nn.R") from cs_ssl.R and the scoring steps; Rscript R/cs_nn.R selftest [device=cpu]
## Not: cs_lib.R - that file turns raw files into numbers one file at a time; this one holds the batched network pieces the sound encoder trains with
suppressPackageStartupMessages({ library(data.table); library(torch); library(torchvision) })

## the stored windows: uint8 log-mel relative to each window's own peak, clamped at -80 dB, in shards
nn_load_windows <- function(au, items_f) {
  W <- fread(file.path(au, "audio_windows.csv"))
  sz <- W[, .(n = max(row)), by = shard][order(shard)]; sz[, off := cumsum(c(0, head(n, -1)))]
  W <- merge(W, sz[, .(shard, off)], by = "shard", sort = FALSE); W[, g := as.integer(off + row)]
  I <- fread(items_f)
  keep <- intersect(c("item_id", "source", "modality", "role", "split", "label", "label_hidden", "label_key", "taxon_key", "group", "quality", "year", "wg", "stratum"), names(I))
  W <- merge(W, I[, ..keep], by = "item_id", all.x = TRUE, sort = FALSE); setorder(W, g)
  X <- torch_cat(lapply(sz$shard, function(s) torch_load(file.path(au, sprintf("shard_%04d.pt", s)))), dim = 1)
  if (X$size(1) != sum(sz$n)) stop(sprintf("shards hold %d windows but the index lists %d", X$size(1), sum(sz$n)))
  list(W = W, X = X)
}
nn_db <- function(xb) xb$to(dtype = torch_float()) / 255 * 80 - 80

## PCEN on the mel power behind the stored log-mel: a causal smoother (time constant 1/s frames) as a 160-tap filter
nn_pcen <- function(LM, s = 0.025, alpha = 0.98, delta = 2, r = 0.5, eps = 1e-6, K = 160L) {
  B <- LM$size(1); Fq <- LM$size(2); Tn <- LM$size(3)
  M <- torch_pow(10, LM / 10) * 65536
  k <- rev(s * (1 - s)^(0:(K - 1))); k <- k / sum(k)
  w <- torch_tensor(k, dtype = torch_float(), device = LM$device)$view(c(1, 1, K))
  E <- nnf_conv1d(nnf_pad(M$reshape(c(B * Fq, 1, Tn)), c(K - 1L, 0L), mode = "replicate"), w)$reshape(c(B, Fq, Tn))
  torch_pow(M / torch_pow(eps + E, alpha) + delta, r) - delta^r
}
## three channels, each standardised within the window
nn_img <- function(LM) {
  Tn <- LM$size(3)
  Lp <- nnf_pad(LM, c(1L, 1L), mode = "replicate")
  D <- (Lp[, , 3:(Tn + 2)] - Lp[, , 1:Tn]) / 2
  x <- torch_stack(list(LM, nn_pcen(LM), D), dim = 2)
  mu <- x$mean(dim = c(3, 4), keepdim = TRUE); sd <- x$std(dim = c(3, 4), keepdim = TRUE)
  (x - mu) / (sd + 1e-5)
}
## a training view of one window: a 3.84 s crop, a raised background floor half the time, one frequency band and one time span masked
nn_view <- function(LM, width = 384L, fmask = 16L, tmask = 40L, p_floor = 0.5) {
  B <- LM$size(1); Tn <- LM$size(3); Fq <- LM$size(2)
  st <- sample.int(Tn - width + 1L, B, replace = TRUE)
  V <- torch_stack(lapply(seq_len(B), function(i) LM[i, , st[i]:(st[i] + width - 1L)]))
  fl <- ifelse(runif(B) < p_floor, runif(B, -70, -25), -200)
  V <- 10 * torch_log10(torch_pow(10, V / 10) + torch_tensor(10^(fl / 10), dtype = torch_float(), device = LM$device)$view(c(B, 1, 1)))
  for (i in seq_len(B)) {
    fw <- sample.int(fmask, 1); f0 <- sample.int(Fq - fw, 1); V[i, f0:(f0 + fw - 1L), ] <- -80
    tw <- sample.int(tmask, 1); t0 <- sample.int(width - tw, 1); V[i, , t0:(t0 + tw - 1L)] <- -80
  }
  V$clamp(min = -80, max = 0)
}
nn_backbone <- function(name = "efficientnet_b0", pretrained = TRUE) {
  m <- switch(name, efficientnet_b0 = model_efficientnet_b0(pretrained = pretrained), resnet18 = model_resnet18(pretrained = pretrained), stop("unknown backbone ", name))
  if (name == "resnet18") { m$fc <- nn_identity(); d <- 512L } else { m$classifier <- nn_identity(); d <- 1280L }
  list(net = m, dim = d)
}
nn_ntxent <- function(z1, z2, tau = 0.1) {
  B <- z1$size(1); z <- nnf_normalize(torch_cat(list(z1, z2), dim = 1), dim = 2)
  S <- torch_matmul(z, z$t()) / tau
  S <- S$masked_fill(torch_eye(2 * B, device = z$device)$to(dtype = torch_bool()), -1e4)
  nnf_cross_entropy(S, torch_tensor(c((B + 1):(2 * B), 1:B), dtype = torch_long(), device = z$device))
}
## embeddings of the full 5 s windows, in the order of idx
nn_embed <- function(net, X, idx, dev, bs = 128L) {
  net$eval(); nb <- ceiling(length(idx) / bs); out <- vector("list", nb)
  with_no_grad({ for (b in seq_len(nb)) { j <- idx[((b - 1) * bs + 1):min(b * bs, length(idx))]
    out[[b]] <- net(nn_img(nn_db(X[j, , ]$to(device = dev))))$to(device = "cpu", dtype = torch_float()) } })
  torch_cat(out, dim = 1)
}
## linear probe (multinomial, class-weighted), standardised on the training rows
nn_probe <- function(Etr, ytr, Eva, K, epochs = 300L, lr = 0.01, wd = 1e-3, dev = "cpu") {
  mu <- Etr$mean(dim = 1, keepdim = TRUE); sd <- Etr$std(dim = 1, keepdim = TRUE) + 1e-5
  A <- ((Etr - mu) / sd)$to(device = dev); V <- ((Eva - mu) / sd)$to(device = dev)
  y <- torch_tensor(ytr, dtype = torch_long(), device = dev)
  cnt <- tabulate(ytr, K); w <- torch_tensor(ifelse(cnt > 0, length(ytr) / (K * pmax(cnt, 1)), 0), dtype = torch_float(), device = dev)
  lin <- nn_linear(A$size(2), K)$to(device = dev); opt <- optim_adamw(lin$parameters, lr = lr, weight_decay = wd)
  for (e in seq_len(epochs)) { opt$zero_grad(); l <- nnf_cross_entropy(lin(A), y, weight = w); l$backward(); opt$step() }
  with_no_grad(list(va = nnf_log_softmax(lin(V), dim = 2)$cpu(), lin = lin, mu = mu, sd = sd))
}
## one score per recording: the mean of its windows' log-probabilities
nn_rec <- function(LP, item) { M <- as.matrix(LP); S <- rowsum(M, item); S / as.vector(table(item)[rownames(S)]) }

if (sys.nframe() == 0L && identical(commandArgs(TRUE)[1], "selftest")) {
  a <- commandArgs(TRUE); dev <- sub("^device=", "", c(grep("^device=", a, value = TRUE), "device=cpu")[1])
  torch_manual_seed(1); set.seed(1)
  xb <- torch_randint(0, 256, c(6, 128, 501), dtype = torch_uint8())$to(device = dev)
  LM <- nn_db(xb); P <- nn_pcen(LM); v <- nn_view(LM); im <- nn_img(v); imf <- nn_img(LM)
  stopifnot(identical(as.integer(im$shape), c(6L, 3L, 128L, 384L)), identical(as.integer(imf$shape), c(6L, 3L, 128L, 501L)), as.numeric(P$min()$cpu()) >= 0)
  bb <- nn_backbone("efficientnet_b0", pretrained = FALSE); bb$net$to(device = dev)
  z <- bb$net(im); stopifnot(identical(as.integer(z$shape), c(6L, 1280L)))
  proj <- nn_sequential(nn_linear(1280, 64), nn_relu(), nn_linear(64, 16))$to(device = dev)
  l <- nn_ntxent(proj(z), proj(bb$net(nn_img(nn_view(LM))))); l$backward()
  E <- torch_randn(60, 8); y <- rep(1:3, 20); E[y == 2, 1] <- E[y == 2, 1] + 4; E[y == 3, 2] <- E[y == 3, 2] + 4
  pr <- nn_probe(E, y, E, 3L, epochs = 200L); acc <- mean(max.col(as.matrix(pr$va)) == y)
  R <- nn_rec(pr$va, rep(1:30, each = 2)); stopifnot(nrow(R) == 30, acc > 0.9)
  cat(sprintf("NN selftest on %s: windows 6x128x501 -> views 6x3x128x384, PCEN min %.3f, EfficientNet-B0 embedding 6x1280, NT-Xent %.3f with gradients, probe accuracy %.2f: all pass\n",
              dev, as.numeric(P$min()$cpu()), l$item(), acc))
}
