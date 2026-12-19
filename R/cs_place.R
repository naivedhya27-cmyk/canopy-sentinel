## cs_place.R - Canopy Sentinel place layers: pulls WorldClim 2.1 elevation (2.5 arc-minutes) and its 19 bioclimatic variables (5 arc-minutes) once, with their manifest rows, and joins elevation and four climate values (annual mean temperature, temperature seasonality, annual precipitation, precipitation seasonality) to every item and every pooled record that has a place
## Use: Rscript R/cs_place.R layers | join   [data=<dir>; default the CS_DATA variable, else ./data]
## Not: o26_data.R / o26_get.R - those pull the sound and picture records; this pulls the two raster layers and joins them to the records by place
suppressPackageStartupMessages({ library(data.table); library(terra); library(httr2) })
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "join"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); LY <- file.path(DATA, "layers"); M <- file.path(DATA, "meta")
dir.create(LY, recursive = TRUE, showWarnings = FALSE)
UA <- "canopy-sentinel/0.1 (R httr2; hackathon build)"
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S %z")
URLS <- c(elev = "https://geodata.ucdavis.edu/climate/worldclim/2_1/base/wc2.1_2.5m_elev.zip",
          bio = "https://geodata.ucdavis.edu/climate/worldclim/2_1/base/wc2.1_5m_bio.zip")
LIC <- "WorldClim 2.1: free for academic and other non-commercial use; redistribution or commercial use not allowed without prior permission (worldclim.org/about.html, read whole); the rasters stay out of the repository and the app"
BIO <- c(bio1 = "annual mean temperature (C)", bio4 = "temperature seasonality (SD x 100)", bio12 = "annual precipitation (mm)", bio15 = "precipitation seasonality (CV)")

if (verb == "layers") {
  for (k in names(URLS)) {
    z <- file.path(LY, basename(URLS[[k]]))
    if (!file.exists(z)) {
      t0 <- Sys.time(); tmp <- paste0(z, ".part")
      r <- request(URLS[[k]]) |> req_user_agent(UA) |> req_timeout(3600) |> req_retry(max_tries = 3) |> req_perform(path = tmp)
      file.rename(tmp, z)
      fwrite(data.table(file = z, url = URLS[[k]], status = resp_status(r), ok = TRUE, why = "", fetched = stamp(), bytes = file.size(z), md5 = unname(tools::md5sum(z)),
                        licence = LIC, rightsholder = "Fick S.E. and Hijmans R.J. (2017) WorldClim 2", source = "WorldClim 2.1 (1970-2000)"),
             file.path(DATA, "manifest.csv"), append = file.exists(file.path(DATA, "manifest.csv")))
      say("LAYER %s: %.1f MB in %.1f min", basename(z), file.size(z) / 1e6, as.numeric(difftime(Sys.time(), t0, units = "mins")))
    }
    utils::unzip(z, exdir = file.path(LY, k), overwrite = FALSE)
  }
  say("LAYERS: %s", paste(basename(list.files(LY, "\\.tif$", recursive = TRUE)), collapse = " "))
}

if (verb == "join") {
  el <- rast(list.files(file.path(LY, "elev"), "\\.tif$", full.names = TRUE)[1])
  bf <- list.files(file.path(LY, "bio"), "\\.tif$", full.names = TRUE)
  ## each layer by the exact end of its file name ("_bio_1.tif" never takes "_bio_11.tif"); the pairing is printed
  want <- paste0("_", sub("bio", "bio_", names(BIO)), ".tif"); ix <- vapply(want, function(w) which(endsWith(basename(bf), w))[1], 1L)
  if (anyNA(ix)) stop("climate layer missing: ", paste(want[is.na(ix)], collapse = ", "))
  bi <- rast(bf[ix]); names(bi) <- names(BIO); cat(sprintf("LAYER %s <- %s\n", names(BIO), basename(bf[ix])), sep = "")
  one <- function(P) {
    v <- vect(as.data.frame(P[, .(lon, lat)]), geom = c("lon", "lat"), crs = "EPSG:4326")
    X <- data.table(elev_wc = as.numeric(extract(el, v, ID = FALSE)[[1]]), as.data.table(extract(bi, v, ID = FALSE)))
    ## a point in a sea or lake cell takes the mean of the land cells within 20 km; the rule is counted
    na <- which(is.na(X$elev_wc) | is.na(X$bio1)); X[, filled := FALSE]
    if (length(na)) { b <- buffer(v[na], 20000)
      X[na, elev_wc := extract(el, b, fun = mean, na.rm = TRUE, ID = FALSE)[[1]]]
      B <- as.data.table(extract(bi, b, fun = mean, na.rm = TRUE, ID = FALSE)); for (n in names(BIO)) set(X, na, n, B[[n]])
      X[na, filled := TRUE] }
    X
  }
  I <- fread(file.path(DATA, "items", "items.csv"))
  P <- I[!is.na(lat) & !is.na(lon) & abs(lat) <= 90 & abs(lon) <= 180, .(item_id, lat, lon)]
  out <- cbind(P[, .(item_id)], one(P)); fwrite(out, file.path(DATA, "items", "place.csv"))
  J <- merge(I[, .(item_id, source, date, elev_m)], out, by = "item_id", all.x = TRUE)
  S <- J[, .(items = .N, place = sum(!is.na(elev_wc) | item_id %in% P$item_id), date = sum(!is.na(date) & nzchar(date)),
             elevation = sum(!is.na(elev_wc) | !is.na(elev_m)), climate = sum(!is.na(bio1)), all_four = sum(item_id %in% P$item_id & !is.na(date) & nzchar(date) & !is.na(elev_wc) & !is.na(bio1)),
             filled_from_20km = sum(filled, na.rm = TRUE)), by = source]
  S[, share := round(all_four / items, 4)]; print(S)
  ## the pooled records behind the habitat model
  for (f in c("xc_meta.csv", "inat_meta.csv")) { p <- file.path(M, f); if (!file.exists(p)) next
    R <- fread(p, select = intersect(c("xc", "obs", "lat", "lon"), names(fread(p, nrows = 1))))
    id <- if ("xc" %in% names(R)) "xc" else "obs"; R <- R[!is.na(lat) & !is.na(lon) & abs(lat) <= 90 & abs(lon) <= 180]
    O <- cbind(R[, .(id = as.character(get(id)))], one(R)); fwrite(O, file.path(DATA, "items", sub("_meta", "_place", f)))
    say("POOL %s: %d records with a place, climate joined for %d (%.2f%%), %d filled from land within 20 km", f, nrow(R), sum(!is.na(O$bio1)), 100 * mean(!is.na(O$bio1)), sum(O$filled)) }
  say("JOIN written %s", stamp())
}
