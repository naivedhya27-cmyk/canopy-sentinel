## ask.R - the Ask tab of Canopy Sentinel: what is said in the Google Meet is heard; a question is answered on screen at once, a request to improve the model starts a real training run
## Use: source("D:/ootyhacks_lane/canopy-sentinel/app/ask.R") in app.R, o43_askbank.R and o44_askimprove.R
## Why: 20 Dec 2026, her word during the Ooty Hacks evaluation: the model hears the judges' questions in the Google Meet and answers them in
##   front of them; and when anyone says the model should be improved, it starts improving the model itself (not the wording of an answer).
##   Answers come from the project's own record (ask/qa_bank.csv, built by o43_askbank.R from docs/JUDGE_QA.md and the run sheet); when no
##   record fits, the local model on this laptop (Ollama) answers from the three closest records only. An improvement run refits the photo or
##   camera-trap head with more seeds than the live head (five, then ten; R/cs_heads.R fit ens=, files in ask/runs), judges it against the live head on the
##   validation split, and the app switches to it only when it does better; the test split is never read.
ASK_ENV <- environment()
ASK_DIR <- file.path(APP, "ask"); ASK_BANK_F <- file.path(ASK_DIR, "qa_bank.csv"); ASK_RUNS <- file.path(ASK_DIR, "runs")
ASK_REPO <- normalizePath(file.path(APP, ".."), winslash = "/", mustWork = FALSE); ASK_HEADS <- file.path(ASK_REPO, "R", "cs_heads.R")
ASK_OLLAMA <- Sys.getenv("CS_OLLAMA", "http://localhost:11434"); ASK_T <- as.numeric(Sys.getenv("CS_ASK_T", "4")); ASK_ENS <- 5L
## Adaption AI (adaptionlabs.ai), the tool the organiser made mandatory on 19 Dec 2026: with a key set (ADAPTION_API_KEY, or the file named by
## CS_ADAPTION_KEY_FILE), its hosted model writes the answer from the same records under the same number check; the local model otherwise, then the records alone
ASK_ADAPTION <- Sys.getenv("CS_ADAPTION_URL", "https://api.prod.adaptionlabs.ai/api/v1"); ASK_ADAPTION_MODEL <- Sys.getenv("CS_ADAPTION_MODEL", "gemma-4-31b-it")
## why Gemma (probe of 20 Dec 2026, R/o65 in the team's lane): qwen3.5-397b thinks before it answers and spent the whole 900-token budget thinking
## (status "incomplete", reasoning 900 of 900, no answer), with thinking switched off and at low effort alike; gemma-4-31b-it answers at once
local({ f <- Sys.getenv("CS_ADAPTION_KEY_FILE"); if (!nzchar(Sys.getenv("ADAPTION_API_KEY")) && nzchar(f) && file.exists(f)) Sys.setenv(ADAPTION_API_KEY = trimws(readLines(f, n = 1L, warn = FALSE))) })
ASK_IMP <- new.env(); ASK_IMP$run <- NULL; ASK_IMP$warm <- NULL
## every sentence heard and what the app did with it, kept on this laptop (ask/heard.csv) so a rehearsal's misses can be found and fixed
ASK_HEARD_F <- file.path(ASK_DIR, "heard.csv"); ASK_RELAY_F <- file.path(ASK_DIR, "relay.txt")
ask_heard <- function(via, q, did, out = "") invisible(try(data.table::fwrite(data.table::data.table(time = format(Sys.time(), "%H:%M:%S"), via = via, heard = trimws(q), did = did,
  out = substr(gsub("\\s+", " ", paste(out, collapse = " ")), 1, 300)), ASK_HEARD_F, append = file.exists(ASK_HEARD_F)), silent = TRUE))
ask_live_dir <- function() if (exists("LIVE", envir = ASK_ENV)) get("LIVE", envir = ASK_ENV) else file.path(APP, "models")
ASK_STOP <- c("the", "a", "an", "and", "or", "of", "to", "in", "on", "for", "is", "are", "was", "were", "be", "been", "it", "its", "this", "that",
  "these", "those", "with", "as", "at", "by", "from", "how", "what", "why", "when", "where", "which", "who", "whom", "do", "does", "did", "you",
  "your", "we", "our", "i", "me", "my", "can", "could", "would", "should", "will", "there", "their", "they", "them", "about", "into", "than",
  "then", "so", "if", "not", "no", "any", "all", "has", "have", "had", "much", "many", "more", "most", "very", "just", "also", "tell", "us",
  "please", "explain", "give", "say", "said", "sir", "madam", "maam", "okay", "ok", "yes", "like", "get", "got", "use", "used", "using",
  "project", "model", "system", "canopy", "sentinel", "app", "thing", "things", "kind", "way", "make", "made", "basically", "actually")
ASK_SYN <- list(
  leak = c("test", "tune", "split", "once"), overfit = c("test", "tune", "split"), cheat = c("test", "tune"),
  accura = c("macro", "f1", "accurate"), perform = c("macro", "f1"), metric = c("macro", "f1"), precision = c("macro", "f1"),
  unknown = c("unfamiliar", "held", "never", "seen"), unseen = c("unfamiliar", "held", "never"), novel = c("unfamiliar", "novelty"),
  rare = c("unfamiliar", "held"), discover = c("unfamiliar", "registry", "discovery"),
  fast = c("second", "cpu", "fast"), speed = c("second", "cpu", "fast"), latency = c("second", "cpu"), slow = c("second", "cpu"),
  hardware = c("cpu", "thread", "laptop"), offline = c("cpu", "laptop", "thread"), deploy = c("cpu", "laptop", "host"),
  cost = c("pay", "subscription"), price = c("pay", "subscription"), money = c("pay", "subscription"), business = c("pay", "subscription", "programme"),
  revenue = c("pay", "subscription"), customer = c("pay", "programme"), monetis = c("pay", "subscription"), monetiz = c("pay", "subscription"),
  india = c("western", "ghats", "strip"), nilgiri = c("western", "ghats", "strip"), ooty = c("western", "ghats"), ghat = c("western", "ghats"),
  trust = c("calibrated", "plausible", "trust"), confiden = c("calibrated", "plausible", "calibration"), reliab = c("calibrated", "trust"),
  calibrat = c("calibration", "calibrated"),
  dataset = c("records", "sources", "learn"), train = c("records", "sources", "learn"),
  limitation = c("work", "yet", "miss"), weakness = c("work", "yet", "weakest"), drawback = c("work", "yet", "miss"), fail = c("work", "miss"),
  future = c("next"), roadmap = c("next"), scale = c("next"),
  camera = c("camera", "frame", "trap"), trap = c("camera", "frame"), image = c("photo", "picture", "camera"), photo = c("photo", "picture"),
  picture = c("photo", "picture"), audio = c("sound", "recording"), song = c("sound", "recording"),
  noise = c("noise", "rain", "storm"), noisy = c("noise", "rain", "storm"), rain = c("noise", "rain"), wind = c("noise", "wind"),
  twelfth = c("12th", "hour", "mission", "registry"), mission = c("12th", "mission", "registry"), uncharted = c("12th", "registry", "unknown"),
  signal = c("12th", "registry", "signature"), registry = c("registry", "unknown", "entry"),
  expert = c("expert", "queue", "review"), queue = c("queue", "expert", "rank"), human = c("expert", "queue"),
  reproduc = c("rebuild", "log", "check"), verify = c("check", "rebuild", "log"),
  combin = c("join", "pool", "pooling"), fuse = c("join", "pool", "pooling"), fusion = c("join", "pool", "pooling"), merg = c("join", "pool"),
  multimodal = c("join", "pool", "sound", "photo"),
  disagree = c("disagree", "disagreement"), conflict = c("disagree", "disagreement"), softmax = c("softmax", "threshold"), threshold = c("softmax", "threshold", "gate"),
  cluster = c("cluster", "group"), trend = c("trend", "ecology", "monthly"), ecolog = c("ecology", "habitat", "trend"), habitat = c("habitat", "place", "month"),
  drift = c("time", "2022", "2023"))
## other ways a judge asks the same thing, matched as if they were part of the recorded question
ASK_ALIAS <- c(J1 = "what problem does it solve what is the purpose what is the idea who is it for overview summary",
  J2 = "which datasets what data sources what data did you train it on where does the data come from",
  J4 = "what happens with a species it has never seen or heard before unknown new unseen novel species",
  J19 = "limitations weaknesses drawbacks what are the limits where does it fail",
  J20 = "what next future work roadmap future plans what will you do next")
ask_words <- function(s) { w <- strsplit(tolower(gsub("[^A-Za-z0-9 ]+", " ", paste(s, collapse = " "))), "\\s+")[[1]]; w[nzchar(w) & !w %in% ASK_STOP] }
ask_stem <- function(w) { w <- sub("(ations|ation|ings|ing|ied|ies|ed|es|s)$", "", w); w[nchar(w) > 1] }
ask_tok <- function(s) ask_stem(ask_words(s))
ask_load <- function() {
  B <- data.table::fread(ASK_BANK_F, encoding = "UTF-8", colClasses = "character")
  al <- unname(ASK_ALIAS[B$id]); B$question_ix <- ifelse(is.na(al), B$question, paste(B$question, al)); B }
ask_index <- function(B) {
  docs <- lapply(seq_len(nrow(B)), function(i) c(rep(ask_tok(B$question_ix[i]), 2), ask_tok(B$answer[i])))
  list(docs = docs, dl = lengths(docs), avg = mean(lengths(docs)), N = length(docs), df = table(unlist(lapply(docs, unique)))) }
