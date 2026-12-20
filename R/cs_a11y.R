## cs_a11y.R - Canopy Sentinel accessibility checks in headless Chrome (chromote, no window): every tab's visible text against WCAG 2.2 AA contrast (4.5:1, large text 3:1), every control reached with the Tab key and showing a focus ring of 3:1 or more against the page, and the app's colour sets under the three colour-vision deficiencies (Machado 2009 simulation, OKLab distance)
## Use: Rscript R/cs_a11y.R [url=http://127.0.0.1:8080] [out=logs/a11y_checks.csv] [presses=200] [tabs=<a,b>]
## Not: cs_shots.R - that opens every tab for errors, overflow, alt text, labels and screenshots; this measures contrast, keyboard use and colour-blind safety
suppressPackageStartupMessages({ library(chromote); library(data.table); library(jsonlite) })
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
args <- commandArgs(TRUE); kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); URL <- kv("url", "http://127.0.0.1:8080"); OUT <- kv("out", file.path(ROOT, "logs", "a11y_checks.csv")); NP <- as.integer(kv("presses", "200"))
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- format(Sys.time(), "%Y-%m-%d %H:%M:%S")

## 1. colour sets, read from app.R itself so the check follows the code; each pair's distance in OKLab (x100) for normal sight and the three deficiencies
lin <- function(v) ifelse(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055)^2.4)
hex_lin <- function(h) t(vapply(h, function(x) lin(strtoi(substring(x, c(2, 4, 6), c(3, 5, 7)), 16L) / 255), numeric(3)))
CVD <- list(normal = diag(3),
  protan = matrix(c(0.152286, 1.052583, -0.204868, 0.114503, 0.786281, 0.099216, -0.003882, -0.048116, 1.051998), 3, byrow = TRUE),
  deutan = matrix(c(0.367322, 0.860646, -0.227968, 0.280085, 0.672501, 0.047413, -0.011820, 0.042940, 0.968881), 3, byrow = TRUE),
  tritan = matrix(c(1.255528, -0.076749, -0.178779, -0.078411, 0.930809, 0.147602, 0.004733, 0.691367, 0.303900), 3, byrow = TRUE))
oklab <- function(L) { L <- pmin(pmax(L, 0), 1)
  lms <- L %*% t(matrix(c(0.4122214708, 0.5363325363, 0.0514459929, 0.2119034982, 0.6806995451, 0.1073969566, 0.0883024619, 0.2817188376, 0.6299787005), 3, byrow = TRUE))
  lms <- sign(lms) * abs(lms)^(1 / 3)
  lms %*% t(matrix(c(0.2104542553, 0.7936177850, -0.0040720468, 1.9779984951, -2.4285922050, 0.4505937099, 0.0259040371, 0.7827717662, -0.8086757660), 3, byrow = TRUE)) }
src <- readLines(file.path(ROOT, "app", "app.R"), warn = FALSE)
grab <- function(pat) { l <- grep(pat, src, value = TRUE)[1]; if (is.na(l)) return(character()); regmatches(l, gregexpr("#[0-9A-Fa-f]{6}", l))[[1]] }
SETS <- list(list(name = "verdict colours (known, ambiguous, unfamiliar, noise)", hex = grab("^VERDICT_COL <-"), second = "each verdict is also written in words"),
  list(name = "map cluster fills", hex = setdiff(grab("cp <- c\\(\"#000000\""), character()), second = "each marker's pop-up names its cluster"),
  list(name = "Discoveries plot groups", hex = grab("colors = setNames\\(c\\([^)]*\\), lv\\), symbol = ~grp"), second = "each group also has its own marker shape"),
  list(name = "Unfamiliar plot groups", hex = grab("colors = setNames\\(c\\(\"#BBBBBB\""), second = "legend and hover text name each group"),
  list(name = "Evidence histogram sides", hex = grab("colors = setNames\\(c\\(\"#0072B2\", \"#D55E00\"\\)"), second = "legend names each side"))
