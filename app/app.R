## app.R - Canopy Sentinel, the field app: drop a sound or a photo and get the four-way answer (known species, ambiguous, unfamiliar, noise) with its reasons; species results, sounds with spectrograms, camera-trap frames, unfamiliar clusters with the expert's review, trends, the review queue with its budget, a name-that-call game and the evidence behind every number
## Use: Rscript R/cs_bundle.R serve (runs this folder as a Shiny app); it reads app/data, which R/cs_bundle.R builds, and writes the expert's decisions and game labels to CS_REVIEW_DIR (default app/data/reviews)
## Not: cs_eval.R and cs_triage.R - those compute every number once; this only shows them, runs the light live path for uploads and records the expert's decisions
suppressPackageStartupMessages({ library(shiny); library(bslib); library(data.table); library(leaflet); library(plotly) })
APP <- if (file.exists("data/obs.csv")) "." else "app"
options(shiny.maxRequestSize = 200 * 1024^2)   # uploads up to 200 MB arrive, so the live path's own 25 MB check gives the plain message
D <- file.path(APP, "data"); RV <- Sys.getenv("CS_REVIEW_DIR", file.path(D, "reviews")); dir.create(RV, recursive = TRUE, showWarnings = FALSE)
rd <- function(f) { p <- file.path(D, f); if (file.exists(p)) fread(p, encoding = "UTF-8") else NULL }
OBS <- rd("obs.csv"); SPP <- rd("species.csv"); MET <- rd("metrics.csv"); TRD <- rd("trends.csv"); MON <- rd("monthly.csv"); CLU <- rd("clusters.csv"); MED <- rd("media.csv")
FAM <- rd("trend_families.csv"); DIV <- rd("diversity.csv"); DIEL <- rd("diel.csv"); GRID <- rd("grid.csv")
if (!is.null(OBS)) {
  if (!is.null(MED)) OBS <- merge(OBS, MED[, intersect(c("obs_id", "clip", "spec", "thumb", "day_night"), names(MED)), with = FALSE], by = "obs_id", all.x = TRUE)
  for (c in c("clip", "spec", "thumb", "cam_heat", "day_night", "page_url", "answer", "answer_group", "reason1", "reason2", "reason3", "top", "date", "country", "rightsholder", "licence", "label", "role", "split", "s_item", "model", "md5"))
    if (!c %in% names(OBS)) OBS[, (c) := NA_character_] else set(OBS, j = c, value = as.character(OBS[[c]]))
  for (c in c("queue", "ux", "uy", "lat", "lon", "p_top")) if (!c %in% names(OBS)) OBS[, (c) := NA_real_]
  if (!"cluster" %in% names(OBS)) OBS[, cluster := NA_integer_]
}
if (file.exists(file.path(APP, "infer.R"))) source(file.path(APP, "infer.R"), local = TRUE)
## which live models this build carries: the answer box only promises what is loaded
live_have <- if (exists("cs_infer")) c(sound = !is.null(L_SND), photo = !is.null(L_PHO), camera = !is.null(L_CAM), place = !is.null(HAB), fusion = !is.null(L_FUS)) else c(sound = FALSE, photo = FALSE, camera = FALSE, place = FALSE, fusion = FALSE)
live_ok <- any(live_have[c("sound", "photo", "camera")])
LIVE_NAME <- c(sound = "sound", photo = "field photo", camera = "camera trap", place = "habitat (place and month)", fusion = "sound with place")

## Okabe-Ito colours (safe for the common colour-vision differences); text stays near black on white for contrast
VERDICT_COL <- c(known = "#0072B2", ambiguous = "#E69F00", unfamiliar = "#D55E00", noise = "#555555")
VERDICT_TXT <- c(known = "Known species", ambiguous = "Ambiguous: more than one known species fits", unfamiliar = "Unfamiliar: no known species fits", noise = "Noise or false trigger")
theme <- bs_theme(version = 5, bg = "#FFFFFF", fg = "#1A1A1A", primary = "#0072B2", secondary = "#555555", base_font = font_collection("system-ui", "Segoe UI", "Roboto", "Arial"), "font-size-base" = "1rem")
badge <- function(v) span(class = "badge", style = sprintf("background:%s;color:#fff;font-size:0.95rem", VERDICT_COL[[v]]), VERDICT_TXT[[v]])
src_note <- function(...) div(class = "text-muted small mt-2", ...)
have <- function(x) !is.null(x) && nrow(x) > 0
empty_note <- function(what) div(class = "alert alert-secondary", sprintf("%s appear here once the pipeline has written them (R/cs_bundle.R).", what))

