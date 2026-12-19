## cs_batch.R - Canopy Sentinel batch scoring: every recording and picture in a folder put through the app's own live path (app/infer.R, the same answer a judge gets by uploading the file), the answers written to a table, and, when the folder carries names (a labels CSV, or sub-folders named after species), the scores a reviewer asks for: macro-F1 and top-1 on the species the models know, the plausible set's coverage, the share of other species called unfamiliar, and seconds per file
## Use: Rscript R/cs_batch.R [dir=<folder>; default the CS_EVENT_DIR variable] [out=<folder>; default CS_EVENT_OUT, else ./batch_out] [kind=photo|camera] [labels=auto|folders|none|<csv with a file and a label column>] [n=<most files, a seeded random draw>] [seed=2026] [app=<app folder>] [threads=2]
## Not: cs_live.R - that holds the live path to the pipeline's own numbers on our items; this scores a folder nobody has seen, and prints its figures only as SCORE lines, so it can run behind a data guard
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages({ library(data.table); library(torch) })
args <- commandArgs(TRUE)
kv <- function(k, d = NULL) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
say <- function(...) { cat(sprintf(...), "\n", sep = ""); flush(stdout()) }
ROOT <- dirname(here)
DIR <- kv("dir", Sys.getenv("CS_EVENT_DIR", "")); if (!nzchar(DIR) || !dir.exists(DIR)) stop("no folder to score: give dir=<folder>, or run through the data guard's wrapper")
OUT <- kv("out", Sys.getenv("CS_EVENT_OUT", file.path(getwd(), "batch_out"))); dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
KIND <- kv("kind", "photo"); if (!(KIND %in% c("photo", "camera"))) stop("kind is photo or camera (for the pictures; recordings are always sound)")
torch_set_num_threads(as.integer(kv("threads", "2")))
APP <- normalizePath(kv("app", file.path(ROOT, "app")), winslash = "/"); source(file.path(APP, "infer.R"))
AUD <- c("mp3", "wav", "m4a", "flac", "ogg"); PIC <- c("jpg", "jpeg", "png")
F <- list.files(DIR, recursive = TRUE, full.names = TRUE)
S <- data.table(file = F, ext = tolower(tools::file_ext(F)))[ext %in% c(AUD, PIC)]
if (!nrow(S)) stop("no recording or picture in the folder")
S[, kind := fifelse(ext %in% AUD, "sound", KIND)]
n <- as.integer(kv("n", "0")); if (n > 0 && nrow(S) > n) { set.seed(as.integer(kv("seed", "2026"))); S <- S[sort(sample(.N, n))] }

## names: a CSV with a file column and a label column (given, or found at the top of the folder), else sub-folder names when most of them are species the models know
norm <- function(x) tolower(trimws(gsub("[_]+", " ", x)))
CLS <- list(sound = L_SND$classes, photo = L_PHO$classes, camera = L_CAM$classes)
lab_csv <- function(f) { Lb <- tryCatch(fread(f), error = function(e) NULL); if (is.null(Lb)) return(NULL); setnames(Lb, tolower(names(Lb)))
  fc <- intersect(c("file", "filename", "file_name", "path", "name", "image", "audio"), names(Lb))[1]; lc <- intersect(c("label", "species", "scientific_name", "class", "category", "taxon"), names(Lb))[1]
  if (is.na(fc) || is.na(lc)) NULL else Lb[, .(key = basename(as.character(get(fc))), label = as.character(get(lc)))] }
lab <- kv("labels", "auto"); S[, label := NA_character_]; how <- "none"
if (!(lab %in% c("auto", "folders", "none"))) { Lb <- lab_csv(lab); if (is.null(Lb)) stop("the labels file has no file and label columns"); S[, label := Lb$label[match(basename(file), Lb$key)]]; how <- "csv" }
if (lab == "auto") for (f in list.files(DIR, "\\.csv$", full.names = TRUE)) { Lb <- lab_csv(f); if (!is.null(Lb) && any(basename(S$file) %in% Lb$key)) { S[, label := Lb$label[match(basename(file), Lb$key)]]; how <- "csv"; break } }
if (how == "none" && lab %in% c("auto", "folders")) { pf <- basename(dirname(S$file)); known <- norm(unlist(CLS))
  if (lab == "folders" || mean(norm(pf) %in% known) >= 0.5) { S[, label := pf]; how <- "folders" } }

## every file through the live path, one at a time, timed by the live path itself
A <- rbindlist(lapply(seq_len(nrow(S)), function(i) {
  a <- tryCatch(cs_infer(S$file[i], S$ext[i], kind = if (S$kind[i] == "sound") "photo" else S$kind[i]), error = function(e) list(err = conditionMessage(e), secs = NA_real_))
  if (!is.null(a$err)) return(data.table(verdict = NA_character_, top = NA_character_, p_top = NA_real_, n_plausible = NA_integer_, plausible = NA_character_, secs = a$secs %||% NA_real_, err = a$err))
  data.table(verdict = a$verdict, top = a$top, p_top = round(a$p_top, 4), n_plausible = length(a$plausible), plausible = paste(a$plausible, collapse = "; "), secs = round(a$secs, 3), err = "") }))
S <- cbind(S, A); fwrite(S, file.path(OUT, "answers.csv"))
ok <- S[!nzchar(err)]
say("SCORE scored without error: %.3f of the files; seconds per file: median %.2f, 95th %.2f, highest %.2f", nrow(ok) / nrow(S), median(ok$secs), quantile(ok$secs, 0.95, names = FALSE), max(ok$secs))
for (k in unique(ok$kind)) { D <- ok[kind == k]
  say("SCORE %s verdicts: known %.3f, ambiguous %.3f, unfamiliar %.3f, noise %.3f", k, mean(D$verdict == "known"), mean(D$verdict == "ambiguous"), mean(D$verdict == "unfamiliar"), mean(D$verdict == "noise"))
  D <- D[!is.na(label)]; if (!nrow(D)) next
  kn <- norm(D$label) %in% norm(CLS[[k]])
  if (sum(kn) >= 5) { tp <- norm(D$top[kn]); tl <- norm(D$label[kn]); inset <- mapply(function(p, l) l %in% norm(strsplit(p, "; ", fixed = TRUE)[[1]]), D$plausible[kn], tl)
    say("SCORE %s, species the models know (names from %s): macro-F1 %.3f, top-1 %.3f, plausible-set coverage %.3f, called unfamiliar %.3f", k, how, cs_macro_f1(tp, tl), mean(tp == tl), mean(inset), mean(D$verdict[kn] == "unfamiliar")) }
  if (sum(!kn) >= 5) say("SCORE %s, species the models do not know: called unfamiliar %.3f, called known %.3f, called noise %.3f", k, mean(D$verdict[!kn] == "unfamiliar"), mean(D$verdict[!kn] == "known"), mean(D$verdict[!kn] == "noise"))
}
say("BATCH PASS: answers written to the out folder (answers.csv)")