crow <- list()
for (s in SETS) { h <- unique(toupper(s$hex)); if (length(h) < 2) { say("colour set '%s' not found in app.R", s$name); next }
  P <- t(combn(seq_along(h), 2))
  for (v in names(CVD)) { O <- oklab(hex_lin(h) %*% t(CVD[[v]])); d <- sqrt(rowSums((O[P[, 1], , drop = FALSE] - O[P[, 2], , drop = FALSE])^2)) * 100
    k <- which.min(d); crow[[length(crow) + 1]] <- data.table(set = s$name, colours = length(h), vision = v, min_distance = round(d[k], 1), closest_pair = paste(h[P[k, ]], collapse = " "), second_cue = s$second) } }
C <- rbindlist(crow)
C[, verdict := fifelse(vision == "normal", fifelse(min_distance >= 15, "pass", "fail"), fifelse(min_distance >= 8, "pass", fifelse(min_distance >= 6, "pass with second cue", "fail")))]
say("COLOUR SETS (OKLab distance x100; 15 or more for normal sight, 8 or more under a deficiency, 6 to 8 only with a second cue):")
for (i in seq_len(nrow(C))) say("  %-52s %-7s min %5.1f (%s) %s", C$set[i], C$vision[i], C$min_distance[i], C$closest_pair[i], C$verdict[i])

## 2 and 3. the page: contrast of every visible text and the Tab key's path, tab by tab
b <- ChromoteSession$new(width = 1366, height = 900); b$default_timeout <- 90   # a fresh session may compile the theme first
js <- function(x) b$Runtime$evaluate(x, returnByValue = TRUE)$result$value
wait_idle <- function(t = 20) { t0 <- Sys.time(); Sys.sleep(0.8)
  while (as.numeric(difftime(Sys.time(), t0, units = "secs")) < t) { busy <- js("document.documentElement.classList.contains('shiny-busy') || !window.Shiny || !Shiny.shinyapp || !Shiny.shinyapp.isConnected()"); if (isFALSE(busy)) break; Sys.sleep(0.4) }
  Sys.sleep(0.6) }
open_tab <- function(name) js(sprintf("(function(){var a=[...document.querySelectorAll('.navbar .nav-link')].find(e=>e.textContent.trim()=='%s'); if(a){a.click(); return true} return false})()", name))
CONTRAST_JS <- r"---((() => {
  const lin = c => { c /= 255; return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); };
  const lum = c => 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2]);
  const parse = s => { const m = (s || '').match(/rgba?\(([^)]+)\)/); if (!m) return null; const p = m[1].split(/[\s,\/]+/).filter(Boolean).map(Number); return [p[0], p[1], p[2], p.length > 3 ? p[3] : 1]; };
  const over = (f, g) => [0, 1, 2].map(i => f[i] * f[3] + g[i] * (1 - f[3]));
  const bgOf = el => { const layers = []; for (let e = el; e; e = e.parentElement) { const cs = getComputedStyle(e);
      if (cs.backgroundImage && cs.backgroundImage !== 'none' && !/gradient/.test(cs.backgroundImage)) return null;
      const c = parse(cs.backgroundColor); if (c && c[3] > 0) { layers.push(c); if (c[3] >= 1) break; } }
    let g = [255, 255, 255]; for (let i = layers.length - 1; i >= 0; i--) g = over(layers[i], g); return g; };
  const out = []; const seen = new Set(); const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  while (w.nextNode()) { const t = w.currentNode; const txt = t.nodeValue.trim(); if (!txt) continue; const el = t.parentElement; if (!el || seen.has(el)) continue; seen.add(el);
    if (el.closest('script, style, noscript, .leaflet-tile-container, [aria-hidden="true"]')) continue;
    const r = el.getBoundingClientRect(); if (r.width < 1 || r.height < 1) continue;
    const cs = getComputedStyle(el); if (cs.visibility === 'hidden' || cs.display === 'none') continue;
    let op = 1; for (let e = el; e; e = e.parentElement) op *= parseFloat(getComputedStyle(e).opacity); if (op < 0.05) continue;
    const svg = el instanceof SVGElement; let f = parse(svg ? cs.fill : cs.color); const g = bgOf(el); if (!f || !g) { out.push({ txt: txt.slice(0, 60), skip: 1 }); continue; }
    f = [f[0], f[1], f[2], f[3] * op]; const fc = over(f, g); const a = lum(fc), z = lum(g); const ratio = (Math.max(a, z) + 0.05) / (Math.min(a, z) + 0.05);
    const size = parseFloat(cs.fontSize), wt = parseInt(cs.fontWeight) || 400; const large = size >= 24 || (size >= 18.66 && wt >= 700);
    out.push({ txt: txt.slice(0, 60), tag: el.tagName.toLowerCase(), fg: 'rgb(' + fc.map(Math.round).join(',') + ')', bg: 'rgb(' + g.map(Math.round).join(',') + ')', ratio: Math.round(ratio * 100) / 100, need: large ? 3 : 4.5, size: size, skip: 0 }); }
  return JSON.stringify(out); })())---"