ask_score <- function(ix, q) {
  raw <- unique(ask_words(q)); base <- unique(ask_stem(raw)); if (!length(base)) return(list(score = rep(0, ix$N), base = base))
  keys <- names(ASK_SYN); ex <- unlist(lapply(raw, function(w) { k <- keys[startsWith(w, keys)]; if (length(k)) unlist(ASK_SYN[k]) }))
  extra <- setdiff(unique(ask_tok(ex)), base); terms <- c(base, extra); wt <- c(rep(1, length(base)), rep(0.6, length(extra)))
  idf <- vapply(terms, function(t) { n <- if (t %in% names(ix$df)) as.numeric(ix$df[[t]]) else 0; log(1 + (ix$N - n + 0.5) / (n + 0.5)) }, 0)
  sc <- vapply(seq_len(ix$N), function(i) { d <- ix$docs[[i]]; tf <- vapply(terms, function(t) sum(d == t), 0)
    sum(wt * idf * tf * 2.2 / (tf + 1.2 * (0.25 + 0.75 * ix$dl[i] / ix$avg))) }, 0)
  list(score = sc, base = base) }
ask_match <- function(B, q) {
  s <- ask_score(ask_index(B), q); o <- order(-s$score); top <- o[1]
  qov <- length(intersect(s$base, unique(ask_tok(B$question_ix[top]))))
  list(top = top, order = o, score = s$score[top], qov = qov, strong = s$score[top] >= ASK_T && qov >= 1) }
ask_models <- function() tryCatch({
  r <- httr2::req_perform(httr2::req_timeout(httr2::request(paste0(ASK_OLLAMA, "/api/tags")), 2))
  vapply(httr2::resp_body_json(r)$models, function(x) x$name, "") }, error = function(e) character())
ask_pick_model <- function(m) { p <- m[grepl("^qwen", m, ignore.case = TRUE)]; if (!length(p)) return(""); d <- p[grepl("^qwen-desk", p)]; if (length(d)) d[1] else p[1] }
## Adaption AI's request is sent with the key as a bearer token: from ADAPTION_API_KEY, or by a sender the team's own runner hands in
## (options(cs.adaption.perform = function(req) ...)), which adds the key from the team's key store for that one request, so the key never sits in
## this process's environment, in a file of the repository or in a log
ask_adaption_ready <- function() nzchar(Sys.getenv("ADAPTION_API_KEY")) || is.function(getOption("cs.adaption.perform"))
ask_adaption_send <- function(rq) { f <- getOption("cs.adaption.perform")
  ## Adaption's rate limit (HTTP 429, seen 20 Dec 2026 after 25 questions in a row) and a busy gateway are waited out: up to 5 tries,
  ## Retry-After when the reply gives one, else 2, 4, 8, 16 s
  rq <- httr2::req_retry(rq, max_tries = 5, is_transient = function(resp) httr2::resp_status(resp) %in% c(429L, 502L, 503L), backoff = function(i) min(2^i, 20))
  if (is.function(f)) f(rq) else httr2::req_perform(httr2::req_auth_bearer_token(rq, Sys.getenv("ADAPTION_API_KEY"))) }
## the writer of an answer: Adaption AI's hosted model when its key is set (on the public host too), else the local model on this laptop
ask_backend <- function() if (ask_adaption_ready()) list(url = ASK_ADAPTION, model = ASK_ADAPTION_MODEL, who = sprintf("Adaption AI's hosted model %s", ASK_ADAPTION_MODEL)) else {
  m <- ask_pick_model(ask_models()); list(url = ASK_OLLAMA, model = m, who = sprintf("Local model %s on this laptop", m)) }
## what every written answer may lean on: the facts, and the earlier exchanges of the conversation, so a follow-up is answered in their light (his word,
## 20 Dec 2026: "even the follow-up questions that are asked, it should have the knowledge of that also ... Should not be some dumb chatbot only")
ASK_FU_SYS <- paste("Earlier questions and answers of this conversation, when shown, come before the facts. When the new question follows on from them",
  "(it, that, why, what about, is that good, tell me more), answer it in their light and add what the facts say rather than repeating the earlier answer;",
  "otherwise answer the new question on its own. When asked why, give the reason the facts state; if they state none, say so in one sentence and give the closest fact.",
  "When asked whether a number is good, answer from a comparison the facts give, such as a target, a baseline or chance, and name that comparison.",
  "Compare two numbers only when the facts give both, and check which is larger before saying so (a time of 1.5 s is inside a 2 s limit; a score of 0.85",
  "is below a 0.90 target). Never call a number by another measure's name: an AUROC is not an accuracy.")
ASK_SYS <- paste("You answer a hackathon judge's question about Canopy Sentinel, a system that names wildlife species from sound recordings,",
  "photos and camera-trap frames, flags unfamiliar species and ranks them for an expert. Use only the facts given and the earlier answers shown.", ASK_FU_SYS,
  "Keep every number exactly as written. Answer in at most four short sentences of plain English, in the first person singular. If the facts do not answer",
  "the question, reply exactly: The record does not cover that; the presenter will answer.")
## hist: the earlier exchanges, oldest first, each list(q, a); hint: the question leans on the last answer ("why?", "is that good?")
ask_compose <- function(url, model, q, ctx, sys, hist = NULL, hint = FALSE) {
  past <- if (length(hist)) paste0("Earlier in this conversation, oldest first:\n", paste(vapply(hist, function(h) paste0("Q: ", h$q, "\nA: ", h$a), ""), collapse = "\n\n"), "\n\n") else ""
  why <- isTRUE(hint) && nzchar(past) && grepl("^\\W*((and|but|so|okay|ok)\\W+)*why\\b", tolower(q))
  note <- if (why) "This question asks the reason for the last answer above: give the reason the facts state; if they state none, begin with: The record gives no reason. Then give the closest fact.\n" else
    if (isTRUE(hint) && nzchar(past)) "This question follows on from the last answer above.\n" else ""
  msg <- paste0(past, "Facts:\n", ctx, "\n\n", note, "Question: ", q)
  body <- list(model = model, stream = FALSE, think = FALSE, keep_alive = "2h", options = list(temperature = 0.1, num_predict = 220),
               messages = list(list(role = "system", content = sys), list(role = "user", content = msg)))
  ## Adaption AI's Responses API (POST /responses, the key from ADAPTION_API_KEY as a bearer token) takes the same system words as its instructions and the same messages as its input
  ada <- grepl("adaptionlabs", url, fixed = TRUE)
  go <- function(bd) if (ada) ask_adaption_send(httr2::req_timeout(httr2::req_body_json(httr2::request(paste0(url, "/responses")),
      list(model = model, instructions = bd$messages[[1]]$content, input = bd$messages[-1], temperature = 0.1, max_output_tokens = 900)), 90)) else
    httr2::req_perform(httr2::req_timeout(httr2::req_body_json(httr2::request(paste0(url, "/api/chat")), bd), 90))
  ask1 <- function(bd) tryCatch(go(bd), error = function(e) { if (ada) stop(e); bd$think <- NULL; go(bd) })
  said <- function(r) { j <- httr2::resp_body_json(r)
    x <- if (!ada) j$message$content else if (!is.null(j$output_text)) j$output_text else
      paste(unlist(lapply(j$output, function(o) lapply(o$content, function(p) if (identical(p$type, "output_text")) p$text))), collapse = "")
    ## a reply that stopped before any answer (the budget spent thinking) is an error, never an empty answer read as a decline
    if (ada && !nzchar(trimws(paste(x, collapse = ""))) && identical(j$status, "incomplete"))
      stop("Adaption's model stopped before it answered (", if (is.null(j$incomplete_details$reason)) "incomplete" else j$incomplete_details$reason, ")")
    trimws(gsub("(?s)<think>.*?</think>", "", if (is.null(x)) "" else x, perl = TRUE)) }
  a <- said(ask1(body))
  ## a number said must stand in the facts, the earlier answers or the question (as written, rounded as said, as a percentage, or as the gap between
  ## two of them), and a comparison of two numbers said must hold: a sentence that fails is left out. When none is left, the model is told why and asked once more.
  W <- c(one = 1, two = 2, three = 3, four = 4, five = 5, six = 6, seven = 7, eight = 8, nine = 9, ten = 10, eleven = 11, twelve = 12, twenty = 20, hundred = 100)
  num <- function(s) regmatches(s, gregexpr("[0-9]+(?:[.,][0-9]+)*", s, perl = TRUE))[[1]]
  val <- function(x) suppressWarnings(as.numeric(gsub(",", "", x)))
  src <- paste(ctx, past, q); sv <- c(val(num(src)), unname(W[intersect(names(W), tolower(regmatches(src, gregexpr("[A-Za-z]+", src))[[1]]))]))
  sv <- unique(sv[!is.na(sv)]); gaps <- if (length(sv) > 1 && length(sv) <= 80) abs(outer(sv, sv, "-")) else numeric()
  near <- function(x, v) any(abs(x - v) < 1e-9)
  bears <- function(x) { v <- val(x); if (is.na(v)) return(TRUE); d <- if (grepl(".", x, fixed = TRUE)) nchar(sub("^[^.]*\\.", "", x)) else 0L
    near(sv, v) || near(round(sv, d), v) || near(round(100 * sv, d), v) || near(round(sv / 100, max(d, 2L)), v) || (d > 0 && length(gaps) > 0 && near(round(gaps, d), v)) }
  holds <- function(s) { t <- gsub("\\b[A-Za-z]+-?[0-9]+\\b|\\b[0-9]+(st|nd|rd|th)\\b", " ", s, perl = TRUE)
    m <- regmatches(t, regexec("([0-9]+(?:\\.[0-9]+)?)[^0-9]*?\\b(higher|greater|more|above|exceeds?|exceeding|better|beats?|outperforms?|lower|less|below|worse|smaller|fewer)\\b[^0-9]*?([0-9]+(?:\\.[0-9]+)?)", t, perl = TRUE))[[1]]
    if (length(m) != 4) return(TRUE); x <- as.numeric(m[2]); y <- as.numeric(m[4]); up <- grepl("^(higher|greater|more|above|exceed|better|beat|outperform)", m[3])
    is.na(x) || is.na(y) || x == y || up == (x > y) }
  keep <- function(a) { ss <- trimws(unlist(strsplit(a, "(?<=[.!?])\\s+", perl = TRUE))); ss <- ss[nzchar(ss)]
    ok <- vapply(ss, function(s) all(vapply(num(s), bears, TRUE)) && holds(s), TRUE, USE.NAMES = FALSE); list(out = paste(ss[ok], collapse = " "), drop = ss[!ok]) }
  k <- keep(a)
  if (!nzchar(k$out) && length(k$drop)) {
    b2 <- body; b2$messages <- c(body$messages, list(list(role = "assistant", content = a), list(role = "user", content = paste(
      "That answer gave a number the facts do not give, or compared two numbers the wrong way round. Answer again in at most three short sentences,",
      "with every number exactly as written in the facts or the earlier answers, and before saying one number is higher or lower than another, check it."))))
    a2 <- tryCatch(said(ask1(b2)), error = function(e) ""); k2 <- keep(a2); k <- list(out = k2$out, drop = c(k$drop, k2$drop)) }
  structure(k$out, dropped = k$drop) }
