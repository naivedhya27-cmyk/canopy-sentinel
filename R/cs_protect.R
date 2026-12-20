## cs_protect.R - Canopy Sentinel: the locations of threatened species protected in every public file and view, following GBIF's guidance on generalising sensitive species occurrence data (Chapman 2020, version 1.2, read whole): each species' global IUCN Red List category is read from the GBIF species API, and every observation whose recorded, predicted or answer species is Critically Endangered, Endangered or Vulnerable has its coordinates rounded on a decimal grid (1 degree for CR, 0.1 degree for EN and VU, the longitude step widened wherever 0.1 degree is narrower than 10 km), with the reason, review date and both precisions written beside it in Darwin Core terms; the check reads the public files, the pictures' embedded GPS tags and the live map itself
## Use: Rscript R/cs_protect.R fetch [days=30] | apply | check [url=http://127.0.0.1:8080] [out=logs/protect_check.csv]   (CS_DATA=<data dir>)
## Not: cs_bundle.R - that builds app/data/obs.csv from the data and calls cs_protect_obs() from here before writing it; this holds that function, the Red List look-ups and the checks
suppressPackageStartupMessages({ library(data.table); library(jsonlite) })
cs_protect_root <- function() { a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); dirname(if (length(f)) dirname(normalizePath(f)) else normalizePath("R")) }
cs_protect_cache <- function() file.path(Sys.getenv("CS_DATA", file.path(cs_protect_root(), "data")), "protect", "gbif_iucn.csv")
CS_PROTECT <- list(order = c("EX", "EW", "CR", "EN", "VU", "NT", "LC", "DD", "NE"), threatened = c("EX", "EW", "CR", "EN", "VU"), extreme = c("EX", "EW", "CR"),
  words = c(EX = "Extinct", EW = "Extinct in the Wild", CR = "Critically Endangered", EN = "Endangered", VU = "Vulnerable", NT = "Near Threatened", LC = "Least Concern", DD = "Data Deficient", NE = "Not Evaluated"),
  review = "2028-12-20",   # two years on: the guidance asks for a review date on every sensitive record, and the Australian policy it cites reviews every 2 to 5 years
  min_km = 10, km_deg = 111.32, ladder = c(0.1, 0.2, 0.5, 1, 2, 5, 10),
  cols = c("iucn", "sensitive", "dataGeneralizations", "informationWithheld", "coordinateUncertaintyInMeters", "precisionDataProvided", "precisionDataStored", "dataSensitiveReason", "sensitiveDateForReview"),
  guide = "Chapman AD (2020) Current Best Practices for Generalizing Sensitive Species Occurrence Data, version 1.2. Copenhagen: GBIF Secretariat. https://doi.org/10.15468/doc-5jp4-5g10")

## the names worth a look-up: Latin binomials or trinomials (camera classes such as 'Bird' have no species to look up)
cs_protect_names <- function(x) { x <- unique(trimws(as.character(x[!is.na(x)]))); sort(x[grepl("^[A-Z][a-z]+ [a-z][a-z-]+( [a-z][a-z-]+)?$", x)]) }

