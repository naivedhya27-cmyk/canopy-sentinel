## cs_reps.R - Canopy Sentinel item representations: one row per item, item ids as row names, from the stored sound measures, from any sound encoder's window embeddings pooled per recording, or from the picture embeddings
## Use: source("R/cs_reps.R") after FE (feats folder) and MD (models folder) are set, then rep_get("hand" | "emb:<file in models>" | "tune:<tag>" | "pics" | "pics:<network>" | "crops:<tau>:<mode>[:<network>]")
## Not: cs_nn.R - that builds and runs the networks; this only reads what they stored and lines it up by item for cs_heads.R and cs_triage.R
suppressPackageStartupMessages({ library(data.table); library(torch) })
rep_hand <- function() {
  R <- fread(file.path(FE, "audio", "audio_rows.csv"))[ok == TRUE][!duplicated(item_id)]
  ## acoustic measures only: length, sample rate, channels and codec describe the file, not the animal, and would let a model tell the archives apart
  cols <- grep("^(mfcc[0-9]+_[ms]|aci|ndsi|entropy|snr_db|rms_db|crest_db|silent_share|n_events|cfar_hit)$", names(R), value = TRUE)
  M <- as.matrix(R[, ..cols]); M[!is.finite(M)] <- NA
  for (j in seq_len(ncol(M))) M[is.na(M[, j]), j] <- median(M[, j], na.rm = TRUE)
  rownames(M) <- R$item_id; M
}
pool_windows <- function(E, idx) { M <- as.matrix(E$to(dtype = torch_float())); S <- rowsum(M, idx$item_id, reorder = FALSE); S / as.vector(table(idx$item_id)[rownames(S)]) }
read_index <- function(tag) { f <- file.path(MD, paste0(tag, "_index.csv")); fread(if (file.exists(f)) f else file.path(MD, "window_index.csv")) }
rep_emb <- function(file) { E <- torch_load(file.path(MD, file)); idx <- read_index(sub("\\.pt$", "", file))
  if (E$size(1) != nrow(idx)) stop(sprintf("%s holds %d windows, its index %d", file, E$size(1), nrow(idx))); pool_windows(E, idx) }
read_shards <- function(R, prefix, model) { M <- NULL
  for (s in sort(unique(R$shard))) { E <- as.matrix(torch_load(file.path(FE, sprintf("%s_%s_%04d.pt", prefix, model, s)))$to(dtype = torch_float()))
    j <- which(R$shard == s); if (is.null(M)) M <- matrix(NA_real_, nrow(R), ncol(E)); M[j, ] <- E[R$row[j], , drop = FALSE] }
  rownames(M) <- R$item_id; M }
rep_pics <- function(model = "convnext_tiny_22k") read_shards(fread(file.path(FE, sprintf("pics_%s_rows.csv", model)))[ok == TRUE][!duplicated(item_id)], "pics", model)
## camera frames seen through the animal finder (cs_dets.R): the best box's embedding where its score reaches tau, the whole frame elsewhere; mode "both" puts the whole frame beside it
rep_crops <- function(tau = 0.3, mode = "crop", model = "convnext_tiny_22k") {
  F <- rep_pics(model); R <- fread(file.path(FE, sprintf("crops_%s_rows.csv", model)))[ok == TRUE][!duplicated(item_id)]; C <- read_shards(R, "crops", model)
  use <- R$item_id[R$score >= tau & R$item_id %in% rownames(F)]; M <- F; M[use, ] <- C[use, , drop = FALSE]
  if (mode == "both") { n <- rownames(M); M <- cbind(F, M); rownames(M) <- n }
  M
}
rep_get <- function(enc) {
  if (enc == "hand") return(rep_hand()); if (enc == "pics") return(rep_pics()); if (startsWith(enc, "pics:")) return(rep_pics(sub("^pics:", "", enc)))
  ## crops:<tau>:<mode>[:<picture network>], the network ConvNeXt-Tiny 22k unless named
  if (startsWith(enc, "crops")) { p <- strsplit(enc, ":", fixed = TRUE)[[1]]; return(rep_crops(if (length(p) > 1) as.numeric(p[2]) else 0.3, if (length(p) > 2) p[3] else "crop", if (length(p) > 3) p[4] else "convnext_tiny_22k")) }
  if (startsWith(enc, "emb:")) return(rep_emb(sub("^emb:", "", enc))); if (startsWith(enc, "tune:")) return(rep_emb(paste0(sub("^tune:", "", enc), "_emb.pt")))
  stop("unknown representation ", enc)
}