ask_warm <- function(url, model) { try(httr2::req_perform(httr2::req_timeout(httr2::req_body_json(httr2::request(paste0(url, "/api/generate")),
  list(model = model, prompt = "", keep_alive = "2h")), 120)), silent = TRUE); TRUE }
ask_ctx <- function(B, ids) paste(sprintf("[%s] %s %s", B$source[ids], B$question[ids], B$answer[ids]), collapse = "\n")
## a follow-up: level 2 leans on the last answer by its form ("why?", "is that good?", "what about the camera traps?", "and the sound model?", "tell me more");
## level 1 is a short question that says it, that or they with at most two words of its own ("is it fast?"), a follow-up only when no record fits it alone
ASK_FU2 <- paste0("^(how come|how so|what about|how about|what else|(is|are|was|were|does|do|did|can|could|would|will|has|have) (that|those|these|they)\\b|",
  "what (does|do|did) (that|those|these)\\b|what do you mean|meaning\\b|explain (that |it |this |them |those )?(more|further|again|in detail|simply)\\b|",
  "tell (me|us|them) more|more (detail|details|on (that|this|it)|about (that|this|it))|(can you )?elaborate|go on\\b|in what way|which (one|ones)\\b|",
  "compared (to|with) what|really\\b|how (sure|certain) are you|how do you know( that)?$|why not\\b|give (me |us |them )?an example|for example|like what|any examples?\\b)")
## said aloud, only a short follow-up that asks ("why is that", "is that good") is taken; small talk to the judges ("does that make sense?") never is
ASK_FU_SAY <- "^(why|how|what|which|is|are|was|were|does|do|did|can|could|would|will|has|have|tell (me|us|them) more|explain)\\b"
ASK_PHATIC <- paste0("^(is|does|did|was|are|can|could) (that|this|it|everything|my screen|my voice|the screen|i|you|we)( all)? ",
  "(ok|okay|fine|clear|alright|all right|visible|audible|make sense|makes sense|loud enough|hear me|see (it|this|that|my screen))\\b|",
  "^can you (all )?(hear|see) (me|us|it|this|my screen)|^am i audible|^are you able to (hear|see)")
ask_followup <- function(s, spoken = FALSE) {
  s0 <- tolower(trimws(ask_lead(s))); r <- ask_norm1(s); if (!nzchar(r)) return(0L); w <- strsplit(r, " ")[[1]]; n <- length(w)
  if (spoken && (n > 12 || !grepl(ASK_FU_SAY, r, perl = TRUE) || grepl(ASK_PHATIC, r, perl = TRUE))) return(0L)
  k <- length(ask_tok(r))
  if (grepl(ASK_FU2, r, perl = TRUE) || (n <= 4 && grepl("^why\\b", r)) || (grepl("^(and|but|also)\\b", s0) && n <= 8 && k <= 3)) return(2L)
  if (n <= 8 && k <= 2 && any(w %in% c("it", "its", "that", "those", "these", "they", "them", "this", "there"))) return(1L)
  0L }
ASK_QW <- c("what", "how", "why", "when", "where", "which", "who", "whose", "whom", "can", "could", "do", "does", "did", "is", "are", "was", "were",
  "will", "would", "should", "shall", "may", "might", "have", "has", "tell", "explain", "describe", "walk", "suppose", "if", "whats", "hows", "what's", "how's")
ASK_FILL <- c("so", "and", "but", "okay", "ok", "alright", "right", "now", "then", "also", "um", "uh", "hmm", "sir", "madam", "maam", "ma'am", "mam",
  "yeah", "yes", "well", "hello", "hi", "actually", "basically", "fine", "good", "great", "nice", "thank", "thanks", "you", "one", "next", "last",
  "hey", "canopy", "sentinel", "first", "firstly", "kindly", "quickly")
ask_norm <- function(s) { w <- strsplit(trimws(tolower(gsub("[^A-Za-z0-9' ]+", " ", s))), "\\s+")[[1]]; w[nzchar(w)] }
ask_is_question <- function(s) {
  s <- tolower(trimws(s)); w <- strsplit(gsub("[^a-z0-9' ?]+", " ", s), "\\s+")[[1]]; w <- gsub("\\?", "", w[nzchar(w)]); w <- w[nzchar(w)]
  if (length(w) < 4) return(FALSE)
  k <- 1; while (k <= length(w) && w[k] %in% ASK_FILL) k <- k + 1
  grepl("\\?", s) || (k <= length(w) && w[k] %in% ASK_QW) || grepl("question|tell (me|us)|walk (me|us) through|explain|what about|how about", s) }
## a request to improve the model, said or typed: an order ("improve the camera model", "can you retrain it") or a wish ("it should be improved");
## a question about improving ("how would you improve it?") is a question, answered from the record
ASK_IMP_GO <- paste0("^((please|now|go ahead and|let us|lets|let's|i want you to|i would like you to|i'd like you to|we want you to|try to|try and|just)\\s+)*",
  "((can|could|will|would) you\\s+(please\\s+)?(now\\s+|try to\\s+|try and\\s+|just\\s+)?)?",
  "(improve|retrain|re train|train (it|the|again|more|on)|fine tune|finetune|tune (it|the)|upgrade (it|the)|",
  "make (it|the model|this|the camera model|the photo model)( a bit| much)? (more accurate|better|smarter)|",
  "(increase|raise|boost) (the |its )?(accuracy|performance|f1|macro f1|score)|start (an |the |a )?(improvement|training|retraining)|run (an |the |a )?(improvement|training))\\b")
ASK_IMP_SAY <- paste0("(should|must|needs? to|has to|have to) be (further |more |a bit |much )?(improved|better|retrained|more accurate|trained)|",
  "(i|we) (want|would like|d like|wish) (to see )?(it|the model|you|this) (to )?(improve|be better|get better|be retrained|retrain|learn)|",
  "improve (it|the model|this|accuracy|the accuracy|its accuracy)( further| more| now)?$|(let's|lets|let us) (see|watch) (it|the model) (improve|learn|get better)")
ask_is_improve <- function(s) {
  w <- ask_norm(s); if (length(w) < 2) return(FALSE)
  k <- 1; while (k <= length(w) && w[k] %in% ASK_FILL) k <- k + 1; if (k > length(w)) return(FALSE)
  if (w[k] %in% c("how", "what", "why", "where", "when", "which", "who", "whats", "hows", "what's", "how's", "is", "are", "was", "were", "does", "did", "do", "has", "have")) return(FALSE)
  r <- paste(w[k:length(w)], collapse = " ")
  grepl(ASK_IMP_GO, r, perl = TRUE) || grepl(ASK_IMP_SAY, r, perl = TRUE) }
ask_imp_mod <- function(s) { s <- tolower(s)
  if (grepl("camera|trap|frame", s)) "camera" else if (grepl("sound|audio|bird|call|song|recording|acoustic|voice", s)) "sound" else "photo" }
ask_imp_label <- function(mod) switch(mod, camera = "camera-trap", photo = "photo", sound = "sound", mod)
ask_mmss <- function(s) sprintf("%d min %02d s", as.integer(s %/% 60), as.integer(floor(s %% 60)))
## one improvement run at a time, shared by every page: R/cs_heads.R fit with the live head's own representation and seed, five seeds averaged
ask_imp_start <- function(mod) {
  r <- ASK_IMP$run
  if (!is.null(r) && r$p$is_alive()) return(list(err = sprintf("A run on the %s head is already going; its result appears here when it ends.", ask_imp_label(r$mod))))
  if (!file.exists(ASK_HEADS)) return(list(err = "This copy has no training pipeline; improvement runs work on the presenter's laptop."))
  data <- Sys.getenv("CS_DATA", file.path(ASK_REPO, "data"))
  if (!file.exists(file.path(data, "items", "items.csv"))) return(list(err = "This copy has no training data; improvement runs work on the presenter's laptop."))
  lf <- file.path(ask_live_dir(), sprintf("live_%s.rds", mod)); if (!file.exists(lf)) return(list(err = sprintf("No %s model on this copy.", ask_imp_label(mod))))
  L <- readRDS(lf); if (is.null(L$head)) return(list(err = sprintf("The %s model has no linear head to retrain here.", ask_imp_label(mod))))
  cur <- if (is.null(L$ens)) 1L else as.integer(L$ens); n <- if (cur < ASK_ENS) ASK_ENS else 2L * cur
  t0 <- Sys.time(); dir <- file.path(ASK_RUNS, sprintf("%s_%s", mod, format(t0, "%Y%m%d_%H%M%S"))); dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  dir <- normalizePath(dir, winslash = "/"); logf <- file.path(dir, "run.log")
  rs <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
  p <- processx::process$new(rs, c(ASK_HEADS, "fit", paste0("mod=", mod), paste0("enc=", L$enc), paste0("seed=", L$seed), paste0("ens=", n), paste0("ens_base=", cur), "threads=2",
                                   paste0("save=", dir), paste0("data=", data)), stdout = logf, stderr = "2>&1", wd = ASK_REPO, cleanup = FALSE)
  run <- list(p = p, mod = mod, enc = L$enc, seed = L$seed, cur = cur, n = n, dir = dir, log = logf, t0 = t0, lf = lf, done = FALSE)
  ASK_IMP$run <- run; run }
