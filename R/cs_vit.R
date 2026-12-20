## cs_vit.R - Canopy Sentinel self-supervised picture network: DINOv2 (ViT-S/14 or ViT-B/14, Apache-2.0, trained without any label) read from its published Hugging Face safetensors into R torch; the feature is the class token beside the mean of the patch tokens, as in DINOv2's own linear evaluation
## Use: source("R/cs_vit.R"); m <- cs_dinov2("base" | "small", dir = <folder holding config.json and model.safetensors>); with_no_grad(m(x)) for x of shape (n, 3, 224, 224) normalised as CS$mean and CS$sd
## Not: cs_pics.R backbone() - that builds the torchvision networks (ConvNeXt-Tiny and others) with the weights torchvision fetches; this builds the one network torchvision does not carry
suppressPackageStartupMessages(library(torch))

cs_dinov2_block <- nn_module("cs_dinov2_block",
  initialize = function(d, h, eps) {
    self$norm1 <- nn_layer_norm(d, eps = eps); self$norm2 <- nn_layer_norm(d, eps = eps)
    self$q <- nn_linear(d, d); self$k <- nn_linear(d, d); self$v <- nn_linear(d, d); self$o <- nn_linear(d, d)
    self$ls1 <- nn_parameter(torch_ones(d)); self$ls2 <- nn_parameter(torch_ones(d))
    self$fc1 <- nn_linear(d, 4L * d); self$fc2 <- nn_linear(4L * d, d); self$h <- h; self$d <- d
  },
  forward = function(x) {
    B <- x$size(1); N <- x$size(2); hd <- self$d %/% self$h
    y <- self$norm1(x); sp <- function(t) t$view(c(B, N, self$h, hd))$transpose(2, 3)
    a <- nnf_softmax(torch_matmul(sp(self$q(y)), sp(self$k(y))$transpose(3, 4)) / sqrt(hd), dim = 4)
    x <- x + self$ls1 * self$o(torch_matmul(a, sp(self$v(y)))$transpose(2, 3)$reshape(c(B, N, self$d)))
    x + self$ls2 * self$fc2(nnf_gelu(self$fc1(self$norm2(x))))
  })

cs_dinov2_net <- nn_module("cs_dinov2",
  initialize = function(d, L, h, p, npos, eps) {
    self$patch <- nn_conv2d(3, d, kernel_size = p, stride = p)
    self$cls <- nn_parameter(torch_zeros(1, 1, d)); self$pos <- nn_parameter(torch_zeros(1, npos, d))
    self$blocks <- nn_module_list(lapply(seq_len(L), function(i) cs_dinov2_block(d, h, eps)))
    self$norm <- nn_layer_norm(d, eps = eps); self$p <- p; self$d <- d
  },
  forward = function(x) {
    B <- x$size(1); gh <- x$size(3) %/% self$p; gw <- x$size(4) %/% self$p
    t <- self$patch(x)$flatten(start_dim = 3)$transpose(2, 3)
    n0 <- self$pos$size(2) - 1L; g0 <- as.integer(round(sqrt(n0))); pp <- self$pos[, 2:(n0 + 1L), , drop = FALSE]
    if (gh != g0 || gw != g0) {   # the published grid is 37 x 37 (518 px); bicubic to this picture's grid, with the 0.1 nudge the published code uses
      pp <- pp$reshape(c(1L, g0, g0, self$d))$permute(c(1, 4, 2, 3))
      pp <- nnf_interpolate(pp, scale_factor = c((gh + 0.1) / g0, (gw + 0.1) / g0), mode = "bicubic", align_corners = FALSE)
      pp <- pp$permute(c(1, 3, 4, 2))$reshape(c(1L, gh * gw, self$d))
    }
    t <- torch_cat(list(self$cls$expand(c(B, -1, -1)) + self$pos[, 1:1, , drop = FALSE], t + pp), dim = 2)
    for (i in seq_along(self$blocks)) t <- self$blocks[[i]](t)
    t <- self$norm(t)
    torch_cat(list(t[, 1, ], t[, 2:t$size(2), ]$mean(dim = 2)), dim = 2)
  })

cs_dinov2 <- function(size = "base", dir = NULL) {
  if (is.null(dir)) dir <- file.path(Sys.getenv("CS_DATA", "data"), "models", "hf", paste0("facebook__dinov2-", size))
  cf <- jsonlite::fromJSON(file.path(dir, "config.json")); W <- safetensors::safe_load_file(file.path(dir, "model.safetensors"), framework = "torch")
  d <- cf$hidden_size; L <- cf$num_hidden_layers; p <- cf$patch_size
  if (isTRUE(cf$use_swiglu_ffn)) stop("this reader covers the plain feed-forward DINOv2 sizes (small, base, large), not giant")
  m <- cs_dinov2_net(d, L, cf$num_attention_heads, p, W[["embeddings.position_embeddings"]]$size(2), cf$layer_norm_eps)
  used <- character()
  put <- function(par, key) { w <- W[[key]]; if (is.null(w)) stop("missing weight ", key)
    if (!identical(as.integer(par$shape), as.integer(w$shape))) stop(sprintf("%s: %s against %s", key, paste(w$shape, collapse = "x"), paste(par$shape, collapse = "x")))
    par$copy_(w$to(dtype = par$dtype)); used <<- c(used, key) }
  with_no_grad({
    put(m$patch$weight, "embeddings.patch_embeddings.projection.weight"); put(m$patch$bias, "embeddings.patch_embeddings.projection.bias")
    put(m$cls, "embeddings.cls_token"); put(m$pos, "embeddings.position_embeddings")
    for (i in seq_len(L)) { b <- m$blocks[[i]]; k <- sprintf("encoder.layer.%d.", i - 1L)
      put(b$norm1$weight, paste0(k, "norm1.weight")); put(b$norm1$bias, paste0(k, "norm1.bias"))
      for (z in c("q", "k", "v")) { nm <- c(q = "query", k = "key", v = "value")[[z]]
        put(b[[z]]$weight, paste0(k, "attention.attention.", nm, ".weight")); put(b[[z]]$bias, paste0(k, "attention.attention.", nm, ".bias")) }
      put(b$o$weight, paste0(k, "attention.output.dense.weight")); put(b$o$bias, paste0(k, "attention.output.dense.bias"))
      put(b$ls1, paste0(k, "layer_scale1.lambda1")); put(b$ls2, paste0(k, "layer_scale2.lambda1"))
      put(b$norm2$weight, paste0(k, "norm2.weight")); put(b$norm2$bias, paste0(k, "norm2.bias"))
      put(b$fc1$weight, paste0(k, "mlp.fc1.weight")); put(b$fc1$bias, paste0(k, "mlp.fc1.bias"))
      put(b$fc2$weight, paste0(k, "mlp.fc2.weight")); put(b$fc2$bias, paste0(k, "mlp.fc2.bias")) }
    put(m$norm$weight, "layernorm.weight"); put(m$norm$bias, "layernorm.bias") })
  left <- setdiff(names(W), c(used, "embeddings.mask_token")); if (length(left)) stop("weights not read: ", paste(head(left, 5), collapse = ", "))
  attr(m, "cs_weights") <- list(size = size, tensors = length(used), params = sum(vapply(m$parameters, function(t) t$numel(), 0)))
  m$eval(); m
}
