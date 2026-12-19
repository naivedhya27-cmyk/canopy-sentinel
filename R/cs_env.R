## cs_env.R - Canopy Sentinel: prints the compute environment the pipeline runs on (R, packages and versions, torch device, the pretrained vision backbones torchvision offers, the audio functions av and seewave offer), for the README and the model cards
## Use: Rscript R/cs_env.R [out=<file>]
args <- commandArgs(TRUE); out <- sub("^out=", "", grep("^out=", args, value = TRUE)[1])
pk <- c("torch", "torchvision", "luz", "av", "tuneR", "seewave", "soundecology", "signal", "magick", "shiny", "bslib", "leaflet", "plotly",
        "terra", "sf", "rgbif", "httr2", "ranger", "xgboost", "lightgbm", "data.table", "duckdb", "dbscan", "uwot", "mclust", "aricode",
        "pROC", "yardstick", "elevatr", "geodata", "warbleR", "monitoR", "bioacoustics", "testthat", "digest", "jsonlite", "DT", "rmarkdown", "pagedown")
v <- vapply(pk, function(p) tryCatch(as.character(packageVersion(p)), error = function(e) "not installed"), "")
lines <- c(sprintf("R %s on %s", getRversion(), R.version$platform), sprintf("%-14s %s", pk, v))
if (requireNamespace("torch", quietly = TRUE)) {
  lines <- c(lines, sprintf("torch cuda available: %s; threads %d", torch::cuda_is_available(), torch::torch_get_num_threads()))
}
if (requireNamespace("torchvision", quietly = TRUE)) {
  m <- grep("^model_", getNamespaceExports("torchvision"), value = TRUE)
  lines <- c(lines, "torchvision models:", paste(sort(m), collapse = " "))
}
if (requireNamespace("seewave", quietly = TRUE)) lines <- c(lines, "seewave indices present:", paste(intersect(c("ACI", "NDSI", "H", "sh", "th", "soundscapespec", "ffilter", "bwfilter", "spectro", "meanspec"), getNamespaceExports("seewave")), collapse = " "))
if (requireNamespace("av", quietly = TRUE)) lines <- c(lines, "av audio:", paste(grep("audio", getNamespaceExports("av"), value = TRUE), collapse = " "))
cat(lines, sep = "\n")
if (!is.na(out)) writeLines(lines, out)
