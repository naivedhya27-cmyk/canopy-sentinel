## cs_ci.R - the app measured on Linux the way the free host runs it (a GitHub Actions runner on Ubuntu): the packages app/manifest.json lists, LibTorch and the two downloaded networks fetched once, app/ served as the host serves it, then the judge test and the memory steps under one setting of the environment, every row labelled with it
## Use: Rscript R/cs_ci.R deps                      every package app/manifest.json lists, with chromote, ps and processx for the checks, installed by pak with the system libraries each needs
##      Rscript R/cs_ci.R prep                      LibTorch and Lantern fetched at torch's first load (TORCH_INSTALL=1), then the picture network's and the animal finder's weights downloaded once, as the server's warm-up would
##      Rscript R/cs_ci.R serve [port=8081]         app/ served the host's way: shiny::runApp on app/, nothing from the laptop's data folder
##      Rscript R/cs_ci.R measure note=<label> [port=8081] [n=10] [frames=3] [up=900] [settle=30]   serve started with this process's environment, its first page awaited, cs_deploy.R judge n= cam=1 note= run against it, the server's own VmHWM read, the server stopped, then cs_mem.R frames= note= -> logs/judge_sessions.csv, logs/memory_steps.csv, logs/ci_serve_<label>.log
## Not: cs_deploy.R - that ships the live branch and judges a server; this only stages the same checks on a Linux machine
a <- commandArgs(trailingOnly = TRUE); verb <- if (length(a)) a[1] else ""
## the options live in an environment: on a list, opt$n with no n= given would return note= (R completes a partial name), and the judge got n=linux_t2
rest <- a[-1]; opt <- new.env(); for (x in rest[grepl("^[a-z_]+=", rest)]) opt[[sub("=.*$", "", x)]] <- sub("^[a-z_]+=", "", x)
`%or%` <- function(x, y) if (is.null(x) || length(x) == 0 || is.na(x[1]) || !nzchar(x[1])) y else x
me <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])
ROOT <- normalizePath(file.path(dirname(me), ".."), winslash = "/"); APP <- file.path(ROOT, "app"); LOGS <- file.path(ROOT, "logs"); dir.create(LOGS, showWarnings = FALSE)
RS <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
secs <- function(t0) as.numeric(difftime(Sys.time(), t0, units = "secs"))
ver <- function(p) tryCatch(as.character(utils::packageVersion(p)), error = function(e) "absent")
mver <- function(M, p) M$packages[[p]]$description$Version %or% "absent"

if (verb == "deps") {
  t0 <- Sys.time()
  if (!requireNamespace("jsonlite", quietly = TRUE)) install.packages("jsonlite")
  if (!requireNamespace("pak", quietly = TRUE)) install.packages("pak", repos = sprintf("https://r-lib.github.io/p/pak/stable/%s/%s/%s", .Platform$pkgType, R.Version()$os, R.Version()$arch))
  M <- jsonlite::read_json(file.path(APP, "manifest.json"))
  pk <- setdiff(union(names(M$packages), c("chromote", "ps", "processx", "data.table", "jsonlite")), rownames(installed.packages(priority = "base")))
  pak::pkg_install(pk, upgrade = FALSE, ask = FALSE)
  miss <- setdiff(pk, rownames(installed.packages()))
  cat(sprintf("RESULT: %s | %d packages (%d in the manifest, written for R %s; R here %s), %d missing%s, in %.0f s | torch %s (manifest %s), torchvision %s (manifest %s)\n",
              if (length(miss)) "FAIL" else "PASS", length(pk), length(M$packages), M$platform %or% "?", getRversion(), length(miss),
              if (length(miss)) paste0(": ", paste(miss, collapse = ", ")) else "", secs(t0), ver("torch"), mver(M, "torch"), ver("torchvision"), mver(M, "torchvision")))
  quit(save = "no", status = if (length(miss)) 1 else 0)
}