ask_imp_read <- function(run) { x <- if (file.exists(run$log)) readLines(run$log, warn = FALSE) else character(); x[nzchar(trimws(x))] }
ask_imp_status <- function(run) {
  x <- ask_imp_read(run); el <- as.numeric(difftime(Sys.time(), run$t0, units = "secs"))
  m <- Filter(length, regmatches(x, regexec("([0-9]+)-seed head at weight decay ([^:]+): validation macro-F1 ([0-9.]+) \\(([0-9]+) seed head ([0-9.]+)\\)", x)))
  ens <- if (length(m)) as.numeric(m[[1]][4]) else NA_real_; one <- if (length(m)) as.numeric(m[[1]][6]) else NA_real_
  sd <- grep("^  seed [0-9]+ of [0-9]+ trained", x, value = TRUE)
  stage <- if (any(startsWith(x, "FIT "))) "Refitting the temperature, the open-set gate and the naming threshold on calibration" else
    if (!is.na(ens)) sprintf("%d seeds give %.3f on validation against %.3f for the current head; refitting the gates on calibration", run$n, ens, one) else
    if (length(sd)) sprintf("Training seed %s of %d", sub("^  seed ([0-9]+) of.*", "\\1", tail(sd, 1)), run$n) else
    if (any(grepl("probe weight decay picked on validation", x))) sprintf("Weight decay chosen on validation; training seed 2 of %d", run$n) else
    "Loading the features and the training split"
  list(x = x, el = el, one = one, ens = ens, stage = stage, alive = run$p$is_alive()) }
ask_reload <- function(mod) {
  nm <- switch(mod, photo = "L_PHO", camera = "L_CAM", NULL)
  if (is.null(nm) || !exists("knn_prep", envir = ASK_ENV) || !exists("ld", envir = ASK_ENV)) return(FALSE)
  x <- get("knn_prep", envir = ASK_ENV)(get("ld", envir = ASK_ENV)(sprintf("live_%s.rds", mod))); if (is.null(x)) return(FALSE)
  assign(nm, x, envir = ASK_ENV); TRUE }
ask_imp_finish <- function(run, adopt = TRUE) {
  if (!is.null(ASK_IMP$run) && identical(ASK_IMP$run$dir, run$dir)) ASK_IMP$run$done <- TRUE
  st <- ask_imp_status(run); new <- list.files(run$dir, "^live_.*\\.rds$", full.names = TRUE)
  if (is.na(st$ens) || !length(new)) return(list(ok = FALSE, text = paste0("The run stopped before it finished; the current model stays. Last lines: ", paste(tail(st$x, 2), collapse = " | "))))
  gain <- st$ens - st$one; took <- ask_mmss(st$el)
  cw <- if (run$cur == 1L) "one seed" else sprintf("%d seeds", run$cur)
  if (!(gain > 0)) return(list(ok = TRUE, gain = gain, text = sprintf("Validation macro-F1: the current head (%s) %.3f, %d seeds %.3f. No gain, so the current model stays (%s).", cw, st$one, run$n, st$ens, took)))
  sw <- "Dry run: the app was not switched."
  if (adopt) { nl <- readRDS(new[1]); sw <- "The new head did not load; the current model stays."
    if (!is.null(nl$head)) { bk <- file.path(ask_live_dir(), "backup"); dir.create(bk, showWarnings = FALSE)
      file.copy(run$lf, file.path(bk, sprintf("live_%s_%s.rds", run$mod, format(run$t0, "%Y%m%d_%H%M%S"))))
      if (file.copy(new[1], run$lf, overwrite = TRUE)) sw <- if (ask_reload(run$mod)) "The app now uses the improved head for every new file." else "Saved; the app takes it at its next start." } }
  list(ok = TRUE, gain = gain, text = sprintf("Validation macro-F1 went from %.3f (the current head, %s) to %.3f (%d seeds), up %.3f, in %s. %s The test split was not read.",
                                               st$one, cw, st$ens, run$n, gain, took, sw)) }
## ---- the hands (her word, 20 Dec 2026: "it should switch between all the tabs according to the need ... scrolling, switching between the tabs ...
## and giving host the answer that what does what"): what is said moves the app itself. Each tab with the words that call it and what it does, in the app's own words.
ASK_TABS <- list(
  Analyse = list(cue = "analy[sz]|upload|drop a|identif|classif|live answer|demo|try it|test it|the answer box",
    what = "Analyse: drop a recording or a photo and get the four-way answer (known species, ambiguous, unfamiliar or noise) with its reasons, what the model heard or looked at, and how long it took. The two buttons run a real test-split recording or camera-trap frame."),
  Ask = list(cue = "\\bask (tab|page|panel)|questions? (tab|page|log)|improvement run|retrain(ing)? (run|progress)",
    what = "Ask: the questions heard in the Meet with their answers, and the improvement runs a request starts, each judged on the validation split."),
  Species = list(cue = "\\bspecies (list|table|tab|page|results)|which species|how many species|list of species|per species|test recall|download (the )?(csv|pdf|observations)",
    what = "Species: every observation's verdict and calibrated confidence by source and verdict, with each species' test recall and F1, downloadable as CSV or a PDF report."),
  Map = list(cue = "\\bmaps?\\b|where (are|is|do|were)|location|geograph|plausib\\w* (map|layer)|grid|on the map",
    what = "Map: where the observations are, where each species is plausible in a chosen month on a 1-degree grid (the habitat model), and the unfamiliar clusters."),
  Sounds = list(cue = "\\bsounds? (tab|page|library|list)|spectrogram|call events?|listen to|play (a|the) (recording|sound|call)",
    what = "Sounds: pick any recording to see its spectrogram with the call events boxed by the detector, and play it."),
  `Camera traps` = list(cue = "camera[- ]?traps? (tab|page|frames)|camera frames|\\bframes\\b|night (frames|shots)|day or night|time of day|camera traps?$",
    what = "Camera traps: frames filtered by time of day and verdict, each with the region the model relied on and its answer."),
  Unfamiliar = list(cue = "unfamiliar|clusters?|encoder'?s? space|expert'?s? decision|unknown species|never (seen|heard)|unseen|novel",
    what = "Unfamiliar: the observations the gate called unfamiliar, grouped without any name in the encoder's space, with the expert's decision to confirm, reject or name a cluster."),
  Discoveries = list(cue = "discover|uncharted|signal|registry|12th|twelfth|mission|new species|investigation report|unknown signature",
    what = "Discoveries: the Uncharted Signal. Unknown signatures grouped without names, ranked by novelty, recurrence and reliability, each entry with its evidence, the before and after numbers, and the automated investigation report."),
  Trends = list(cue = "trend|activity|monthly|cusum|mann|diversity|climate|rainfall|elevation|diel|active (at|by)|peak (hour|time)",
    what = "Trends: each species' activity by month with CUSUM alarms and Mann-Kendall tests, diversity against place and climate, and when animals are active, every p-value Holm-corrected."),
  `Review queue` = list(cue = "review queue|\\bqueue\\b|budget|prioriti|triage|look at first",
    what = "Review queue: what an expert should look at first within a review budget, with three reasons for each, downloadable as CSV or PDF."),
  Game = list(cue = "\\bgame\\b|name that call|quiz",
    what = "Game: Name that call. A real recording the system could not place; the listener picks the closest group, and the picks are kept as labels for the expert."),
  Evidence = list(cue = "evidence|every number|metrics?|accura|macro|\\bf1\\b|performance|how good|how well|results|proof|benchmark|confidence interval",
    what = "Evidence: every number with its 95% interval, its bar and its source. Test numbers were read once per frozen model and each read is logged with the model's hash."))
ASK_DO_VERB <- "^(show|open|go|take|switch|move|navigate|jump|bring|display|scroll|run|try|test|analy[sz]e|identify|classify|play|start|give|walk|tour|explain|demonstrate|demo|load|pick|let'?s|let us|lets|can you|could you|would you|will you|please|i want|i'd like|we want|now)\\b"
## "do one thing" before an order (20 Dec rehearsal: "do one thing go to camera traps") is no part of the order
ASK_LEAD <- "^\\s*(?:(?:okay|ok|so|and|now|sir|madam|ma'am|maam|yes|right|alright|then|please)[,.!]?\\s+)*(?:do one thing|one more thing|one thing)\\b[,.!:]?\\s*"
ask_lead <- function(s) sub(ASK_LEAD, "", s, ignore.case = TRUE, perl = TRUE)
ask_norm1 <- function(s) { w <- ask_norm(ask_lead(s)); k <- 1; while (k <= length(w) && w[k] %in% ASK_FILL) k <- k + 1; if (k > length(w)) "" else paste(w[k:length(w)], collapse = " ") }
## a tab said by its own name: "the map tab", "open camera traps", "go to the review queue"
ask_tab_named <- function(s) { s <- tolower(s)
  nm <- names(ASK_TABS)[vapply(tolower(names(ASK_TABS)), function(n) grepl(sprintf("\\b%s\\s*(tab|page|screen|section)\\b|(go to|open|open up|switch to|move to|take (me|us|them) to|jump to|navigate to|back to|show( me| us| them)?|see) (the )?%s$", n, n), s, perl = TRUE), TRUE)]
  if (length(nm)) nm[length(nm)] else "" }