LIST_JS <- r"---((() => { const sel = 'a[href], button, input:not([type=hidden]), select, textarea, summary, [tabindex]';
  const els = [...document.querySelectorAll(sel)].filter(e => { const r = e.getBoundingClientRect(); const cs = getComputedStyle(e);
    const shown = (r.width > 0 && r.height > 0) || (e.type === 'file' && e.closest('.btn-file, .input-group') && e.closest('.btn-file, .input-group').getBoundingClientRect().width > 0);
    return shown && cs.visibility !== 'hidden' && !e.disabled && !e.closest('[hidden], [aria-hidden="true"], .tab-pane:not(.active)'); });
  els.forEach((e, i) => e.setAttribute('data-a11y', i));
  return JSON.stringify(els.map(e => ({ i: +e.getAttribute('data-a11y'), tag: e.tagName.toLowerCase(), type: e.type || '', ti: e.tabIndex, grp: e.type === 'radio' ? (e.name || '') : '',
    nav: !!e.closest('.navbar') && e.classList.contains('nav-link'),
    txt: (e.getAttribute('aria-label') || e.innerText || e.value || e.id || '').trim().replace(/\s+/g, ' ').slice(0, 40) }))); })())---"
FOCUS_JS <- r"---((() => { const e = document.activeElement; if (!e || e === document.body) return JSON.stringify({ i: -1 });
  const ring = x => { const cs = getComputedStyle(x); const ow = parseFloat(cs.outlineWidth) || 0;
    return { ow: cs.outlineStyle === 'none' ? 0 : ow, os: cs.outlineStyle, oc: cs.outlineColor, bs: cs.boxShadow }; };
  const r = e.getBoundingClientRect(); const off = r.right < -50 || r.bottom < -window.scrollY - 50 || r.width < 1 || r.height < 1 || r.left > document.documentElement.scrollWidth;
  let q = ring(e), via = 'itself';
  if (off || (q.ow === 0 && q.bs === 'none')) { const p = e.closest('.btn-file, .selectize-input, .input-group, .selectize-control, .form-check, label'); if (p && p !== e) { const pq = ring(p); if (pq.ow > 0 || pq.bs !== 'none') { q = pq; via = 'its wrapper'; } } }
  return JSON.stringify({ i: e.hasAttribute('data-a11y') ? +e.getAttribute('data-a11y') : -2, tag: e.tagName.toLowerCase(), id: e.id || '', cls: String(e.getAttribute('class') || '').slice(0, 40), off: off && via === 'itself', via: via, ow: q.ow, os: q.os, oc: q.oc, bs: q.bs }); })())---"
lum1 <- function(rgb) { v <- lin(rgb / 255); sum(c(0.2126, 0.7152, 0.0722) * v) }
ring_ratio <- function(oc) { p <- as.numeric(regmatches(oc, gregexpr("[0-9.]+", oc))[[1]]); if (length(p) < 3) return(NA_real_)
  a <- if (length(p) > 3) p[4] else 1; c3 <- p[1:3] * a + 255 * (1 - a); (1.05) / (lum1(c3) + 0.05) }   # against the white page
