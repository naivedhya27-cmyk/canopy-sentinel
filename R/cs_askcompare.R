## cs_askcompare.R - two answer writers compared on the same questions of the answer bank: the share of the recorded answer's numbers each keeps, paired question by question, with a bootstrap 95% interval and a sign-flip test of the difference, and how often each keeps every number
## Use: Rscript R/cs_askcompare.R [a=local] [b=adaption] [B=10000] [seed=2026]   reads logs/ask_eval_<a>.csv and logs/ask_eval_<b>.csv (R/cs_askeval.R), adds one line to logs/ask_eval_compare.csv
## Not: R/cs_askeval.R - that runs one writer and scores it; this only compares two runs already scored
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", grep("^--file=", a, value = TRUE)); if (length(f)) dirname(normalizePath(f)) else "R" })
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(TRUE); kv <- function(k, d) { a <- grep(paste0("^", k, "="), args, value = TRUE); if (length(a)) sub("^[^=]+=", "", a[1]) else d }
LG <- file.path(dirname(here), "logs"); A <- kv("a", "local"); Bw <- kv("b", "adaption"); NB <- as.integer(kv("B", "10000")); set.seed(as.integer(kv("seed", "2026")))
rd <- function(w) { f <- file.path(LG, sprintf("ask_eval_%s.csv", w)); if (!file.exists(f)) stop("no run of writer ", w, ": ", f); fread(f, select = c("id", "kept", "error", "secs")) }
X <- merge(rd(A), rd(Bw), by = "id", suffixes = c("_a", "_b"))
P <- X[!is.na(kept_a) & !is.na(kept_b) & error_a == FALSE & error_b == FALSE]
if (nrow(P) < 5) stop("fewer than 5 questions with numbers answered by both writers")
d <- P$kept_b - P$kept_a; n <- length(d)
bs <- replicate(NB, mean(sample(d, n, replace = TRUE))); ci <- unname(quantile(bs, c(0.025, 0.975)))
pf <- (sum(abs(replicate(NB, mean(d * sample(c(-1, 1), n, replace = TRUE)))) >= abs(mean(d))) + 1) / (NB + 1)
S <- data.table(time = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), a = A, b = Bw, questions = nrow(X), with_numbers_both = n,
                kept_a = round(mean(P$kept_a), 3), kept_b = round(mean(P$kept_b), 3), diff = round(mean(d), 3), ci_low = round(ci[1], 3), ci_high = round(ci[2], 3),
                p_signflip = signif(pf, 3), all_kept_a = round(mean(P$kept_a == 1), 3), all_kept_b = round(mean(P$kept_b == 1), 3),
                b_better = sum(d > 0), a_better = sum(d < 0), ties = sum(d == 0),
                median_secs_a = round(median(X[error_a == FALSE]$secs_a), 2), median_secs_b = round(median(X[error_b == FALSE]$secs_b), 2))
rf <- file.path(LG, "ask_eval_compare.csv"); fwrite(S, rf, append = file.exists(rf))
cat(sprintf("%s against %s on %d questions with numbers answered by both: numbers kept %.3f against %.3f, difference %+.3f (95%% CI %+.3f to %+.3f, sign-flip p %.3g); every number kept %.3f against %.3f; %s better on %d, %s on %d, %d equal; median %.2f s against %.2f s\n",
            Bw, A, n, S$kept_b, S$kept_a, S$diff, S$ci_low, S$ci_high, S$p_signflip, S$all_kept_b, S$all_kept_a, Bw, S$b_better, A, S$a_better, S$ties, S$median_secs_b, S$median_secs_a))
