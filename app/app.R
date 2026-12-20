## app.R - Canopy Sentinel, the field app: drop a sound or a photo and get the four-way answer (known species, ambiguous, unfamiliar, noise) with its reasons; species results, sounds with spectrograms, camera-trap frames, unfamiliar clusters with the expert's review, trends, the review queue with its budget, a name-that-call game and the evidence behind every number
## Use: Rscript R/cs_bundle.R serve (runs this folder as a Shiny app); it reads app/data, which R/cs_bundle.R builds, and writes the expert's decisions and game labels to CS_REVIEW_DIR (default app/data/reviews)
## Not: cs_eval.R and cs_triage.R - those compute every number once; this only shows them, runs the light live path for uploads and records the expert's decisions
suppressPackageStartupMessages({ library(shiny); library(bslib); library(data.table); library(leaflet); library(plotly) })
APP <- if (file.exists("data/obs.csv")) "." else "app"
options(shiny.maxRequestSize = 200 * 1024^2)   # uploads up to 200 MB arrive, so the live path's own 25 MB check gives the plain message
if (.Platform$OS.type == "unix") {   # a Linux host (Posit Connect Cloud) installs the torch package but not LibTorch: torch fetches it at its first load, into its own folder or, when that is read-only, the app's home
  tp <- system.file(package = "torch")
  if (nzchar(tp) && !nzchar(Sys.getenv("TORCH_HOME")) && file.access(tp, 2) != 0) Sys.setenv(TORCH_HOME = file.path(if (file.access(path.expand("~"), 2) == 0) path.expand("~") else tempdir(), ".cs_torch"))
  if (!nzchar(Sys.getenv("TORCH_INSTALL"))) Sys.setenv(TORCH_INSTALL = "1") }
D <- file.path(APP, "data"); RV <- Sys.getenv("CS_REVIEW_DIR", file.path(D, "reviews")); dir.create(RV, recursive = TRUE, showWarnings = FALSE)
if (file.access(RV, 2) != 0) { rv0 <- RV; RV <- file.path(tempdir(), "reviews"); dir.create(RV, recursive = TRUE, showWarnings = FALSE)   # a read-only host keeps the expert's decisions for the life of the server, starting from those shipped
  file.copy(list.files(rv0, full.names = TRUE), RV, overwrite = FALSE) }
rd <- function(f) { p <- file.path(D, f); if (file.exists(p)) fread(p, encoding = "UTF-8") else NULL }
OBS <- rd("obs.csv"); SPP <- rd("species.csv"); MET <- rd("metrics.csv"); TRD <- rd("trends.csv"); MON <- rd("monthly.csv"); CLU <- rd("clusters.csv"); MED <- rd("media.csv")
FAM <- rd("trend_families.csv"); DIV <- rd("diversity.csv"); DIEL <- rd("diel.csv"); GRID <- rd("grid.csv")
REG <- rd("registry.csv"); DIS <- rd("discover.csv"); DMET <- rd("discover_metrics.csv"); DCHK <- rd("discover_check.csv")   # the 12th-hour registry, written by R/cs_discover.R
if (!is.null(DIS)) DIS[!is.na(reg) & !nzchar(reg), reg := NA_character_]   # a blank cell is no entry
DMET1 <- rd("discover_metrics_v1.csv"); if (!is.null(DMET1) && !is.null(DMET) && isTRUE(all.equal(DMET1$est, DMET$est))) DMET1 <- NULL   # version 1, shown beside a later version only
src_ok <- function(x) length(x) == 1 && !is.na(x) && nzchar(x) && file.exists(file.path(APP, "www", x))   # never a broken picture or an empty player
media_pic <- function(o, id) if (src_ok(o$thumb)) tagList(tags$img(src = o$thumb, class = "thumb", alt = sprintf("Picture of observation %s", id)), credit(o, "pic")) else
  if (src_ok(o$spec)) tagList(tags$img(src = o$spec, class = "thumb", alt = sprintf("Spectrogram of recording %s", id)), credit(o, "spec"))
cross_line <- function(e) { o <- if (e$modality == "sound") "photo" else "sound"
  if (e$cross_n == 1) sprintf("Across the senses: 1 member also has a %s entry.", o) else
    sprintf("Across the senses: %d members also have a %s entry, and %.0f%% of them point to the same one.", e$cross_n, o, 100 * e$cross_agree) }
