## cs_video.R - Canopy Sentinel demo video: the running app driven in headless Chrome (chromote, no window) at 1920 x 1080 along a fixed path (docs/VIDEO_SCRIPT.md, one row a scene: its tab, its clicks, its seconds, the criteria it shows and its caption), a caption band on each still, drawn title and closing cards, short cross-fades and an optional music bed, joined into one H.264 MP4 no longer than max= seconds
## Use: Rscript R/cs_video.R [url=http://127.0.0.1:8080] [script=docs/VIDEO_SCRIPT.md] [out=docs/video] [fps=10] [fade=4] [max=120] [zoom=1.5] [music=<wav>]   (the app must be running: Rscript R/cs_bundle.R serve port=8080; zoom= draws the page larger, as on a 1280 x 720 screen at 150%)
## Not: cs_shots.R - that checks every tab at desktop and phone widths for errors; this films one path through the app for the judges
suppressPackageStartupMessages({ library(chromote); library(data.table); library(magick); library(av) })
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
args <- commandArgs(TRUE); kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); URL <- kv("url", "http://127.0.0.1:8080"); SCR <- kv("script", file.path(ROOT, "docs", "VIDEO_SCRIPT.md")); OUT <- kv("out", file.path(ROOT, "docs", "video"))
FPS <- as.integer(kv("fps", "10")); FADE <- as.integer(kv("fade", "4")); MAXS <- as.numeric(kv("max", "120")); MUS <- kv("music", ""); LG <- file.path(ROOT, "logs")
W <- 1920L; H <- 1080L; BG <- "#0B1F14"; INK <- "#9FE2B0"; FONT <- "Arial"; ZOOM <- as.numeric(kv("zoom", "1.5"))
FR <- file.path(OUT, "frames"); dir.create(FR, recursive = TRUE, showWarnings = FALSE); unlink(list.files(FR, full.names = TRUE))
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }

## ---- the script: a markdown table | scene | tab | do | secs | criteria | caption |
L <- grep("^\\|", readLines(SCR, encoding = "UTF-8", warn = FALSE), value = TRUE); L <- L[!grepl("^\\|\\s*-", L)]
cells <- lapply(strsplit(L, "|", fixed = TRUE), function(x) trimws(x[-1])); hd <- cells[[1]]
S <- rbindlist(lapply(cells[-1], function(x) as.list(setNames(c(x, rep("", length(hd)))[seq_along(hd)], hd))))
S[, secs := as.numeric(secs)]
if (anyNA(S$secs)) stop("every scene needs its seconds")
if (sum(S$secs) > MAXS) stop(sprintf("the script runs %.0f s, above max=%.0f s", sum(S$secs), MAXS))
if (any(grepl("{{", c(S$caption, S$criteria), fixed = TRUE))) stop("a caption still holds a {{key}}: run R/cs_docs.R fill first (it writes docs/VIDEO_SCRIPT.md)")