## the Red List category of each name, by the GBIF backbone (synonyms followed to the accepted name); kept in the data folder and read again after <days> days
cs_protect_fetch <- function(names, days = 30) {
  cf <- cs_protect_cache(); dir.create(dirname(cf), recursive = TRUE, showWarnings = FALSE)
  C0 <- if (file.exists(cf)) fread(cf, colClasses = "character") else data.table(name = character(), gbif_key = character(), matched = character(), match_type = character(), status = character(), code = character(), category = character(), read_on = character())
  todo <- setdiff(names, C0[!is.na(read_on) & as.Date(read_on) >= Sys.Date() - days, name])
  h <- curl::new_handle(useragent = "canopy-sentinel (R curl)")
  get <- function(u) { for (k in 1:5) { r <- tryCatch(curl::curl_fetch_memory(u, handle = h), error = function(e) NULL)
      if (!is.null(r) && r$status_code %in% c(200L, 204L, 404L)) return(list(code = r$status_code, txt = rawToChar(r$content))); Sys.sleep(1.5 * k) }
    stop("the GBIF API did not answer: ", u) }
  g1 <- function(x, k) if (is.null(x[[k]])) NA_character_ else as.character(x[[k]])
  rows <- vector("list", length(todo)); t0 <- Sys.time()
  for (i in seq_along(todo)) { nm <- todo[i]
    m <- get(sprintf("https://api.gbif.org/v1/species/match?name=%s&kingdom=Animalia", URLencode(nm, reserved = TRUE))); mj <- if (m$code == 200L && nzchar(m$txt)) fromJSON(m$txt) else list()
    key <- if (!is.null(mj$acceptedUsageKey)) mj$acceptedUsageKey else if (!is.null(mj$speciesKey)) mj$speciesKey else mj$usageKey
    code <- NA_character_; catg <- NA_character_
    if (!is.null(key) && !g1(mj, "matchType") %in% c("NONE", "HIGHERRANK")) {
      r <- get(sprintf("https://api.gbif.org/v1/species/%s/iucnRedListCategory", key))
      if (r$code == 200L && nzchar(r$txt)) { rj <- fromJSON(r$txt); code <- g1(rj, "code"); catg <- g1(rj, "category") } }
    rows[[i]] <- data.table(name = nm, gbif_key = if (is.null(key)) NA_character_ else as.character(key), matched = g1(mj, "scientificName"), match_type = g1(mj, "matchType"), status = g1(mj, "status"), code = code, category = catg, read_on = format(Sys.Date()))
    if (i %% 50 == 0) cat(sprintf("  %d of %d names read (%.1f min)\n", i, length(todo), as.numeric(difftime(Sys.time(), t0, units = "mins"))))
    Sys.sleep(0.05) }
  C <- rbind(C0[!name %in% todo], rbindlist(rows), fill = TRUE)[order(name)]; fwrite(C, cf); C }

cs_protect_cats <- function(dir = NULL) { cf <- if (is.null(dir)) cs_protect_cache() else file.path(dir, "protect", "gbif_iucn.csv"); if (!file.exists(cf)) stop("no Red List look-ups yet: run R/cs_protect.R fetch first (", cf, ")"); fread(cf, colClasses = "character") }

## the grid for each record: rows of latitude step, longitude step and the cell's narrowest width; the longitude step widens until the cell is 10 km wide at its pole-ward edge
cs_protect_grid <- function(code, lat) {
  ls <- fifelse(code %in% CS_PROTECT$extreme, 1, fifelse(code %in% CS_PROTECT$threatened, 0.1, NA_real_))
  lr <- round(round(lat / ls) * ls, 4)
  wd <- function(s) s * CS_PROTECT$km_deg * cos(pmin(abs(lr) + ls / 2, 89.99) * pi / 180)
  os <- ls; for (s in CS_PROTECT$ladder) { i <- which(!is.na(os) & wd(os) < CS_PROTECT$min_km & os < s); if (length(i)) os[i] <- s }
  list(lat_step = ls, lon_step = os, lat = lr, width_km = wd(os), height_km = ls * CS_PROTECT$km_deg) }

## the most severe Red List category among a record's recorded, predicted and answer names, and the name that set it
cs_protect_code <- function(O, C) {
  cols <- intersect(c("label", "top", "answer"), names(O)); rk <- function(n) match(C$code[match(as.character(n), C$name)], CS_PROTECT$order)
  R <- sapply(cols, function(c) rk(O[[c]])); if (is.null(dim(R))) R <- matrix(R, ncol = length(cols))
  b <- apply(R, 1, function(v) if (all(is.na(v))) NA_integer_ else which.min(v))
  code <- CS_PROTECT$order[R[cbind(seq_len(nrow(O)), fifelse(is.na(b), 1L, b))]]; code[is.na(b)] <- NA_character_
  nm <- vapply(seq_len(nrow(O)), function(i) if (is.na(b[i])) NA_character_ else as.character(O[[cols[b[i]]]][i]), "")
  list(code = code, name = nm) }