if (!is.null(OBS)) {
  if (!is.null(MED)) OBS <- merge(OBS, MED[, intersect(c("obs_id", "clip", "spec", "thumb", "day_night"), names(MED)), with = FALSE], by = "obs_id", all.x = TRUE)
  for (c in c("clip", "spec", "thumb", "cam_heat", "day_night", "page_url", "answer", "answer_group", "reason1", "reason2", "reason3", "top", "date", "country", "rightsholder", "licence", "licence_name", "licence_url", "label", "role", "split", "s_item", "model", "md5",
             "iucn", "sensitive", "dataGeneralizations", "informationWithheld", "coordinateUncertaintyInMeters", "precisionDataProvided", "sensitiveDateForReview"))
    if (!c %in% names(OBS)) OBS[, (c) := NA_character_] else set(OBS, j = c, value = as.character(OBS[[c]]))
  for (c in c("queue", "ux", "uy", "lat", "lon", "p_top")) if (!c %in% names(OBS)) OBS[, (c) := NA_real_]
  if (!"cluster" %in% names(OBS)) OBS[, cluster := NA_integer_]
}
if (file.exists(file.path(APP, "infer.R"))) source(file.path(APP, "infer.R"), local = TRUE)
## torch takes every core it sees (24 on the laptop; a container sees its host's cores while it may use fewer): two threads unless CS_THREADS sets another number (the free host gives one CPU, so it runs with CS_THREADS=1)
if (exists("cs_infer")) torch::torch_set_num_threads(max(1L, suppressWarnings(as.integer(Sys.getenv("CS_THREADS", "2"))), na.rm = TRUE))
## which live models this build carries: the answer box only promises what is loaded
live_have <- if (exists("cs_infer")) c(sound = !is.null(L_SND), photo = !is.null(L_PHO), camera = !is.null(L_CAM), place = !is.null(HAB), fusion = !is.null(L_FUS)) else c(sound = FALSE, photo = FALSE, camera = FALSE, place = FALSE, fusion = FALSE)
live_ok <- any(live_have[c("sound", "photo", "camera")])
## the Ask tab (app/ask.R): what is said in the Google Meet is heard; a question is answered on screen, a request to improve the model starts a training run,
## and an order moves the app itself (opens a tab, scrolls, runs a real example, explains the tab on screen, tours every tab), its answer in the floating box; each sentence heard, and what was done with it, is logged in ask/heard.csv, and the page's ears in ask/diag.csv; each tab carries its own guide, which reads the tab on the screen and explains it in plain, everyday words, a fault in one answer never stops the page, a question relayed on this laptop (ask/relay.txt) is done on the open page, and every answer, in the Ask tab and in each tab's guide, carries the exchanges before it, so a follow-up (why, is that good, what about the camera traps) is answered in their light, and a written answer keeps no number, and no comparison of two numbers, that the record does not bear out (when nothing is left, the model is told why and asked once more); every text meets WCAG AA contrast and every control shows a 3:1 focus ring (R/cs_a11y.R)
ASK_OK <- tryCatch({ source(file.path(APP, "ask.R"), local = environment()); TRUE }, error = function(e) { message("ask.R: ", conditionMessage(e)); FALSE })
if (!ASK_OK) { ask_ui <- function() card(card_header("Ask"), p("Not available in this build.")); ask_server <- function(...) NULL }
LIVE_NAME <- c(sound = "sound", photo = "field photo", camera = "camera trap", place = "habitat (place and month)", fusion = "sound with place")
## no visitor waits while the networks load (10 judge sessions in a row on the laptop: the first answer took 11.9 s, the next nine 1.4 to 2.2 s): a real test-split recording,
## with its place and month as the opening answer has them, is answered once as the server starts, and a camera frame a few seconds after it is up, so the picture
## networks are loaded before anyone asks (CS_WARM=0 skips both, CS_WARM=sound skips the frame)
CS_WARM <- Sys.getenv("CS_WARM", "all")
warm_one <- function(col, srcs, kind) { snd <- col == "clip"; v <- OBS[[col]]
  ok <- !is.na(v) & nzchar(v) & OBS$role %in% "known" & OBS$split %in% "test" & OBS$source %in% srcs & (!snd | !is.na(OBS$s_item))
  ok[ok] <- file.exists(file.path(APP, "www", v[ok])); if (!any(ok)) return(invisible(NULL)); o <- OBS[which(ok)[1]]; f <- file.path(APP, "www", o[[col]])
  t <- system.time(r <- try(cs_infer(f, tools::file_ext(f), lat = if (snd) o$lat else NA, lon = if (snd) o$lon else NA,
                                     month = if (snd) suppressWarnings(as.integer(substr(o$date, 6, 7))) else NA, kind = kind), silent = TRUE))[["elapsed"]]
  message(sprintf("warm-up: one %s answered in %.1f s%s", if (snd) "recording" else "camera frame", t, if (inherits(r, "try-error") || !is.null(r$err)) " (no answer)" else ""))
  rm(r); invisible(gc(verbose = FALSE)); invisible(NULL) }
if (live_ok && NROW(OBS) > 0 && CS_WARM != "0") {
  if (isTRUE(live_have[["sound"]])) warm_one("clip", c("xeno-canto", "inaturalist"), "photo")
  if (CS_WARM == "all" && isTRUE(live_have[["camera"]])) later::later(function() warm_one("thumb", c("ena24", "kruger"), "camera"), 3) }

## Okabe-Ito colours (safe for the common colour-vision differences); text stays near black on white for contrast
VERDICT_COL <- c(known = "#0072B2", ambiguous = "#E69F00", unfamiliar = "#D55E00", noise = "#555555")
VERDICT_TXT <- c(known = "Known species", ambiguous = "Ambiguous: more than one known species fits", unfamiliar = "Unfamiliar: no known species fits", noise = "Noise or false trigger")
## success green darkened so its text and buttons meet WCAG AA (6.7:1 on white; the default green measured 4.48, logs/a11y_checks_before.csv)
## link blue darkened so links keep a clear margin over AA on the light grey boxes too (6.7:1 there, 7.4:1 on white; the primary blue measured 4.71 on grey)
theme <- bs_theme(version = 5, bg = "#FFFFFF", fg = "#1A1A1A", primary = "#0072B2", secondary = "#555555", success = "#00694D", "link-color" = "#005A8C", base_font = font_collection("system-ui", "Segoe UI", "Roboto", "Arial"), "font-size-base" = "1rem")
## badge text: white where it reaches 4.5:1 on the verdict colour (known 5.2, noise 7.5), black on the two light ones (ambiguous 9.3, unfamiliar 5.4)
VERDICT_INK <- c(known = "#FFFFFF", ambiguous = "#000000", unfamiliar = "#000000", noise = "#FFFFFF")
badge <- function(v) span(class = "badge", style = sprintf("background:%s;color:%s;font-size:0.95rem", VERDICT_COL[[v]], VERDICT_INK[[v]]), VERDICT_TXT[[v]])
src_note <- function(...) div(class = "text-muted small mt-2", ...)
## the credit beside every recording, photo and frame shown: the rights holder, a link to the licence, what was changed and the source page
## (CC 4.0 section 3(a)(1): credit, the licence's link, changes marked; CDLA-Permissive 1.0 section 3.1: the licence named and linked, the provider's credit kept)
CHANGED <- c(clip = "Clip cut from the original recording; spectrogram drawn from the clip.", pic = "Picture resized from the original.", spec = "Spectrogram drawn from a clip cut from the original recording.")
credit <- function(o, what) { if (is.null(o) || !NROW(o)) return(NULL); nm <- fifelse(is.na(o$licence_name), o$licence, o$licence_name)
  lic <- if (!is.na(o$licence_url)) tags$a(href = o$licence_url, target = "_blank", nm) else nm
  src_note(o$rightsholder, " (", lic, "). ", CHANGED[[what]], " ", if (!is.na(o$page_url)) tags$a(href = o$page_url, target = "_blank", "Source page")) }