ask_tab_of <- function(s) { s <- tolower(s); nm <- ask_tab_named(s); if (nzchar(nm)) return(nm)
  hit <- vapply(ASK_TABS, function(t) grepl(t$cue, s, perl = TRUE), TRUE); if (any(hit)) names(ASK_TABS)[which(hit)[1]] else "" }
## what is said, as one action: tour, explain the tab on screen, scroll, run a real example, open a tab; "" when it is no order
ask_action <- function(s) { r <- ask_norm1(s); if (!nzchar(r)) return(list(kind = ""))
  if (grepl("\\b(tour|walk (me|us|them) through (the |this |your )?(app|application|tabs|whole|product|dashboard|tool|everything|all)|show (me|us|them) (around|everything|all the tabs|every tab|each tab)|what does (each|every) tab|go through (all|every|each) (the )?tabs?|explain (me |us |them )?(all|each|every) (of )?(the )?tabs?|tabs? one by one)", r)) return(list(kind = "tour"))
  if (grepl(paste0("(what does this (tab|page|screen|section) (do|show|mean)|what is (this|on) (the )?(tab|page|screen)|explain (this|the current) (tab|page|screen)|what am i looking at|what are we (looking at|seeing)|what is this showing|what does it show here|",
    "tell (me|us|them) what (everything|each thing|all this|all of this|this tab|this page|this screen|this section)( here)? (sho\\w*|does|do|means?|is)|",
    "tell (me|us|them) what (it|this|that) (sho\\w*|means?)( here)?$|what (does|do) (everything|all this|all of this|each thing|each part)( here)? (sho\\w*|mean|do)|",
    "^explain( (it|this|that|everything|all this|all of this))?( to (me|us|them))?$|^what (it|this) sho\\w*$)"), r, perl = TRUE)) return(list(kind = "explain"))
  if (grepl("\\bscroll\\b", r) || grepl("^(please |can you |could you |now |just )*((go|move) (down|up|to the (top|bottom|end))|page (down|up)|(go )?(back )?to the top)\\b", r))
    return(list(kind = "scroll", dir = if (grepl("\\btop\\b|beginning|start", r)) "top" else if (grepl("bottom|\\bend\\b", r)) "bottom" else if (grepl("\\bup\\b", r)) "up" else "down"))
  cmd <- grepl(ASK_DO_VERB, r, perl = TRUE); nm <- ask_tab_named(r)
  if (cmd && nzchar(nm)) return(list(kind = "tab", tab = nm))
  if (cmd && grepl("(analy[sz]e|identif|classif|run|try|test|demo|show).*(bird|sound|recording|\\bcall\\b|audio|song|camera|trap|frame|photo|picture|image|example|file|it live|live)|\\bdemo\\b|live demo", r)) {
    snd <- !grepl("camera|trap|frame|photo|picture|image", r); return(list(kind = "demo", snd = snd, tab = "Analyse")) }
  t <- ask_tab_of(r); if (cmd && nzchar(t)) return(list(kind = "tab", tab = t)); list(kind = "") }
## an order in parts (20 Dec rehearsal: "go to evidence tab and then scroll and tell me what everything shows" only scrolled): each part is done in
## turn on the page, and a question part is answered in the box. Only when the first part is itself an order, so a question that says "and" stays one question.
ASK_SPLIT <- "\\s*(?:[,;.!?]+|\\band then\\b|\\bthen\\b|\\bafter that\\b|\\band also\\b|\\band\\b)\\s*"
ask_parts <- function(s) { p <- trimws(strsplit(tolower(ask_lead(s)), ASK_SPLIT, perl = TRUE)[[1]]); p[nzchar(p)] }
ask_chain <- function(s) {
  p <- ask_parts(s); if (length(p) < 2) return(NULL)
  a <- lapply(p, ask_action); k <- vapply(a, function(x) x$kind, "")
  if (!nzchar(k[1]) || any(k == "tour")) return(NULL)
  ## a later part that only names a tab takes the first part's verb: "open the map and then the trends"
  for (i in seq_along(p)[-1]) if (!nzchar(k[i])) { nm <- ask_tab_named(paste("show", ask_norm1(p[i]))); if (nzchar(nm)) { a[[i]] <- list(kind = "tab", tab = nm); k[i] <- "tab" } }
  qs <- p[!nzchar(k) & vapply(p, ask_is_question, TRUE)]
  if (sum(nzchar(k)) < 2 && !length(qs)) return(NULL)
  ## a bare "scroll" inside an order goes through the whole tab, down and back up
  for (i in which(k == "scroll")) if (!grepl("\\b(up|down|top|bottom|end|beginning|start)\\b", p[i])) a[[i]]$dir <- "slow"
  list(acts = a[nzchar(k)], q = if (length(qs)) paste(qs, collapse = ". ") else "") }
ask_float_ui <- function() div(id = "ask_float", style = "position:fixed;right:16px;bottom:16px;width:min(440px,92vw);max-height:46vh;overflow:auto;z-index:1080;background:#fff;border:1px solid #c9d3dd;border-left:5px solid #0072B2;border-radius:8px;box-shadow:0 6px 24px rgba(0,0,0,.18);padding:.7rem .9rem;display:none",
  tags$button(type = "button", class = "btn-close", style = "float:right", `aria-label` = "Hide the answer box", onclick = "document.getElementById('ask_float').style.display='none'"),
  div(id = "ask_float_say", style = "display:none;font-size:1.02rem;margin:0 1.6rem .5rem 0;color:#0b3d62;font-weight:500"), uiOutput("ask_float_body"))
## ---- the tab guides (his word, 20 Dec 2026: "for every tab there should be a separate chat assistant which will explain that tab when I will ask that
## tab ... a main ask tab which will switch between the tab and scroll, and this tab should actually communicate with the separate chat ... in each tab"):
## every tab but Ask carries its own guide at its top. The main Ask opens the tab and scrolls; the tab's guide reads the text on the tab's screen and explains it.
ASK_GUIDE_TABS <- setdiff(names(ASK_TABS), "Ask")
ask_slug <- function(t) gsub("[^a-z0-9]+", "_", tolower(t))
ask_guide_explain <- function(t) sprintf("Explain what the %s tab shows on the screen now and how to read its main numbers.", t)
ask_guide_ui <- function(tab) div(class = "ask-guide", `data-tab` = tab,
  style = "border:1px solid #c9d3dd;border-left:4px solid #009E73;border-radius:8px;padding:.5rem .75rem;margin:0 0 1rem 0;background:#fbfdfc",
  div(style = "display:flex;gap:.5rem;align-items:center;flex-wrap:wrap",
    tags$strong(style = "color:#00694d", sprintf("%s guide", tab)),
    tags$input(type = "text", class = "form-control form-control-sm", style = "flex:1;min-width:220px", `aria-label` = sprintf("Ask the %s guide", tab),
               placeholder = "Ask about this tab: what it shows, what a number means"),
    tags$button(type = "button", class = "btn btn-sm btn-outline-success ask-guide-go", "Ask this tab")),
  uiOutput(paste0("guide_log_", ask_slug(tab))))
ask_guide_sys <- function(tab) paste0("You are the guide built into the ", tab, " tab of Canopy Sentinel, a system that names wildlife species from sound recordings, ",
  "photos and camera-trap frames, flags unfamiliar species and ranks them for an expert. A hackathon judge who is not a specialist is looking at this tab now. ",
  "Explain simply what the tab shows and how to read it, naming the main items on the screen. Use only the facts given: what the tab is for, ",
  "the text now on its screen, the project records and the earlier answers shown. ", ASK_FU_SYS, " Write for someone with no technical background, in short everyday words. Never use these terms: ",
  "macro-F1, F1, conformal, calibration, CUSUM, Mann-Kendall, tau, novelty, recurrence, bootstrap, prototype, radius, encoder, embedding, cluster, p-value. ",
  "Say what they measure instead, for example: a score out of 1 for how well it names species; how often its short list of possible species held the right one; ",
  "recordings set aside for checking; whether activity rose or fell over the years; a group of similar records; how unlike anything it knows. ",
  "Give at most two numbers, each exactly as written. Never say a number meets, passes or misses a target unless the screen says so for that same row. ",
  "Answer in at most four short sentences of plain English, in the first person singular, with no asterisks or other markdown. ",
  "If the facts do not answer the question, reply exactly: The record does not cover that; the presenter will answer.")
## a question about what is on the screen ("what does this number mean", "what is shown here"): the open tab's guide answers it
ASK_SCREEN <- paste0("\\b(this|these|that|those) (tab|page|screen|chart|table|graph|plot|map|number|numbers|figure|column|columns|row|rows|bar|bars|cluster|clusters|list|value|values|",
  "colou?rs?|points?|dots?|line|lines)\\b|\\bhere\\b|on (the |this )?screen|(we|you|i) (can )?see|\\bshown\\b|\\bshowing\\b")
## a question that names a tab ("what does the map show", "tell me about the discoveries tab"): that tab's guide answers it
ask_tab_about <- function(s) { s <- tolower(s)
  for (n in ASK_GUIDE_TABS) if (grepl(sprintf("\\b(what does|what do|what is on|what's on|what is in|what's in|explain|describe|tell (me|us|them) about|walk (me|us|them) through|what can (i|we) see (in|on)) (the |this )?%s\\b", tolower(n)), s, perl = TRUE)) return(n)
  "" }
