## cs_saliency_batch.R - the plan 3.14 deletion test end to end as one heavy job: for each modality, validation reads at Grad-CAM stage 4 and stage 3 on the same fixed items, the stage picked on validation alone (the higher D salient, a tie keeps 4), then that modality's single test read at the picked stage on a fixed random 150 test items
## Use: Rscript R/cs_saliency_batch.R [val_n=40] [test_n=150] [threads=4] [mods=sound,photo] [data=<folder>]
##   -> logs/saliency_batch.log (this job's own lines, when started through a detacher with out=), logs/saliency_<split>_<mod><stage>.log and .err per read,
##      and the rows R/cs_saliency.R appends to logs/saliency_runs.csv and logs/saliency_items.csv
## Not: R/cs_saliency.R - that is one read; this runs the reads in their fixed order, one after another, and makes the one choice between them.
##      A modality whose frozen model was already read on test is refused by cs_saliency.R itself (exit 3), and this job says so and goes on.
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
args <- commandArgs(TRUE)
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
say <- function(...) { cat(format(Sys.time(), "%Y-%m-%d %H:%M:%S"), sprintf(...), "\n"); flush(stdout()) }
ROOT <- dirname(here); LG <- file.path(ROOT, "logs"); ONE <- file.path(here, "cs_saliency.R")
RSCRIPT <- file.path(R.home("bin"), "Rscript.exe"); if (!file.exists(RSCRIPT)) RSCRIPT <- "Rscript"
val_n <- kv("val_n", "40"); test_n <- kv("test_n", "150"); thr <- kv("threads", "4"); mods <- strsplit(kv("mods", "sound,photo"), ",")[[1]]
data_a <- if (!is.null(kv("data"))) paste0("data=", kv("data")) else character()
read1 <- function(mod, sp, layer, n, note) {
  tag <- sprintf("saliency_%s_%s%d", sp, mod, layer); lf <- file.path(LG, paste0(tag, ".log")); ef <- file.path(LG, paste0(tag, ".err"))
  a <- c(ONE, "run", paste0("mod=", mod), paste0("split=", sp), paste0("n=", n), paste0("layer=", layer), paste0("threads=", thr), data_a, shQuote(paste0("note=", note)))
  say("start %s (%s)", tag, paste(a[-1], collapse = " ")); t0 <- Sys.time()
  st <- suppressWarnings(system2(RSCRIPT, a, stdout = lf, stderr = ef))
  L <- if (file.exists(lf)) readLines(lf, warn = FALSE) else character()
  id <- regmatches(L, regexpr("(?<=deletion test )[0-9]{8}_[0-9]{6}", L, perl = TRUE)); res <- grep("^RESULT:", L, value = TRUE)
  say("end %s: exit %s in %.1f min | %s", tag, st, as.numeric(difftime(Sys.time(), t0, units = "mins")), if (length(res)) res[length(res)] else "no RESULT line (see the .err file)")
  list(status = st, run_id = if (length(id)) id[1] else NA_character_)
}
D_of <- function(run_id) { f <- file.path(LG, "saliency_runs.csv"); if (is.na(run_id) || !file.exists(f)) return(NA_real_)
  R <- data.table::fread(f, colClasses = "character"); v <- R$D_sal[R$run_id == run_id]; if (length(v)) as.numeric(v[length(v)]) else NA_real_ }
say("batch start: modalities %s, validation %s items a stage, test %s items, threads %s", paste(mods, collapse = ", "), val_n, test_n, thr)
for (mod in mods) {
  v4 <- read1(mod, "val", 4L, val_n, "validation read, stage 4 (batch)"); v3 <- read1(mod, "val", 3L, val_n, "validation read, stage 3 (batch)")
  d4 <- D_of(v4$run_id); d3 <- D_of(v3$run_id)
  if (is.na(d4) && is.na(d3)) { say("%s: no validation result at either stage, so no test read", mod); next }
  pick <- if (!is.na(d3) && (is.na(d4) || d3 > d4)) 3L else 4L
  say("%s: validation D salient %.3f at stage 4, %.3f at stage 3 -> stage %d for the test read", mod, d4, d3, pick)
  read1(mod, "test", pick, test_n, sprintf("test read, stage %d picked on validation (D salient %.3f at stage 4, %.3f at stage 3)", pick, d4, d3))
}
say("batch end")