have <- function(x) !is.null(x) && nrow(x) > 0
## readable names for the camera archives' run-together codes (display only: scoring, saved answers and the batch file keep the archives' own labels)
NICE <- c(zebraburchells = "Burchell's zebra", hyenaspotted = "Spotted hyena", birdother = "Other bird", wildebeestblue = "Blue wildebeest", dikdik = "Dik-dik",
          duikercommongrey = "Common duiker", lionfemale = "Lion (female)", wilddog = "African wild dog", jackalsidestriped = "Side-striped jackal", harespring = "Springhare",
          rabbitredrock = "Red rock hare", jackalblackbacked = "Black-backed jackal", birdsofprey = "Bird of prey", genetcommonsmallspotted = "Small-spotted genet",
          monkeyvervet = "Vervet monkey", aardvarkantbear = "Aardvark", duikerrednatal = "Red duiker", foxbateared = "Bat-eared fox", wildcat = "African wildcat",
          roan = "Roan antelope", elephant = "African elephant", buffalo = "African buffalo", baboon = "Chacma baboon", kudu = "Greater kudu", civet = "African civet",
          porcupine = "Cape porcupine", reedbuck = "Southern reedbuck", crocodile = "Nile crocodile", White_Tailed_Deer = "White-tailed deer", empty = "Empty frame", human = "Person")
nice <- function(x) { x <- as.character(x); i <- !is.na(x) & x %in% names(NICE); x[i] <- unname(NICE[x[i]])
  j <- !is.na(x) & grepl("^[a-z]", x); x[j] <- paste0(toupper(substr(x[j], 1, 1)), substring(x[j], 2)); x }
nice_txt <- function(s) { for (k in setdiff(names(NICE), c("empty", "human"))) s <- gsub(sprintf("\\b%s\\b", k), NICE[[k]], s, perl = TRUE); s }   # plain words such as "empty" stay as written inside sentences
## the plausible list: the most probable few by name, then a count of the rest
plaus_line <- function(v, k = 6) { v <- nice(v); if (length(v) <= k) paste(v, collapse = ", ") else sprintf("%s and %d more", paste(v[1:k], collapse = ", "), length(v) - k) }
if (!is.null(OBS)) OBS[, `:=`(top = nice(top), label = nice(label), reason1 = nice_txt(reason1), reason2 = nice_txt(reason2), reason3 = nice_txt(reason3))]
empty_note <- function(what) div(class = "alert alert-secondary", sprintf("%s appear here once the pipeline has written them (R/cs_bundle.R).", what))

