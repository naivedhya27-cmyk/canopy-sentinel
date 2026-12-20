## cs_deploy.R - Canopy Sentinel on a free host (Posit Connect Cloud's free plan: public GitHub repositories, 4 GB, R 4.0.0 to 4.6.0): the packages the app loads, the live branch (main plus the app's data and media, with app/manifest.json), and the judge test (sessions one after another in headless Chrome, each timed to its first answer on screen, with the server's peak memory)
## Use: Rscript R/cs_deploy.R deps                                    the packages app/*.R loads, this machine's version of each and what each needs on Linux -> logs/deploy_deps.csv
##      Rscript R/cs_deploy.R live [dir=../canopy-live] [r=4.6.0]     fills the live worktree (made once with: git worktree add ../canopy-live -b live, then git merge main in it): app/data and app/www/media mirrored from this folder, app/manifest.json written for R r= (the host's highest); then, in that worktree: git add -f app/data app/www/media app/manifest.json, commit, push
##      Rscript R/cs_deploy.R judge [url=http://127.0.0.1:8081] [n=10] [wait=60] [port=8081] [cam=1] [note=<label>]   n sessions one after another, each timed from opening the page to the first answer on screen and then (cam=1) from a click on the camera-frame example to its answer, Shiny errors counted; the server's peak memory when it runs on this machine (Windows: peak working set; Linux: VmHWM), each row labelled note= -> logs/judge_sessions.csv
##      Rscript R/cs_deploy.R walk [url=http://127.0.0.1:8081] [tabs="Analyse;Species;..."] [wait=60] [shots=<dir>]   one session through the screens in the order the demo shows them, each timed from its click until nothing is busy or recalculating, Shiny errors counted, a picture of each when shots= is given; when this machine serves the app, the Game's saved picks counted (none on opening the screen, one on a press of Check, the walk's own pick then taken out) -> logs/walk.csv
## Not: cs_bundle.R - that builds app/data and app/www/media and serves the app here; this only checks and ships what it built
suppressPackageStartupMessages({ library(data.table) })
a <- commandArgs(trailingOnly = TRUE); verb <- if (length(a)) a[1] else ""
## the options live in an environment: on a list, opt$n with no n= given would return note= (R completes a partial name)
rest <- a[-1]; kv <- grepl("^[a-z_]+=", rest); opt <- new.env(); for (x in rest[kv]) opt[[sub("=.*$", "", x)]] <- sub("^[a-z_]+=", "", x)
`%or%` <- function(x, y) if (is.null(x) || length(x) == 0 || is.na(x[1]) || !nzchar(x[1])) y else x
me <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])
ROOT <- normalizePath(file.path(dirname(me), ".."), winslash = "/")
LOGS <- file.path(ROOT, "logs"); dir.create(LOGS, showWarnings = FALSE)
usage <- function() { cat("Use: cs_deploy.R deps | live [dir=../canopy-live] [r=4.6.0] | judge [url=http://127.0.0.1:8081] [n=10] [wait=60] [port=8081] [cam=1] [note=<label>] | walk [url=http://127.0.0.1:8081] [tabs=\"a;b\"] [wait=60] [shots=<dir>]\n"); quit(save = "no", status = 2) }
same_file <- function(x, y) { if (!file.exists(y) || !file.exists(x)) return(FALSE)
  if (grepl("\\.(R|r|csv|txt|md|json)$", x)) identical(readLines(x, warn = FALSE), readLines(y, warn = FALSE))   # git may write text with CRLF on this PC
  else file.size(x) == file.size(y) && identical(unname(tools::md5sum(x)), unname(tools::md5sum(y))) }