ask_ui <- function() tagList(
  tags$script(src = "ask.js"),
  card(card_header("Ask Canopy Sentinel"),
    tags$p("Ask Canopy Sentinel anything, or tell it to get better. With Hear the Google Meet on, it listens to the call itself: a question is answered here as soon as it is asked, and a request such as \"improve the camera-trap model\" starts a real training run on this laptop. The run trains a challenger, measures it on the validation split, and the app switches to it only when it does better."),
    div(style = "display:flex;gap:.5rem;align-items:center;flex-wrap:wrap",
        tags$button(id = "ask_meet", type = "button", class = "btn btn-primary", "Hear the Google Meet"),
        tags$button(id = "ask_listen", type = "button", class = "btn btn-outline-secondary", "Use the microphone"),
        tags$span(id = "ask_status", class = "text-muted", "Not listening")),
    div(id = "ask_live", class = "text-muted", style = "min-height:1.6em;font-style:italic;margin:.4rem 0"),
    textAreaInput("ask_q", NULL, width = "100%", rows = 2, placeholder = "Type a question or a request, or let the Meet say it"),
    actionButton("ask_go", "Send", class = "btn-primary"),
    tags$p(class = "small text-muted", style = "margin-top:.5rem", "Hear the Google Meet: choose the Meet tab, keep Also share tab audio on, and allow the microphone so the presenter's own requests are heard too. Use the microphone hears the room alone.")),
  card(card_header("Questions, requests and answers"), uiOutput("ask_log")))