## ---- drawing: the caption band under a filmed still, and the cards
wrap <- function(x, n) strwrap(x, width = n)
band <- function(img, caption, crit) {
  ln <- wrap(caption, 92); if (length(ln) > 2) stop("caption longer than two lines: ", caption)
  bh <- 158L; img <- image_composite(img, image_blank(W, bh, paste0(BG, "EB")), offset = sprintf("+0+%d", H - bh))
  if (nzchar(crit)) img <- image_annotate(img, crit, size = 25, color = INK, font = FONT, weight = 700, location = sprintf("+64+%d", H - bh + 16))
  image_annotate(img, paste(ln, collapse = "\n"), size = 37, color = "white", font = FONT, location = sprintf("+64+%d", H - bh + 54))
}
card <- function(kind, caption, crit) {
  ln <- trimws(strsplit(caption, "//", fixed = TRUE)[[1]]); img <- image_blank(W, H, BG)
  img <- image_composite(img, image_blank(10, H, INK), offset = "+0+0")
  if (kind == "numbers") {
    img <- image_annotate(img, crit, size = 30, color = INK, font = FONT, weight = 700, location = "+140+150")
    img <- image_annotate(img, ln[1], size = 58, color = "white", font = FONT, weight = 700, location = "+140+205")
    for (i in seq_along(ln)[-1]) { li <- wrap(ln[i], 78)
      img <- image_annotate(img, paste(li, collapse = "\n"), size = 38, color = "white", font = FONT, location = sprintf("+140+%d", 330 + (i - 2) * 112)) }
    return(img) }
  y0 <- if (kind == "title") 330L else 420L
  img <- image_annotate(img, ln[1], size = if (kind == "title") 120 else 96, color = "white", font = FONT, weight = 700, location = sprintf("+140+%d", y0))
  if (length(ln) > 1) img <- image_annotate(img, paste(wrap(ln[2], 70), collapse = "\n"), size = 44, color = "white", font = FONT, location = sprintf("+140+%d", y0 + 175))
  if (length(ln) > 2) img <- image_annotate(img, ln[3], size = 32, color = INK, font = FONT, weight = 700, location = sprintf("+140+%d", y0 + 330))
  if (nzchar(crit)) img <- image_annotate(img, crit, size = 30, color = INK, font = FONT, weight = 700, location = sprintf("+140+%d", y0 - 70))
  img
}

## ---- the app in headless Chrome at the video's own size
CW <- as.integer(round(W / ZOOM)); CH <- as.integer(round(H / ZOOM))
b <- ChromoteSession$new(width = CW, height = CH); b$Emulation$setDeviceMetricsOverride(width = CW, height = CH, deviceScaleFactor = ZOOM, mobile = FALSE)
js <- function(x) b$Runtime$evaluate(x, returnByValue = TRUE)$result$value
## scrolling: the app's panels scroll inside their own boxes, not the window, so a step scrolls the nearest box that overflows (else the page); "top" sets every box back
RESET <- "(function(){document.querySelectorAll('*').forEach(function(x){if(x.scrollTop)x.scrollTop=0}); var s=document.scrollingElement||document.documentElement; s.scrollTop=0; return true})()"
SCROLL <- paste0("(function(sel){var e=document.querySelector(sel); if(!e) return 'none'; var p=e.parentElement, R=document.body, D=document.documentElement;",
  " while(p && p!==R && p!==D && !(p.scrollHeight>p.clientHeight+4 && /(auto|scroll|hidden)/.test(getComputedStyle(p).overflowY))) p=p.parentElement;",
  " var t=e.getBoundingClientRect().top; if(p && p!==R && p!==D){var b0=p.scrollTop; p.scrollTop+=t-p.getBoundingClientRect().top-12; return 'box '+String(p.className).slice(0,40)+' '+b0+' to '+p.scrollTop}",
  " var s=document.scrollingElement||D, b1=s.scrollTop; s.scrollTop+=t-64; return 'page '+b1+' to '+s.scrollTop})('%s')")
wait_idle <- function(t = 20) { t0 <- Sys.time(); Sys.sleep(0.8)
  while (as.numeric(difftime(Sys.time(), t0, units = "secs")) < t) { busy <- js("document.documentElement.classList.contains('shiny-busy') || !window.Shiny || !Shiny.shinyapp || !Shiny.shinyapp.isConnected()"); if (isFALSE(busy)) break; Sys.sleep(0.4) }
  Sys.sleep(0.8) }