if (verb == "deps") {
  SYS <- c(av = "FFmpeg libraries", magick = "ImageMagick", sf = "GDAL, GEOS, PROJ", terra = "GDAL, GEOS, PROJ", curl = "libcurl", xml2 = "libxml2",
           jpeg = "libjpeg", png = "libpng", tiff = "libtiff", openssl = "libssl", ragg = "freetype, libpng, libtiff", textshaping = "harfbuzz, fribidi",
           systemfonts = "fontconfig, freetype", torch = "LibTorch and Lantern, fetched by torch at its first load (TORCH_INSTALL=1, set by app.R on Linux)")
  fs <- list.files(file.path(ROOT, "app"), "\\.[Rr]$", full.names = TRUE)
  tx <- unlist(lapply(fs, readLines, warn = FALSE, encoding = "UTF-8")); tx <- tx[!grepl("^\\s*#", tx)]
  p1 <- unlist(regmatches(tx, gregexpr("(?<![A-Za-z0-9._$@])[A-Za-z][A-Za-z0-9.]*(?=:::?[A-Za-z.])", tx, perl = TRUE)))
  p2 <- unlist(regmatches(tx, gregexpr("(?<=library\\(|require\\()[A-Za-z][A-Za-z0-9.]*|(?<=requireNamespace\\(\")[A-Za-z][A-Za-z0-9.]*", tx, perl = TRUE)))
  pk <- sort(unique(c(p1, p2)))
  ip <- utils::installed.packages(); base <- rownames(utils::installed.packages(priority = "base"))
  ver <- function(p) if (p %in% rownames(ip)) unname(ip[p, "Version"])[1] else NA_character_
  repo <- function(p) { d <- tryCatch(suppressWarnings(utils::packageDescription(p)), error = function(e) NULL)
    if (is.null(d) || !is.list(d)) NA_character_ else d$Repository %or% (d$RemoteType %or% "unknown") }
  D <- data.table(package = pk, version = vapply(pk, ver, ""), base = pk %in% base)
  D[, source := ifelse(base, "R itself", vapply(package, repo, ""))]
  D[, linux_needs := ifelse(package %in% names(SYS), SYS[package], "")]
  nb <- D[base == FALSE & !is.na(version), package]
  rec <- unique(unlist(tools::package_dependencies(nb, db = ip, recursive = TRUE, which = c("Depends", "Imports", "LinkingTo"))))
  rec <- setdiff(union(nb, rec), base)
  fwrite(D, file.path(LOGS, "deploy_deps.csv"))
  cat(sprintf("%s | rsconnect %s\n", R.version.string, ver("rsconnect")))
  print(D, row.names = FALSE)
  cat(sprintf("RESULT: the app loads %d packages (%d from R itself); the host installs %d packages with their dependencies; not installed here: %s -> %s\n",
              nrow(D), sum(D$base), length(rec), if (anyNA(D$version)) paste(D[is.na(version), package], collapse = ", ") else "none", file.path(LOGS, "deploy_deps.csv")))
  quit(save = "no", status = 0)
}

