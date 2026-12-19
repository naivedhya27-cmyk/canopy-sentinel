## cs_build.R - Canopy Sentinel one-command rebuild: from the raw files in the data folder it runs every step in order (item table and its leak check, sound measures, picture embeddings, the self-supervised and fine-tuned sound network, the animal finder, place and climate, the heads, the joined answer, the review queue and clusters, the trends, the app bundle and the tests), stops at the first failing step, and logs each step's time and exit status in logs/build.csv
## Use: Rscript R/cs_build.R [from=<step>] [to=<step>] [dry=yes] [test=no|yes] [gpu=yes|no] [threads=2]   [data=<dir>; default the CS_DATA variable, else ./data]   steps: env items feats pics items2 pool sound sound_seeds dets place heads fuse seeds triage trends tests_read bundle tests
## Not: the steps themselves (R/cs_*.R) - each still runs alone; this only runs them in the order the results depend on. The raw files come first: data/raw and data/meta as docs/DATA_CARD.md lists them
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
args <- commandArgs(TRUE)
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- normalizePath(kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))), winslash = "/", mustWork = FALSE)
LG <- file.path(ROOT, "logs"); dir.create(LG, showWarnings = FALSE); BL <- file.path(LG, "build"); dir.create(BL, showWarnings = FALSE)
Sys.setenv(CS_DATA = DATA)
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
th <- kv("threads", "2"); dev <- if (kv("gpu", "yes") == "yes") "cuda" else "cpu"; TEST <- kv("test", "no") == "yes"; DRY <- kv("dry", "no") == "yes"

## the frozen run: these tags are what the app ships (docs/ANALYSIS_PLAN version 9.0.md; seed 2026 kept by plan 14.2, logs/ensemble_decision.csv)
SND <- "tune_resnet18_ssl_s2026"; ST <- paste0("sound_tune_", SND, "_s2026"); PT <- "photo_crops_0_1_both_s2026"; CT <- "camera_crops_0_3_both_s2026"
FT <- sprintf("fused_%s_%s_s2026", ST, PT); CL <- sprintf("clusters_%s_tune_%s", FT, SND); QT <- sprintf("queue_%s_%s_s2026_cl", ST, PT)
## the other four seeds (plan 5): the fine-tuned sound network re-run for its spread, and the heads, calibration draws and conformal thresholds repeated
SEEDS <- 2027:2030; FTs <- function(s) sprintf("fused_sound_tune_%s_s%d_photo_crops_0_1_both_s%d_s%d", SND, s, s, s)

