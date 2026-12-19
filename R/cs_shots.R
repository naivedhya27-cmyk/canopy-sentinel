## cs_shots.R - Canopy Sentinel app checks in headless Chrome (chromote, no window): every tab opened at desktop and phone widths with its screenshot, Shiny output errors counted, sideways overflow on the phone, pictures without alt text and inputs without a label, and one real recording uploaded through the page with the answer and its time read back
## Use: Rscript R/cs_shots.R [url=http://127.0.0.1:8080] [upload=<audio file>] [out=docs/shots] [widths=1366,390]
## Not: cs_live.R - that holds the live path's numbers to the batch run inside R; this drives the page itself as a judge or a phone user meets it
suppressPackageStartupMessages({ library(chromote); library(data.table) })
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
args <- commandArgs(TRUE); kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); URL <- kv("url", "http://127.0.0.1:8080"); OUT <- kv("out", file.path(ROOT, "docs", "shots")); LG <- file.path(ROOT, "logs")
dir.create(OUT, recursive = TRUE, showWarnings = FALSE); WS <- as.integer(strsplit(kv("widths", "1366,390"), ",")[[1]])
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
b <- ChromoteSession$new(width = 1366, height = 900)
js <- function(x) b$Runtime$evaluate(x, returnByValue = TRUE)$result$value
size <- function(w) { ph <- w < 700; b$Emulation$setDeviceMetricsOverride(width = w, height = if (ph) 844 else 900, deviceScaleFactor = if (ph) 2 else 1, mobile = ph) }
wait_idle <- function(t = 20) { t0 <- Sys.time(); Sys.sleep(0.8)
  while (as.numeric(difftime(Sys.time(), t0, units = "secs")) < t) { busy <- js("document.documentElement.classList.contains('shiny-busy') || !window.Shiny || !Shiny.shinyapp || !Shiny.shinyapp.isConnected()"); if (isFALSE(busy)) break; Sys.sleep(0.4) }
  Sys.sleep(0.6) }
open_tab <- function(name) js(sprintf("(function(){var a=[...document.querySelectorAll('.navbar .nav-link')].find(e=>e.textContent.trim()=='%s'); if(!a){ var t=document.querySelector('.navbar-toggler'); if(t && getComputedStyle(t).display!='none'){t.click();} a=[...document.querySelectorAll('.navbar .nav-link')].find(e=>e.textContent.trim()=='%s'); } if(a){a.click(); return true} return false})()", name, name))
checks <- function() as.list(js("(function(){
  var pane=document.querySelector('.tab-pane.active')||document.body;
  var errs=[...pane.querySelectorAll('.shiny-output-error')].filter(e=>!/silent|validation/.test(e.className)).map(e=>e.textContent.trim().slice(0,120));
  var imgs=[...pane.querySelectorAll('img')].filter(i=>!i.hasAttribute('alt')).length;
  /* only what a screen reader meets: elements not hidden by display none; a searchable list's typing box must carry its own aria-label */
  var shown=e=>getComputedStyle(e).display!='none' && getComputedStyle(e).visibility!='hidden' && !e.closest('[style*=\"display: none\"]');
  var named=i=>{ var id=i.id; return !!(i.getAttribute('aria-label')||i.getAttribute('aria-labelledby')||(id && document.querySelector('label[for=\"'+id+'\"]'))||i.closest('label')); };
  var bad=[...pane.querySelectorAll('input:not([type=hidden]),select,textarea')].filter(shown).filter(i=>!named(i));
  var unl=bad.length; var unlh=bad.map(i=>i.outerHTML.slice(0,140)).join(' || ');
  return {errors: errs.length, first_error: errs[0]||'', no_alt: imgs, unlabelled: unl, unlabelled_html: unlh, overflow: document.documentElement.scrollWidth > window.innerWidth + 1, height: document.documentElement.scrollHeight};
})()"))
b$Page$navigate(URL, wait_ = FALSE); b$Page$loadEventFired(timeout_ = 60); wait_idle(40)
tabs <- unlist(js("[...document.querySelectorAll('.navbar .nav-link')].map(e=>e.textContent.trim()).filter(t=>t.length && !/^Data:/.test(t))"))
say("APP %s: %d tabs: %s", URL, length(tabs), paste(tabs, collapse = " | "))
rows <- list()
for (w in WS) { size(w); b$Page$reload(); b$Page$loadEventFired(timeout_ = 60); wait_idle(40)
  for (t in tabs) { ok <- open_tab(t); wait_idle(25); ck <- checks(); f <- file.path(OUT, sprintf("%s_%d.png", gsub("[^a-z0-9]+", "_", tolower(t)), w))
    b$screenshot(f, selector = "html", show = FALSE, delay = 0.3)
    rows[[length(rows) + 1]] <- data.table(width = w, tab = t, opened = isTRUE(ok), errors = ck$errors, first_error = ck$first_error, no_alt = ck$no_alt, unlabelled = ck$unlabelled, overflow = isTRUE(ck$overflow), shot = basename(f))
    say("  %4d %-14s errors %d, no alt %d, unlabelled %d, sideways overflow %s%s%s", w, t, ck$errors, ck$no_alt, ck$unlabelled, ck$overflow, if (nzchar(ck$first_error)) paste0(" | ", ck$first_error) else "",
        if (ck$unlabelled > 0 && w == WS[1]) paste0("\n       unlabelled: ", ck$unlabelled_html) else "") } }
## one real recording through the page: the file input, the Analyse button, the answer read back with its time
up <- kv("upload", ""); upl <- NULL
if (nzchar(up) && file.exists(up)) { size(1366); b$Page$reload(); b$Page$loadEventFired(timeout_ = 60); wait_idle(40); open_tab("Analyse"); wait_idle(10)
  root <- b$DOM$getDocument()$root$nodeId; nd <- b$DOM$querySelector(nodeId = root, selector = "#up")$nodeId
  b$DOM$setFileInputFiles(files = list(normalizePath(up, winslash = "/")), nodeId = nd); Sys.sleep(3); t0 <- Sys.time()
  js("document.getElementById('go').click()"); wait_idle(120)
  ans <- js("(document.getElementById('answer')||{}).innerText||''"); secs <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  f <- file.path(OUT, "analyse_upload_1366.png"); b$screenshot(f, selector = "html", show = FALSE, delay = 0.5)
  upl <- data.table(file = basename(up), answer = gsub("\\s+", " ", ans), page_secs = round(secs, 1)); say("UPLOAD %s: %s (%.1f s on the page)", basename(up), substr(upl$answer, 1, 300), secs) }
b$close()
R <- rbindlist(rows); fwrite(R, file.path(LG, "app_checks.csv"))
if (!is.null(upl)) fwrite(upl[, time := format(Sys.time(), "%Y-%m-%d %H:%M:%S")], file.path(LG, "app_upload.csv"), append = file.exists(file.path(LG, "app_upload.csv")))
say("RESULT: %d views; %d with an output error; %d phone views with sideways overflow; %d pictures without alt; %d unlabelled inputs -> %s",
    nrow(R), sum(R$errors > 0), sum(R$overflow & R$width < 700), sum(R$no_alt), sum(R$unlabelled), OUT)
