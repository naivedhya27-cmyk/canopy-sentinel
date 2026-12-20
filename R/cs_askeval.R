## cs_askeval.R - the Ask tab's answer writer measured on the project's own questions: each question of the answer bank (app/ask/qa_bank.csv, from docs/JUDGE_QA.md and the run sheet) is answered from its three closest records by one writer (the local model, or Adaption AI's hosted model) under the app's own number check, and scored on the bank answer's numbers kept, the sentences the check left out, the questions declined and the seconds taken
## Use: Rscript R/cs_askeval.R [who=local|adaption] [model=<Adaption model id>] [n=<first n questions>] [questions=<csv of id,question,record>] [tag=<run name>]   writes logs/ask_eval_<who>[_<tag>].csv (one row per question) and adds one line to logs/ask_eval_runs.csv; who=adaption needs ADAPTION_API_KEY or CS_ADAPTION_KEY_FILE
## Not: the Ask tab itself (app/ask.R); the bank's word-for-word answers need no writer and are not scored here
here <- getOption("cs.askeval.here", local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" }))
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(TRUE); kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
ROOT <- dirname(here); APP <- file.path(ROOT, "app"); LG <- file.path(ROOT, "logs"); WHO <- kv("who", "local")
if (!WHO %in% c("local", "adaption")) stop("who= is local or adaption")
source(file.path(APP, "ask.R"))
B <- ask_load(); QF <- kv("questions"); TAG <- kv("tag", ""); SUF <- if (nzchar(TAG)) paste0("_", TAG) else ""
## questions=: new wordings of the bank's questions (columns id, question, record), each scored on the answer of the record it names;
## the records the writers draw on stay the app's bank. tag= names the run's files (logs/ask_eval_<who>_<tag>.csv) so a bank run is kept
Q <- if (is.null(QF)) copy(B)[, record := id] else {
  q <- fread(QF, encoding = "UTF-8", colClasses = "character"); if (!all(c("id", "question", "record") %in% names(q))) stop("questions= needs columns id, question, record")
  bad <- setdiff(q$record, B$id); if (length(bad)) stop("records not in the bank: ", paste(bad, collapse = ", "))
  q[, answer := B$answer[match(record, B$id)]] }
n <- min(as.integer(kv("n", nrow(Q))), nrow(Q)); Q <- Q[seq_len(n)]
bk <- if (WHO == "adaption") {
  if (!ask_adaption_ready()) stop("no Adaption key: set ADAPTION_API_KEY, or CS_ADAPTION_KEY_FILE to the file that holds it, or hand in a sender (options(cs.adaption.perform =))")
  list(url = ASK_ADAPTION, model = kv("model", ASK_ADAPTION_MODEL))
} else { m <- ask_pick_model(ask_models()); if (!nzchar(m)) stop("no local model answers at ", ASK_OLLAMA); list(url = ASK_OLLAMA, model = m) }
num <- function(s) unique(regmatches(s, gregexpr("[0-9]+(?:[.,][0-9]+)*", s, perl = TRUE))[[1]])
DECLINE <- "The record does not cover that"
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
say("writer %s (%s), %d questions from %s", WHO, bk$model, n, basename(if (is.null(QF)) ASK_BANK_F else QF))
R <- rbindlist(lapply(seq_len(n), function(i) {
  q <- Q$question[i]; ids <- head(ask_match(B, q)$order, 3); t0 <- Sys.time()
  a <- tryCatch(ask_compose(bk$url, bk$model, q, ask_ctx(B, ids), ASK_SYS), error = function(e) structure(paste("error:", conditionMessage(e)), dropped = character()))
  secs <- as.numeric(difftime(Sys.time(), t0, units = "secs")); g <- num(Q$answer[i]); an <- as.character(a); if (!length(an)) an <- ""
  r <- data.table(id = Q$id[i], record = Q$record[i], question = q, gold_in_context = Q$record[i] %in% B$id[ids], gold_numbers = length(g),
                  kept = if (length(g)) mean(g %in% num(an)) else NA_real_, declined = !nzchar(an) || startsWith(an, DECLINE), error = startsWith(an, "error:"),
                  dropped = length(attr(a, "dropped")), secs = round(secs, 2), answer = an)
  say("%-4s numbers kept %s, sentences left out %d, %.1f s%s", r$id, if (is.na(r$kept)) "-" else sprintf("%.2f", r$kept), r$dropped, secs, if (r$error) paste0("  [", substr(an, 1, 120), "]") else "")
  r }))
fwrite(R, file.path(LG, sprintf("ask_eval_%s%s.csv", WHO, SUF)))
ok <- R[error == FALSE]
S <- data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), writer = paste0(WHO, SUF), model = bk$model, questions = nrow(R), errors = sum(R$error),
                with_numbers = sum(!is.na(ok$kept)), numbers_kept = round(mean(ok$kept, na.rm = TRUE), 3), all_numbers_kept = round(mean(ok$kept[!is.na(ok$kept)] == 1), 3),
                declined = round(mean(ok$declined), 3), left_out_per_answer = round(mean(ok$dropped), 3), median_secs = round(median(ok$secs), 2))
rf <- file.path(LG, "ask_eval_runs.csv"); fwrite(S, rf, append = file.exists(rf))
say("RUN %s %s: %d questions, %d errors; numbers kept %.3f (every number kept in %.3f of the answers that have numbers); declined %.3f; sentences left out per answer %.3f; median %.2f s",
    S$writer, S$model, S$questions, S$errors, S$numbers_kept, S$all_numbers_kept, S$declined, S$left_out_per_answer, S$median_secs)