if (verb == "live") {
  LD <- normalizePath(opt$dir %or% file.path(ROOT, "..", "canopy-live"), winslash = "/", mustWork = FALSE)
  if (!file.exists(file.path(LD, ".git"))) { cat(sprintf("RESULT: no worktree at %s; make it once with: git worktree add ../canopy-live -b live\n", LD)); quit(save = "no", status = 1) }
  mirror <- function(from, to) {
    fs <- list.files(from, recursive = TRUE, no.. = TRUE); dir.create(to, recursive = TRUE, showWarnings = FALSE)
    old <- list.files(to, recursive = TRUE, no.. = TRUE); gone <- setdiff(old, fs); if (length(gone)) file.remove(file.path(to, gone))
    ch <- fs[!vapply(fs, function(f) same_file(file.path(from, f), file.path(to, f)), TRUE)]
    for (d in unique(dirname(file.path(to, ch)))) dir.create(d, recursive = TRUE, showWarnings = FALSE)
    ok <- if (length(ch)) file.copy(file.path(from, ch), file.path(to, ch), overwrite = TRUE, copy.date = TRUE) else logical()
    if (!all(ok)) stop("copy failed: ", paste(head(ch[!ok], 5), collapse = ", "))
    c(files = length(fs), copied = length(ch), removed = length(gone), mb = round(sum(file.size(file.path(from, fs))) / 2^20, 1))
  }
  m1 <- mirror(file.path(ROOT, "app", "data"), file.path(LD, "app", "data"))
  m2 <- mirror(file.path(ROOT, "app", "www", "media"), file.path(LD, "app", "www", "media"))
  ## the code and the models reach the live branch through git (git merge main there); one that differs from this folder means that merge is due
  code <- c(list.files(file.path(ROOT, "app"), "\\.R$"), file.path("models", list.files(file.path(ROOT, "app", "models"))))
  stale <- code[!vapply(code, function(f) same_file(file.path(ROOT, "app", f), file.path(LD, "app", f)), TRUE)]
  APPD <- file.path(LD, "app"); mf <- file.path(APPD, "manifest.json"); if (file.exists(mf)) file.remove(mf)
  files <- list.files(APPD, recursive = TRUE, no.. = TRUE); files <- files[!grepl("^rsconnect/|^manifest\\.json$", files)]
  rsconnect::writeManifest(appDir = APPD, appFiles = files, appPrimaryDoc = "app.R", quiet = TRUE)
  M <- jsonlite::read_json(mf); r_here <- M$platform %or% "?"; rv <- opt$r %or% "4.6.0"
  if (!identical(r_here, "?") && package_version(r_here) > package_version(rv)) {   # the host runs R up to 4.6.0 (its own R page, Dec 2026); the same 4.6 series reads these packages
    tx <- readLines(mf, warn = FALSE); tx <- sub('"platform": ?"[0-9.]+"', sprintf('"platform": "%s"', rv), tx); writeLines(tx, mf); M <- jsonlite::read_json(mf) }
  pk <- names(M$packages); tsrc <- if ("torch" %in% pk) paste(M$packages$torch$Source, M$packages$torch$Repository %or% "") else "absent"
  mb <- round(sum(file.size(file.path(APPD, files))) / 2^20, 1)
  cat(sprintf("RESULT: live worktree %s | data %s files (%s copied, %s removed, %s MB) | media %s files (%s copied, %s removed, %s MB) | manifest: R %s (here %s), %d packages, torch from %s, %d files, %.1f MB of the free plan's 1024 MB | code or models behind main: %s\n",
              LD, m1[["files"]], m1[["copied"]], m1[["removed"]], m1[["mb"]], m2[["files"]], m2[["copied"]], m2[["removed"]], m2[["mb"]], M$platform, r_here, length(pk), tsrc,
              length(files) + 1L, mb, if (length(stale)) paste(stale, collapse = ", ") else "none"))
  quit(save = "no", status = if (length(stale)) 1 else 0)
}