ask_server <- function(input, output, session) {
  log <- reactiveVal(list()); job <- reactiveVal(NULL); imp <- reactiveVal(NULL)
  put <- function(i, ...) { L <- log(); v <- list(...); for (n in names(v)) L[[i]][n] <- list(v[[n]]); log(L) }
  heard_of <- function(via) switch(via, meet = "heard in the Meet", mic = "heard in the room", relay = "asked in the Meet", "typed")
  ask_heard("page", "", "page opened")
  if (is.null(ASK_IMP$warm) && requireNamespace("callr", quietly = TRUE)) { m0 <- ask_pick_model(ask_models())
    if (nzchar(m0)) ASK_IMP$warm <- callr::r_bg(ask_warm, list(url = ASK_OLLAMA, model = m0), package = FALSE) }
  ## an exchange worth remembering: an answer, a guide's reading or an improvement run (not a scroll or a tab opened, not a stopped answer)
  ok_turn <- function(x) !isTRUE(x$pending) && !identical(x$src, "Done on this page") && nzchar(x$a %||% "") && !startsWith(x$a, "Stopped:")
  turns <- function(L, n) lapply(tail(Filter(ok_turn, L), n), function(x) list(q = x$qm %||% x$q, a = substr(x$a, 1, 600), raw = x$q, id = x$ids %||% x$id))
  ask_one <- function(q, via = "typed") {
    q <- trimws(q); if (nchar(q) < 3) return(invisible())
    j0 <- job(); if (!is.null(j0)) { try(j0$p$kill(), silent = TRUE); put(j0$i, a = "Stopped: a new question came first.", pending = FALSE); job(NULL) }
    ## the conversation so far goes with every written answer; a follow-up is looked up together with the question before it and is never
    ## answered by repeating a record word for word
    B <- ask_load(); m <- ask_match(B, q); top <- m$top; H <- turns(log(), 3)
    lv <- if (length(H)) ask_followup(q) else 0L; fu <- lv == 2L || (lv == 1L && !m$strong); prev <- if (length(H)) H[[length(H)]]$raw else ""
    e <- list(q = q, time = format(Sys.time(), "%H:%M"), heard = heard_of(via), id = B$id[top], pending = FALSE, fu = lv == 2L)
    if (m$strong && !fu) { e$a <- B$answer[top]; e$src <- sprintf("From the record: %s, \"%s\"", B$source[top], B$question[top]) } else {
      bk <- ask_backend(); mod <- bk$model
      ## a follow-up keeps the records the answer before it stood on, then what fits the two questions together
      ids <- if (!fu) head(m$order, 3) else { mf <- ask_match(B, paste(prev, q))$order; pid <- match(head(H[[length(H)]]$id, 2), B$id); pid <- pid[!is.na(pid)]
        if (lv == 2L) head(unique(c(if (m$strong) top, pid, mf)), 3) else head(unique(c(head(m$order, 2), mf)), 3) }
      e$ids <- B$id[ids]
      if (nzchar(mod) && requireNamespace("callr", quietly = TRUE)) {
        e$a <- if (lv == 2L) "Following on from the answer before..." else "Writing an answer from the three closest records..."; e$pending <- TRUE
        e$src <- sprintf("%s, %sfrom: %s", bk$who, if (lv == 2L) sprintf("following on from \"%s\", ", prev) else if (length(H)) "with the conversation so far, " else "",
                         paste(B$source[ids], collapse = "; "))
        p <- callr::r_bg(ask_compose, args = list(url = bk$url, model = mod, q = q, ctx = ask_ctx(B, ids), sys = ASK_SYS,
                                                  hist = lapply(H, function(h) h[c("q", "a")]), hint = lv == 2L), package = FALSE)
        job(list(p = p, i = length(log()) + 1, t0 = Sys.time()))
      } else { e$a <- B$answer[ids[1]]; e$src <- sprintf("Closest record, not an exact fit: %s, \"%s\"", B$source[ids[1]], B$question[ids[1]]) } }
    log(c(log(), list(e))) }
  ask_improve <- function(q, via = "typed") {
    want <- ask_imp_mod(q); note <- ""; mod <- want
    if (want == "sound") { mod <- "photo"; note <- "The sound model is a fine-tuned network that is retrained offline in a longer run, so this run improves the photo head now. " }
    e <- list(q = trimws(q), time = format(Sys.time(), "%H:%M"), heard = heard_of(via), pending = FALSE, src = "Improvement run on this laptop")
    r0 <- ASK_IMP$run; if (!is.null(r0) && !isTRUE(r0$done) && !r0$p$is_alive()) ask_imp_finish(r0, adopt = FALSE)
    r <- ask_imp_start(mod)
    if (!is.null(r$err)) e$a <- paste0(note, r$err) else {
      e$src <- sprintf("Improvement run on this laptop: %s head, R/cs_heads.R fit ens=%d", ask_imp_label(mod), r$n)
      e$a <- paste0(note, sprintf("Started: the %s head is being retrained with %d seeds and judged against the current head on the validation split.", ask_imp_label(mod), r$n))
      e$pending <- TRUE; e$stage <- "Loading the features and the training split"; imp(list(run = r, i = length(log()) + 1)) }
    log(c(log(), list(e))) }
  observe({ j <- job(); req(j); invalidateLater(400)
    if (j$p$is_alive()) { if (as.numeric(difftime(Sys.time(), j$t0, units = "secs")) > 75) { try(j$p$kill(), silent = TRUE); put(j$i, a = "The local model took too long; the presenter will answer.", pending = FALSE); job(NULL) }; return() }
    a <- tryCatch(j$p$get_result(), error = function(e) ""); dr <- attr(a, "dropped"); a <- as.character(a); if (!length(a)) a <- ""
    if (length(dr)) ask_heard("guard", log()[[j$i]]$q, "left out: a number or a comparison the record does not bear out", dr)
    ## nothing left that the facts bear out: the closest record's own words; for a follow-up, the record after the one the last answer stood on
    if (!nzchar(a)) { e0 <- isolate(log())[[j$i]]; i0 <- e0$ids; i0 <- i0[if (isTRUE(e0$fu) && length(i0) > 1) 2 else 1]
      k0 <- match(if (length(i0) && !is.na(i0[1])) i0[1] else "", (B0 <- ask_load())$id); if (!is.na(k0)) a <- B0$answer[k0] }
    put(j$i, a = if (nzchar(a)) a else "The local model did not answer; the presenter will answer.", pending = FALSE); job(NULL)
    ask_heard("local model", log()[[j$i]]$q, "answer written by the local model", a) })
  observe({ s <- imp(); req(s); invalidateLater(1000)
    st <- ask_imp_status(s$run)
    if (st$alive) { put(s$i, stage = sprintf("%s (%s)", st$stage, ask_mmss(st$el))); return() }
    f <- ask_imp_finish(s$run); put(s$i, a = f$text, pending = FALSE, stage = NULL); imp(NULL) })
  ## the hands: every step goes to ask.js as one list (open a tab, scroll, press a button, show a line), played in order on the page
  do <- function(steps) session$sendCustomMessage("ask_do", list(steps = steps))
  cur_tab <- function() { t <- isolate(input$cs_nav); if (is.null(t) || !t %in% names(ASK_TABS)) "Analyse" else t }
  note <- function(q, via, a, src = "Done on this page") log(c(log(), list(list(q = trimws(q), a = a, time = format(Sys.time(), "%H:%M"), heard = heard_of(via), pending = FALSE, src = src))))
  ## the tab guides: each placed at the top of its tab; a question for a tab goes to its guide with the tab's own screen text (ask.js reads it and sends it back)
  gd <- reactiveVal(setNames(vector("list", length(ASK_GUIDE_TABS)), ASK_GUIDE_TABS)); gjob <- reactiveVal(NULL); GREQ <- new.env()
  for (t in ASK_GUIDE_TABS) insertUI(sprintf(".tab-content > .tab-pane[data-value='%s']", t), "afterBegin", ask_guide_ui(t))
  for (t in ASK_GUIDE_TABS) local({ tt <- t; oid <- paste0("guide_log_", ask_slug(tt))
    output[[oid]] <- renderUI({ G <- gd()[[tt]]
      if (!length(G)) return(div(class = "small text-muted", style = "margin-top:.3rem", "Ask me anything about this tab. A question about this tab said in the Meet opens it and comes to me."))
      e <- G[[length(G)]]; older <- head(rev(head(G, -1)), 3)
      tagList(div(style = "margin-top:.45rem", div(class = "small text-muted", paste0(e$time, ", ", e$via)), div(style = "font-weight:600", e$q), div(style = "white-space:pre-wrap;margin-top:.15rem", e$a)),
        if (length(older)) tags$details(class = "small", style = "margin-top:.3rem", tags$summary(class = "text-muted", sprintf("%d earlier on this tab", length(older))),
          lapply(older, function(x) div(style = "margin-top:.3rem", tags$b(x$q), div(style = "white-space:pre-wrap", x$a))))) })
    outputOptions(output, oid, suspendWhenHidden = FALSE) })
  ## a question put to a tab's guide: kept in the guide's box (and in the main log unless i is NA), answered when ask.js sends the tab's screen text
  guide_reg <- function(tab, q, via, qm, first = NULL, i = NA_integer_) {
    a0 <- if (is.null(first)) sprintf("Reading the %s tab...", tab) else first
    G <- gd(); G[[tab]] <- c(G[[tab]], list(list(q = trimws(q), qm = qm, a = a0, time = format(Sys.time(), "%H:%M"), via = heard_of(via), pending = TRUE))); gd(G)
    id <- sprintf("g%s_%d", format(Sys.time(), "%H%M%S"), sample.int(1e6, 1)); assign(id, list(tab = tab, k = length(G[[tab]]), i = i, q = trimws(q), qm = qm, via = via), envir = GREQ); id }
  guide_ask <- function(tab, q, via, qm = q, before = list(), after = list(), delay = 1600, first = NULL) {
    q <- trimws(q); a0 <- if (is.null(first)) sprintf("Reading the %s tab...", tab) else first
    log(c(log(), list(list(q = q, a = a0, time = format(Sys.time(), "%H:%M"), heard = heard_of(via), pending = TRUE, src = sprintf("The %s tab's guide", tab))))); i <- length(log())
    id <- guide_reg(tab, q, via, qm, first, i)
    do(c(before, list(list(guide = list(tab = tab, id = id), delay = delay)), after)); invisible(id) }
  gfin <- function(r, a, mod = NULL) { G <- gd(); if (length(G[[r$tab]]) >= r$k) { G[[r$tab]][[r$k]]$a <- a; G[[r$tab]][[r$k]]$pending <- FALSE; gd(G) }
    said <- if (isTRUE(r$hint)) sprintf(", following on from \"%s\"", r$prev) else if (isTRUE(r$nh > 0)) ", the conversation so far" else ""
    if (!is.na(r$i)) put(r$i, a = a, pending = FALSE, src = sprintf("The %s tab's guide, from the text on the tab%s%s", r$tab, said, if (is.null(mod)) "" else sprintf(" and the project record (local model %s)", mod)))
    ask_heard("tab guide", r$q, paste0(r$tab, " guide answered", if (isTRUE(r$hint)) " a follow-up" else ""), a) }
  guide_start <- function(g) { id <- g$id %||% ""
    if (!nzchar(id) || !exists(id, envir = GREQ, inherits = FALSE)) return(); r <- get(id, envir = GREQ); rm(list = id, envir = GREQ)
    j0 <- gjob(); if (!is.null(j0)) { try(j0$p$kill(), silent = TRUE); gjob(NULL); gfin(j0, "Stopped: a new question came first.") }
    ## the guide knows the conversation: the two exchanges before this question, and its own last reading of this tab (on the tour, say);
    ## a follow-up ("is that good?") is looked up together with the question it follows
    L <- log(); H <- turns(if (!is.na(r$i)) L[seq_len(r$i - 1)] else L, 2)
    own <- Filter(function(x) !x$raw %in% vapply(H, function(h) h$raw, ""), turns(head(gd()[[r$tab]], r$k - 1), 3))
    H <- c(tail(own, 1), H); hint <- length(H) > 0 && ask_followup(r$q) == 2L; prev <- if (length(H)) H[[length(H)]]$raw else ""
    txt <- substr(as.character(g$text %||% ""), 1, 4000); B <- ask_load(); ids <- head(ask_match(B, paste(if (hint) prev else "", r$qm, r$tab))$order, 3)
    if (hint) { pid <- match(head(H[[length(H)]]$id, 1), B$id); if (length(pid) && !is.na(pid)) ids <- head(unique(c(pid, ids)), 3) }
    ctx <- paste0("What the ", r$tab, " tab is for: ", ASK_TABS[[r$tab]]$what, "\n\nText now on the screen of the ", r$tab, " tab:\n",
                  if (nzchar(trimws(txt))) txt else "(nothing readable on the screen yet)", "\n\nProject records:\n", ask_ctx(B, ids),
                  "\n\nTerms, kept apart: a 95% CI (95% interval) is the range in which the true value of that one number is likely to lie, given the size of the test set. ",
                  "A plausible set is the short list of species still possible for one observation; how often it held the right species is a different number. Never join two numbers into one claim.")
    bk <- ask_backend(); mod <- bk$model
    if (!nzchar(mod) || !requireNamespace("callr", quietly = TRUE)) return(gfin(r, ASK_TABS[[r$tab]]$what))
    p <- callr::r_bg(ask_compose, args = list(url = bk$url, model = mod, q = r$qm, ctx = ctx, sys = ask_guide_sys(r$tab),
                                              hist = lapply(H, function(h) h[c("q", "a")]), hint = hint), package = FALSE)
    gjob(c(r, list(p = p, t0 = Sys.time(), mod = mod, nh = length(H), hint = hint, prev = prev))) }
  ## a fault in one answer never stops the page during a call: it is logged in ask/heard.csv and the presenter answers
  observeEvent(input$ask_guide, tryCatch(guide_start(input$ask_guide), error = function(e) ask_heard("tab guide", "", paste("guide error:", conditionMessage(e)))))
  observe({ j <- gjob(); req(j); invalidateLater(400)
    if (j$p$is_alive()) { if (as.numeric(difftime(Sys.time(), j$t0, units = "secs")) > 60) { try(j$p$kill(), silent = TRUE); gjob(NULL); gfin(j, ASK_TABS[[j$tab]]$what) }; return() }
    a <- tryCatch(j$p$get_result(), error = function(e) ""); dr <- attr(a, "dropped"); a <- as.character(a); if (!length(a)) a <- ""; gjob(NULL)
    if (length(dr)) ask_heard("guard", j$q, "left out: a number or a comparison the record does not bear out", dr)
    gfin(j, if (nzchar(trimws(a))) a else ASK_TABS[[j$tab]]$what, j$mod) })
  observeEvent(input$guide_typed, { g <- input$guide_typed; tb <- g$tab %||% ""; qq <- trimws(g$q %||% "")
    if (nzchar(qq) && tb %in% ASK_GUIDE_TABS) tryCatch({ guide_ask(tb, qq, "typed", delay = 100); ask_heard("typed", qq, paste("asked the", tb, "guide")) },
      error = function(e) ask_heard("typed", qq, paste("guide error:", conditionMessage(e)))) })
  ask_act <- function(q, via, x) {
    if (x$kind == "tour") { tabs <- setdiff(names(ASK_TABS), "Ask")
      ## each tab's own guide explains it while the tour stands on it (his word, 20 Dec 2026: "explain me all the tabs one by one")
      do(lapply(tabs, function(t) list(tab = t, say = ASK_TABS[[t]]$what, scroll = "slow", wait = 12000, delay = 2500,
        guide = list(tab = t, id = guide_reg(t, sprintf("The %s tab, on the tour", t), via, ask_guide_explain(t))))))
      ov <- ""; qs <- Filter(function(p) !nzchar(ask_action(p)$kind) && ask_is_question(p), ask_parts(q))
      if (length(qs)) { B <- ask_load(); m <- ask_match(B, paste(qs, collapse = " ")); if (isTRUE(m$strong)) ov <- paste0(B$answer[m$top], "\n\n") }
      return(note(q, via, sprintf("%sTouring all %d tabs, about 12 seconds each: each tab opens and scrolls, and its own guide explains it in the box at its top.", ov, length(tabs)))) }
    if (x$kind == "explain") { t <- cur_tab(); if (t == "Ask") { do(list(list(glow = "main"))); return(note(q, via, ASK_TABS[[t]]$what)) }
      return(guide_ask(t, q, via, qm = sprintf("%s (asked about the %s tab on the screen now)", q, t), before = list(list(glow = "main", wait = 300)), delay = 200, first = ASK_TABS[[t]]$what)) }
    if (x$kind == "scroll") { do(list(list(scroll = x$dir))); return(note(q, via, sprintf("Scrolled %s.", switch(x$dir, top = "to the top", bottom = "to the bottom", x$dir)))) }
    if (x$kind == "demo") { b <- if (x$snd) "demo_snd" else "demo_cam"
      do(list(list(tab = "Analyse"), list(click = b, wait = 400), list(scrollto = "answer", wait = 6000), list(scrollto = "spec_card")))
      return(note(q, via, sprintf("Opened Analyse and ran a real %s from the test split, which no model learned from; the answer, its reasons and %s appear there.",
                                  if (x$snd) "bird recording" else "camera-trap frame", if (x$snd) "the recording with its spectrogram" else "the box where the model looked"))) }
    if (x$kind == "tab") { if (x$tab == "Ask") { do(list(list(tab = x$tab))); return(note(q, via, ASK_TABS[[x$tab]]$what)) }
      return(guide_ask(x$tab, q, via, qm = ask_guide_explain(x$tab), before = list(list(tab = x$tab, wait = 900)), first = ASK_TABS[[x$tab]]$what)) }
    if (x$kind == "chain") { steps <- list(); done <- character(); t <- cur_tab(); cut <- 0L; demo <- FALSE
      for (y in x$acts) {
        if (y$kind == "tab") { steps <- c(steps, list(list(tab = y$tab, wait = 1000))); t <- y$tab; cut <- length(steps); done <- c(done, paste("opened", y$tab)) }
        if (y$kind == "scroll") { steps <- c(steps, list(list(scroll = y$dir, wait = if (y$dir == "slow") 7600 else 1200)))
          done <- c(done, switch(y$dir, slow = "scrolled through it", top = "went to the top", bottom = "went to the bottom", paste("scrolled", y$dir))) }
        if (y$kind == "explain") steps <- c(steps, list(list(glow = "main", wait = 2600)))
        if (y$kind == "demo") { demo <- TRUE; t <- "Analyse"; steps <- c(steps, list(list(tab = "Analyse"), list(click = if (y$snd) "demo_snd" else "demo_cam", wait = 400), list(scrollto = "answer", wait = 6000), list(scrollto = "spec_card")))
          done <- c(done, sprintf("ran a real %s from the test split", if (y$snd) "bird recording" else "camera-trap frame")) } }
      d <- paste(done, collapse = ", "); if (nzchar(d)) { substr(d, 1, 1) <- toupper(substr(d, 1, 1)); d <- paste0(d, ".\n") }
      if (demo || t == "Ask") { do(steps); note(q, via, paste0(d, ASK_TABS[[t]]$what)); if (nzchar(x$q %||% "")) ask_one(x$q, via); return(invisible()) }
      ## the tab's guide starts reading as soon as its tab is open, while the scrolling goes on
      return(guide_ask(t, q, via, qm = if (nzchar(x$q %||% "")) x$q else ask_guide_explain(t), before = steps[seq_len(cut)], after = if (cut > 0) steps[-seq_len(cut)] else steps,
                       first = paste0(d, ASK_TABS[[t]]$what))) } }
  last <- function() { L <- log(); if (length(L)) L[[length(L)]] else list(a = "", src = "") }
  handle <- function(q, via) {
    q0 <- q; q <- ask_lead(q); if (!nzchar(trimws(q))) return(ask_heard(via, q0, "heard, no action (not a question or an order)"))
    if (ask_is_improve(q) || any(vapply(ask_parts(q), ask_is_improve, TRUE))) { ask_improve(q, via); do(list(list(tab = "Ask"))); return(ask_heard(via, q0, "improve", last()$a)) }
    ch <- ask_chain(q)
    if (!is.null(ch)) { ask_act(q, via, list(kind = "chain", acts = ch$acts, q = ch$q))
      did <- vapply(ch$acts, function(y) paste0(y$kind, if (!is.null(y$tab)) paste0(":", y$tab) else if (!is.null(y$dir)) paste0(":", y$dir) else ""), "")
      return(ask_heard(via, q0, paste0("chain: ", paste(did, collapse = " > "), if (nzchar(ch$q)) " > question" else ""), last()$a)) }
    x <- ask_action(q); if (nzchar(x$kind)) { ask_act(q, via, x); return(ask_heard(via, q0, paste0(x$kind, if (!is.null(x$tab)) paste0(":", x$tab) else ""))) }
    spoken <- !via %in% c("typed", "relay"); said <- Filter(function(x) !identical(x$src, "Done on this page"), log())
    if (spoken && grepl(ASK_PHATIC, ask_norm1(q), perl = TRUE)) return(ask_heard(via, q0, "heard, small talk to the judges (no action)"))
    ## a follow-up said aloud is taken even when it is short ("why is that?", "is that good?")
    fl <- if (length(Filter(ok_turn, said))) ask_followup(q) else 0L
    if (!spoken || ask_is_question(q) || (fl > 0L && ask_followup(q, spoken = TRUE) > 0L)) {
      ## a question about a tab, or about what is on the screen, goes to that tab's own guide, which reads the tab before it answers;
      ## a follow-up goes back to the guide that gave the last answer, unless it names another tab
      ta <- ask_tab_about(q); ct <- cur_tab()
      if (!nzchar(ta) && fl == 2L && length(said)) { g <- sub("^The (.+?) tab's guide.*$", "\\1", said[[length(said)]]$src %||% ""); tq <- ask_tab_of(q)
        if (g %in% ASK_GUIDE_TABS && (!nzchar(tq) || identical(tq, g))) ta <- g }
      if (!nzchar(ta) && ct != "Ask" && grepl(ASK_SCREEN, tolower(q), perl = TRUE) && !isTRUE(ask_match(ask_load(), q)$strong)) ta <- ct
      if (nzchar(ta)) { mv <- !identical(ta, ct)
        guide_ask(ta, q, via, qm = q, before = if (mv) list(list(tab = ta, wait = 900)) else list(), delay = if (mv) 1600 else 200, first = if (mv) ASK_TABS[[ta]]$what else NULL)
        return(ask_heard(via, q0, paste0("question to the ", ta, " guide", if (fl == 2L) " (follow-up)" else ""))) }
      ask_one(q, via)
      ## the answer stays in the box on every tab, while the app opens the tab that holds its evidence
      t <- ask_tab_of(q); if (nzchar(t) && !identical(t, cur_tab())) do(list(list(tab = t)))
      e <- last(); return(ask_heard(via, q0, paste0("question", if (isTRUE(e$fu)) " (follow-up)" else "", if (nzchar(t)) paste0(", opened ", t) else ""), c(e$a, "|", e$src))) }
    ask_heard(via, q0, "heard, no action (not a question or an order)") }
  ## an empty Send does nothing (20 Dec rehearsal: empty rows in ask/heard.csv)
  safe <- function(q, via) tryCatch(handle(q, via), error = function(e) { ask_heard(via, q, paste("error:", conditionMessage(e))); note(q, via, "Heard; the presenter will answer this one.") })
  observeEvent(input$ask_go, { q <- input$ask_q; updateTextAreaInput(session, "ask_q", value = ""); if (nzchar(trimws(q %||% ""))) safe(q, "typed") })
  observeEvent(input$ask_voice, { v <- input$ask_voice; if (nzchar(trimws(v$q %||% ""))) safe(v$q, if (is.null(v$via)) "mic" else v$via) })
  ## the relay (his word, 20 Dec 2026: "whatever question is asked by the host, just do one thing, paste it in the ask portal so that automatically everything goes"):
  ## a line added to ask/relay.txt on this laptop (R/o50_relay.R) is done on the open page as if asked in the Meet; a line "test|..." only on a page opened with ?relay=test
  RL <- new.env(); RL$n <- if (file.exists(ASK_RELAY_F)) length(readLines(ASK_RELAY_F, warn = FALSE, encoding = "UTF-8")) else 0L
  observe({ invalidateLater(800)
    tag <- tryCatch(parseQueryString(isolate(session$clientData$url_search) %||% "")$relay %||% "", error = function(e) "")
    L <- if (file.exists(ASK_RELAY_F)) tryCatch(readLines(ASK_RELAY_F, warn = FALSE, encoding = "UTF-8"), error = function(e) NULL) else character()
    if (is.null(L)) return(); if (length(L) < RL$n) RL$n <- 0L; if (length(L) <= RL$n) return()
    new <- L[(RL$n + 1):length(L)]; RL$n <- length(L)
    for (ln in new) { tg <- if (grepl("^[a-z]+\\|", ln)) sub("\\|.*$", "", ln) else ""; qq <- trimws(sub("^[a-z]+\\|", "", ln))
      if (identical(tg, tag) && nzchar(qq)) isolate(safe(qq, "relay")) } })
  ## the page's ears, every 3 s while listening (ask.js): kept in ask/diag.csv, so a call that is not heard shows why (silent mixer, no call sound, recogniser stopped)
  observeEvent(input$ask_diag, { d <- input$ask_diag; f <- file.path(ASK_DIR, "diag.csv")
    try(data.table::fwrite(data.table::data.table(time = format(Sys.time(), "%H:%M:%S"), mode = d$mode %||% "", mix = isTRUE(d$mix), actx = d$actx %||% "", track = d$track %||% "",
      meet = d$meet %||% NA_real_, mic = d$mic %||% NA_real_, running = isTRUE(d$running), results = d$results %||% NA_integer_, err = d$err %||% "", hidden = isTRUE(d$hidden),
      chrome = d$chrome %||% ""), f, append = file.exists(f)), silent = TRUE) })
  output$ask_log <- renderUI({ L <- log(); if (!length(L)) return(tags$p(class = "text-muted", "Nothing asked yet."))
    tagList(lapply(rev(seq_along(L)), function(i) { e <- L[[i]]
      div(style = "border-bottom:1px solid #e5e5e5;padding:.6rem 0",
        div(style = "font-weight:600", e$q),
        div(style = "white-space:pre-wrap;margin:.3rem 0", e$a),
        if (!is.null(e$stage)) div(class = "small", style = "color:#1a7f37;font-weight:600", e$stage),
        div(class = "small text-muted", paste0(e$time, ", ", e$heard, " | ", e$src))) })) })
  ## the floating box: the newest question or order and its answer, on whichever tab is open
  output$ask_float_body <- renderUI({ L <- log(); if (!length(L)) return(NULL); e <- L[[length(L)]]
    tagList(div(class = "small text-muted", "Canopy Sentinel heard"), div(style = "font-weight:600", e$q), div(style = "white-space:pre-wrap;margin:.3rem 0", e$a),
      if (!is.null(e$stage)) div(class = "small", style = "color:#1a7f37;font-weight:600", e$stage), div(class = "small text-muted", paste0(e$time, ", ", e$heard))) })
  ## the box starts hidden, and Shiny holds back a hidden output: drawn anyway, so its first answer can open it
  outputOptions(output, "ask_float_body", suspendWhenHidden = FALSE)
  invisible(NULL) }
