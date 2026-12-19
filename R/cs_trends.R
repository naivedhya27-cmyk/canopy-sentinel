## cs_trends.R - Canopy Sentinel trends and patterns in the field records: monthly activity change points per known species (CUSUM, threshold from permuted series for 5% false alarms), Mann-Kendall trends with Holm correction, richness and Shannon diversity per 1-degree cell and month with a 1,000-permutation band, rarefied richness against elevation and climate, and Snapshot Kruger visits by hour against a uniform day (Rayleigh, Holm)
## Use: Rscript R/cs_trends.R gbif [years=2010:2025] | all [B=1000] [seed=2026] [src=gbif|pool] | cusum | mk | diversity | diel | status   [data=<dir>]
## Not: cs_eval.R - that scores the models; this describes the records themselves (plan 3.11, 3.15, 3.16) for the trends page and the methods note
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(TRUE); verb <- if (length(args)) args[1] else "status"
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); DATA <- kv("data", Sys.getenv("CS_DATA", file.path(ROOT, "data"))); M <- file.path(DATA, "meta")
TD <- file.path(DATA, "trends"); LG <- file.path(ROOT, "logs"); for (d in c(TD, LG)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
B <- as.integer(kv("B", "1000")); SEED <- as.integer(kv("seed", "2026"))
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
stamp <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")
logline <- function(what, ...) fwrite(data.table(time = stamp(), what, ...), file.path(LG, "trends.csv"), append = file.exists(file.path(LG, "trends.csv")))

## field records of the planned species from both archives, with date, place and the joined climate
recs <- function() {
  S <- fread(file.path(M, "species_plan.csv"))
  X <- fread(file.path(M, "xc_meta.csv"), select = c("xc", "speciesKey", "year", "month", "lat", "lon"))[, .(id = as.character(xc), arch = "xeno-canto", sk = as.integer(speciesKey), year = as.integer(year), month = as.integer(month), lat, lon)]
  N <- fread(file.path(M, "inat_meta.csv"), select = c("obs", "inat_id", "date", "lat", "lon"))
  N <- merge(N, unique(fread(file.path(M, "pool_inat.csv"), select = c("inat_id", "speciesKey"))), by = "inat_id")[, .(id = as.character(obs), arch = "inaturalist", sk = as.integer(speciesKey),
             year = as.integer(substr(date, 1, 4)), month = as.integer(substr(date, 6, 7)), lat, lon)]
  R <- rbind(X, N)
  P <- rbind(fread(file.path(DATA, "items", "xc_place.csv"), colClasses = list(character = "id"))[, arch := "xeno-canto"],
             fread(file.path(DATA, "items", "inat_place.csv"), colClasses = list(character = "id"))[, arch := "inaturalist"], fill = TRUE)
  R <- merge(R, P[, intersect(c("id", "arch", "elev_wc", "bio1", "bio12"), names(P)), with = FALSE], by = c("id", "arch"), all.x = TRUE)
  R[, known := sk %in% S[role == "known", speciesKey]]; R[, species := S$species[match(sk, S$speciesKey)]]
  list(R = R, S = S)
}

cusum_stat <- function(z, k = 0.5) { sp <- 0; sm <- 0; path <- numeric(length(z))
  for (t in seq_along(z)) { sp <- max(0, sp + z[t] - k); sm <- max(0, sm - z[t] - k); path[t] <- max(sp, sm) }
  list(stat = max(path), path = path) }

## ---------------------------------------------------------------- complete archive counts (GBIF facets, no record pulled): each known species in its own main country,
## every Xeno-canto recording of that country as the effort, month by month; the record pool is capped at 1,200 per species, so its months say how it was pulled, not how active a species was
if (verb == "gbif") {
  suppressPackageStartupMessages(library(httr2))
  XC_DS <- "b1047888-ae52-4179-9dd5-5448ea342a24"; UA <- "canopy-sentinel/0.1 (R httr2; hackathon build)"; GC <- file.path(TD, "gbif_cache"); dir.create(GC, showWarnings = FALSE)
  calls <- 0L; cached <- 0L
  gb <- function(q) { f <- file.path(GC, paste0(digest::digest(q, algo = "md5"), ".json")); if (file.exists(f)) { cached <<- cached + 1L; return(jsonlite::read_json(f)) }
    r <- request("https://api.gbif.org/v1/occurrence/search") |> req_url_query(!!!q) |> req_user_agent(UA) |> req_timeout(120) |> req_retry(max_tries = 5, backoff = function(i) 2^i) |> req_perform()
    j <- resp_body_json(r); jsonlite::write_json(j, f, auto_unbox = TRUE, null = "null"); calls <<- calls + 1L; Sys.sleep(0.15); j }
  fac <- function(j) { fc <- j$facets; if (!length(fc)) return(data.table(name = character(), count = numeric())); rbindlist(lapply(fc[[1]]$counts, function(x) data.table(name = as.character(x$name), count = as.numeric(x$count)))) }
  S <- fread(file.path(M, "species_plan.csv"))[role == "known"]; yy <- as.integer(strsplit(kv("years", "2010:2025"), ":")[[1]]); years <- yy[1]:yy[2]; t0 <- Sys.time()
  main <- rbindlist(lapply(seq_len(nrow(S)), function(i) { j <- gb(list(datasetKey = XC_DS, speciesKey = S$speciesKey[i], limit = 0, facet = "country", facetLimit = 3)); f <- fac(j)
    data.table(species = S$species[i], sk = S$speciesKey[i], total = as.numeric(j$count), country = if (nrow(f)) f$name[1] else NA_character_, in_country = if (nrow(f)) f$count[1] else 0) }))
  fwrite(main, file.path(TD, "gbif_main_country.csv")); say("MAIN COUNTRY: %d species, %s Xeno-canto recordings in all, %.0f%% of them inside each species' main country", nrow(main), format(sum(main$total), big.mark = ","), 100 * sum(main$in_country) / sum(main$total))
  mrows <- function(j) { f <- fac(j); m <- data.table(month = 1:12, n = 0); if (nrow(f)) m[match(as.integer(f$name), month), n := f$count]; m }
  num <- rbindlist(lapply(seq_len(nrow(main)), function(i) { if (is.na(main$country[i])) return(NULL)
    rbindlist(lapply(years, function(y) mrows(gb(list(datasetKey = XC_DS, speciesKey = main$sk[i], country = main$country[i], year = y, limit = 0, facet = "month", facetLimit = 12)))[, `:=`(species = main$species[i], country = main$country[i], year = y)])) }))
  den <- rbindlist(lapply(unique(na.omit(main$country)), function(cc) rbindlist(lapply(years, function(y)
    mrows(gb(list(datasetKey = XC_DS, country = cc, year = y, limit = 0, facet = "month", facetLimit = 12)))[, `:=`(country = cc, year = y)]))))
  mon <- merge(num, den[, .(country, year, month, all = n)], by = c("country", "year", "month"))[, share := fifelse(all > 0, n / all, NA_real_)]
  setcolorder(mon, c("species", "country", "year", "month", "n", "all", "share")); setorder(mon, species, year, month); fwrite(mon, file.path(TD, "gbif_monthly.csv"))
  logline("gbif_counts", species = uniqueN(mon$species), countries = uniqueN(mon$country), months = nrow(mon), species_records = sum(mon$n), effort_records = sum(den$n), calls = calls, cached = cached)
  say("GBIF COUNTS: %d species in %d countries, %d species-months %d-%d; %s species recordings against %s recordings of effort; %d calls, %d from cache, %.1f min",
      uniqueN(mon$species), uniqueN(mon$country), nrow(mon), min(years), max(years), format(sum(mon$n), big.mark = ","), format(sum(den$n), big.mark = ","), calls, cached, as.numeric(difftime(Sys.time(), t0, units = "mins")))
}

if (verb %in% c("all", "cusum", "mk")) {
  src <- kv("src", if (file.exists(file.path(TD, "gbif_monthly.csv"))) "gbif" else "pool")
  if (src == "gbif") mon <- fread(file.path(TD, "gbif_monthly.csv")) else {
  L <- recs(); R <- L$R[!is.na(year) & !is.na(month) & year >= 2010 & year <= 2026]
  ## effort: every record of the planned species in that month, so a species' series is its share of what was recorded, not how busy the archives were
  R[, ym := year * 12L + month - 1L]; tot <- R[, .(all = .N), by = ym]; grid <- data.table(ym = seq(min(R$ym), max(R$ym)))
  K <- R[known == TRUE, .(n = .N), by = .(species, ym)]
  mon <- rbindlist(lapply(sort(unique(K$species)), function(s) { g <- merge(grid, K[species == s, .(ym, n)], by = "ym", all.x = TRUE); g[is.na(n), n := 0L]
    g <- merge(g, tot, by = "ym", all.x = TRUE); g[is.na(all), all := 0L]; g[, `:=`(species = s, year = ym %/% 12L, month = ym %% 12L + 1L, share = fifelse(all > 0, n / all, NA_real_))]; g })) }
  setorder(mon, species, year, month); fwrite(mon[, .(species, year, month, n, all, share)], file.path(TD, "monthly.csv")); say("SERIES from %s: %d species, %d months", src, uniqueN(mon$species), nrow(mon))
  if (verb %in% c("all", "cusum")) {
    set.seed(SEED)
    cu <- rbindlist(lapply(split(mon, mon$species), function(g) { g <- g[!is.na(share) & all >= 20]; if (nrow(g) < 36) return(NULL)
      ## the month-of-year profile comes off first, so a species that simply sings in spring is not called a change; the permuted residuals then set the bar
      g[, r := share - mean(share), by = month]; z <- (g$r - mean(g$r)) / max(sd(g$r), 1e-12); o <- cusum_stat(z)
      nul <- replicate(B, cusum_stat(sample(z))$stat); h <- quantile(nul, 0.95, names = FALSE)
      t1 <- which(o$path > h)[1]
      data.table(species = g$species[1], months = nrow(g), stat = o$stat, h95 = h, flagged = o$stat > h,
                 change_month = if (is.na(t1)) NA_character_ else sprintf("%d-%02d", g$year[t1], g$month[t1]), p = (1 + sum(nul >= o$stat)) / (B + 1)) }))
    cu[, p_holm := p.adjust(p, "holm")]; cu[, src := src]; fwrite(cu, file.path(TD, "cusum.csv"))
    logline("cusum", src = src, species = nrow(cu), flagged = sum(cu$flagged), holm_below_005 = sum(cu$p_holm < 0.05), B = B)
    say("CUSUM: %d species with 36+ months of 20+ records; %d cross their 5%% false-alarm threshold; %d stay below 0.05 after Holm", nrow(cu), sum(cu$flagged), sum(cu$p_holm < 0.05))
  }
  if (verb %in% c("all", "mk")) {
    ky <- mon[, .(n = sum(n), all = sum(all)), by = .(species, year)]
    mk <- rbindlist(lapply(sort(unique(ky$species)), function(s) { g <- ky[species == s & all >= 50][order(year)]
      if (nrow(g) < 8) return(NULL); ct <- suppressWarnings(cor.test(g$year, g$n / g$all, method = "kendall", exact = FALSE))
      data.table(species = s, years = nrow(g), tau = unname(ct$estimate), p = ct$p.value) }))
    mk[, p_holm := p.adjust(p, "holm")]; mk[, src := src]; fwrite(mk, file.path(TD, "mann_kendall.csv"))
    logline("mann_kendall", src = src, species = nrow(mk), holm_below_005 = sum(mk$p_holm < 0.05), rising = sum(mk$p_holm < 0.05 & mk$tau > 0), falling = sum(mk$p_holm < 0.05 & mk$tau < 0))
    say("MANN-KENDALL: %d species with 8+ years of 50+ records; %d trends hold after Holm (%d rising, %d falling)", nrow(mk), sum(mk$p_holm < 0.05), sum(mk$p_holm < 0.05 & mk$tau > 0), sum(mk$p_holm < 0.05 & mk$tau < 0))
  }
}

if (verb %in% c("all", "diversity")) {
  L <- recs(); R <- L$R[known == TRUE & !is.na(month) & !is.na(lat) & !is.na(lon)]
  R[, cell := sprintf("%d_%d", floor(lat), floor(lon))]
  rich <- function(d) d[, .(n = .N, richness = uniqueN(species), shannon = { p <- table(species) / .N; -sum(p * log(p)) }), by = .(cell, month)]
  obs <- rich(R); keep <- R[, .N, by = cell][N >= 30, cell]; obs <- obs[cell %in% keep]
  ## the band: months shuffled among a cell's records, so each cell keeps its species and effort and only the timing is broken
  set.seed(SEED); Rk <- R[cell %in% keep]
  sims <- rbindlist(lapply(seq_len(B), function(b) { Rk[, m2 := sample(month), by = cell]; Rk[, .(r = uniqueN(species)), by = .(cell, month = m2)] }))
  band <- sims[, .(lo = quantile(r, 0.025, names = FALSE), hi = quantile(r, 0.975, names = FALSE)), by = .(cell, month)]
  obs <- merge(obs, band, by = c("cell", "month"), all.x = TRUE); obs[, outside := richness < lo | richness > hi]
  ## each cell-month's own two-sided permutation p (a shuffle keeps every month's record count, so each cell-month has all B shuffles), Benjamini-Hochberg across every cell-month
  pm <- merge(sims, obs[, .(cell, month, x = richness)], by = c("cell", "month"))[, .(p_perm = (1 + sum(abs(r - mean(r)) >= abs(x[1] - mean(r)) - 1e-9)) / (.N + 1)), by = .(cell, month)]
  obs <- merge(obs, pm, by = c("cell", "month"), all.x = TRUE); obs[, q_bh := p.adjust(p_perm, "BH")]
  fwrite(obs, file.path(TD, "diversity_cells.csv"))
  ## rarefied richness at 20 records per cell against elevation and climate, permutation p (Holm across the three)
  cr <- R[cell %in% keep, .(N = .N, elev = mean(elev_wc, na.rm = TRUE), bio1 = mean(bio1, na.rm = TRUE), bio12 = mean(bio12, na.rm = TRUE)), by = cell]
  rr <- R[cell %in% keep, .(Ni = .N), by = .(cell, species)][, .(rare20 = { Nt = sum(Ni); sum(1 - exp(lchoose(Nt - Ni, 20) - lchoose(Nt, 20))) }), by = cell]
  cr <- merge(cr, rr, by = "cell")
  co <- rbindlist(lapply(c("elev", "bio1", "bio12"), function(v) { ok <- is.finite(cr[[v]]); r0 <- cor(cr$rare20[ok], cr[[v]][ok], method = "spearman")
    rp <- replicate(B, cor(sample(cr$rare20[ok]), cr[[v]][ok], method = "spearman")); data.table(variable = v, cells = sum(ok), rho = r0, p = (1 + sum(abs(rp) >= abs(r0))) / (B + 1)) }))
  co[, p_holm := p.adjust(p, "holm")]; fwrite(co, file.path(TD, "diversity_corr.csv"))
  logline("diversity", cells = length(keep), cell_months = nrow(obs), outside_band = round(mean(obs$outside, na.rm = TRUE), 4), bh_below_005 = sum(obs$q_bh < 0.05, na.rm = TRUE), B = B)
  say("DIVERSITY: %d cells with 30+ records, %d cell-months; %.1f%% of cell-months outside the 95%% permutation band (5%% expected with no seasonal structure); %d unusual after Benjamini-Hochberg at 5%%",
      length(keep), nrow(obs), 100 * mean(obs$outside, na.rm = TRUE), sum(obs$q_bh < 0.05, na.rm = TRUE))
  for (i in seq_len(nrow(co))) say("  rarefied richness (20 records) against %s: Spearman %.3f over %d cells, permutation p %.4f, Holm %.4f", co$variable[i], co$rho[i], co$cells[i], co$p[i], co$p_holm[i])
}

if (verb %in% c("all", "diel")) {
  C <- fread(file.path(M, "cam_kruger.csv"))[frame_num == 1 & corrupt == FALSE & !(label %in% c("empty", "human")) & !is.na(datetime)]
  C[, h := as.numeric(substr(datetime, 12, 13)) + as.numeric(substr(datetime, 15, 16)) / 60]
  ray <- function(h) { th <- 2 * pi * h / 24; n <- length(th); C1 <- mean(cos(th)); S1 <- mean(sin(th)); Rb <- sqrt(C1^2 + S1^2); Z <- n * Rb^2
    p <- exp(-Z) * (1 + (2 * Z - Z^2) / (4 * n) - (24 * Z - 132 * Z^2 + 76 * Z^3 - 9 * Z^4) / (288 * n^2))
    list(n = n, R = Rb, p = min(1, max(p, 0)), peak = (atan2(S1, C1) %% (2 * pi)) * 24 / (2 * pi)) }
  dl <- C[, { r <- ray(h); .(frames = r$n, R = r$R, p = r$p, peak_hour = r$peak) }, by = .(species = label)][frames >= 10]
  dl[, p_holm := p.adjust(p, "holm")]; setorder(dl, p_holm); fwrite(dl, file.path(TD, "kruger_diel.csv"))
  logline("kruger_diel", species = nrow(dl), holm_below_005 = sum(dl$p_holm < 0.05))
  say("KRUGER BY HOUR: %d species with 10+ sequences; %d visit at hours far from uniform after Holm (p below 0.05)", nrow(dl), sum(dl$p_holm < 0.05))
  print(head(dl[, .(species, frames, R = round(R, 3), peak_hour = round(peak_hour, 1), p_holm = signif(p_holm, 3))], 12))
}

if (verb == "status") { f <- file.path(LG, "trends.csv"); if (file.exists(f)) print(tail(fread(f, fill = TRUE), 10)); for (x in list.files(TD)) say("  %s", x) }