## each step: one or more tool calls, in order
S <- list(
  env    = list(c("cs_env.R")),
  items  = list(c("cs_items.R", "build"), c("cs_items.R", "check"), c("cs_items.R", "ready", sprintf("out=%s/items/ready.csv", DATA))),
  feats  = list(c("cs_feats.R", "audio", sprintf("in=%s/items/ready.csv", DATA), sprintf("out=%s/feats/audio", DATA), "max_win=4", paste0("threads=", th)), c("cs_feats.R", "merge", sprintf("out=%s/feats/audio", DATA))),
  pics   = list(c("cs_pics.R", "embed", paste0("threads=", th), paste0("device=", dev)), c("cs_pics.R", "dups")),
  ## the item table again: ESC-50 clips with digital silence and near-duplicate camera frames are only known once the sound and picture steps have read every file
  items2 = list(c("cs_items.R", "build"), c("cs_items.R", "check"), c("cs_items.R", "audit")),
  pool   = list(c("cs_items.R", "pool")),
  sound  = list(c("cs_ssl.R", "pick", paste0("device=", dev)), c("cs_ssl.R", "ssl", paste0("device=", dev)), c("cs_ssl.R", "tune", "from=ssl", "epochs=30", "seed=2026", paste0("device=", dev)),
                c("cs_ssl.R", "embed", "enc=ssl", paste0("device=", dev)), c("cs_ssl.R", "embed", "enc=imagenet", paste0("device=", dev)), c("cs_ssl.R", "embed", "enc=random", paste0("device=", dev))),
  sound_seeds = lapply(SEEDS, function(s) c("cs_ssl.R", "tune", "from=ssl", "epochs=30", paste0("seed=", s), paste0("device=", dev))),
  dets   = list(c("cs_dets.R", "run", "what=all", paste0("device=", if (dev == "cuda") "auto" else "cpu"), paste0("threads=", th)), c("cs_dets.R", "crops", "what=all"), c("cs_dets.R", "eval", "split=val")),
  place  = list(c("cs_place.R", "layers"), c("cs_place.R", "join"), c("cs_place.R", "habitat", paste0("threads=", th)), c("cs_place.R", "grid", paste0("threads=", th))),
  heads  = list(c("cs_heads.R", "fit", "mod=sound", paste0("enc=tune:", SND), "seed=2026", paste0("threads=", th)),
                c("cs_heads.R", "fit", "mod=photo", "enc=crops:0.1:both", "seed=2026", paste0("threads=", th)),
                c("cs_heads.R", "fit", "mod=camera", "enc=crops:0.3:both", "seed=2026", paste0("threads=", th))),
  fuse   = list(c("cs_eval.R", "fuse", paste0("sound=", ST), paste0("photo=", PT), "seed=2026")),
  seeds  = unlist(lapply(SEEDS, function(s) list(c("cs_heads.R", "fit", "mod=sound", paste0("enc=tune:", SND), paste0("seed=", s), paste0("threads=", th)),
                                                 c("cs_heads.R", "fit", "mod=photo", "enc=crops:0.1:both", paste0("seed=", s), paste0("threads=", th)),
                                                 c("cs_heads.R", "fit", "mod=camera", "enc=crops:0.3:both", paste0("seed=", s), paste0("threads=", th)),
                                                 c("cs_eval.R", "fuse", sprintf("sound=sound_tune_%s_s%d", SND, s), sprintf("photo=photo_crops_0_1_both_s%d", s), paste0("seed=", s)))), recursive = FALSE),
  triage = list(c("cs_triage.R", "cluster", paste0("fused=", FT), paste0("enc=tune:", SND)), c("cs_triage.R", "queue", paste0("fused=", FT), paste0("clusters=", CL))),
  trends = list(c("cs_trends.R", "all"), c("cs_trends.R", "cusum"), c("cs_trends.R", "mk"), c("cs_trends.R", "diversity"), c("cs_trends.R", "diel")),
  ## test reads: once per frozen model (plan 5); a rebuild repeats them only when asked, as a reproduction
  tests_read = c(lapply(c(2026L, SEEDS), function(s) c("cs_eval.R", "test", paste0("fused=", FTs(s)), "again=yes")),
                 lapply(c(2026L, SEEDS), function(s) c("cs_eval.R", "test_camera", sprintf("camera=camera_crops_0_3_both_s%d", s), "again=yes")),
                 list(c("cs_eval.R", "seeds", sprintf("tags=fused_sound_tune_%s_sSEED_photo_crops_0_1_both_sSEED_sSEED", SND)), c("cs_eval.R", "seeds", "tags=camera_crops_0_3_both_sSEED"),
                      c("cs_triage.R", "test", paste0("queue=", QT), paste0("clusters=", CL), "again=yes"), c("cs_dets.R", "eval", "split=test", "again=yes"), c("cs_place.R", "habitat_test"),
                      c("cs_checks.R", "temporal", "again=yes"), c("cs_checks.R", "geo", paste0("sound=", ST), paste0("photo=", PT), paste0("fused=", FT), "again=yes"))),
  bundle = list(c("cs_bundle.R", "build", paste0("fused=", FT), paste0("queue=", QT), paste0("clusters=", CL), paste0("camera=", CT)), c("cs_bundle.R", "media", "n=500", "seed=2026")),
  tests  = list(c("cs_tests.R"))
)
ord <- names(S); fr <- match(kv("from", ord[1]), ord); to <- match(kv("to", ord[length(ord)]), ord)
if (is.na(fr) || is.na(to) || fr > to) stop("from and to are step names in this order: ", paste(ord, collapse = " "))
run <- ord[fr:to]; if (!TEST) run <- setdiff(run, "tests_read")
RS <- file.path(R.home("bin"), "Rscript"); t00 <- Sys.time(); n_ok <- 0L
say("BUILD %s: %d steps (%s), data %s%s", stamp(), length(run), paste(run, collapse = ", "), DATA, if (DRY) ", dry run" else "")
for (st in run) for (j in seq_along(S[[st]])) {
  cl <- S[[st]][[j]]; line <- paste("Rscript", file.path("R", cl[1]), paste(cl[-1], collapse = " "))
  if (DRY) { say("  [%s %d] %s", st, j, line); next }
  of <- file.path(BL, sprintf("%s_%d.out", st, j)); ef <- file.path(BL, sprintf("%s_%d.err", st, j)); t0 <- Sys.time()
  rc <- system2(RS, c(shQuote(file.path(here, cl[1])), cl[-1]), stdout = of, stderr = ef)
  secs <- round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 1); last <- tail(readLines(of, warn = FALSE), 1); last <- if (length(last)) substr(last, 1, 300) else ""
  row <- data.frame(time = stamp(), step = st, call = j, line = line, exit = rc, secs = secs, last_line = last)
  f <- file.path(LG, "build.csv"); utils::write.table(row, f, sep = ",", row.names = FALSE, col.names = !file.exists(f), append = file.exists(f), qmethod = "double")
  say("  [%s %d] exit %d, %.0f s: %s", st, j, rc, secs, line)
  if (rc != 0) { say("STOPPED at %s %d; its messages: %s", st, j, ef); quit(status = 1) }
  n_ok <- n_ok + 1L
}
say("BUILD done: %d calls in %.1f min", n_ok, as.numeric(difftime(Sys.time(), t00, units = "mins")))