if (verb == "prep") {
  t0 <- Sys.time(); if (!nzchar(Sys.getenv("TORCH_INSTALL"))) Sys.setenv(TORCH_INSTALL = "1")
  suppressPackageStartupMessages(library(torch))
  if (!torch::torch_is_installed()) torch::install_torch()
  ok <- torch::torch_is_installed(); t1 <- secs(t0)
  if (ok) { invisible(torchvision::model_convnext_tiny_22k(pretrained = TRUE)); invisible(torchvision::model_rfdetr_base(pretrained = TRUE)) }
  cat(sprintf("RESULT: %s | LibTorch %s in %.0f s; the picture network and the animal finder downloaded in %.0f s | torch %s, torchvision %s, %d cores, torch threads %s\n",
              if (ok) "PASS" else "FAIL", if (ok) "ready" else "MISSING", t1, secs(t0) - t1, ver("torch"), ver("torchvision"), parallel::detectCores(),
              if (ok) torch::torch_get_num_threads() else "-"))
  quit(save = "no", status = if (ok) 0 else 1)
}

if (verb == "serve") {
  shiny::runApp(APP, port = as.integer(opt$port %or% "8081"), launch.browser = FALSE, host = "127.0.0.1")
  quit(save = "no", status = 0)
}

if (verb == "measure") {
  note <- opt$note %or% "ci"; port <- opt$port %or% "8081"; lg <- file.path(LOGS, sprintf("ci_serve_%s.log", note))
  env <- Sys.getenv(c("CS_THREADS", "MALLOC_MMAP_THRESHOLD_", "MALLOC_TRIM_THRESHOLD_", "MALLOC_ARENA_MAX"), unset = "-")
  cat(sprintf("== %s | %s | %d cores\n", note, paste(names(env), env, sep = "=", collapse = " "), parallel::detectCores()))
  px <- processx::process$new(RS, c(file.path(ROOT, "R", "cs_ci.R"), "serve", paste0("port=", port)), stdout = lg, stderr = "2>&1", wd = ROOT, cleanup_tree = TRUE)
  up <- function() { con <- NULL; on.exit(if (!is.null(con)) try(close(con), silent = TRUE))
    tryCatch({ con <- url(sprintf("http://127.0.0.1:%s/", port)); length(readLines(con, n = 1L, warn = FALSE)) > 0 }, error = function(e) FALSE, warning = function(w) FALSE) }
  t0 <- Sys.time(); while (px$is_alive() && secs(t0) < as.numeric(opt$up %or% "900") && !up()) Sys.sleep(2)
  s_up <- secs(t0)
  if (!px$is_alive() || !up()) { if (file.exists(lg)) cat(tail(readLines(lg, warn = FALSE), 60), sep = "\n"); px$kill_tree()
    cat(sprintf("RESULT: FAIL | %s: the server was not up after %.0f s -> %s\n", note, s_up, lg)); quit(save = "no", status = 1) }
  Sys.sleep(as.numeric(opt$settle %or% "30"))   # the camera warm-up starts 3 s after the server is up
  j <- suppressWarnings(system2(RS, c(file.path(ROOT, "R", "cs_deploy.R"), "judge", sprintf("url=http://127.0.0.1:%s", port), paste0("n=", opt$n %or% "10"), "cam=1", "wait=120",
                                     paste0("note=", note)), stdout = TRUE, stderr = TRUE))
  cat(j, sep = "\n")
  f <- sprintf("/proc/%d/status", px$get_pid()); hw <- if (file.exists(f)) grep("^Vm(HWM|RSS):", readLines(f, warn = FALSE), value = TRUE) else character()
  hw <- paste(gsub("\\s+", " ", hw), collapse = ", ")
  px$kill_tree()
  m <- suppressWarnings(system2(RS, c(file.path(ROOT, "R", "cs_mem.R"), paste0("frames=", opt$frames %or% "3"), paste0("note=", note)), stdout = TRUE, stderr = TRUE))
  cat(m, sep = "\n")
  last <- function(x) { r <- grep("^RESULT", x, value = TRUE); if (length(r)) sub("^RESULT: ", "", r[length(r)]) else "no result" }
  cat(sprintf("RESULT: %s | server up in %.0f s; its own %s | judge: %s | memory steps: %s\n", note, s_up, if (nzchar(hw)) hw else "status not read", last(j), last(m)))
  quit(save = "no", status = 0)
}

cat("Use: cs_ci.R deps | prep | serve [port=8081] | measure note=<label> [port=8081] [n=10] [frames=3] [up=900] [settle=30]\n"); quit(save = "no", status = 2)