if (verb == "judge") {
  suppressPackageStartupMessages({ library(chromote) })
  url <- opt$url %or% "http://127.0.0.1:8081"; n <- as.integer(opt$n %or% "10"); wait <- as.numeric(opt$wait %or% "60")
  port <- opt$port %or% sub("^https?://[^:/]+:?([0-9]*).*$", "\\1", url)
  h <- NULL
  if (grepl("^https?://(127\\.0\\.0\\.1|localhost)", url)) {   # the server on this machine: the R process whose command line serves that port
    P <- ps::ps(); P <- P[grepl("^R(script|term)?(\\.exe)?$", P$name), ]; best <- -1
    for (i in seq_len(nrow(P))) { cl <- tryCatch(ps::ps_cmdline(P$ps_handle[[i]]), error = function(e) character())
      if (any(cl == paste0("port=", port)) && any(cl == "serve") && P$rss[i] > best) { h <- P$ps_handle[[i]]; best <- P$rss[i] } } }
  ## its peak: Windows keeps it as peak_wset; Linux keeps it as VmHWM in /proc/<pid>/status, in kB
  hwm <- function(pid) { f <- sprintf("/proc/%d/status", pid); x <- if (file.exists(f)) grep("^VmHWM:", readLines(f, warn = FALSE), value = TRUE) else character()
    if (length(x)) as.numeric(gsub("[^0-9]", "", x[1])) / 1024 else NA_real_ }
  mem <- function() { if (is.null(h)) return(c(NA_real_, NA_real_)); m <- tryCatch(ps::ps_memory_info(h), error = function(e) NULL); if (is.null(m)) return(c(NA_real_, NA_real_))
    c(unname(m[["rss"]]) / 2^20, if ("peak_wset" %in% names(m)) unname(m[["peak_wset"]]) / 2^20 else hwm(ps::ps_pid(h))) }
  JS <- paste0("(function(){var a=document.getElementById('answer');var e=document.querySelectorAll('.shiny-output-error').length;",
               "var v=document.querySelectorAll('.shiny-output-error-validation').length;return JSON.stringify({txt:a?a.innerText.trim().length:-1,err:e-v,",
               "busy:document.documentElement.classList.contains('shiny-busy'),cam:!!document.querySelector('#spec_card img[alt^=\"The picture\"]')});})()")
  ## reads the page every quarter second until done(state) holds or wait seconds pass
  poll <- function(s, t0, done) { st <- NULL
    repeat { Sys.sleep(0.25); st <- tryCatch(jsonlite::fromJSON(s$Runtime$evaluate(JS)$result$value), error = function(e) NULL); el <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
      if (!is.null(st) && done(st)) return(list(ok = TRUE, st = st, secs = el)); if (el > wait) return(list(ok = FALSE, st = st, secs = el)) } }
  cam <- !identical(opt$cam, "0"); out <- list()
  for (k in seq_len(n)) {
    s <- ChromoteSession$new(width = 1366, height = 900)
    t0 <- Sys.time(); s$Page$navigate(url, wait_ = FALSE)
    a1 <- poll(s, t0, function(st) st$txt > 20 && !isTRUE(st$busy))
    ## then what a judge does next: the camera-frame example, timed from the click to the frame's answer with the finder's picture on screen
    a2 <- if (cam && a1$ok) { t1 <- Sys.time(); try(s$Runtime$evaluate("document.getElementById('demo_cam').click()"), silent = TRUE)
      poll(s, t1, function(st) isTRUE(st$cam) && st$txt > 20 && !isTRUE(st$busy)) } else list(ok = NA, st = NULL, secs = NA_real_)
    st <- if (!is.null(a2$st)) a2$st else a1$st; mm <- mem()
    out[[k]] <- data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), url = url, session = k, secs_to_answer = round(a1$secs, 2), answered = a1$ok,
                           secs_to_camera = round(a2$secs, 2), camera_answered = a2$ok,
                           shiny_errors = if (is.null(st)) NA_integer_ else as.integer(st$err), server_now_mb = round(mm[1], 1), server_peak_mb = round(mm[2], 1),
                           note = opt$note %or% "")
    cat(sprintf("session %d: %s in %.2f s%s, %s Shiny errors, server %s MB (peak %s MB)\n", k, if (a1$ok) "answer on screen" else "NO ANSWER", a1$secs,
                if (!cam) "" else if (isTRUE(a2$ok)) sprintf("; camera frame answered in %.2f s", a2$secs) else "; camera frame NOT answered",
                out[[k]]$shiny_errors, out[[k]]$server_now_mb, out[[k]]$server_peak_mb))
    try(s$close(), silent = TRUE)
  }
  R <- rbindlist(out); f <- file.path(LOGS, "judge_sessions.csv"); fwrite(if (file.exists(f)) rbind(fread(f), R, fill = TRUE) else R, f)   # earlier runs kept; a new column fills them with NA
  cam_ok <- !cam || (all(R$camera_answered %in% TRUE) && max(R$secs_to_camera) <= 10)
  pass <- all(R$answered) && max(R$secs_to_answer) <= 10 && sum(R$shiny_errors, na.rm = TRUE) == 0 && cam_ok
  cat(sprintf("RESULT: %s | %d of %d sessions showed the answer; slowest %.2f s, median %.2f s (bar 10 s)%s; Shiny errors %d; server peak %s MB -> %s\n",
              if (pass) "PASS" else "FAIL", sum(R$answered), n, max(R$secs_to_answer), median(R$secs_to_answer),
              if (!cam) "" else sprintf("; camera frame answered in %d of %d, slowest %s s, median %s s", sum(R$camera_answered %in% TRUE), n,
                                         suppressWarnings(round(max(R$secs_to_camera, na.rm = TRUE), 2)), round(median(R$secs_to_camera, na.rm = TRUE), 2)),
              sum(R$shiny_errors, na.rm = TRUE), if (all(is.na(R$server_peak_mb))) "not read" else max(R$server_peak_mb, na.rm = TRUE), f))
  quit(save = "no", status = if (pass) 0 else 1)
}