ui <- page_navbar(
  title = "Canopy Sentinel", theme = theme, fillable = FALSE, lang = "en",
  header = tags$head(tags$meta(name = "viewport", content = "width=device-width, initial-scale=1"),
    tags$style(HTML("a:focus, button:focus, input:focus, select:focus { outline: 3px solid #E69F00 !important; outline-offset: 2px; }
                     .card { margin-bottom: 1rem; } .tbl-wrap { overflow-x: auto; } img.thumb { max-width: 100%; height: auto; border-radius: 4px; }")),
    ## screen readers: the typing box of a searchable list takes its list's label, and the file box says what it holds
    tags$script(HTML("$(document).on('shiny:connected shiny:value shiny:inputchanged', function(){ setTimeout(function(){
      document.querySelectorAll('select.selectized').forEach(function(s){ var l=document.querySelector('label[for=\"'+s.id+'\"]'); var i=document.getElementById(s.id+'-selectized'); if(i && l && !i.getAttribute('aria-label')) i.setAttribute('aria-label', l.textContent.trim()); });
      document.querySelectorAll('.shiny-input-container input[type=text][readonly]').forEach(function(i){ if(!i.getAttribute('aria-label')) i.setAttribute('aria-label', 'Name of the chosen file'); }); }, 50); });"))),
  nav_panel("Analyse",
    layout_columns(col_widths = c(12, 12), fill = FALSE,
      card(card_header("Drop a recording or a photo"),
        layout_columns(col_widths = c(6, 6), fill = FALSE,
          div(fileInput("up", "Sound (MP3, WAV, M4A, FLAC, OGG) or picture (JPEG, PNG)", accept = c(".mp3", ".wav", ".m4a", ".flac", ".ogg", ".jpg", ".jpeg", ".png")),
              radioButtons("kind", "If a picture: what kind", c("Field photo" = "photo", "Camera-trap frame" = "camera"), inline = TRUE),
              numericInput("lat", "Latitude (optional)", NA, -90, 90, 0.0001), numericInput("lon", "Longitude (optional)", NA, -180, 180, 0.0001),
              selectInput("month", "Month (optional)", c("not given" = "", setNames(1:12, month.name)), selectize = FALSE), actionButton("go", "Analyse", class = "btn-primary"),
              div(class = "mt-3", p(class = "small mb-1", "No file to hand? Try a real one from the test split:"),
                  actionButton("demo_snd", "A real bird recording"), actionButton("demo_cam", "A real camera-trap frame"))),
          div(uiOutput("answer")))),
      uiOutput("spec_card"),
      card(card_header("How the answer is reached"),
        p("The sound and the photo are each scored against the 40 known species. Where a place and month are given, a habitat model adds how plausible each species is there. The three are joined by the rule that scored best on validation (weighted log-linear pooling), and Dempster's rule measures how much they disagree. A conformal gate keeps the species that stay plausible at 95% coverage. A species is named only when it stays plausible and its calibrated probability clears the level at which names were right 90% of the time; otherwise the answer is ambiguous, and when no species stays plausible it is unfamiliar. A separate detector catches rain, wind, engines and empty frames."),
        uiOutput("live_note")))),
  nav_panel("Species",
    card(card_header("Species recognition"),
      layout_columns(col_widths = c(4, 4, 4), fill = FALSE,
        selectInput("sp_src", "Source", c("All" = "", "Xeno-canto" = "xeno-canto", "iNaturalist" = "inaturalist", "ENA24" = "ena24", "Snapshot Kruger" = "kruger", "ESC-50" = "esc50"), selectize = FALSE),
        selectInput("sp_ver", "Verdict", c("All" = "", setNames(names(VERDICT_TXT), VERDICT_TXT)), selectize = FALSE),
        sliderInput("sp_conf", "Lowest confidence shown", 0, 1, 0, 0.05)),
      div(downloadButton("sp_csv", "Download these observations (CSV)"), downloadButton("sp_pdf", "Download a PDF report of them")),
      div(class = "tbl-wrap", tableOutput("sp_tab")), uiOutput("sp_note"))),
  nav_panel("Map",
    card(card_header("Where the observations are, where each species is plausible, and the unfamiliar clusters"),
      layout_columns(col_widths = c(5, 3, 4), fill = FALSE,
        selectInput("map_sp", "Plausibility layer: species", c("None" = ""), selectize = FALSE),
        selectInput("map_month", "Month", setNames(1:12, month.name), selected = as.integer(format(Sys.Date(), "%m")), selectize = FALSE),
        checkboxInput("map_clu", "Show the unfamiliar clusters", TRUE)),
      leafletOutput("map", height = "520px"),
      src_note("Plausibility is the habitat model's suitability for the chosen species and month on a 1-degree grid, drawn where it reaches the species' own 5th-percentile training suitability (the out-of-range line). Circles are observations coloured by verdict; ringed points are unfamiliar observations by cluster. iNaturalist places marked obscured by the observer stay obscured. Click a point for the species, verdict and source page."))),
  nav_panel("Sounds",
    layout_columns(col_widths = c(4, 8), fill = FALSE,
      card(card_header("Pick a recording"), selectizeInput("snd", "Recording", choices = NULL), uiOutput("snd_meta")),
      card(card_header("Spectrogram, call events and playback"), uiOutput("snd_view")))),
  nav_panel("Camera traps",
    layout_columns(col_widths = c(4, 8), fill = FALSE,
      card(card_header("Frames"), radioButtons("cam_dn", "Time of day", c("All" = "", "Day" = "day", "Night" = "night"), inline = TRUE),
           selectInput("cam_ver", "Verdict", c("All" = "", setNames(names(VERDICT_TXT), VERDICT_TXT)), selectize = FALSE), selectizeInput("cam", "Frame", choices = NULL)),
      card(card_header("Frame, the region the model used, and the answer"), uiOutput("cam_view")))),
  nav_panel("Unfamiliar",
    layout_columns(col_widths = c(7, 5), fill = FALSE,
      card(card_header("Unfamiliar observations in the encoder's space"), plotlyOutput("clu_plot", height = "420px"), src_note("Each point is an observation the gate called unfamiliar; colours are clusters found without any name.")),
      card(card_header("Cluster and the expert's decision"), selectInput("clu", "Cluster", choices = NULL, selectize = FALSE), uiOutput("clu_view"),
           radioButtons("clu_dec", "Decision", c("Confirm as one new kind" = "confirm", "Reject (mixed or artefact)" = "reject", "Name it" = "name"), inline = FALSE),
           textInput("clu_name", "Name (when naming)"), actionButton("clu_save", "Save decision", class = "btn-primary"), uiOutput("clu_saved")))),
  nav_panel("Trends",
    layout_columns(col_widths = c(4, 8), fill = FALSE,
      card(card_header("Species and test"), selectInput("tr_sp", "Species", choices = NULL, selectize = FALSE), div(class = "tbl-wrap", tableOutput("tr_tab")),
           src_note("Activity is the species' share of all Xeno-canto recordings made in its main country that month, from complete GBIF counts. A CUSUM alarm is set for 5% false alarms on permuted, deseasonalised series; Mann-Kendall tests the yearly share. Every p-value is Holm-corrected within its family.")),
      card(card_header("Activity by month (per 1,000 recordings in the country)"), plotlyOutput("tr_plot", height = "380px"))),
    layout_columns(col_widths = c(6, 6), fill = FALSE,
      card(card_header("Every family of tests, with its false-alarm rate"), div(class = "tbl-wrap", tableOutput("tr_fam"))),
      card(card_header("Diversity against place and climate"), div(class = "tbl-wrap", tableOutput("tr_div")),
           src_note("Richness rarefied to 20 records per 1-degree cell; Spearman correlation with elevation, mean temperature (bio1) and yearly rainfall (bio12), 1,000-shuffle permutation p, Holm across the three."))),
    card(card_header("When animals are active (camera traps, Snapshot Kruger)"), div(class = "tbl-wrap", tableOutput("tr_diel")),
         src_note("Rayleigh test of the hour of each sequence's first frame against an even spread over the day; Holm across species. Peak hour in local time."))),
  nav_panel("Review queue",
    card(card_header("What an expert should look at first"),
      layout_columns(col_widths = c(6, 6), fill = FALSE,
        sliderInput("budget", "Review budget (share of observations)", 0.01, 0.25, 0.05, 0.01),
        div(downloadButton("dl_csv", "Download CSV"), downloadButton("dl_pdf", "Download PDF report"))),
      uiOutput("q_sum"), div(class = "tbl-wrap", tableOutput("q_tab")))),
  nav_panel("Game",
    card(card_header("Name that call"),
      p("A real recording the system could not place. Listen, pick the closest group, then see what the archive's recordist named it. Your answers are kept as labels for the expert."),
      uiOutput("game_q"), actionButton("game_next", "Next recording"), uiOutput("game_res"))),
  nav_panel("Evidence",
    card(card_header("Every number, its bar and its source"), div(class = "tbl-wrap", tableOutput("met_tab")),
      src_note("Test numbers were read once per frozen model and each read is logged with the model's hash (logs/test_reads.csv). The analysis plan was committed before any test read."))),
  nav_spacer(),
  nav_item(tags$a(href = "#", onclick = "return false;", class = "nav-link small", "Data: Xeno-canto, iNaturalist, ESC-50, LILA ENA24, Snapshot Kruger, WorldClim, GBIF"))
)

server <- function(input, output, session) {
  ## ------------------------------------------------ live analysis
  job <- reactiveVal(NULL)
  observeEvent(input$go, { req(input$up)
    job(list(f = input$up$datapath, name = input$up$name, kind = input$kind, lat = input$lat, lon = input$lon, month = suppressWarnings(as.integer(input$month)), ex = NULL)) })
  ## a real item from the bundle for a first answer without a file of one's own: a known-species recording (with its place and month) or camera frame from the test split; its archive name is shown after the answer
  demo <- function(snd) { if (!have(OBS)) return(NULL); col <- if (snd) "clip" else "thumb"
    x <- OBS[!is.na(OBS[[col]]) & nzchar(OBS[[col]]) & role == "known" & split == "test"]
    x <- if (snd) x[source %in% c("xeno-canto", "inaturalist") & !is.na(s_item)] else x[source %in% c("ena24", "kruger")]
    x <- x[file.exists(file.path(APP, "www", x[[col]]))]; if (!nrow(x)) return(NULL); o <- x[sample.int(.N, 1)]
    list(f = file.path(APP, "www", o[[col]]), name = basename(o[[col]]), kind = if (snd) "photo" else "camera", lat = if (snd) o$lat else NA, lon = if (snd) o$lon else NA,
         month = if (snd) suppressWarnings(as.integer(substr(o$date, 6, 7))) else NA, ex = o) }
  observeEvent(input$demo_snd, job(demo(TRUE) %||% list(err = "No example recording is in this build.")))
  observeEvent(input$demo_cam, job(demo(FALSE) %||% list(err = "No example camera frame is in this build.")))
  res <- reactive({ j <- job(); req(j); if (!is.null(j$err)) return(list(err = j$err))
    f <- j$f; ext <- tolower(tools::file_ext(j$name))
    if (!live_ok) return(list(err = "The live models are not in this build yet."))
    need <- if (ext %in% c("jpg", "jpeg", "png")) j$kind else "sound"
    if (!isTRUE(live_have[[need]])) return(list(err = sprintf("The %s model is not in this build yet; loaded now: %s.", LIVE_NAME[[need]], paste(LIVE_NAME[names(live_have)[live_have]], collapse = ", "))))
    t0 <- Sys.time(); out <- tryCatch(cs_infer(f, ext, lat = j$lat, lon = j$lon, month = j$month, kind = j$kind), error = function(e) list(err = conditionMessage(e)))
    out$secs <- as.numeric(difftime(Sys.time(), t0, units = "secs")); out$ex <- j$ex
    ## audit trail: every live answer is kept with the model version, the file's MD5 and the time
    if (is.null(out$err)) { pf <- file.path(RV, "predictions.csv")
      try(fwrite(data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), file = j$name, md5 = out$md5, kind = need, verdict = out$verdict, answer = out$top,
                            p_top = round(out$p_top, 4), model = out$model, seconds = round(out$secs, 2)), pf, append = file.exists(pf)), silent = TRUE) }
    out })
  ## the spectrogram card shows only once a sound has been answered
  output$spec_card <- renderUI({ r <- res(); req(is.null(r$err), !is.null(r$spec), file.exists(r$spec))
    uri <- paste0("data:image/png;base64,", jsonlite::base64_enc(readBin(r$spec, "raw", file.info(r$spec)$size)))
    card(card_header("What the model heard"), tags$img(src = uri, alt = "Spectrogram of the uploaded recording with call events boxed", style = "width:100%;height:auto"),
      src_note("Log-mel spectrogram of the upload; orange boxes are the call events the detector found.")) })
  output$answer <- renderUI({
    r <- res(); if (!is.null(r$err)) return(div(class = "alert alert-warning", r$err))
    tagList(badge(r$verdict), h4(class = "mt-3", if (r$verdict %in% c("known", "ambiguous")) r$top else ""),
      if (length(r$plausible)) p("Species still plausible: ", paste(r$plausible, collapse = ", ")),
      tags$ul(lapply(r$reasons, tags$li)),
      if (!is.null(r$ex)) div(class = "alert alert-light mt-2", sprintf("This example is %s from the test split, which no model learned from. The archive names it %s. ", r$ex$obs_id, fifelse(is.na(r$ex$label), "nothing", r$ex$label)),
                              if (!is.na(r$ex$page_url)) tags$a(href = r$ex$page_url, target = "_blank", "Source page"), sprintf(" (%s, %s)", r$ex$rightsholder, r$ex$licence)),
      src_note(sprintf("Answered in %.1f s on this server. Model: %s. File MD5 %s.", r$secs, r$model, r$md5)))
  })
  output$live_note <- renderUI(if (live_ok) src_note(sprintf("Live models in this build: %s.", paste(LIVE_NAME[names(live_have)[live_have]], collapse = ", "))) else src_note("The live models are not in this build yet; the results in the other tabs come from the full pipeline."))

  ## ------------------------------------------------ species table
  sp_sel <- reactive({ if (!have(OBS)) return(NULL); x <- OBS
    if (nzchar(input$sp_src)) x <- x[source == input$sp_src]; if (nzchar(input$sp_ver)) x <- x[verdict == input$sp_ver]; x[is.na(p_top) | p_top >= input$sp_conf] })
  sel_cols <- function(x) x[, intersect(c("obs_id", "source", "split", "verdict", "top", "p_top", "n_plausible", "lat", "lon", "date", "country", "queue", "reason1", "reason2", "reason3", "rightsholder", "licence", "page_url"), names(x)), with = FALSE]
  output$sp_csv <- downloadHandler(filename = function() sprintf("canopy_sentinel_observations_%s.csv", format(Sys.Date())), content = function(f) fwrite(sel_cols(sp_sel()), f))
  output$sp_pdf <- downloadHandler(filename = function() sprintf("canopy_sentinel_observations_%s.pdf", format(Sys.Date())), content = function(f) {
    x <- sp_sel(); grDevices::pdf(f, width = 8.27, height = 11.69); op <- par(mar = c(1, 1, 3, 1)); on.exit({ par(op); grDevices::dev.off() })
    tb <- x[, .N, by = verdict][order(-N)]; per <- 40; rows <- seq_len(nrow(x)); pages <- split(rows, ceiling(rows / per)); if (!length(pages)) pages <- list(integer())
    for (pg in seq_along(pages)) { plot.new(); title(main = sprintf("Canopy Sentinel: %s observations (page %d of %d)", format(nrow(x), big.mark = ","), pg, length(pages)), adj = 0)
      if (pg == 1) text(0, 0.99, paste(sprintf("%s %s", tb$N, tb$verdict), collapse = "   "), adj = 0, cex = 0.8)
      y <- 0.95; for (i in pages[[pg]]) { text(0, y, sprintf("%-24s %-11s %-11s %-30s %.2f", x$obs_id[i], x$source[i], x$verdict[i], substr(fifelse(is.na(x$top[i]), "", x$top[i]), 1, 30), fifelse(is.na(x$p_top[i]), NA_real_, x$p_top[i])), adj = 0, family = "mono", cex = 0.6); y <- y - 0.023 } } })
  output$sp_tab <- renderTable({
    x <- sp_sel(); if (is.null(x)) return(NULL)
    s <- x[verdict %in% c("known", "ambiguous") & !is.na(top), .(observations = .N, `known verdicts` = sum(verdict == "known"), `mean confidence` = round(mean(p_top, na.rm = TRUE), 2)), by = .(species = top)][order(-observations)]
    if (have(SPP) && "test_f1" %in% names(SPP)) s <- merge(s, SPP[, .(species, common, `test recall` = round(test_recall, 2), `test F1` = round(test_f1, 2))], by = "species", all.x = TRUE, sort = FALSE)
    s }, striped = TRUE, hover = TRUE, na = "")
  output$sp_note <- renderUI(if (!have(OBS)) empty_note("Species results") else src_note(sprintf("%s observations in the build. Confidence is the calibrated probability of the answer.", format(nrow(OBS), big.mark = ","))))

  ## ------------------------------------------------ map
  observe({ if (have(GRID)) updateSelectInput(session, "map_sp", choices = c("None" = "", sort(unique(GRID$species)))) })
  output$map <- renderLeaflet({ m <- leaflet() |> addProviderTiles(providers$OpenStreetMap); grp <- character()
    if (have(GRID) && nzchar(input$map_sp)) { g <- GRID[species == input$map_sp & month == as.integer(input$map_month)]
      if (nrow(g)) { h <- g$res / 2; pal <- colorNumeric("viridis", domain = c(0, max(g$suit))); grp <- c(grp, "Plausibility")
        m <- m |> addRectangles(lng1 = g$lon - h, lat1 = g$lat - h, lng2 = g$lon + h, lat2 = g$lat + h, stroke = FALSE, fillColor = pal(g$suit), fillOpacity = 0.55, group = "Plausibility",
                                label = sprintf("%s in %s: suitability %.2f", input$map_sp, month.name[as.integer(input$map_month)], g$suit)) |>
          addLegend("bottomleft", pal = pal, values = g$suit, title = "Suitability", opacity = 0.8) } }
    if (!have(OBS) || !all(c("lat", "lon") %in% names(OBS))) return(m |> setView(76.7, 11.4, 4))
    x <- OBS[is.finite(lat) & is.finite(lon)]; grp <- c(grp, "Observations")
    m <- m |> addCircleMarkers(data = x, lng = ~lon, lat = ~lat, radius = 4, stroke = FALSE, fillOpacity = 0.75, color = ~unname(VERDICT_COL[verdict]), group = "Observations",
                          popup = ~sprintf("<b>%s</b><br>%s<br>%s%s", htmltools::htmlEscape(fifelse(is.na(top), "", top)), htmltools::htmlEscape(VERDICT_TXT[verdict]), htmltools::htmlEscape(obs_id),
                                           fifelse(is.na(page_url), "", sprintf("<br><a href='%s' target='_blank'>source page</a>", page_url)))) |>
      addLegend("bottomright", colors = unname(VERDICT_COL), labels = unname(VERDICT_TXT), opacity = 1)
    y <- x[!is.na(cluster) & cluster > 0]
    if (isTRUE(input$map_clu) && nrow(y)) { cp <- c("#000000", "#56B4E9", "#009E73", "#F0E442", "#CC79A7", "#0072B2", "#D55E00", "#E69F00"); grp <- c(grp, "Unfamiliar clusters")
      m <- m |> addCircleMarkers(data = y, lng = ~lon, lat = ~lat, radius = 7, weight = 2, color = "#000000", fillOpacity = 0.9, fillColor = cp[(y$cluster - 1) %% length(cp) + 1], group = "Unfamiliar clusters",
                                 popup = ~sprintf("Unfamiliar, cluster %s<br>%s", cluster, htmltools::htmlEscape(obs_id))) }
    m |> addLayersControl(overlayGroups = grp, options = layersControlOptions(collapsed = TRUE)) })

  ## ------------------------------------------------ sounds
  observe({ if (have(OBS)) { s <- OBS[!is.na(clip) & nzchar(clip)]; updateSelectizeInput(session, "snd", choices = setNames(s$obs_id, sprintf("%s | %s | %s", s$obs_id, fifelse(is.na(s$top), "", s$top), s$verdict)), server = TRUE) } })
  output$snd_meta <- renderUI({ req(input$snd); o <- OBS[obs_id == input$snd]
    tagList(badge(o$verdict), p(class = "mt-2", if (!is.na(o$top)) o$top), p(sprintf("%s, %s", fifelse(is.na(o$date), "date not given", o$date), fifelse(is.na(o$country), "", o$country))),
            src_note(sprintf("Recording: %s (%s). ", o$rightsholder, o$licence), if (!is.na(o$page_url)) tags$a(href = o$page_url, target = "_blank", "Source page"))) })
  output$snd_view <- renderUI({ req(input$snd); o <- OBS[obs_id == input$snd]
    tagList(if (!is.na(o$spec)) tags$img(src = o$spec, class = "thumb", alt = "Spectrogram with call-event boxes"), tags$audio(src = o$clip, controls = NA, style = "width:100%"),
            src_note("Boxes mark call events found by the CFAR detector on frame energy.")) })

  ## ------------------------------------------------ camera traps
  observe({ if (have(OBS)) { x <- OBS[source %in% c("ena24", "kruger") & !is.na(thumb)]
    if (nzchar(input$cam_dn)) x <- x[day_night == input$cam_dn]; if (nzchar(input$cam_ver)) x <- x[verdict == input$cam_ver]
    updateSelectizeInput(session, "cam", choices = setNames(x$obs_id, sprintf("%s | %s | %s", x$obs_id, fifelse(is.na(x$top), "", x$top), x$verdict)), server = TRUE) } })
  output$cam_view <- renderUI({ req(input$cam); o <- OBS[obs_id == input$cam]
    tagList(layout_columns(col_widths = c(6, 6), fill = FALSE, tags$img(src = o$thumb, class = "thumb", alt = "Camera-trap frame"),
              if (!is.na(o$cam_heat)) tags$img(src = o$cam_heat, class = "thumb", alt = "Region the model relied on")),
            badge(o$verdict), p(class = "mt-2", if (!is.na(o$top)) sprintf("%s (confidence %.2f)", o$top, o$p_top)), src_note(sprintf("%s, %s.", o$rightsholder, o$licence))) })

  ## ------------------------------------------------ unfamiliar clusters and the expert loop
  observe({ if (have(CLU)) updateSelectInput(session, "clu", choices = setNames(CLU$cluster, sprintf("Cluster %s (%s observations)", CLU$cluster, CLU$size))) })
  output$clu_plot <- renderPlotly({ if (!have(OBS) || !"ux" %in% names(OBS)) return(NULL); x <- OBS[!is.na(ux)]
    plot_ly(x, x = ~ux, y = ~uy, color = ~factor(cluster), text = ~obs_id, type = "scatter", mode = "markers", marker = list(size = 7)) |>
      layout(xaxis = list(title = ""), yaxis = list(title = ""), showlegend = FALSE) })
  output$clu_view <- renderUI({ req(input$clu); c0 <- CLU[cluster == as.integer(input$clu)]
    ex <- OBS[cluster == as.integer(input$clu)][order(-queue)][seq_len(min(.N, 3))]
    tagList(p(sprintf("%s observations; nearest known species %s.", c0$size, c0$nearest_known)),
            lapply(seq_len(nrow(ex)), function(i) div(if (!is.na(ex$clip[i])) tags$audio(src = ex$clip[i], controls = NA, style = "width:100%"), if (!is.na(ex$thumb[i])) tags$img(src = ex$thumb[i], class = "thumb")))) })
  saved <- reactiveVal(NULL)
  observeEvent(input$clu_save, { req(input$clu)
    rec <- data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), cluster = as.integer(input$clu), decision = input$clu_dec, name = trimws(input$clu_name))
    f <- file.path(RV, "cluster_decisions.csv"); fwrite(rec, f, append = file.exists(f)); saved(rec) })
  output$clu_saved <- renderUI({ s <- saved(); if (is.null(s)) return(NULL)
    src_note(sprintf("Saved: cluster %s, %s%s. The queue now ranks this cluster's observations %s.", s$cluster, s$decision, if (nzchar(s$name)) paste0(" as ", s$name) else "",
                     if (s$decision == "reject") "lower" else "as reviewed")) })
  ## the expert's decisions feed the queue: a reviewed cluster leaves the queue, a rejected one is pushed down
  decisions <- reactive({ saved(); f <- file.path(RV, "cluster_decisions.csv"); if (file.exists(f)) fread(f)[, .SD[.N], by = cluster] else NULL })

  ## ------------------------------------------------ trends
  observe({ if (have(TRD)) updateSelectInput(session, "tr_sp", choices = sort(unique(TRD$species))) })
  output$tr_tab <- renderTable({ req(input$tr_sp); TRD[species == input$tr_sp, .(test, statistic = round(stat, 3), p = signif(p, 3), `Holm p` = signif(p_holm, 3))] }, na = "")
  output$tr_plot <- renderPlotly({ req(input$tr_sp); if (!have(MON)) return(NULL); m <- MON[species == input$tr_sp]; m[, d := as.Date(sprintf("%d-%02d-01", year, month))]
    if ("share" %in% names(m)) m[, y := 1000 * share] else m[, y := n]
    p <- plot_ly(m, x = ~d, y = ~y, type = "scatter", mode = "lines+markers", line = list(color = "#0072B2"), marker = list(color = "#0072B2", size = 4),
      text = ~sprintf("%s: %d of %s recordings", format(d, "%b %Y"), n, if ("all" %in% names(m)) format(all, big.mark = ",") else "?"), hoverinfo = "text")
    cm <- if (have(TRD)) TRD[species == input$tr_sp & grepl("CUSUM change point from", test), sub(".* from ", "", test)] else character()
    shp <- if (length(cm)) list(list(type = "line", x0 = as.Date(paste0(cm[1], "-01")), x1 = as.Date(paste0(cm[1], "-01")), y0 = 0, y1 = 1, yref = "paper", line = list(color = "#D55E00", dash = "dash"))) else list()
    p |> layout(xaxis = list(title = "Month"), yaxis = list(title = if ("share" %in% names(m)) "Per 1,000 recordings" else "Records"), shapes = shp) })
  output$tr_fam <- renderTable({ req(have(FAM)); FAM }, na = "")
  output$tr_div <- renderTable({ req(have(DIV)); DIV[, .(measure = variable, cells, rho = round(rho, 3), p = signif(p, 3), `Holm p` = signif(p_holm, 3))] }, na = "")
  output$tr_diel <- renderTable({ req(have(DIEL)); mn <- round(DIEL$peak_hour * 60) %% 1440
    DIEL[, pk := sprintf("%02d:%02d", mn %/% 60, mn %% 60)][order(p_holm)][, .(species, sequences = frames, `peak time` = pk, `concentration R` = round(R, 2), `Holm p` = signif(p_holm, 3))] }, na = "")

  ## ------------------------------------------------ review queue
  queue <- reactive({ if (!have(OBS)) return(NULL); q <- OBS[!is.na(queue)][order(-queue)]; d <- decisions()
    if (!is.null(d)) { rv <- d[decision %in% c("confirm", "name"), cluster]; rj <- d[decision == "reject", cluster]
      q <- q[!(cluster %in% rv)]; q[cluster %in% rj, queue := queue / 4]; setorder(q, -queue) }
    q[seq_len(max(1, floor(nrow(q) * input$budget)))] })
  output$q_sum <- renderUI({ q <- queue(); if (is.null(q)) return(empty_note("The review queue")); src_note(sprintf("%d observations fit a %.0f%% budget.", nrow(q), 100 * input$budget)) })
  output$q_tab <- renderTable({ q <- queue(); if (is.null(q)) return(NULL)
    q[, .(observation = obs_id, verdict, `best guess` = top, priority = round(queue, 3), `reason 1` = reason1, `reason 2` = reason2, `reason 3` = reason3)] }, striped = TRUE, na = "")
  output$dl_csv <- downloadHandler(filename = function() sprintf("canopy_sentinel_queue_%s.csv", format(Sys.Date())), content = function(f) fwrite(queue(), f))
  output$dl_pdf <- downloadHandler(filename = function() sprintf("canopy_sentinel_queue_%s.pdf", format(Sys.Date())), content = function(f) {
    q <- queue(); grDevices::pdf(f, width = 8.27, height = 11.69); op <- par(mar = c(1, 1, 3, 1)); plot.new(); title(main = "Canopy Sentinel: review queue", adj = 0)
    y <- 0.95; for (i in seq_len(min(nrow(q), 40))) { text(0, y, sprintf("%2d  %-22s %-11s %-28s %.3f  %s", i, q$obs_id[i], q$verdict[i], substr(fifelse(is.na(q$top[i]), "", q$top[i]), 1, 28), q$queue[i], q$reason1[i]), adj = 0, family = "mono", cex = 0.6); y <- y - 0.023 }
    par(op); grDevices::dev.off() })

  ## ------------------------------------------------ game
  gq <- reactiveVal(NULL)
  pick_game <- function() { if (!have(OBS)) return(NULL); x <- OBS[verdict == "unfamiliar" & !is.na(clip) & !is.na(answer)]; if (!nrow(x)) return(NULL); x[sample.int(.N, 1)] }
  observeEvent(input$game_next, gq(pick_game()), ignoreNULL = FALSE)
  output$game_q <- renderUI({ g <- gq(); if (is.null(g)) return(empty_note("Game recordings"))
    opts <- unique(c(g$answer_group, OBS[!is.na(answer_group), sample(unique(answer_group), min(3, uniqueN(answer_group)))]))
    tagList(tags$audio(src = g$clip, controls = NA, style = "width:100%"), radioButtons("game_pick", "Closest group", sample(opts)), actionButton("game_check", "Check")) })
  output$game_res <- renderUI({ input$game_check; g <- isolate(gq()); if (is.null(g) || is.null(isolate(input$game_pick))) return(NULL)
    f <- file.path(RV, "game_labels.csv"); fwrite(data.table(time = format(Sys.time()), obs_id = g$obs_id, pick = isolate(input$game_pick)), f, append = file.exists(f))
    ok <- identical(isolate(input$game_pick), g$answer_group)
    div(class = if (ok) "alert alert-success mt-2" else "alert alert-secondary mt-2", sprintf("%s The recordist named it %s (%s).", if (ok) "Right." else "Not quite.", g$answer, g$answer_group)) })

  ## ------------------------------------------------ evidence
  output$met_tab <- renderTable({ if (!have(MET)) return(NULL); MET[, .(quantity = metric, value = est, `95% CI` = fifelse(is.na(lo), "", sprintf("%.3f to %.3f", lo, hi)), bar, met = fifelse(is.na(pass), "", fifelse(pass, "yes", "no")), source)] }, striped = TRUE, na = "")
}

shinyApp(ui, server)