## the generalisation itself: only threatened species' points with coordinates change; everything else is left as it came
cs_protect_obs <- function(O, C) {
  O <- copy(O); old <- intersect(CS_PROTECT$cols, names(O)); if (length(old)) O[, (old) := NULL]
  chr <- is.character(O$lat); la <- suppressWarnings(as.numeric(O$lat)); lo <- suppressWarnings(as.numeric(O$lon))
  k <- cs_protect_code(O, C); s <- which(k$code %in% CS_PROTECT$threatened & is.finite(la) & is.finite(lo))
  dec <- function(x) { z <- sub("0+$", "", sprintf("%.10f", abs(x))); nchar(sub("^[0-9]*\\.?", "", z)) }
  O[, iucn := k$code]; for (c in setdiff(CS_PROTECT$cols, "iucn")) O[, (c) := NA_character_]
  if (length(s)) {
    g <- cs_protect_grid(k$code[s], la[s]); lor <- round(round(lo[s] / g$lon_step) * g$lon_step, 4)
    unc <- ceiling(sqrt((g$lat_step / 2 * CS_PROTECT$km_deg * 1000)^2 + (g$lon_step / 2 * CS_PROTECT$km_deg * 1000 * cos(pmax(abs(g$lat) - g$lat_step / 2, 0) * pi / 180))^2))
    ext <- k$code[s] %in% CS_PROTECT$extreme; cat_no <- fifelse(ext, "1 (extreme)", "2 (high)"); st <- fifelse(ext, "4c", "4d")
    w <- CS_PROTECT$words[k$code[s]]; rd <- C$read_on[match(k$name[s], C$name)]
    set(O, i = s, j = "sensitive", value = "Y")
    set(O, i = s, j = "dataGeneralizations", value = sprintf("Coordinates rounded to %s degree of latitude and %s degree of longitude on a decimal geographic grid (each cell at least %d km across); GBIF sensitivity category %s", g$lat_step, g$lon_step, CS_PROTECT$min_km, cat_no))
    set(O, i = s, j = "informationWithheld", value = sprintf("Precise coordinates withheld: %s is %s on the IUCN Red List", k$name[s], w))
    set(O, i = s, j = "coordinateUncertaintyInMeters", value = as.character(unc))
    set(O, i = s, j = "precisionDataProvided", value = sprintf("%s degree latitude, %s degree longitude", g$lat_step, g$lon_step))
    set(O, i = s, j = "precisionDataStored", value = sprintf("as received from the source: %d decimal places of latitude, %d of longitude", dec(la[s]), dec(lo[s])))
    set(O, i = s, j = "dataSensitiveReason", value = sprintf("%s on the IUCN Red List (GBIF species API, read %s), taken as the trigger; precise locations could expose it to disturbance, collection or exploitation (GBIF guidance, statement %s); decided by precaution without a taxon-specific harm assessment", w, rd, st))
    set(O, i = s, j = "sensitiveDateForReview", value = CS_PROTECT$review)
    if (chr) { set(O, i = s, j = "lat", value = as.character(g$lat)); set(O, i = s, j = "lon", value = as.character(lor)) } else { set(O, i = s, j = "lat", value = g$lat); set(O, i = s, j = "lon", value = lor) } }
  O }

## one check of a table of points: each threatened species' point on its grid, its cell 10 km or more across both ways, and its record marked
cs_protect_judge <- function(lat, lon, code) {
  t <- which(code %in% CS_PROTECT$threatened & is.finite(lat) & is.finite(lon)); if (!length(t)) return(data.table(threatened_points = 0L, on_grid = 0L, cell_10km = 0L))
  g <- cs_protect_grid(code[t], lat[t]); on <- abs(lat[t] / g$lat_step - round(lat[t] / g$lat_step)) < 1e-6 & abs(lon[t] / g$lon_step - round(lon[t] / g$lon_step)) < 1e-6
  data.table(threatened_points = length(t), on_grid = sum(on), cell_10km = sum(g$width_km >= CS_PROTECT$min_km - 1e-9 & g$height_km >= CS_PROTECT$min_km - 1e-9)) }

