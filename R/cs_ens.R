## cs_ens.R - Canopy Sentinel five-network sound answer (plan 14.2): for every 5-second window, the mean of the five fine-tuned networks' log-probabilities and the mean of their features, saved under one tag that cs_heads.R reads like any fine-tuned network, and each seed's own best validation macro-F1 for the spread
## Use: Rscript R/cs_ens.R build [seeds=2026:2030] [base=tune_resnet18_ssl] [out=tune_resnet18_ssl_ens5] | decide [one=<seed 2026 sound preds tag>] [five=<the five's preds tag>] [bar=2] | status   [data=<dir>]
## Not: cs_ssl.R - that trains each network and writes its window scores; this only averages what the five wrote, and the live app runs the five the same way (app/infer.R)
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages({ library(data.table); library(torch) })
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); MD <- file.path(DATA, "models"); LG <- file.path(ROOT, "logs")
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
sd_txt <- kv("seeds", "2026:2030"); seeds <- eval(parse(text = sd_txt)); base <- kv("base", "tune_resnet18_ssl"); out <- kv("out", "tune_resnet18_ssl_ens5")

if (verb == "build") {
  tags <- sprintf("%s_s%d", base, seeds); f <- function(t, s) file.path(MD, paste0(t, s))
  miss <- unlist(lapply(tags, function(t) { x <- c(f(t, "_emb.pt"), f(t, "_logits.pt"), f(t, "_classes.txt"), f(t, "_emb_index.csv"), f(t, "_net.pt"), f(t, "_head.pt")); x[!file.exists(x)] }))
  if (length(miss)) stop("missing: ", paste(miss, collapse = ", "))
  ## the five must score the same windows in the same order with the same classes
  ix <- lapply(tags, function(t) fread(f(t, "_emb_index.csv"))); cl <- lapply(tags, function(t) readLines(f(t, "_classes.txt")))
  for (j in seq_along(tags)[-1]) { if (!identical(ix[[j]]$item_id, ix[[1]]$item_id)) stop(tags[j], " scores other windows than ", tags[1]); if (!identical(cl[[j]], cl[[1]])) stop(tags[j], " has other classes than ", tags[1]) }
  LP <- NULL; EM <- NULL
  for (t in tags) { lp <- nnf_log_softmax(torch_load(f(t, "_logits.pt"))$to(dtype = torch_float()), dim = 2); em <- torch_load(f(t, "_emb.pt"))$to(dtype = torch_float())
    LP <- if (is.null(LP)) lp else LP + lp; EM <- if (is.null(EM)) em else EM + em }
  LP <- LP / length(tags); EM <- EM / length(tags)
  torch_save(LP, f(out, "_logits.pt")); torch_save(EM, f(out, "_emb.pt")); writeLines(cl[[1]], f(out, "_classes.txt")); fwrite(ix[[1]], f(out, "_emb_index.csv"))
  ## the members, so the app and the bundle load the very same five networks and heads
  fwrite(data.table(seed = seeds, tag = tags, net = paste0(tags, "_net.pt"), head = paste0(tags, "_head.pt"),
                    net_md5 = vapply(tags, function(t) unname(digest::digest(file = f(t, "_net.pt"), algo = "md5")), ""),
                    best_val_macro_f1 = vapply(tags, function(t) { g <- file.path(LG, paste0(t, ".csv")); if (file.exists(g)) max(fread(g)[[3]], na.rm = TRUE) else NA_real_ }, 0)),
         f(out, "_members.csv"))
  m <- fread(f(out, "_members.csv"))
  say("ENS %s: %d networks (%s), %d windows, %d classes; each network's best validation macro-F1 %s (SD %.4f)", out, length(tags), paste(seeds, collapse = ", "), nrow(ix[[1]]), length(cl[[1]]),
      paste(sprintf("%.3f", m$best_val_macro_f1), collapse = " / "), sd(m$best_val_macro_f1))
}
if (verb == "decide") {
  ## plan 14.2 as written: the five replace seed 2026 only if (a) the sound head's validation macro-F1 is higher with the five than with seed 2026 alone and (b) the speed test of R/cs_tests.R (one CPU thread, 2 s or less for each observation) passes on the sound recordings with the five live in the app; the numbers and the verdict go to logs/ensemble_decision.csv
  one <- kv("one", "sound_tune_tune_resnet18_ssl_s2026_s2026"); five <- kv("five", sprintf("sound_tune_%s_s2026", out)); bar <- as.numeric(kv("bar", "2"))
  H <- fread(file.path(LG, "heads.csv")); f1 <- function(t) { h <- H[tag == t]; if (!nrow(h)) stop("no row in logs/heads.csv for ", t); h[.N, val_macro_f1] }
  ab <- readLines(file.path(ROOT, "app", "data", "about.txt"), warn = FALSE); built <- as.POSIXct(sub("^built (\\S+ \\S+) from .*$", "\\1", ab[1]))
  live <- readRDS(file.path(ROOT, "app", "models", "live_sound.rds"))$enc
  if (live != paste0("tune:", out)) stop("the app's live sound model is ", live, ", not the five (tune:", out, "): build the bundle with the five before the speed test")
  ## the speed log gained a steps column after its first rows, so it is read by position: the first seven fields keep their place, and the time is the field shaped like one
  rl <- readLines(file.path(LG, "latency.csv"), warn = FALSE)[-1]; tm <- function(v) grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$", v)
  Lt <- as.data.table(read.csv(text = rl, header = FALSE, fill = TRUE, col.names = paste0("V", 1:14), colClasses = "character"))
  Lt <- Lt[, .(kind = V1, item_id = V2, warm_up = V3 == "TRUE", secs = as.numeric(V5), err = V7, time = fifelse(tm(V9), V9, fifelse(tm(V8), V8, NA_character_)))][, t := as.POSIXct(time)]
  run <- Lt[kind == "sound" & t >= built, min(t)]; if (!is.finite(run)) stop("no speed test since the bundle was built at ", format(built))
  S <- Lt[kind == "sound" & t == run & !warm_up & !nzchar(err)]; if (!nrow(S)) stop("the speed run of ", format(run), " has no timed sound recording")
  a1 <- f1(one); a5 <- f1(five); q <- quantile(S$secs, c(0.5, 0.95), names = FALSE); ok_a <- a5 > a1; ok_b <- max(S$secs) <= bar
  D <- data.table(time = stamp(), rule = "plan 14.2", one = one, five = five, val_macro_f1_one = a1, val_macro_f1_five = a5, a_holds = ok_a,
                  speed_run = format(run), sound_n = nrow(S), sound_median_s = round(q[1], 2), sound_p95_s = round(q[2], 2), sound_max_s = round(max(S$secs), 2), bar_s = bar, b_holds = ok_b,
                  kept = if (ok_a && ok_b) out else sub("^sound_tune_(.+)_s[0-9]+$", "\\1", one))
  g <- file.path(LG, "ensemble_decision.csv"); fwrite(D, g)
  say("DECIDE plan 14.2: (a) validation macro-F1 %.3f with the five against %.3f with seed 2026 alone: %s; (b) speed with the five on %d recordings: median %.2f s, 95th %.2f s, max %.2f s against %.1f s: %s -> %s",
      a5, a1, if (ok_a) "holds" else "fails", nrow(S), q[1], q[2], max(S$secs), bar, if (ok_b) "holds" else "fails", if (ok_a && ok_b) "the five replace seed 2026" else "seed 2026 stays")
}
if (verb == "status") { g <- file.path(MD, paste0(out, "_members.csv")); if (file.exists(g)) print(fread(g)) else say("no %s yet", out) }
