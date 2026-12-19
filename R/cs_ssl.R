## cs_ssl.R - Canopy Sentinel sound encoder: picks the ImageNet backbone by a linear probe on validation recordings, adapts it with a contrastive objective (SimCLR, NT-Xent) on unlabelled training and validation windows, fine-tunes a species head with class-balanced sampling, and writes embeddings and species scores for every stored window
## Use: Rscript R/cs_ssl.R pick | ssl [backbone=] [epochs=20] [batch=128] [lr=3e-4] [tau=0.1] [seed=2026] [amp=1] | tune [from=ssl|imagenet] [ssl_seed=2026] [epochs=12] [batch=96] [seed=2026] | embed enc=imagenet|random|ssl|tune [backbone=] [seed=2026] | status   [data=<dir>] [device=cuda|cpu] [threads=4] [limit=N: a smoke run on N windows, outputs named smoke_]
## Not: cs_nn.R - that file holds the pieces; this is the step that trains with them, keeps the logs and writes the outputs the scoring steps read
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
source(file.path(here, "cs_lib.R")); source(file.path(here, "cs_nn.R"))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data")))
AU <- file.path(DATA, "feats", "audio"); MD <- file.path(DATA, "models"); LG <- file.path(ROOT, "logs"); ITEMS <- file.path(DATA, "items", "items.csv")
for (d in c(MD, LG)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
nth <- as.integer(kv("threads", "4")); hl <- Sys.getenv("CS_HEAT_LIB"); if (nzchar(hl) && file.exists(hl)) { source(hl); nth <- heat_threads(nth) }
torch_set_num_threads(nth)
dev <- kv("device", if (cuda_is_available()) "cuda" else "cpu")
if (dev == "cuda") { f <- get0("cuda_set_per_process_memory_fraction", envir = asNamespace("torch"), inherits = FALSE); if (is.function(f)) f(0.6) }
seed <- as.integer(kv("seed", "2026")); set.seed(seed); torch_manual_seed(seed)
say <- function(...) cat(sprintf(...), "\n", sep = "")
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
mins <- function(t0) as.numeric(difftime(Sys.time(), t0, units = "mins"))
## limit=N is a smoke run: N windows per set, outputs under smoke_ names, the real outputs untouched
LIM <- as.integer(kv("limit", "0")); SMOKE <- LIM > 0; pre <- if (SMOKE) "smoke_" else ""
cap <- function(D) { if (!SMOKE || NROW(D) <= LIM) return(D); i <- sort(sample.int(NROW(D), LIM)); if (is.data.frame(D)) D[i] else D[i] }
SSL_SEED <- as.integer(kv("ssl_seed", "2026"))
## a batch of stored windows by row number: the rows are worked out by plain R first, because the tensor's own [ reads its index expression in another frame
rows_of <- function(X, j) X[j, , ]
## every output that holds one row per window gets its own index beside it, smoke runs too, so the scoring step maps rows back to recordings
widx <- function(W, stem) fwrite(W[, .(g, item_id, win)], file.path(MD, paste0(stem, "_index.csv")))
pick_f <- file.path(LG, "backbone_pick.csv")
BB <- kv("backbone", if (file.exists(pick_f)) { p <- fread(pick_f); p$backbone[which.max(p$val_macro_f1)] } else "efficientnet_b0")
known_sound <- function(W) W[role == "known" & modality == "sound" & !is.na(label)]
classes_of <- function(W) sort(unique(known_sound(W)$label))
rec_f1 <- function(LP, Wv, cls) { R <- nn_rec(LP, Wv$item_id); truth <- Wv[!duplicated(item_id)][match(rownames(R), item_id), label]
  cs_macro_f1(cls[max.col(R, ties.method = "first")], truth, levels = cls) }
amp_ok <- function() dev == "cuda" && kv("amp", "1") == "1" && exists("with_autocast", asNamespace("torch")) && exists("cuda_amp_grad_scaler", asNamespace("torch"))

## ---------------------------------------------------------------- pick the backbone on validation (ImageNet weights, no adaptation)
if (verb == "pick") {
  D <- nn_load_windows(AU, ITEMS); W <- D$W; cls <- classes_of(W); K <- length(cls)
  tr <- cap(known_sound(W)[split == "train"]); va <- cap(known_sound(W)[split == "val"])
  out <- rbindlist(lapply(c("efficientnet_b0", "resnet18"), function(bn) {
    t0 <- Sys.time(); bb <- nn_backbone(bn, TRUE); bb$net$to(device = dev)
    E <- nn_embed(bb$net, D$X, c(tr$g, va$g), dev); Etr <- E[seq_len(nrow(tr)), ]; Eva <- E[nrow(tr) + seq_len(nrow(va)), ]
    pr <- nn_probe(Etr, match(tr$label, cls), Eva, K, dev = dev)
    data.table(backbone = bn, val_macro_f1 = round(rec_f1(pr$va, va, cls), 4), train_windows = nrow(tr), val_recordings = uniqueN(va$item_id),
               classes = K, minutes = round(mins(t0), 2), device = dev, time = stamp()) }))
  fwrite(out, if (SMOKE) file.path(LG, "smoke_backbone_pick.csv") else pick_f); print(out)
  say("PICK %s: validation macro-F1 %.3f against %.3f", out$backbone[which.max(out$val_macro_f1)], max(out$val_macro_f1), min(out$val_macro_f1))
}

## ---------------------------------------------------------------- contrastive adaptation on unlabelled windows
if (verb == "ssl") {
  D <- nn_load_windows(AU, ITEMS); W <- D$W; X <- D$X
  ## no held-out species, no left-out clip, nothing from calibration or test; names are never read here
  use <- cap(W[split %in% c("train", "val") & !is.na(role) & !(role %in% c("heldout", "excluded", "unused")), g])
  epochs <- as.integer(kv("epochs", "20")); bs <- as.integer(kv("batch", "128")); lr <- as.numeric(kv("lr", "3e-4")); tau <- as.numeric(kv("tau", "0.1"))
  bb <- nn_backbone(BB, TRUE); net <- bb$net$to(device = dev)
  proj <- nn_sequential(nn_linear(bb$dim, 512), nn_relu(), nn_linear(512, 128))$to(device = dev)
  opt <- optim_adamw(c(net$parameters, proj$parameters), lr = lr, weight_decay = 1e-4)
  amp <- amp_ok(); if (amp) scaler <- cuda_amp_grad_scaler()
  nb <- floor(length(use) / bs); steps <- epochs * nb; warm <- max(1L, round(0.05 * steps)); s <- 0L
  tag <- sprintf("%sssl_%s_s%d", pre, BB, seed); logf <- file.path(LG, paste0(tag, ".csv")); t0 <- Sys.time()
  say("SSL %s: %d windows from %d recordings (no names read), %d epochs of %d steps, batch %d, amp %s, device %s, %s",
      BB, length(use), uniqueN(W[g %in% use, item_id]), epochs, nb, bs, amp, dev, stamp())
  for (ep in seq_len(epochs)) {
    net$train(); proj$train(); perm <- sample(use); tl <- 0
    for (b in seq_len(nb)) {
      s <- s + 1L; lr_now <- if (s <= warm) lr * s / warm else lr * 0.5 * (1 + cos(pi * (s - warm) / (steps - warm)))
      for (i in seq_along(opt$param_groups)) opt$param_groups[[i]]$lr <- lr_now
      LM <- nn_db(rows_of(X, perm[((b - 1) * bs + 1):(b * bs)])$to(device = dev)); v1 <- nn_img(nn_view(LM)); v2 <- nn_img(nn_view(LM))
      opt$zero_grad()
      if (amp) { with_autocast(device_type = "cuda", { loss <- nn_ntxent(proj(net(v1)), proj(net(v2)), tau) })
        scaler$scale(loss)$backward(); scaler$step(opt); scaler$update()
      } else { loss <- nn_ntxent(proj(net(v1)), proj(net(v2)), tau); loss$backward(); opt$step() }
      tl <- tl + loss$item()
    }
    row <- data.table(epoch = ep, loss = round(tl / nb, 4), lr = signif(lr_now, 3), minutes = round(mins(t0), 2), time = stamp())
    fwrite(row, logf, append = ep > 1); say("  epoch %d: loss %.4f, %.1f min", ep, row$loss, row$minutes)
    torch_save(net$state_dict(), file.path(MD, paste0(tag, ".pt")))
  }
  say("SSL done: %s in %.1f min; weights %s", tag, mins(t0), file.path(MD, paste0(tag, ".pt")))
}

## ---------------------------------------------------------------- species head, class-balanced, chosen on validation recordings
if (verb == "tune") {
  D <- nn_load_windows(AU, ITEMS); W <- D$W; X <- D$X; cls <- classes_of(W); K <- length(cls)
  from <- kv("from", "ssl"); epochs <- as.integer(kv("epochs", "12")); bs <- as.integer(kv("batch", "96"))
  bb <- nn_backbone(BB, TRUE); net <- bb$net
  if (from == "ssl") net$load_state_dict(torch_load(file.path(MD, sprintf("%sssl_%s_s%d.pt", pre, BB, SSL_SEED))))
  net$to(device = dev); head <- nn_linear(bb$dim, K)$to(device = dev)
  opt <- optim_adamw(list(list(params = net$parameters, lr = 3e-4), list(params = head$parameters, lr = 1e-3)), weight_decay = 1e-4)
  base_lr <- c(3e-4, 1e-3)
  tr <- cap(known_sound(W)[split == "train"]); va <- cap(known_sound(W)[split == "val"])
  ytr <- match(tr$label, cls); wt <- 1 / tabulate(ytr, K)[ytr]
  nb <- floor(nrow(tr) / bs); steps <- epochs * nb; s <- 0L; amp <- amp_ok(); if (amp) scaler <- cuda_amp_grad_scaler()
  tag <- sprintf("%stune_%s_%s_s%d", pre, BB, from, seed); logf <- file.path(LG, paste0(tag, ".csv")); best <- -1; t0 <- Sys.time()
  say("TUNE %s from %s: %d classes, %d training windows (%d recordings), %d validation recordings, %d epochs, %s", BB, from, K, nrow(tr), uniqueN(tr$item_id), uniqueN(va$item_id), epochs, stamp())
  for (ep in seq_len(epochs)) {
    net$train(); head$train(); j <- sample.int(nrow(tr), nb * bs, replace = TRUE, prob = wt); tl <- 0
    for (b in seq_len(nb)) {
      s <- s + 1L; f <- 0.5 * (1 + cos(pi * s / steps)); for (i in 1:2) opt$param_groups[[i]]$lr <- base_lr[i] * f
      jj <- j[((b - 1) * bs + 1):(b * bs)]
      xb <- nn_img(nn_view(nn_db(rows_of(X, tr$g[jj])$to(device = dev)))); yb <- torch_tensor(ytr[jj], dtype = torch_long(), device = dev)
      opt$zero_grad()
      lossf <- function() { lp <- nnf_log_softmax(head(net(xb)), dim = 2); 0.9 * nnf_nll_loss(lp, yb) - 0.1 * lp$mean(dim = 2)$mean() }
      if (amp) { with_autocast(device_type = "cuda", { loss <- lossf() }); scaler$scale(loss)$backward(); scaler$step(opt); scaler$update() }
      else { loss <- lossf(); loss$backward(); opt$step() }
      tl <- tl + loss$item()
    }
    net$eval(); head$eval()
    LP <- with_no_grad(nnf_log_softmax(head(nn_embed(net, X, va$g, dev)$to(device = dev)), dim = 2)$cpu())
    f1 <- rec_f1(LP, va, cls)
    fwrite(data.table(epoch = ep, loss = round(tl / nb, 4), val_macro_f1 = round(f1, 4), minutes = round(mins(t0), 2), time = stamp()), logf, append = ep > 1)
    say("  epoch %d: loss %.4f, validation macro-F1 %.3f", ep, tl / nb, f1)
    if (f1 > best) { best <- f1; torch_save(net$state_dict(), file.path(MD, paste0(tag, "_net.pt"))); torch_save(head$state_dict(), file.path(MD, paste0(tag, "_head.pt"))) }
  }
  ## species scores for every stored window from the best epoch
  net$load_state_dict(torch_load(file.path(MD, paste0(tag, "_net.pt")))); head$load_state_dict(torch_load(file.path(MD, paste0(tag, "_head.pt"))))
  W <- cap(W); E <- nn_embed(net, X, W$g, dev); Z <- with_no_grad(head(E$to(device = dev))$cpu())
  torch_save(Z$to(dtype = torch_float16()), file.path(MD, paste0(tag, "_logits.pt"))); torch_save(E$to(dtype = torch_float16()), file.path(MD, paste0(tag, "_emb.pt")))
  writeLines(cls, file.path(MD, paste0(tag, "_classes.txt"))); widx(W, paste0(tag, "_emb")); if (!SMOKE) fwrite(W[, .(g, item_id, win)], file.path(MD, "window_index.csv"))
  say("TUNE done: best validation macro-F1 %.3f; scores for %d windows in %.1f min", best, nrow(W), mins(t0))
}

## ---------------------------------------------------------------- embeddings of every stored window
if (verb == "embed") {
  enc <- kv("enc", "ssl"); D <- nn_load_windows(AU, ITEMS); W <- cap(D$W); t0 <- Sys.time()
  bb <- nn_backbone(BB, pretrained = enc != "random"); net <- bb$net
  if (enc == "ssl") net$load_state_dict(torch_load(file.path(MD, sprintf("%sssl_%s_s%d.pt", pre, BB, SSL_SEED))))
  if (enc == "random") { torch_manual_seed(seed); bb <- nn_backbone(BB, pretrained = FALSE); net <- bb$net }
  es <- if (enc == "ssl") SSL_SEED else seed; stem <- sprintf("%semb_%s_%s_s%d", pre, enc, BB, es)
  net$to(device = dev); E <- nn_embed(net, D$X, W$g, dev)
  torch_save(E$to(dtype = torch_float16()), file.path(MD, paste0(stem, ".pt"))); widx(W, stem)
  if (!SMOKE) fwrite(W[, .(g, item_id, win)], file.path(MD, "window_index.csv"))
  say("EMBED %s %s: %d windows x %d in %.1f min on %s", enc, BB, E$size(1), E$size(2), mins(t0), dev)
}

if (verb == "status") {
  say("backbone %s; device %s; threads %d", BB, dev, nth)
  for (f in list.files(MD, full.names = TRUE)) say("  %s  %.1f MB  %s", basename(f), file.size(f) / 1e6, format(file.mtime(f), "%H:%M"))
  for (f in list.files(LG, "^(ssl|tune|backbone)", full.names = TRUE)) { say("  %s:", basename(f)); print(tail(fread(f), 3)) }
}