if (sys.nframe() == 0L) local({
  args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "check"
  kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
  say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
  ROOT <- cs_protect_root(); AD <- file.path(ROOT, "app", "data"); DOCS <- file.path(ROOT, "docs"); LG <- file.path(ROOT, "logs"); OF <- file.path(AD, "obs.csv")
  DATA <- Sys.getenv("CS_DATA", file.path(ROOT, "data"))
  if (verb == "fetch") {
    O <- fread(OF, colClasses = "character"); xy <- !is.na(O$lat) & nzchar(O$lat) & !is.na(O$lon) & nzchar(O$lon)
    say("obs.csv: %d records, %d with coordinates; by source: %s", nrow(O), sum(xy), paste(sprintf("%s %d of %d", names(table(O$source)), as.integer(table(factor(O$source[xy], levels = names(table(O$source))))), as.integer(table(O$source))), collapse = ", "))
    sp <- unique(c(O$label, O$top, if ("answer" %in% names(O)) O$answer)); nm <- cs_protect_names(sp)
    odd <- O[xy & !(label %in% nm) & !is.na(label) & nzchar(label), .N, by = .(source, label)][order(-N)]
    say("names to look up: %d binomials; records with coordinates whose recorded name is not a binomial: %d (%s)", length(nm), sum(odd$N), paste(head(sprintf("%s '%s' %d", odd$source, odd$label, odd$N), 8), collapse = "; "))
    C <- cs_protect_fetch(nm, days = as.integer(kv("days", "30")))
    tb <- C[name %in% nm, .N, by = code][order(match(code, CS_PROTECT$order))]
    say("RESULT: %d names read (%s) -> %s", sum(tb$N), paste(sprintf("%s %d", fifelse(is.na(tb$code), "not in GBIF's Red List copy", tb$code), tb$N), collapse = ", "), cs_protect_cache()) }
  if (verb == "apply") {
    C <- cs_protect_cats(); O <- fread(OF, colClasses = "character")
    ## start from the coordinates as held, so a second run gives the same file and a changed category is applied afresh
    itf <- file.path(DATA, "items", "items.csv")
    if (file.exists(itf)) { I <- fread(itf, select = c("item_id", "lat", "lon"), colClasses = "character"); nz <- function(x) fifelse(is.na(x) | !nzchar(x), NA_character_, x)
      it <- I[match(fcoalesce(nz(O$s_item), nz(O$p_item)), item_id)]; k <- cs_protect_code(O, C)$code; r <- which(k %in% CS_PROTECT$threatened & !is.na(it$lat) & nzchar(it$lat))
      if (length(r)) { set(O, i = r, j = "lat", value = it$lat[r]); set(O, i = r, j = "lon", value = it$lon[r]) } }
    P <- cs_protect_obs(O, C); fwrite(P, OF)
    S <- P[sensitive == "Y"]; by <- S[, .(points = .N, sources = paste(sort(unique(source)), collapse = " "), lat_step = paste(sort(unique(sub(" degree latitude.*", "", precisionDataProvided))), collapse = " "), lon_step = paste(sort(unique(sub(".*, ([0-9.]+) degree longitude", "\\1", precisionDataProvided))), collapse = " ")), by = .(species = sub("^Precise coordinates withheld: (.*) is .*$", "\\1", informationWithheld), iucn)][order(match(iucn, CS_PROTECT$order), -points)]
    fwrite(by, file.path(DOCS, "THREATENED_SPECIES.csv"))
    L <- c("# Threatened species: how their locations are protected", "",
      sprintf("Written by `R/cs_protect.R apply` on %s. The method follows GBIF's guidance, read whole: %s.", format(Sys.time(), "%d %b %Y, %H:%M"), CS_PROTECT$guide), "",
      "## What is done", "",
      "- Every species name in the app (the recorded name, the name the networks gave and the game's answer) is looked up in the GBIF backbone, and its global IUCN Red List category is read from the GBIF species API. The look-ups are kept in the private data folder and read again after 30 days.",
      "- A record whose recorded, predicted or answer species is Critically Endangered, Endangered or Vulnerable is treated as sensitive. The Red List category is the trigger: the guidance asks for a case-by-case decision on top of a trigger list, and none was made here, so every threatened species is protected by precaution.",
      sprintf("- Its coordinates are rounded on a decimal geographic grid, as the guidance recommends over random offsets: 0.1 degree for Endangered and Vulnerable species (the guidance's category 2) and 1 degree for Critically Endangered ones (category 1). Where 0.1 degree of longitude is narrower than %d km, away from the tropics, the longitude step is widened (0.2, 0.5 or 1 degree) so that every cell is at least %d km across both ways. This is the one place the method goes past the guidance.", CS_PROTECT$min_km, CS_PROTECT$min_km),
      "- Each such record carries the guidance's record-level metadata in Darwin Core terms: sensitive, dataGeneralizations, informationWithheld, coordinateUncertaintyInMeters, precisionDataProvided, precisionDataStored, dataSensitiveReason and sensitiveDateForReview (the review date is two years on).",
      "- Only the public copy is changed. The coordinates as received stay unaltered in the private data folder, as the guidance asks. The date, the observer's name and the source page stay with every record: the licences ask for the credit, and the guidance advises against hiding related fields.",
      "- The map, the downloads, the app's files in the repository and the live app all read the same generalised file. `R/cs_protect.R check` reads them back, the live map included.", "",
      "## The species", "",
      sprintf("%d records of %d threatened species were generalised.", nrow(S), nrow(by)), "",
      "| Species | Red List | Records | Latitude step (degree) | Longitude step (degree) |", "|---|---|---|---|---|",
      sprintf("| %s | %s | %d | %s | %s |", by$species, CS_PROTECT$words[by$iucn], by$points, by$lat_step, by$lon_step), "",
      "The same table is in docs/THREATENED_SPECIES.csv.")
    writeLines(enc2utf8(L), file.path(DOCS, "SENSITIVE_SPECIES.md"), useBytes = TRUE)
    say("RESULT: %d of %d records generalised (%d species: %s) -> %s; docs/SENSITIVE_SPECIES.md; docs/THREATENED_SPECIES.csv", nrow(S), nrow(P), nrow(by), paste(sprintf("%s %s %d", by$species, by$iucn, by$points), collapse = ", "), OF) }
  if (verb == "check") {
    C <- cs_protect_cats(); rows <- list(); add <- function(view, d, note = "") rows[[length(rows) + 1]] <<- cbind(data.table(view = view), d, data.table(note = note))
    ## 1. every public table with coordinates
    for (f in c(list.files(AD, "\\.csv$", full.names = TRUE, recursive = TRUE), list.files(DOCS, "\\.csv$", full.names = TRUE, recursive = TRUE))) {   # sub-folders too (app/data/reviews)
      h <- names(fread(f, nrows = 0)); la <- intersect(c("lat", "latitude", "decimalLatitude"), h)[1]; lo <- intersect(c("lon", "longitude", "decimalLongitude"), h)[1]
      geo <- grep("(?i)(^|_)(lat|lon|lng|latitude|longitude|coord)", h, perl = TRUE, value = TRUE)   # any other column that could hold a place is named, never passed over in silence
      if (is.na(la) || is.na(lo)) { if (length(geo)) add(sub(paste0("^", ROOT, "/"), "", f), data.table(threatened_points = NA_integer_, on_grid = NA_integer_, cell_10km = NA_integer_), sprintf("not read as points: place-like columns %s", paste(geo, collapse = ", "))); next }
      D <- fread(f, colClasses = "character"); rel <- sub(paste0("^", ROOT, "/"), "", f)
      if (basename(f) == "grid.csv") { code <- C$code[match(D$species, C$name)]; t <- code %in% CS_PROTECT$threatened; res <- as.numeric(D$res)
        add(rel, data.table(threatened_points = sum(t), on_grid = sum(t), cell_10km = sum(t & res * CS_PROTECT$km_deg * cos(pmin(abs(as.numeric(D$lat)) + res / 2, 89.99) * pi / 180) >= CS_PROTECT$min_km)), "model output on a grid; each cell's own size checked"); next }
      code <- if (any(c("label", "top", "answer") %in% h)) cs_protect_code(D, C)$code else C$code[match(D[[intersect(c("species", "scientificName"), h)[1]]], C$name)]
      j <- cs_protect_judge(as.numeric(D[[la]]), as.numeric(D[[lo]]), code)
      mk <- if ("sensitive" %in% h) sum(D$sensitive[code %in% CS_PROTECT$threatened & !is.na(D[[la]]) & nzchar(D[[la]])] == "Y", na.rm = TRUE) else NA_integer_
      add(rel, j, if (is.na(mk)) "no sensitive column" else sprintf("%d of %d marked sensitive with their metadata", mk, j$threatened_points)) }
    ## 2. the pictures the app serves: no GPS position left inside a file
    pics <- list.files(file.path(ROOT, "app", "www"), "\\.(jpe?g|png|webp|tiff?)$", recursive = TRUE, full.names = TRUE, ignore.case = TRUE)
    gps <- vapply(pics, function(p) { a <- tryCatch(magick::image_attributes(magick::image_read(p)), error = function(e) NULL); !is.null(a) && any(grepl("^exif:GPS(Latitude|Longitude)$", a$property)) }, TRUE)
    add("app/www pictures", data.table(threatened_points = NA_integer_, on_grid = NA_integer_, cell_10km = NA_integer_), sprintf("%d pictures read, %d with a GPS position inside", length(pics), sum(gps)))
    ## 2b. the sounds the app serves: no place written in a file's tags (an MP3's ID3 tag at its start and its old-style tag in the last 128 bytes; the first 64 KB of any other sound)
    snds <- list.files(file.path(ROOT, "app", "www"), "\\.(mp3|wav|flac|ogg|m4a)$", recursive = TRUE, full.names = TRUE, ignore.case = TRUE)
    tagtxt <- function(p) { n <- file.size(p); con <- file(p, "rb"); on.exit(close(con)); h <- readBin(con, "raw", min(n, 10))
      mp3 <- grepl("\\.mp3$", p, ignore.case = TRUE); id3 <- length(h) == 10 && identical(h[1:3], charToRaw("ID3"))
      len <- if (id3) sum(as.integer(h[7:10]) * 128^(3:0)) + 10 else if (mp3) 0 else min(n, 65536)
      r <- if (len > 0) { seek(con, 0); readBin(con, "raw", min(n, len)) } else raw(0)
      if (mp3 && n > 128) { seek(con, n - 128); t1 <- readBin(con, "raw", 128); if (identical(t1[1:3], charToRaw("TAG"))) r <- c(r, t1) }
      r <- r[r != as.raw(0)]; r[r < as.raw(32) | r > as.raw(126)] <- as.raw(10); s <- if (length(r)) strsplit(rawToChar(r), "\n", fixed = TRUE)[[1]] else character(); s[nchar(s) >= 4] }
    locre <- "(?i)(latitude|longitude|\\bgps\\b|\\blat\\b|\\blon\\b|\\blng\\b|coordinates|location|-?\\d{1,3}\\.\\d{3,}\\s*[,;/ ]\\s*-?\\d{1,3}\\.\\d{3,})"
    st <- lapply(snds, function(p) tryCatch(tagtxt(p), error = function(e) character())); tagged <- lengths(st) > 0; loc <- vapply(st, function(s) any(grepl(locre, s, perl = TRUE)), TRUE)
    ## what matched is kept in the data folder only (never in the repo), so a place found is not published a second time by this check
    if (any(loc)) fwrite(rbindlist(lapply(which(loc), function(i) data.table(file = basename(snds[i]), tag_text = grep(locre, st[[i]], perl = TRUE, value = TRUE)))), file.path(DATA, "protect", "sound_tags_with_place.csv"))
    if (any(tagged)) fwrite(data.table(tag_text = unlist(st))[, .(files = .N), by = tag_text][order(-files)], file.path(DATA, "protect", "sound_tags_all.csv"))   # every distinct tag text and how many files carry it, for a look by eye
    add("app/www sounds", data.table(threatened_points = NA_integer_, on_grid = NA_integer_, cell_10km = NA_integer_), sprintf("%d sounds read, %d with text tags, %d with a place in their tags", length(snds), sum(tagged), sum(loc)))
    ## 3. the live map: every marker the browser draws, matched to its record by the id in its pop-up
    url <- kv("url"); if (!is.null(url)) { suppressPackageStartupMessages(library(chromote))
      b <- ChromoteSession$new(width = 1366, height = 900); b$default_timeout <- 90; js <- function(x) b$Runtime$evaluate(x, returnByValue = TRUE)$result$value
      b$Page$navigate(url, wait_ = FALSE); b$Page$loadEventFired(timeout_ = 60); Sys.sleep(4)
      js("(function(){var a=[...document.querySelectorAll('.navbar .nav-link')].find(e=>e.textContent.trim()=='Map'); if(a){a.click(); return true} return false})()")
      M <- NULL; for (k in 1:40) { Sys.sleep(1.5); v <- js("(function(){ const el = document.getElementById('map'); if (!el || !window.HTMLWidgets) return ''; const w = HTMLWidgets.find('#map'); if (!w || !w.getMap) return ''; const m = w.getMap(); if (!m) return ''; const out = [];
          m.eachLayer(l => { if (l instanceof L.CircleMarker) { const p = l.getPopup ? l.getPopup() : null; const c = p ? p.getContent() : ''; out.push({ lat: l.getLatLng().lat, lng: l.getLatLng().lng, pop: typeof c === 'string' ? c : '' }); } });
          return out.length ? JSON.stringify(out) : ''; })()")
        if (is.character(v) && nzchar(v)) { M <- as.data.table(fromJSON(v)); break } }
      b$close()
      if (is.null(M)) add("live map", data.table(threatened_points = NA_integer_, on_grid = NA_integer_, cell_10km = NA_integer_), "no markers read") else {
        O <- fread(OF, colClasses = "character"); ids <- O$obs_id; M[, obs_id := vapply(pop, function(p) { z <- strsplit(p, "<br>", fixed = TRUE)[[1]]; hit <- z[z %in% ids]; if (length(hit)) hit[1] else NA_character_ }, "")]
        code <- cs_protect_code(O, C)$code[match(M$obs_id, ids)]
        add(sprintf("live map at %s", url), cs_protect_judge(M$lat, M$lng, code), sprintf("%d markers drawn, %d matched to their record", nrow(M), sum(!is.na(M$obs_id)))) } }
    R <- rbindlist(rows, fill = TRUE); R[, time := format(Sys.time(), "%Y-%m-%d %H:%M:%S")]
    out <- kv("out", file.path(LG, "protect_check.csv")); fwrite(R, out); print(R[, .(view, threatened_points, on_grid, cell_10km, note)])
    bad <- R[!is.na(threatened_points), sum(threatened_points - pmin(on_grid, cell_10km))]
    say("RESULT: %d views read; threatened species' points finer than %d km: %d of %d; pictures with a GPS position inside: %s; sounds with a place in their tags: %s -> %s", nrow(R), CS_PROTECT$min_km, bad, R[!is.na(threatened_points), sum(threatened_points)],
      sub(".*, ([0-9]+) with.*", "\\1", R[view == "app/www pictures", note]), sub(".*, ([0-9]+) with a place.*", "\\1", R[view == "app/www sounds", note]), out) }
})