press_tab <- function() { b$Input$dispatchKeyEvent(type = "rawKeyDown", key = "Tab", code = "Tab", windowsVirtualKeyCode = 9, nativeVirtualKeyCode = 9)
  b$Input$dispatchKeyEvent(type = "keyUp", key = "Tab", code = "Tab", windowsVirtualKeyCode = 9, nativeVirtualKeyCode = 9) }

b$Page$navigate(URL, wait_ = FALSE); b$Page$loadEventFired(timeout_ = 60); wait_idle(40)
tabs <- unlist(js("[...document.querySelectorAll('.navbar .nav-link')].map(e=>e.textContent.trim()).filter(t=>t.length && !/^Data:/.test(t))"))
if (!is.null(kv("tabs"))) tabs <- intersect(tabs, strsplit(kv("tabs"), ",")[[1]])
say("APP %s: %d tabs", URL, length(tabs))
rows <- list(); worst <- list(); missed <- list(); noring <- list(); lowest <- list()
for (t in tabs) { open_tab(t); wait_idle(25); js("window.scrollTo(0,0)")
  X <- as.data.table(fromJSON(js(CONTRAST_JS))); if (!"skip" %in% names(X)) X[, skip := 0L]
  Xc <- X[skip == 0]; Xc[, fail := ratio < need]
  if (nrow(Xc[fail == TRUE])) worst[[t]] <- head(Xc[fail == TRUE][order(ratio), .(tab = t, txt, tag, fg, bg, ratio, need, size)], 6)
  if (nrow(Xc)) lowest[[t]] <- head(Xc[order(ratio / need), .(tab = t, txt, tag, fg, bg, ratio, need, size)], 3)   # the thinnest margins, pass or fail
  L <- as.data.table(fromJSON(js(LIST_JS))); n_list <- nrow(L); out_order <- if (n_list) L[ti < 0, .N] else 0L
  js("document.activeElement && document.activeElement.blur(); window.scrollTo(0,0)"); seen <- list(); first <- NULL
  for (k in seq_len(NP)) { press_tab(); f <- fromJSON(js(FOCUS_JS)); if (f$i == -1) next
    key <- if (f$i >= 0) as.character(f$i) else paste0("x", k)
    if (!is.null(first) && key == first && k > 3) break; if (is.null(first)) first <- key
    if (is.null(seen[[key]])) seen[[key]] <- f }
  S <- rbindlist(lapply(seen, function(f) data.table(i = f$i, tag = f$tag, id = if (is.null(f$id)) "" else f$id, cls = if (is.null(f$cls)) "" else f$cls, off = isTRUE(f$off), via = f$via, ow = as.numeric(f$ow), os = f$os, oc = f$oc, bs = f$bs)), fill = TRUE)
  if (!nrow(S)) S <- data.table(i = integer(), tag = character(), id = character(), cls = character(), off = logical(), via = character(), ow = numeric(), os = character(), oc = character(), bs = character())
  S[, ring := (ow > 0) | (!is.na(bs) & bs != "none")]; S[, ratio := fifelse(os == "auto", 21, vapply(oc, ring_ratio, 0))]
  S[, shown := ring & !off & (os == "auto" | (!is.na(ratio) & ratio >= 3) | (!is.na(bs) & bs != "none"))]
  if (nrow(S[shown == FALSE])) { N0 <- S[shown == FALSE, .(tab = t, i, tag, id, cls, via, off, ow, os, oc, bs)]
    noring[[t]] <- if (n_list) merge(N0, L[, .(i, txt)], by = "i", all.x = TRUE, sort = FALSE) else N0[, txt := NA_character_] }
  ## a radio group is one Tab stop (its arrow keys move inside it), so a group counts as reached when any of its buttons took focus
  reach <- if (n_list) L[ti >= 0, i] else integer(); got <- intersect(reach, S$i)
  if (n_list && any(nzchar(L$grp))) { hit <- unique(L[i %in% S$i & nzchar(grp), grp]); got <- union(got, L[nzchar(grp) & grp %in% hit & ti >= 0, i]) }
  if (length(setdiff(reach, got))) missed[[t]] <- L[i %in% setdiff(reach, got), .(tab = t, tag, type, txt)]
  ## the tab strip: one link in the Tab order (the open tab) and the arrow keys moving across the rest, as the tabs pattern asks
  nav_n <- if (n_list) L[nav == TRUE, .N] else 0L; nav_seen <- character()
  if (nav_n > 1) { js("(()=>{const a=document.querySelector('.navbar .nav-link.active'); if(a) a.focus();})()")
    for (k in seq_len(nav_n + 1)) { b$Input$dispatchKeyEvent(type = "rawKeyDown", key = "ArrowRight", code = "ArrowRight", windowsVirtualKeyCode = 39, nativeVirtualKeyCode = 39)
      b$Input$dispatchKeyEvent(type = "keyUp", key = "ArrowRight", code = "ArrowRight", windowsVirtualKeyCode = 39, nativeVirtualKeyCode = 39)
      nav_seen <- c(nav_seen, js("(()=>{const e=document.activeElement; return e && e.classList.contains('nav-link') ? e.textContent.trim() : ''})()")) }
    open_tab(t); wait_idle(10) }
  nav_arrow <- length(unique(nav_seen[nzchar(nav_seen)]))
  rows[[length(rows) + 1]] <- data.table(time = stamp, tab = t, texts = nrow(X), texts_checked = nrow(Xc), contrast_fail = sum(Xc$fail), min_ratio = if (nrow(Xc)) min(Xc$ratio) else NA_real_,
    controls = n_list, out_of_tab_order = out_order, reached = length(got), nav_links = nav_n, nav_by_arrows = nav_arrow, focused_stops = nrow(S), ring_shown = sum(S$shown), ring_missing = sum(!S$shown),
    min_ring_ratio = if (nrow(S[ring == TRUE & os != "auto"])) round(min(S[ring == TRUE & os != "auto", ratio], na.rm = TRUE), 2) else NA_real_)
  r <- tail(rows, 1)[[1]]
  say("  %-14s text %3d checked, %d below AA (lowest %.2f); controls %d, reached by Tab %d, %d out of the tab order (tab strip: %d of %d links by arrow keys); focus ring shown on %d of %d stops (lowest ring contrast %s)",
      t, r$texts_checked, r$contrast_fail, r$min_ratio, r$controls, r$reached, r$out_of_tab_order, r$nav_by_arrows, r$nav_links, r$ring_shown, r$focused_stops, format(r$min_ring_ratio)) }