if (verb == "walk") {
  suppressPackageStartupMessages({ library(chromote) })
  url <- opt$url %or% "http://127.0.0.1:8081"; wait <- as.numeric(opt$wait %or% "60"); shots <- opt$shots
  tabs <- strsplit(opt$tabs %or% "Analyse;Species;Evidence;Unfamiliar;Discoveries;Review queue;Map;Trends;Camera traps;Sounds;Game", ";", fixed = TRUE)[[1]]
  if (!is.null(shots)) dir.create(shots, recursive = TRUE, showWarnings = FALSE)
  JS <- paste0("(function(){var e=document.querySelectorAll('.shiny-output-error').length;var v=document.querySelectorAll('.shiny-output-error-validation').length;",
               "return JSON.stringify({err:e-v,busy:document.documentElement.classList.contains('shiny-busy'),",
               "recalc:Array.from(document.querySelectorAll('.recalculating')).filter(function(x){return x.offsetParent!==null;}).length});})()")
  s <- ChromoteSession$new(width = 1366, height = 900)
  ## settled: nothing busy and nothing on screen recalculating for one read, at least a second after the click so the server has begun
  ## (an output on a hidden tab keeps its recalculating mark until its tab is shown, so only what is on screen counts)
  settle <- function(t0) { repeat { Sys.sleep(0.25); st <- tryCatch(jsonlite::fromJSON(s$Runtime$evaluate(JS)$result$value), error = function(e) NULL)
      el <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
      if (!is.null(st) && el > 1 && !isTRUE(st$busy) && st$recalc == 0) return(list(ok = TRUE, st = st, secs = el)); if (el > wait) return(list(ok = FALSE, st = st, secs = el)) } }
  ## the Game screen's saved picks, counted when this machine serves the app (its own file, as it was before the walk)
  gl <- file.path(ROOT, "app", "data", "reviews", "game_labels.csv"); here <- grepl("^https?://(127\\.0\\.0\\.1|localhost)[:/]", paste0(url, "/")) && file.exists(gl)
  B0 <- if (here) readBin(gl, "raw", file.size(gl)) else NULL; n_gl <- function() length(readLines(gl, warn = FALSE)); N0 <- if (here) n_gl() else NA_integer_
  out <- list(); t0 <- Sys.time(); s$Page$navigate(url, wait_ = FALSE)
  ## a host that is still waking the app shows its own quiet page with no tabs on it: the walk begins once the app's tabs are there
  repeat { Sys.sleep(0.5); n_nav <- tryCatch(s$Runtime$evaluate("document.querySelectorAll('.nav-link').length")$result$value, error = function(e) 0)
    if (isTRUE(n_nav > 0) || as.numeric(difftime(Sys.time(), t0, units = "secs")) > wait) break }
  t_nav <- as.numeric(difftime(Sys.time(), t0, units = "secs")); a0 <- settle(t0)
  cat(sprintf("   the app's tabs on the page after %.2f s; the opening screen settled after %.2f s\n", t_nav, a0$secs))
  for (i in seq_along(tabs)) { tb <- tabs[i]
    t1 <- Sys.time(); hit <- tryCatch(s$Runtime$evaluate(sprintf("(function(){var a=Array.from(document.querySelectorAll('.nav-link')).find(function(x){return x.innerText.trim()===%s});if(!a)return false;a.click();return true;})()",
                                                                  jsonlite::toJSON(tb, auto_unbox = TRUE)))$result$value, error = function(e) FALSE)
    r <- if (isTRUE(hit)) settle(t1) else list(ok = FALSE, st = NULL, secs = NA_real_)
    if (!is.null(shots) && isTRUE(hit)) try(s$screenshot(file.path(shots, sprintf("%02d_%s.png", i, gsub("[^A-Za-z]+", "_", tb))), show = FALSE), silent = TRUE)
    out[[i]] <- data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), url = url, step = i, screen = tb, found = isTRUE(hit), settled = isTRUE(r$ok), secs = round(r$secs, 2),
                           shiny_errors = if (is.null(r$st)) NA_integer_ else as.integer(r$st$err))
    cat(sprintf("%2d %-14s %s in %s s, %s Shiny errors\n", i, tb, if (!isTRUE(hit)) "NOT FOUND" else if (r$ok) "settled" else "STILL BUSY", out[[i]]$secs, out[[i]]$shiny_errors)) }
  ## then the Game's own rule: opening the screen saves no pick, one press of Check shows its answer and saves one; the walk's own pick is taken out again
  gm <- NULL; ig <- match("Game", tabs)
  if (here && !is.na(ig) && isTRUE(out[[ig]]$found)) {
    on_open <- n_gl() - N0; out[[ig]] <- cbind(out[[ig]], picks_saved = on_open); t2 <- Sys.time()
    pressed <- isTRUE(tryCatch(s$Runtime$evaluate("(function(){var b=document.getElementById('game_check');if(!b)return false;b.click();return true;})()")$result$value, error = function(e) FALSE))
    seen <- FALSE; if (pressed) repeat { Sys.sleep(0.25); seen <- isTRUE(tryCatch(s$Runtime$evaluate("document.querySelector('#game_res .alert')!==null")$result$value, error = function(e) FALSE))
      if (seen || as.numeric(difftime(Sys.time(), t2, units = "secs")) > wait) break }
    Sys.sleep(0.5); on_check <- n_gl() - N0 - on_open; writeBin(B0, gl)
    st <- tryCatch(jsonlite::fromJSON(s$Runtime$evaluate(JS)$result$value), error = function(e) NULL)
    gm <- data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), url = url, step = length(tabs) + 1L, screen = "Game: Check", found = pressed, settled = seen,
                     secs = round(as.numeric(difftime(Sys.time(), t2, units = "secs")), 2), shiny_errors = if (is.null(st)) NA_integer_ else as.integer(st$err), picks_saved = on_check)
    out[[length(out) + 1L]] <- gm
    cat(sprintf("   Game: opening the screen saved %d pick(s) (0 expected); Check %s, its answer %s, %d pick(s) saved (1 expected); the walk's own pick taken out again\n",
                on_open, if (pressed) "pressed" else "NOT FOUND", if (seen) "on screen" else "NOT SHOWN", on_check)) }
  try(s$close(), silent = TRUE)
  R <- rbindlist(out, fill = TRUE); f <- file.path(LOGS, "walk.csv"); fwrite(if (file.exists(f)) rbind(fread(f), R, fill = TRUE) else R, f)
  game_ok <- is.null(gm) || (out[[ig]]$picks_saved == 0 && gm$found && gm$settled && gm$picks_saved == 1)
  pass <- isTRUE(a0$ok) && all(R$found) && all(R$settled) && sum(R$shiny_errors, na.rm = TRUE) == 0 && game_ok
  cat(sprintf("RESULT: %s | opening answer settled in %.2f s; %d of %d screens found and settled, slowest %s s; Shiny errors %d; Game picks %s -> %s\n", if (pass) "PASS" else "FAIL", a0$secs,
              sum(R$found & R$settled), nrow(R), suppressWarnings(max(R$secs, na.rm = TRUE)), sum(R$shiny_errors, na.rm = TRUE),
              if (is.null(gm)) "not counted (another machine serves the app)" else sprintf("%d on opening, %d on one Check", out[[ig]]$picks_saved, gm$picks_saved), f))
  quit(save = "no", status = if (pass) 0 else 1)
}
usage()
