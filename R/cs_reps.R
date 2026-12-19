## cs_reps.R - Canopy Sentinel item representations: one row per item, item ids as row names, from the stored sound measures, from any sound encoder's window embeddings pooled per recording, or from the picture embeddings
## Use: source("R/cs_reps.R") after FE (feats folder) and MD (models folder) are set, then rep_get("hand" | "emb:<file in models>" | "tune:<tag>" | "pics")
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
rep_pics <- function(model = "convnext_tiny_22k") {
  R <- fread(file.path(FE, sprintf("pics_%s_rows.csv", model)))[ok == TRUE][!duplicated(item_id)]
  M <- NULL
  for (s in sort(unique(R$shard))) { E <- as.matrix(torch_load(file.path(FE, sprintf("pics_%s_%04d.pt", model, s)))$to(dtype = torch_float()))
    j <- which(R$shard == s); if (is.null(M)) M <- matrix(NA_real_, nrow(R), ncol(E)); M[j, ] <- E[R$row[j], , drop = FALSE] }
  rownames(M) <- R$item_id; M
}
rep_get <- function(enc) {
  if (enc == "hand") return(rep_hand()); if (enc == "pics") return(rep_pics())
  if (startsWith(enc, "emb:")) return(rep_emb(sub("^emb:", "", enc))); if (startsWith(enc, "tune:")) return(rep_emb(paste0(sub("^tune:", "", enc), "_emb.pt")))
  stop("unknown representation ", enc)
}
