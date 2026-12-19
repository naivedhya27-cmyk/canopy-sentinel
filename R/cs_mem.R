## cs_mem.R - where the app's memory goes: resident memory (and its peak) after each step of what the server does, from loading app.R to answering a recording and camera frames, with garbage collected after each, and the size of each big object it keeps
## Use: Rscript R/cs_mem.R [frames=3] [threads=0] [parts=0] [note=<label>]   one line per step, labelled note= -> logs/memory_steps.csv (threads=0 keeps torch's own thread count, as the server does; parts=1 first runs the animal finder and the picture network alone, twice each; the peak is Windows' peak working set or Linux's VmHWM)
## Not: cs_deploy.R judge - that reads the running server from outside, as a judge's browser sees it; this opens the app's own code in one process and steps through it
suppressPackageStartupMessages({ library(data.table) })
me <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])
ROOT <- normalizePath(file.path(dirname(me), ".."), winslash = "/"); setwd(ROOT)
a <- commandArgs(trailingOnly = TRUE); arg <- function(k, d) { v <- sub(paste0("^", k, "="), "", grep(paste0("^", k, "="), a, value = TRUE)[1]); if (is.na(v)) d else v }
frames <- as.integer(arg("frames", "3")); threads <- as.integer(arg("threads", "0")); note <- arg("note", "")
Sys.setenv(CS_WARM = "0")   # the steps below do the warm-up's work one piece at a time
h <- ps::ps_handle(); rows <- list(); T0 <- Sys.time()
## the peak: Windows keeps it as peak_wset; Linux keeps it as VmHWM in /proc/self/status, in kB
hwm <- function() { f <- "/proc/self/status"; x <- if (file.exists(f)) grep("^VmHWM:", readLines(f, warn = FALSE), value = TRUE) else character()
  if (length(x)) as.numeric(gsub("[^0-9]", "", x[1])) / 1024 else NA_real_ }
step <- function(what) { m <- ps::ps_memory_info(h)
  r <- data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), step = what, secs = round(as.numeric(difftime(Sys.time(), T0, units = "secs")), 1),
                  rss_mb = round(m[["rss"]] / 2^20, 1), peak_mb = round(if ("peak_wset" %in% names(m)) m[["peak_wset"]] / 2^20 else hwm(), 1), note = note)
  rows[[length(rows) + 1]] <<- r; cat(sprintf("%-50s rss %7.1f MB   peak %7.1f MB\n", what, r$rss_mb, r$peak_mb)) }
gcq <- function() invisible(gc(verbose = FALSE))
step("R started")
e <- new.env(); suppressMessages(suppressWarnings(source("app/app.R", local = e)))
if (threads > 0) torch::torch_set_num_threads(threads)
step(sprintf("app.R loaded (torch threads %d)", torch::torch_get_num_threads()))
big <- c("OBS", "GRID", "MED", "L_SND", "L_PHO", "L_CAM", "HAB", "L_FUS")
for (n in big) if (exists(n, envir = e, inherits = FALSE) && !is.null(get(n, envir = e))) cat(sprintf("  object %-6s %8.1f MB\n", n, as.numeric(object.size(get(n, envir = e))) / 2^20))
pick <- function(col, srcs) { O <- e$OBS; v <- O[[col]]; ok <- !is.na(v) & nzchar(v) & O$role %in% "known" & O$split %in% "test" & O$source %in% srcs
  ok[ok] <- file.exists(file.path(e$APP, "www", v[ok])); O[which(ok)] }
S <- pick("clip", c("xeno-canto", "inaturalist")); C <- pick("thumb", c("ena24", "kruger"))
invisible(e$snd_net(e$L_SND)); step("sound networks loaded"); gcq(); step("  after gc")
f <- file.path(e$APP, "www", S$clip[1]); r <- e$cs_infer(f, tools::file_ext(f), lat = S$lat[1], lon = S$lon[1], month = suppressWarnings(as.integer(substr(S$date[1], 6, 7))))
step(sprintf("one recording answered (%s)", if (is.null(r$err)) r$verdict else "no answer")); rm(r); gcq(); step("  after gc")
invisible(e$pic_net()); step("picture network (ConvNeXt-Tiny 22k) loaded"); gcq(); step("  after gc")
invisible(e$det_net()); step("animal finder (RF-DETR base) loaded"); gcq(); step("  after gc")
if (arg("parts", "0") == "1") {   # each network's forward pass alone, on the first frame, before any whole answer
  f <- file.path(e$APP, "www", C$thumb[1])
  for (k in 1:2) { fc <- e$finder_crop(f, 0.3); step(sprintf("finder alone, pass %d (box %s)", k, if (is.null(fc$x)) "none" else fc$cls)); rm(fc); gcq(); step("  after gc") }
  for (k in 1:2) { z <- torch::with_no_grad(as.numeric(e$pic_net()(torch::torch_rand(1, 3, e$CS$img, e$CS$img)))); step(sprintf("picture network alone, pass %d (%d features)", k, length(z))); rm(z); gcq(); step("  after gc") } }
for (i in seq_len(min(frames, nrow(C)))) { f <- file.path(e$APP, "www", C$thumb[i]); r <- e$cs_infer(f, tools::file_ext(f), kind = "camera")
  step(sprintf("camera frame %d answered (%s)", i, if (is.null(r$err)) r$verdict else "no answer")); rm(r); gcq(); step("  after gc") }
R <- rbindlist(rows); fo <- file.path(ROOT, "logs", "memory_steps.csv"); fwrite(if (file.exists(fo)) rbind(fread(fo), R, fill = TRUE) else R, fo)
cat(sprintf("RESULT: peak %.1f MB, last %.1f MB after %d camera frames -> %s\n", max(R$peak_mb, na.rm = TRUE), R$rss_mb[nrow(R)], min(frames, nrow(C)), fo))