b$close()
R <- rbindlist(rows); fwrite(R, OUT); fwrite(C[, time := stamp], sub("\\.csv$", "_colours.csv", OUT))
if (length(worst)) { W <- rbindlist(worst); fwrite(W, sub("\\.csv$", "_contrast_fails.csv", OUT)); say("LOWEST CONTRAST:"); print(head(W[order(ratio)], 12)) }
if (length(lowest)) { Lo <- rbindlist(lowest); fwrite(Lo, sub("\\.csv$", "_thinnest.csv", OUT)); say("THINNEST CONTRAST MARGINS (pass or fail):"); print(head(Lo[order(ratio / need)], 8)) }
if (length(missed)) { M <- rbindlist(missed); fwrite(M, sub("\\.csv$", "_not_reached.csv", OUT)); say("NOT REACHED BY TAB:"); print(head(M, 12)) }
if (length(noring)) { N <- rbindlist(noring, fill = TRUE); fwrite(N, sub("\\.csv$", "_no_ring.csv", OUT)); say("FOCUS STOPS WITHOUT A 3:1 RING:"); print(N[, .N, by = .(tab, tag, id, cls, os, oc)]) }
say("RESULT: %d tabs; text below WCAG AA %d of %d; controls not reached by Tab %d of %d; tab-strip links reached by arrow keys %d of %d; focus stops without a 3:1 ring %d of %d; colour sets failing %d of %d checks -> %s",
    nrow(R), sum(R$contrast_fail), sum(R$texts_checked), sum(R$controls - R$out_of_tab_order - R$reached), sum(R$controls - R$out_of_tab_order), sum(R$nav_by_arrows), sum(R$nav_links),
    sum(R$ring_missing), sum(R$focused_stops), sum(C$verdict == "fail"), nrow(C), OUT)