open_tab <- function(name) { ok <- isTRUE(js(sprintf("(function(){var a=[...document.querySelectorAll('.navbar .nav-link')].find(e=>e.textContent.trim()=='%s'); if(a){a.click(); return true} return false})()", name))); js(RESET); ok }
shoot <- function() { r <- b$Page$captureScreenshot(format = "png"); image_read(jsonlite::base64_dec(r$data)) }
act <- function(d) for (a in trimws(strsplit(d, ";", fixed = TRUE)[[1]])) {
  if (!nzchar(a)) next
  if (a == "top") { js(RESET); Sys.sleep(0.5) }
  else if (startsWith(a, "click:")) { ok <- js(sprintf("(function(){var e=document.getElementById('%s'); if(e){e.click(); return true} return false})()", sub("^click:", "", a))); if (!isTRUE(ok)) say("  no element for %s", a); wait_idle(120) }
  else if (startsWith(a, "scroll:")) { how <- js(sprintf(SCROLL, sub("^scroll:", "", a))); say("  %s: %s", a, how); if (identical(how, "none")) stop("no element for ", a); Sys.sleep(1.2) }
  else if (startsWith(a, "wait:")) Sys.sleep(as.numeric(sub("^wait:", "", a)))
  else stop("unknown step ", a) }
b$Page$navigate(URL, wait_ = FALSE); b$Page$loadEventFired(timeout_ = 90); wait_idle(90)

## ---- one still a scene
stills <- vector("list", nrow(S)); cur <- ""
for (i in seq_len(nrow(S))) { s <- S[i]
  if (startsWith(s$tab, "card:")) stills[[i]] <- card(sub("^card:", "", s$tab), s$caption, s$criteria)
  else { if (s$tab != cur) { if (!open_tab(s$tab)) stop("no tab named ", s$tab); cur <- s$tab; wait_idle(30) }
    act(s$do); stills[[i]] <- band(image_resize(shoot(), sprintf("%dx%d!", W, H)), s$caption, s$criteria) }
  image_write(stills[[i]], file.path(OUT, sprintf("scene_%02d.png", i)), format = "png"); say("  scene %2d  %-13s %4.1f s  %s", i, s$tab, s$secs, substr(s$caption, 1, 90)) }
b$close()

## ---- frames: each scene's still (written once) named again for every frame it holds, the last fade frames of a scene morphing into the next
fr <- character(0); still <- function(i) file.path(OUT, sprintf("scene_%02d.png", i))
for (i in seq_len(nrow(S))) { n <- max(1L, round(S$secs[i] * FPS))
  if (i < nrow(S) && FADE > 0) { fr <- c(fr, rep(still(i), n - FADE)); m <- image_morph(c(stills[[i]], stills[[i + 1]]), frames = FADE)
    for (j in seq_len(FADE)) { f <- file.path(FR, sprintf("m%02d_%02d.png", i, j)); image_write(m[j + 1], f, format = "png"); fr <- c(fr, f) } }
  else fr <- c(fr, rep(still(i), n)) }
mp4 <- file.path(OUT, "canopy_sentinel_demo.mp4")
av_encode_video(fr, output = mp4, framerate = FPS, vfilter = "format=yuv420p", audio = if (nzchar(MUS) && file.exists(MUS)) MUS else NULL, verbose = FALSE)
info <- av_media_info(mp4); sheet <- image_montage(image_join(lapply(stills, image_scale, "480x270")), tile = "4x", geometry = "480x270+6+6", bg = "white")
image_write(sheet, file.path(OUT, "contact_sheet.png"), format = "png"); unlink(FR, recursive = TRUE)
fwrite(data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), file = basename(mp4), seconds = round(info$duration, 1), scenes = nrow(S), width = info$video$width[1], height = info$video$height[1],
                  codec = info$video$codec[1], music = nzchar(MUS), mb = round(file.size(mp4) / 1e6, 1), md5 = unname(tools::md5sum(mp4))), file.path(LG, "video.csv"), append = file.exists(file.path(LG, "video.csv")))
say("VIDEO %s: %.1f s, %d scenes, %dx%d %s, %.1f MB%s; contact sheet %s", mp4, info$duration, nrow(S), info$video$width[1], info$video$height[1], info$video$codec[1], file.size(mp4) / 1e6,
    if (nzchar(MUS)) ", with music" else "", file.path(OUT, "contact_sheet.png"))