ui <- page_navbar(
  title = "Canopy Sentinel", theme = theme, fillable = FALSE, lang = "en", id = "cs_nav",
  ## the Ask panel's floating answer box: seen on every tab, so a judge reads the answer while the app shows the tab that holds its evidence
  footer = if (exists("ask_float_ui")) ask_float_ui(),
  header = tags$head(tags$meta(name = "viewport", content = "width=device-width, initial-scale=1"),
    ## keyboard focus: a 3 px dark amber ring (6.0:1 on white, past the 3:1 WCAG asks) on every control, on the Browse button when its hidden file box has focus, on a searchable list's box, and round a sound player while any of its own buttons has focus
    tags$style(HTML("a:focus, button:focus, input:focus, select:focus, textarea:focus, summary:focus, [tabindex]:focus, .btn-file:focus-within, .selectize-input.focus, audio:focus, audio:focus-within, video:focus, video:focus-within { outline: 3px solid #9A4F00 !important; outline-offset: 2px; }
                     .card { margin-bottom: 1rem; } .tbl-wrap { overflow-x: auto; } img.thumb { max-width: 100%; height: auto; border-radius: 4px; }
                     .leaflet-container .leaflet-control-attribution a { color: #005A80; }")),
    ## screen readers: the typing box of a searchable list takes its list's label, and the file box says what it holds
    tags$script(HTML("$(document).on('shiny:connected shiny:value shiny:inputchanged', function(){ setTimeout(function(){
      document.querySelectorAll('select.selectized').forEach(function(s){ var l=document.querySelector('label[for=\"'+s.id+'\"]'); var i=document.getElementById(s.id+'-selectized'); if(i && l && !i.getAttribute('aria-label')) i.setAttribute('aria-label', l.textContent.trim()); });
      document.querySelectorAll('.shiny-input-container input[type=text][readonly]').forEach(function(i){ if(!i.getAttribute('aria-label')) i.setAttribute('aria-label', 'Name of the chosen file'); }); }, 50); });")), tags$script(src = "pick.js")),
  nav_panel("Analyse",
    layout_columns(col_widths = c(12, 12), fill = FALSE,
      card(card_header("Drop a recording or a photo"),
        layout_columns(col_widths = c(6, 6), fill = FALSE,
          div(fileInput("up", "Sound (MP3, WAV, M4A, FLAC, OGG) or picture (JPEG, PNG)", accept = c(".mp3", ".wav", ".m4a", ".flac", ".ogg", ".jpg", ".jpeg", ".png")),
              radioButtons("kind", "If a picture: what kind", c("Field photo" = "photo", "Camera-trap frame" = "camera"), selected = "camera", inline = TRUE),
              numericInput("lat", "Latitude (optional)", NA, -90, 90, 0.0001), numericInput("lon", "Longitude (optional)", NA, -180, 180, 0.0001),
              selectInput("month", "Month (optional)", c("not given" = "", setNames(1:12, month.name)), selectize = FALSE), actionButton("go", "Analyse", class = "btn-primary"),
              div(class = "mt-3", p(class = "small mb-1", "No file to hand? Try a real one from the test split:"),
                  actionButton("demo_snd", "A real bird recording"), actionButton("demo_cam", "A real camera-trap frame"))),
          div(uiOutput("answer")))),
      uiOutput("spec_card"),
      card(card_header("How the answer is reached"),
        p("The sound and the photo are each scored against the 40 known species. Where a place and month are given, a habitat model adds how plausible each species is there. The three are joined by the rule that scored best on validation (weighted log-linear pooling), and Dempster's rule measures how much they disagree. A conformal gate keeps the species that stay plausible at 95% coverage. A species is named only when it stays plausible and its calibrated probability clears the level at which names were right 90% of the time; otherwise the answer is ambiguous, and when no species stays plausible it is unfamiliar. A separate detector catches rain, wind, engines and empty frames."),
        uiOutput("live_note")))),
  nav_panel("Ask", ask_ui()),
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
  nav_panel("Discoveries",
    div(class = "alert alert-secondary", "The Uncharted Signal. Each entry below is a potential discovery, not a confirmed new species. It was found without any name; the archives' names were read only afterwards, to check it."),
    radioButtons("dis_mod", "Kind of evidence", c("Sounds" = "sound", "Field photos" = "photo", "Camera frames" = "camera"), inline = TRUE),
    layout_columns(col_widths = c(7, 5), fill = FALSE,
      card(card_header("Unknown signatures, grouped without names"), plotlyOutput("dis_plot", height = "440px"),
           src_note("Each point is an observation the gate called unfamiliar, placed by its features. Click a point to open its entry. Grey points are possible variants of a known species or not yet grouped.")),
      card(card_header("The entry and its evidence"), selectInput("dis_id", "Registry entry", choices = NULL, selectize = FALSE, width = "100%"), uiOutput("dis_view"),
           radioButtons("dis_dec", "Expert decision", c("Worth a field visit" = "visit", "A known species after all" = "known", "Artefact or mixed" = "reject")),
           textInput("dis_note", "Note (optional)"), actionButton("dis_save", "Save decision", class = "btn-primary"), uiOutput("dis_saved"))),
    card(card_header("Unknown signature registry, by priority"), uiOutput("dis_none"), div(class = "tbl-wrap", tableOutput("dis_tab")),
         div(downloadButton("dis_csv", "Download the registry (CSV)"), downloadButton("dis_rep", "Download the investigation report")),
         src_note("Priority is the mean of three percentile ranks with equal weights: novelty, recurrence (distinct recordists or sites) and reliability (bootstrap stability times median quality). Ranks are across all kinds of evidence.")),
    layout_columns(col_widths = c(6, 6), fill = FALSE,
      card(card_header("Before and after the update (test split, read once for each version)"), div(class = "tbl-wrap", tableOutput("dis_met"))),
      card(card_header("How far each item sits from its nearest known species"), plotlyOutput("dis_hist", height = "340px"),
           src_note("Distance over that species' own radius. Items left of the cut are possible variants of a known species; the rest are unknown candidates. The cut was set on the validation and calibration splits alone."))),
    accordion(open = FALSE, accordion_panel("Automated investigation report", uiOutput("dis_report")))),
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
  ask_server(input, output, session)
  ## ------------------------------------------------ live analysis
  job <- reactiveVal(NULL)
  observeEvent(input$go, { req(input$up)
    job(list(f = input$up$datapath, name = input$up$name, kind = input$kind, lat = input$lat, lon = input$lon, month = suppressWarnings(as.integer(input$month)), ex = NULL)) })
  ## a new file starts with no place and no month, so the last file's place never leaks into the next answer
  observeEvent(input$up, { updateNumericInput(session, "lat", value = NA); updateNumericInput(session, "lon", value = NA); updateSelectInput(session, "month", selected = "") }, ignoreInit = TRUE)
  ## a real item from the bundle for a first answer without a file of one's own: a known-species recording (with its place and month) or camera frame from the test split; its archive name is shown after the answer
  demo <- function(snd) { if (!have(OBS)) return(NULL); col <- if (snd) "clip" else "thumb"
    x <- OBS[!is.na(OBS[[col]]) & nzchar(OBS[[col]]) & role == "known" & split == "test"]
    x <- if (snd) x[source %in% c("xeno-canto", "inaturalist") & !is.na(s_item)] else x[source %in% c("ena24", "kruger")]
    x <- x[file.exists(file.path(APP, "www", x[[col]]))]; if (!nrow(x)) return(NULL); o <- x[sample.int(.N, 1)]
    list(f = file.path(APP, "www", o[[col]]), name = basename(o[[col]]), kind = if (snd) "photo" else "camera", lat = if (snd) o$lat else NA, lon = if (snd) o$lon else NA,
         month = if (snd) suppressWarnings(as.integer(substr(o$date, 6, 7))) else NA, ex = o) }
  observeEvent(input$demo_snd, job(demo(TRUE) %||% list(err = "No example recording is in this build.")))
  observeEvent(input$demo_cam, job(demo(FALSE) %||% list(err = "No example camera frame is in this build.")))
  ## the page opens on an answer already shown: one real test-split recording with its place and month, so a judge sees a result before touching anything
  isolate(job(demo(TRUE)))
  res <- reactive({ j <- job(); req(j); if (!is.null(j$err)) return(list(err = j$err))
    f <- j$f; ext <- tolower(tools::file_ext(j$name))
    if (!live_ok) return(list(err = "The live models are not in this build yet."))
    need <- if (ext %in% c("jpg", "jpeg", "png")) j$kind else "sound"
    if (!isTRUE(live_have[[need]])) return(list(err = sprintf("The %s model is not in this build yet; loaded now: %s.", LIVE_NAME[[need]], paste(LIVE_NAME[names(live_have)[live_have]], collapse = ", "))))
    t0 <- Sys.time(); out <- tryCatch(cs_infer(f, ext, lat = j$lat, lon = j$lon, month = j$month, kind = j$kind), error = function(e) list(err = conditionMessage(e)))
    ## torch's tensors are freed only when R collects them, and R does not count their size: collect once the answer is on screen (no one waits for it), so memory falls back between answers
    session$onFlushed(function() invisible(gc(verbose = FALSE)), once = TRUE)
    out$secs <- as.numeric(difftime(Sys.time(), t0, units = "secs")); out$ex <- j$ex
    ## audit trail: every live answer is kept with the model version, the file's MD5 and the time
    if (is.null(out$err)) { pf <- file.path(RV, "predictions.csv")
      try(fwrite(data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), file = j$name, md5 = out$md5, kind = need, verdict = out$verdict, answer = out$top,
                            p_top = round(out$p_top, 4), model = out$model, seconds = round(out$secs, 2)), pf, append = file.exists(pf)), silent = TRUE) }
    out })
  ## under the answer: for a picture, the picture with the animal finder's box drawn where the model looked; for a sound, its spectrogram
  output$spec_card <- renderUI({ r <- res(); req(is.null(r$err))
    if (!is.null(r$pic) && file.exists(r$pic)) {
      im <- magick::image_scale(magick::image_read(r$pic)[1], "1100x"); uri <- paste0("data:image/jpeg;base64,", jsonlite::base64_enc(magick::image_write(im, format = "jpeg", quality = 82)))
      bx <- r$box; ov <- if (!is.null(bx)) { v <- pmin(pmax(bx$rel, 0), 1) * 100
        div(style = sprintf("position:absolute;left:%.2f%%;top:%.2f%%;width:%.2f%%;height:%.2f%%;border:3px solid #F28C28;border-radius:2px", v[1], v[2], v[3] - v[1], v[4] - v[2])) }
      return(card(card_header("What the model looked at"),
        div(style = "position:relative;max-width:900px", tags$img(src = uri, alt = "The picture, with the animal finder's box where the model looked", style = "width:100%;height:auto;display:block"), ov),
        src_note(if (!is.null(bx)) sprintf("Orange box: the animal finder's best box (%s, score %.2f); the cut-out around it is read %s.", bx$cls, bx$score,
                                           if (identical(bx$mode, "both")) "beside the whole picture" else "in place of the whole picture")
                 else "The animal finder boxed no animal, person or vehicle at its threshold, so the whole picture is read."))) }
    req(!is.null(r$spec), file.exists(r$spec))
    uri <- paste0("data:image/png;base64,", jsonlite::base64_enc(readBin(r$spec, "raw", file.info(r$spec)$size)))
    ## the recording itself, playable above its spectrogram (her word, 20 Dec 2026: "there is no play button in ... what the model heard")
    j <- job(); au <- NULL
    if (!is.null(j$f) && file.exists(j$f) && isTRUE(file.info(j$f)$size <= 15e6)) {
      mt <- switch(tolower(tools::file_ext(j$name %||% j$f)), wav = "audio/wav", m4a = "audio/mp4", flac = "audio/flac", ogg = "audio/ogg", "audio/mpeg")
      au <- tags$audio(controls = NA, preload = "auto", style = "width:100%;margin-bottom:.5rem", `aria-label` = "Play the recording the model heard",
                       src = paste0("data:", mt, ";base64,", jsonlite::base64_enc(readBin(j$f, "raw", file.info(j$f)$size)))) }
    card(card_header("What the model heard"), au, tags$img(src = uri, alt = "Spectrogram of the uploaded recording with call events boxed", style = "width:100%;height:auto"),
      src_note("Log-mel spectrogram of the upload; orange boxes are the call events the detector found.")) })
  output$answer <- renderUI({
    r <- res(); if (!is.null(r$err)) return(div(class = "alert alert-warning", r$err))
    tagList(badge(r$verdict), h4(class = "mt-3", if (r$verdict %in% c("known", "ambiguous")) nice(r$top) else ""),
      if (length(r$plausible)) p("Species still plausible, most probable first: ", plaus_line(r$plausible)),
      tags$ul(lapply(nice_txt(r$reasons), tags$li)),
      if (!is.null(r$ex)) div(class = "alert alert-light mt-2", sprintf("This example is %s from the test split, which no model learned from. The archive names it %s. ", r$ex$obs_id, fifelse(is.na(r$ex$label), "nothing", r$ex$label)),
                              credit(r$ex, if (r$ex$source %in% c("ena24", "kruger")) "pic" else "clip")),
      src_note(sprintf("Answered in %.1f s on this server. Model: %s. File MD5 %s.", r$secs, r$model, r$md5)))
  })
  output$live_note <- renderUI(if (live_ok) src_note(sprintf("Live models in this build: %s.", paste(LIVE_NAME[names(live_have)[live_have]], collapse = ", "))) else src_note("The live models are not in this build yet; the results in the other tabs come from the full pipeline."))

  ## ------------------------------------------------ species table
  sp_sel <- reactive({ if (!have(OBS)) return(NULL); x <- OBS
    if (nzchar(input$sp_src)) x <- x[source == input$sp_src]; if (nzchar(input$sp_ver)) x <- x[verdict == input$sp_ver]; x[is.na(p_top) | p_top >= input$sp_conf] })
  ## a threatened species' record keeps its rounding note in the download too (R/cs_protect.R, docs/SENSITIVE_SPECIES.md)
  sel_cols <- function(x) x[, intersect(c("obs_id", "source", "split", "verdict", "top", "p_top", "n_plausible", "lat", "lon", "iucn", "sensitive", "dataGeneralizations", "informationWithheld", "coordinateUncertaintyInMeters", "precisionDataProvided", "sensitiveDateForReview", "date", "country", "queue", "reason1", "reason2", "reason3", "rightsholder", "licence", "licence_url", "page_url"), names(x)), with = FALSE]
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
                          popup = ~sprintf("<b>%s</b><br>%s<br>%s%s%s", htmltools::htmlEscape(fifelse(is.na(top), "", top)), htmltools::htmlEscape(VERDICT_TXT[verdict]), htmltools::htmlEscape(obs_id),
                                           fifelse(sensitive %in% "Y", sprintf("<br>Place rounded to a %s-degree square to protect a threatened species", sub(" degree latitude.*", "", precisionDataProvided)), ""),
                                           fifelse(is.na(page_url), "", sprintf("<br><a href='%s' target='_blank'>source page</a>", page_url)))) |>
      addLegend("bottomright", colors = unname(VERDICT_COL), labels = unname(VERDICT_TXT), opacity = 1)
    y <- x[!is.na(cluster) & cluster > 0]
    if (isTRUE(input$map_clu) && nrow(y)) { cp <- c("#000000", "#FF8888", "#888800", "#F0E442", "#00CCDD", "#0072B2", "#000077", "#AA0000"); grp <- c(grp, "Unfamiliar clusters")   # every pair of fills apart for normal sight (24.6) and under protan, deutan and tritan simulation (13 or more; the Okabe-Ito eight measured 7.6 under deutan)
      m <- m |> addCircleMarkers(data = y, lng = ~lon, lat = ~lat, radius = 7, weight = 2, color = "#000000", fillOpacity = 0.9, fillColor = cp[(y$cluster - 1) %% length(cp) + 1], group = "Unfamiliar clusters",
                                 popup = ~sprintf("Unfamiliar, cluster %s<br>%s", cluster, htmltools::htmlEscape(obs_id))) }
    m |> addLayersControl(overlayGroups = grp, options = layersControlOptions(collapsed = TRUE)) })

  ## ------------------------------------------------ sounds
  observe({ if (have(OBS)) { s <- OBS[!is.na(clip) & nzchar(clip)]; updateSelectizeInput(session, "snd", choices = setNames(s$obs_id, sprintf("%s | %s | %s", s$obs_id, fifelse(is.na(s$top), "", s$top), s$verdict)), server = TRUE) } })
  output$snd_meta <- renderUI({ req(input$snd); o <- OBS[obs_id == input$snd]
    tagList(badge(o$verdict), p(class = "mt-2", if (!is.na(o$top)) o$top), p(sprintf("%s, %s", fifelse(is.na(o$date), "date not given", o$date), fifelse(is.na(o$country), "", o$country))),
            credit(o, "clip")) })
  output$snd_view <- renderUI({ req(input$snd); o <- OBS[obs_id == input$snd]
    tagList(if (!is.na(o$spec)) tags$img(src = o$spec, class = "thumb", alt = "Spectrogram with call-event boxes"), tags$audio(src = o$clip, controls = NA, style = "width:100%"),
            src_note("Boxes mark call events found by the CFAR detector on frame energy.")) })

  ## ------------------------------------------------ camera traps
  observe({ if (have(OBS)) { x <- OBS[source %in% c("ena24", "kruger") & !is.na(thumb)]
    if (isTruthy(input$cam_dn)) x <- x[day_night == input$cam_dn]; if (isTruthy(input$cam_ver)) x <- x[verdict == input$cam_ver]
    updateSelectizeInput(session, "cam", choices = setNames(x$obs_id, sprintf("%s | %s | %s", x$obs_id, fifelse(is.na(x$top), "", x$top), x$verdict)), server = TRUE) } })
  output$cam_view <- renderUI({ req(input$cam); o <- OBS[obs_id == input$cam]
    tagList(layout_columns(col_widths = c(6, 6), fill = FALSE, tags$img(src = o$thumb, class = "thumb", alt = "Camera-trap frame"),
              if (!is.na(o$cam_heat)) tags$img(src = o$cam_heat, class = "thumb", alt = "Region the model relied on")),
            badge(o$verdict), p(class = "mt-2", if (!is.na(o$top)) sprintf("%s (confidence %.2f)", o$top, o$p_top)), credit(o, "pic")) })

  ## ------------------------------------------------ unfamiliar clusters and the expert loop
  observe({ if (have(CLU)) updateSelectInput(session, "clu", choices = setNames(CLU$cluster, sprintf("Cluster %s (%s observations)", CLU$cluster, CLU$size))) })
  ## too many clusters for a colour each: the chosen cluster against the others and the unclustered, as on the discoveries map
  output$clu_plot <- renderPlotly({ if (!have(OBS) || !"ux" %in% names(OBS)) return(NULL); x <- OBS[!is.na(ux)]
    sel <- if (isTruthy(input$clu)) suppressWarnings(as.integer(input$clu)) else NA_integer_; lv <- c("Not in a cluster", "Other clusters", "Chosen cluster")
    x[, grp := factor(fifelse(is.na(cluster) | cluster <= 0, lv[1], fifelse(!is.na(sel) & cluster == sel, lv[3], lv[2])), levels = lv)]
    plot_ly(x, x = ~ux, y = ~uy, color = ~grp, colors = setNames(c("#BBBBBB", "#0072B2", "#D55E00"), lv), text = ~sprintf("%s, cluster %s", obs_id, fifelse(is.na(cluster) | cluster <= 0, "none", as.character(cluster))),
            hoverinfo = "text", type = "scatter", mode = "markers", marker = list(size = 7)) |>
      layout(xaxis = list(title = ""), yaxis = list(title = ""), showlegend = TRUE, legend = list(orientation = "h", y = 1.08)) })
  output$clu_view <- renderUI({ req(input$clu); c0 <- CLU[cluster == as.integer(input$clu)]
    ex <- OBS[cluster == as.integer(input$clu)][order(-queue)][seq_len(min(.N, 3))]
    tagList(p(sprintf("%s observations; nearest known species %s.", c0$size, c0$nearest_known)),
            lapply(seq_len(nrow(ex)), function(i) div(if (src_ok(ex$clip[i])) tags$audio(src = ex$clip[i], controls = NA, style = "width:100%", `aria-label` = sprintf("Recording %s", ex$obs_id[i])),
                                                      media_pic(ex[i], ex$obs_id[i])))) })
  saved <- reactiveVal(NULL)
  observeEvent(input$clu_save, { req(input$clu)
    rec <- data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), cluster = as.integer(input$clu), decision = input$clu_dec, name = trimws(input$clu_name))
    f <- file.path(RV, "cluster_decisions.csv"); fwrite(rec, f, append = file.exists(f)); saved(rec) })
  output$clu_saved <- renderUI({ s <- saved(); if (is.null(s)) return(NULL)
    src_note(sprintf("Saved: cluster %s, %s%s. The queue now ranks this cluster's observations %s.", s$cluster, s$decision, if (nzchar(s$name)) paste0(" as ", s$name) else "",
                     if (s$decision == "reject") "lower" else "as reviewed")) })
  ## the expert's decisions feed the queue: a reviewed cluster leaves the queue, a rejected one is pushed down
  decisions <- reactive({ saved(); f <- file.path(RV, "cluster_decisions.csv"); if (file.exists(f)) fread(f)[, .SD[.N], by = cluster] else NULL })

  ## ------------------------------------------------ discoveries (the 12th-hour registry): focus on one entry, the rest as context
  KIND_WORD <- c(sound = "sounds", photo = "field photos", camera = "camera frames")
  dis_cut <- function(m) { if (!have(DMET)) return(NA_real_); v <- DMET[grepl(sprintf("^%s: variant cut", m), metric), est]; if (length(v)) v[1] else NA_real_ }
  reg_of <- reactive({ if (!have(REG)) return(NULL); req(input$dis_mod); REG[modality == input$dis_mod][order(rank)] })
  observe({ r <- reg_of(); updateSelectInput(session, "dis_id", choices = if (is.null(r) || !nrow(r)) character(0) else setNames(r$id, sprintf("%s, priority rank %d (%d members)", r$id, r$rank, r$members))) })
  observeEvent(event_data("plotly_click", source = "dis"), { ev <- event_data("plotly_click", source = "dis"); id <- ev$customdata
    if (length(id) && !is.na(id[1]) && nzchar(id[1])) updateSelectInput(session, "dis_id", selected = id[1]) })
  output$dis_plot <- renderPlotly({ if (!have(DIS)) return(NULL); x <- DIS[modality == input$dis_mod & !is.na(ux)]; if (!nrow(x)) return(NULL)
    sel <- if (is.null(input$dis_id)) "" else input$dis_id; lv <- c("Not grouped", "Possible variant of a known species", "Other registry entries", "Selected entry")
    x[, grp := factor(fcase(!is.na(reg) & reg == sel, lv[4], !is.na(reg), lv[3], variant %in% TRUE, lv[2], default = lv[1]), levels = lv)]
    x[, tip := sprintf("%s<br>%s<br>Nearest known species: %s (%.2f of its radius)", obs_id, fifelse(is.na(reg), how, reg), nice(near), ratio)]
    plot_ly(x, x = ~ux, y = ~uy, color = ~grp, colors = setNames(c("#3A3A3A", "#BBBBBB", "#0072B2", "#D55E00"), lv), symbol = ~grp, symbols = setNames(c("x", "triangle-up", "circle", "circle"), lv),
            customdata = ~reg, text = ~tip, hoverinfo = "text", type = "scatter", mode = "markers", source = "dis", marker = list(size = 9, line = list(color = "#FFFFFF", width = 1))) |>
      layout(xaxis = list(title = "", showticklabels = FALSE, zeroline = FALSE, showgrid = FALSE), yaxis = list(title = "", showticklabels = FALSE, zeroline = FALSE, showgrid = FALSE),
             legend = list(orientation = "h", y = -0.08, traceorder = "reversed")) |> event_register("plotly_click") })
  output$dis_view <- renderUI({ if (!have(REG)) return(empty_note("Registry entries")); req(input$dis_id); e <- REG[id == input$dis_id]; req(nrow(e) == 1)
    k <- if (have(DCHK)) DCHK[id == input$dis_id] else NULL; ex <- strsplit(as.character(e$exemplars), " ", fixed = TRUE)[[1]]; o <- if (have(OBS)) OBS[match(ex, obs_id)] else NULL
    tagList(p(tags$b(e$id), sprintf(", priority rank %d of %d: %s.", e$rank, nrow(REG), e$status)),
      tags$ul(tags$li(sprintf("Novelty %.3f (median of 1 minus the novelty p-value). The nearest known species, %s, is %.2f times its own radius away.", e$novelty, nice(e$nearest_known), e$nearest_ratio)),
              tags$li(sprintf("Recurrence: %d members from %d recordists or sites, %d regions and %d months.", e$members, e$recordists, e$regions, e$months)),
              tags$li(sprintf("Reliability %.3f: stability %.2f over bootstrap refits, median quality %.2f, median membership %.2f.", e$reliability, e$stability, e$quality, e$membership)),
              if (isTRUE(e$cross_n > 0)) tags$li(cross_line(e)),
              if (!is.null(k) && nrow(k)) tags$li(sprintf("Checked afterwards against the archives' names, never used to find it: %.0f%% of its %d founding members carry one name, %s.", 100 * k$purity[1], k$n[1], nice(k$maj[1])))),
      p(class = "mb-1", "Most typical members:"),
      lapply(seq_along(ex), function(i) { oi <- if (!is.null(o)) o[i] else NULL
        div(class = "mb-2", div(class = "small", ex[i]),
            if (!is.null(oi) && src_ok(oi$clip)) tags$audio(src = oi$clip, controls = NA, style = "width:100%", `aria-label` = sprintf("Recording %s", ex[i])),
            if (!is.null(oi)) media_pic(oi, ex[i])) })) })
  dsaved <- reactiveVal(NULL)
  observeEvent(input$dis_save, { req(input$dis_id)
    rec <- data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), entry = input$dis_id, decision = input$dis_dec, note = trimws(input$dis_note))
    f <- file.path(RV, "discovery_decisions.csv"); fwrite(rec, f, append = file.exists(f)); dsaved(rec) })
  output$dis_saved <- renderUI({ s <- dsaved(); if (is.null(s)) return(NULL)
    src_note(sprintf("Saved: %s, %s.", s$entry, c(visit = "worth a field visit", known = "a known species after all", reject = "artefact or mixed")[[s$decision]])) })
  output$dis_none <- renderUI({ if (!have(REG)) return(empty_note("Registry entries")); r <- reg_of(); if (!nrow(r)) src_note(sprintf("No registry entry among the %s yet: every unfamiliar item here is a possible variant or stands alone.", KIND_WORD[[input$dis_mod]])) })
  output$dis_tab <- renderTable({ r <- reg_of(); if (is.null(r) || !nrow(r)) return(NULL)
    r[, .(rank, id, `found in batch` = found_in, members, recordists, regions, months, novelty = sprintf("%.3f", novelty), reliability = sprintf("%.3f", reliability), priority = sprintf("%.3f", priority),
          `nearest known species` = sprintf("%s (%.2f of its radius)", nice(nearest_known), nearest_ratio))] }, striped = TRUE, na = "")
  output$dis_met <- renderTable({ if (!have(DMET)) return(NULL)
    fv <- function(est) fifelse(is.na(est), "", fifelse(abs(est - round(est)) < 1e-9 & abs(est) > 1, sprintf("%.0f", est), sprintf("%.3f", est))); yn <- function(p) fifelse(is.na(p), "", fifelse(p, "yes", "no"))
    if (!have(DMET1)) return(DMET[, .(measure = metric, value = fv(est), bar, met = yn(pass), n)])
    j <- match(DMET$metric, DMET1$metric)
    DMET[, .(measure = metric, `version 1` = fv(DMET1$est[j]), `version 2` = fv(est), bar, `met, v1` = yn(DMET1$pass[j]), `met, v2` = yn(pass), n)] }, striped = TRUE, na = "")
  output$dis_hist <- renderPlotly({ if (!have(DIS)) return(NULL); x <- DIS[modality == input$dis_mod & is.finite(ratio)]; if (!nrow(x)) return(NULL); ct <- dis_cut(input$dis_mod)
    lv <- c("Possible variant of a known species", "Unknown candidate"); x[, side := factor(fifelse(variant %in% TRUE, lv[1], lv[2]), levels = lv)]
    p <- plot_ly(x, x = ~ratio, color = ~side, colors = setNames(c("#0072B2", "#D55E00"), lv), type = "histogram", xbins = list(start = 0, end = ceiling(max(x$ratio) * 10) / 10 + 0.05, size = 0.05),
                 marker = list(line = list(color = "#FFFFFF", width = 1)), hovertemplate = "%{y} items<extra></extra>") |>
      layout(barmode = "overlay", xaxis = list(title = "Distance to the nearest known species, over its radius"), yaxis = list(title = "Items"), legend = list(orientation = "h", y = -0.3))
    if (is.finite(ct)) p <- p |> layout(shapes = list(list(type = "line", x0 = ct, x1 = ct, y0 = 0, y1 = 1, yref = "paper", line = list(color = "#1A1A1A", dash = "dash"))),
                                        annotations = list(list(x = ct, y = 1, yref = "paper", text = sprintf("cut %.2f", ct), showarrow = FALSE, xanchor = "left", yanchor = "bottom")))
    p })
  output$dis_csv <- downloadHandler(filename = function() sprintf("canopy_sentinel_unknown_registry_%s.csv", format(Sys.Date())), content = function(f) fwrite(REG, f))
  output$dis_rep <- downloadHandler(filename = function() sprintf("canopy_sentinel_investigation_report_%s.md", format(Sys.Date())), content = function(f) file.copy(file.path(D, "INVESTIGATION_REPORT.md"), f))
  output$dis_report <- renderUI({ f <- file.path(D, "INVESTIGATION_REPORT.md"); if (!file.exists(f)) return(empty_note("The investigation report"))
    tryCatch(includeMarkdown(f), error = function(e) tags$pre(style = "white-space:pre-wrap", paste(readLines(f, encoding = "UTF-8"), collapse = "\n"))) })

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
  ## only a press of Check answers and saves a pick: the button's own first value as it appears (0, on opening the screen and after Next) is no press
  output$game_res <- renderUI({ n <- input$game_check; g <- isolate(gq()); if (is.null(n) || n < 1 || is.null(g) || is.null(isolate(input$game_pick))) return(NULL)
    f <- file.path(RV, "game_labels.csv"); fwrite(data.table(time = format(Sys.time()), obs_id = g$obs_id, pick = isolate(input$game_pick)), f, append = file.exists(f))
    ok <- identical(isolate(input$game_pick), g$answer_group)
    div(class = if (ok) "alert alert-success mt-2" else "alert alert-secondary mt-2", sprintf("%s The recordist named it %s (%s).", if (ok) "Right." else "Not quite.", g$answer, g$answer_group)) })

  ## ------------------------------------------------ evidence
  output$met_tab <- renderTable({ if (!have(MET)) return(NULL); MET[, .(quantity = metric, value = est, `95% CI` = fifelse(is.na(lo), "", sprintf("%.3f to %.3f", lo, hi)), bar, met = fifelse(is.na(pass), "", fifelse(pass, "yes", "no")), source)] }, striped = TRUE, na = "")
}

shinyApp(ui, server)
