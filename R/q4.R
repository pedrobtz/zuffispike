#' Question 4: c2mir as a preprocessor, and a declaration parser
#'
#' `spike_c2mir_pp()` runs upstream `c2mir` in preprocess-only mode through
#' the standalone tool `tools/c2mir/c2mir-pp` (found from the
#' `ZUFFISPIKE_C2MIR_PP` environment variable), and `spike_cc_pp()` runs
#' the system compiler, `R CMD config CC`, with `-E`. Both preprocess a
#' one-line unit `#include <header>`.
#'
#' `spike_decl_table()` parses preprocessed text into a type table: one row
#' per function, variable, typedef, named struct or union, enum and
#' enumeration constant, with a canonical type string. Attributes are
#' dropped except `packed` and `aligned`, which are kept on struct
#' definitions with the `#pragma pack` state in force.
#' `spike_compare_tables()` lists the rows that differ between two tables.
#' `spike_packed_check()` is design §4.3's check: the files named in the
#' line markers whose raw text says `packed` or `pragma pack` while the
#' output from that file says neither.
#'
#' @param header Header name, as in `#include <header>`.
#' @param include_dirs Directories searched first.
#' @param defines Named character vector of macros to define.
#' @param tool Path to `c2mir-pp`.
#' @param text Preprocessed text, one string or a character vector of lines.
#' @param a,b Tables from `spike_decl_table()`.
#' @return `spike_c2mir_pp()` and `spike_cc_pp()` return a list of `ok`,
#'   `text` and `messages`; `spike_decl_table()` a data frame of `kind`,
#'   `name`, `type` and `file`, with the parse errors as attribute
#'   `"errors"`; `spike_compare_tables()` a data frame of `kind`, `name`,
#'   `a`, `b` and `file`; `spike_packed_check()` the files it fires on.
#' @name spike_q4
#' @export
spike_c2mir_pp <- function(header, include_dirs = character(),
                           defines = character(),
                           tool = Sys.getenv("ZUFFISPIKE_C2MIR_PP")) {
  if (!nzchar(tool) || !file.exists(tool)) {
    stop("no c2mir-pp tool: build tools/c2mir and set ZUFFISPIKE_C2MIR_PP")
  }
  args <- c(paste0("-I", include_dirs), def_args(defines))
  run_pp(tool, args, header)
}

#' @rdname spike_q4
#' @export
spike_cc_pp <- function(header, include_dirs = character(),
                        defines = character()) {
  cc <- strsplit(cc_command(), "[[:space:]]+")[[1]]
  args <- c(cc[-1], "-E", paste0("-I", include_dirs), def_args(defines))
  run_pp(cc[[1]], args, header)
}

cc_command <- function() {
  r <- file.path(R.home("bin"), "R")
  trimws(system2(r, c("CMD", "config", "CC"), stdout = TRUE))
}

def_args <- function(defines) {
  if (!length(defines)) return(character())
  paste0("-D", names(defines), "=", defines)
}

run_pp <- function(cmd, args, header) {
  src <- tempfile(fileext = ".c")
  out <- tempfile(fileext = ".i")
  err <- tempfile(fileext = ".txt")
  on.exit(unlink(c(src, out, err)))
  writeLines(sprintf("#include <%s>", header), src)
  status <- suppressWarnings(system2(cmd, shQuote(c(args, src)),
                                     stdout = out, stderr = err))
  list(ok = identical(as.integer(status), 0L), status = as.integer(status),
       text = if (file.exists(out)) readLines(out, warn = FALSE) else "",
       messages = if (file.exists(err)) readLines(err, warn = FALSE) else "")
}

# The system compiler's own include search list, from `cc -E -v`.
spike_cc_include_dirs <- function() {
  cc <- strsplit(cc_command(), "[[:space:]]+")[[1]]
  src <- tempfile(fileext = ".c")
  on.exit(unlink(src))
  writeLines("int x;", src)
  v <- suppressWarnings(system2(cc[[1]], shQuote(c(cc[-1], "-E", "-v", src)),
                                stdout = FALSE, stderr = TRUE))
  a <- grep("search starts here:", v, fixed = TRUE)
  b <- grep("End of search list.", v, fixed = TRUE)
  if (!length(a) || !length(b)) return(character())
  d <- trimws(v[seq.int(a[length(a)] + 1L, b[1] - 1L)])
  d <- d[!grepl("search starts here", d) & !grepl("framework directory", d)]
  normalizePath(d, winslash = "/", mustWork = FALSE)
}

# ---------------------------------------------------------------------------
# Tokens

tok_pattern <- paste0(
  "[A-Za-z_$][A-Za-z0-9_$]*", "|",
  "\\.?[0-9](?:[eEpP][-+]|[A-Za-z0-9_.])*", "|",
  "L?\"(?:\\\\.|[^\"\\\\])*\"", "|",
  "L?'(?:\\\\.|[^'\\\\])*'", "|",
  "\\.\\.\\.|->|<<=|>>=|<<|>>|[<>=!]=|&&|\\|\\||\\+\\+|--|[-+*/%&|^~!<>=?:;,.(){}\\[\\]#@]"
)

# One record per token: text and the file the line markers put it in. A
# `#pragma pack` line becomes one token "#pack:<args>"; other directives go.
tokenize <- function(text) {
  lines <- unlist(strsplit(text, "\n", fixed = TRUE))
  marker <- "^[[:space:]]*#[[:space:]]*(line[[:space:]]+)?([0-9]+)([[:space:]]+\"(([^\"\\\\]|\\\\.)*)\")?"
  is_dir <- grepl("^[[:space:]]*#", lines)
  is_marker <- grepl(marker, lines, perl = TRUE)
  mfile <- ifelse(is_marker & grepl(paste0(marker, ".*\""), lines, perl = TRUE),
                  sub(paste0(marker, ".*$"), "\\4", lines, perl = TRUE), NA)
  mfile <- gsub("\\\\\\\\", "\\\\", mfile)
  # carry the file forward
  file <- mfile
  file[!is_marker] <- NA
  idx <- cumsum(!is.na(file))
  known <- c(NA_character_, file[!is.na(file)])
  file_of_line <- known[idx + 1L]
  pack <- grepl("^[[:space:]]*#[[:space:]]*pragma[[:space:]]+pack\\b", lines, perl = TRUE)
  body <- lines
  body[is_dir & !pack] <- ""
  body[pack] <- paste0("#pack:", gsub("[[:space:]]", "",
                       sub("^[^(]*\\(([^)]*)\\).*$", "\\1", lines[pack])))
  m <- regmatches(body, gregexpr(paste0("#pack:[^ ]*|", tok_pattern), body, perl = TRUE))
  n <- lengths(m)
  list(tok = unlist(m, use.names = FALSE),
       file = rep(file_of_line, n))
}

drop_words <- c(
  "__extension__", "__restrict", "__restrict__", "restrict", "__inline",
  "__inline__", "inline", "_Nullable", "_Nonnull", "_Null_unspecified",
  "__nullable", "__nonnull", "__null_unspecified", "_Noreturn", "__cdecl",
  "__stdcall", "__fastcall", "__thiscall", "__vectorcall", "__unaligned",
  "__w64", "__ptr32", "__ptr64", "__forceinline", "_Nullable_result",
  "__volatile__", "__signed__", "__const", "__const__", "__signed",
  "__volatile"
)
renames <- c(`__volatile__` = "volatile", `__volatile` = "volatile",
             `__signed__` = "signed", `__signed` = "signed",
             `__const` = "const", `__const__` = "const")

# Drop attributes, asm labels, declspecs and spelling variants. `packed`
# and `aligned(n)` attributes become "@packed" and "@aligned(n)".
clean_tokens <- function(tk) {
  tok <- tk$tok
  file <- tk$file
  keep <- rep(TRUE, length(tok))
  n <- length(tok)
  i <- 1L
  close_paren <- function(j) {
    d <- 0L
    while (j <= n) {
      if (tok[j] == "(") d <- d + 1L
      if (tok[j] == ")") {
        d <- d - 1L
        if (d == 0L) return(j)
      }
      j <- j + 1L
    }
    n
  }
  attr_words <- c("__attribute__", "__attribute", "__declspec", "__asm__",
                  "__asm", "asm", "_Alignas", "__alignas_is_defined",
                  "__has_attribute")
  while (i <= n) {
    t <- tok[i]
    if (t %in% attr_words && i < n && tok[i + 1L] == "(") {
      j <- close_paren(i + 1L)
      inner <- tok[(i + 1L):j]
      marks <- character()
      if (t %in% c("__attribute__", "__attribute")) {
        if (any(inner %in% c("packed", "__packed__"))) marks <- "@packed"
        al <- which(inner %in% c("aligned", "__aligned__"))
        if (length(al)) {
          a <- al[1]
          if (a < length(inner) && inner[a + 1L] == "(") {
            e <- a + 1L
            d <- 0L
            repeat {
              if (inner[e] == "(") d <- d + 1L
              if (inner[e] == ")") d <- d - 1L
              if (d == 0L) break
              e <- e + 1L
            }
            marks <- c(marks, paste0("@aligned(", paste(inner[(a + 2L):(e - 1L)], collapse = " "), ")"))
          } else {
            marks <- c(marks, "@aligned")
          }
        }
      }
      if (t == "_Alignas") {
        marks <- paste0("@aligned(", paste(inner[-c(1L, length(inner))], collapse = " "), ")")
      }
      keep[i:j] <- FALSE
      if (length(marks)) {
        tok[i] <- paste(marks, collapse = " ")
        keep[i] <- TRUE
      }
      i <- j + 1L
      next
    }
    if (t %in% names(renames)) tok[i] <- renames[[t]]
    else if (t %in% drop_words) keep[i] <- FALSE
    i <- i + 1L
  }
  tok <- tok[keep]
  file <- file[keep]
  # split joined marks
  sp <- strsplit(tok, " (?=@)", perl = TRUE)
  list(tok = unlist(sp, use.names = FALSE), file = rep(file, lengths(sp)))
}

# ---------------------------------------------------------------------------
# Parser

type_kw <- c("void", "char", "short", "int", "long", "float", "double",
             "signed", "unsigned", "_Bool", "_Complex", "__int128",
             "_Float128", "__float128", "_Float16", "__fp16", "_Float32",
             "_Float64", "_Float32x", "_Float64x", "__bf16", "_Float128x")
qual_kw <- c("const", "volatile", "_Atomic")
storage_kw <- c("typedef", "extern", "static", "auto", "register",
                "_Thread_local", "__thread", "thread_local")
builtin_types <- c("__builtin_va_list", "__gnuc_va_list", "__int128_t",
                   "__uint128_t")

canon_arith <- function(s) {
  if (!length(s)) return("int")
  cnt <- function(w) sum(s == w)
  u <- cnt("unsigned") > 0
  sg <- cnt("signed") > 0
  l <- cnt("long")
  base <- setdiff(s, c("unsigned", "signed", "long", "short", "int"))
  if (length(base)) {
    b <- paste(base, collapse = " ")
    if (b == "char") return(if (u) "unsigned char" else if (sg) "signed char" else "char")
    if (b == "__int128") return(if (u) "unsigned __int128" else "__int128")
    if (b == "double" && l > 0) return("long double")
    if ("_Complex" %in% base) return(paste(c(if (l) "long", sort(base)), collapse = " "))
    return(b)
  }
  core <- if (cnt("short")) "short" else if (l >= 2) "long long" else if (l == 1) "long" else "int"
  if (u) paste("unsigned", core) else core
}

new_parser <- function(tk) {
  p <- new.env(parent = emptyenv())
  p$tok <- tk$tok
  p$file <- tk$file
  p$n <- length(tk$tok)
  p$i <- 1L
  p$typedefs <- new.env(parent = emptyenv())
  for (b in builtin_types) assign(b, TRUE, envir = p$typedefs)
  p$rows <- list()
  p$errors <- character()
  p$pack <- character()       # #pragma pack stack, "" = default
  p$pack_now <- ""
  p
}

peek <- function(p, k = 0L) {
  j <- p$i + k
  if (j > p$n) "<EOF>" else p$tok[j]
}
advance <- function(p) {
  t <- peek(p)
  p$i <- p$i + 1L
  t
}
expect <- function(p, t) {
  if (peek(p) != t) stop(sprintf("expected '%s', got '%s'", t, peek(p)))
  advance(p)
}
is_typedef_name <- function(p, t) exists(t, envir = p$typedefs, inherits = FALSE)

add_row <- function(p, kind, name, type, file) {
  p$rows[[length(p$rows) + 1L]] <- c(kind, name, type, if (is.na(file)) "" else file)
}

# Skip balanced brackets from an opening token; return their tokens.
skip_balanced <- function(p) {
  open <- advance(p)
  close <- c(`(` = ")", `[` = "]", `{` = "}")[[open]]
  d <- 1L
  start <- p$i
  while (d > 0L && p$i <= p$n) {
    t <- advance(p)
    if (t == open) d <- d + 1L
    if (t == close) d <- d - 1L
  }
  if (p$i - 2L >= start) p$tok[start:(p$i - 2L)] else character()
}

pragma_pack <- function(p, t) {
  a <- strsplit(sub("^#pack:", "", t), ",", fixed = TRUE)[[1]]
  if (!length(a) || identical(a, "")) {
    p$pack_now <- ""
  } else if (a[1] == "push") {
    p$pack <- c(p$pack, p$pack_now)
    if (length(a) >= 2) p$pack_now <- a[length(a)]
  } else if (a[1] == "pop") {
    if (length(p$pack)) {
      p$pack_now <- p$pack[length(p$pack)]
      p$pack <- p$pack[-length(p$pack)]
    } else {
      p$pack_now <- ""
    }
  } else if (a[1] == "show") {
    invisible()
  } else {
    p$pack_now <- a[1]
  }
}

# Declaration specifiers: a list of base type, storage and marks.
parse_specs <- function(p) {
  storage <- character()
  quals <- character()
  arith <- character()
  base <- NULL
  repeat {
    t <- peek(p)
    if (t %in% storage_kw) {
      storage <- c(storage, advance(p))
    } else if (t %in% qual_kw) {
      advance(p)
      if (t == "_Atomic" && peek(p) == "(") {
        inner <- skip_balanced(p)
        base <- paste0("_Atomic(", paste(inner, collapse = " "), ")")
      } else {
        quals <- c(quals, t)
      }
    } else if (startsWith(t, "@") || startsWith(t, "#pack:")) {
      if (startsWith(t, "#pack:")) pragma_pack(p, t)
      advance(p)
    } else if (t %in% type_kw) {
      arith <- c(arith, advance(p))
    } else if (t %in% c("struct", "union")) {
      base <- parse_struct(p)
    } else if (t == "enum") {
      base <- parse_enum(p)
    } else if (t %in% c("__typeof__", "typeof", "__typeof")) {
      advance(p)
      base <- paste0("typeof(", paste(skip_balanced(p), collapse = " "), ")")
    } else if (is.null(base) && !length(arith) &&
               grepl("^[A-Za-z_$]", t) && (is_typedef_name(p, t) ||
                 grepl("^[A-Za-z_$]|^[*(]$", peek(p, 1L)) &&
                 !peek(p, 1L) %in% c(qual_kw, "("))) {
      base <- advance(p)
      if (!is_typedef_name(p, base)) p$errors <- c(p$errors, paste("unknown type name", base))
    } else {
      break
    }
  }
  if (is.null(base)) {
    if (!length(arith) && !length(quals) && !length(storage)) stop(sprintf("no type at '%s'", peek(p)))
    base <- canon_arith(arith)
  }
  q <- unique(quals)
  list(type = paste(c(sort(q), base), collapse = " "), storage = storage)
}

parse_struct <- function(p) {
  kw <- advance(p)
  file <- p$file[p$i - 1L]
  marks <- character()
  while (startsWith(peek(p), "@")) marks <- c(marks, advance(p))
  tag <- NULL
  if (grepl("^[A-Za-z_$]", peek(p))) tag <- advance(p)
  while (startsWith(peek(p), "@")) marks <- c(marks, advance(p))
  if (peek(p) != "{") {
    return(paste(kw, tag))
  }
  pack <- p$pack_now
  advance(p)
  fields <- character()
  while (peek(p) != "}" && peek(p) != "<EOF>") {
    t <- peek(p)
    if (startsWith(t, "#pack:")) {
      pragma_pack(p, advance(p))
      next
    }
    if (t == ";") {
      advance(p)
      next
    }
    if (t %in% c("_Static_assert", "static_assert")) {
      skip_to_semi(p)
      next
    }
    sp <- parse_specs(p)
    if (peek(p) == ";") {
      fields <- c(fields, paste0("<anon>: ", sp$type))
      advance(p)
      next
    }
    repeat {
      if (peek(p) == ":") {
        advance(p)
        w <- collect_until(p, c(",", ";"))
        fields <- c(fields, paste0("<pad>: ", sp$type, " : ", w))
      } else {
        d <- parse_declarator(p)
        ty <- d$apply(sp$type)
        if (peek(p) == ":") {
          advance(p)
          ty <- paste0(ty, " : ", collect_until(p, c(",", ";")))
        }
        while (startsWith(peek(p), "@")) ty <- paste(ty, advance(p))
        fields <- c(fields, paste0(d$name, ": ", ty))
      }
      if (peek(p) == ",") {
        advance(p)
        next
      }
      break
    }
    expect(p, ";")
  }
  expect(p, "}")
  while (startsWith(peek(p), "@")) marks <- c(marks, advance(p))
  attrs <- c(unique(marks), if (nzchar(pack)) paste0("pack(", pack, ")"))
  body <- paste0("{", paste(fields, collapse = "; "), "}",
                 if (length(attrs)) paste0(" ", paste(attrs, collapse = " ")))
  if (is.null(tag)) {
    return(paste(kw, body))
  }
  add_row(p, kw, tag, body, file)
  paste(kw, tag)
}

parse_enum <- function(p) {
  advance(p)
  file <- p$file[p$i - 1L]
  while (startsWith(peek(p), "@")) advance(p)
  tag <- NULL
  if (grepl("^[A-Za-z_$]", peek(p))) tag <- advance(p)
  while (startsWith(peek(p), "@")) advance(p)
  if (peek(p) == ":") { # C23 fixed underlying type
    advance(p)
    collect_until(p, "{")
  }
  if (peek(p) != "{") return(paste("enum", tag))
  advance(p)
  names <- character()
  while (peek(p) != "}" && peek(p) != "<EOF>") {
    nm <- advance(p)
    while (startsWith(peek(p), "@")) advance(p)
    val <- ""
    if (peek(p) == "=") {
      advance(p)
      val <- collect_until(p, c(",", "}"))
    }
    add_row(p, "enumerator", nm, val, file)
    names <- c(names, nm)
    if (peek(p) == ",") advance(p)
  }
  expect(p, "}")
  while (startsWith(peek(p), "@")) advance(p)
  body <- paste0("{", paste(names, collapse = ", "), "}")
  if (is.null(tag)) return(paste("enum", body))
  add_row(p, "enum", tag, body, file)
  paste("enum", tag)
}

# Tokens up to (not including) one of `stops` at depth 0, joined.
collect_until <- function(p, stops) {
  out <- character()
  d <- 0L
  while (p$i <= p$n) {
    t <- peek(p)
    if (d == 0L && t %in% stops) break
    if (t %in% c("(", "[", "{")) d <- d + 1L
    if (t %in% c(")", "]", "}")) d <- d - 1L
    out <- c(out, advance(p))
  }
  paste(out, collapse = " ")
}

skip_to_semi <- function(p) {
  collect_until(p, ";")
  if (peek(p) == ";") advance(p)
}

# A declarator: list(name, apply = function(base) full type).
parse_declarator <- function(p) {
  ptrs <- list()
  while (peek(p) %in% c("*", "^")) {
    kind <- if (advance(p) == "*") "ptr" else "block"
    q <- character()
    while (peek(p) %in% qual_kw || startsWith(peek(p), "@")) {
      t <- advance(p)
      if (t %in% qual_kw) q <- c(q, t)
    }
    ptrs[[length(ptrs) + 1L]] <- list(kind = kind, q = sort(unique(q)))
  }
  while (startsWith(peek(p), "@")) advance(p)
  name <- ""
  inner <- NULL
  t <- peek(p)
  if (t == "(" && (peek(p, 1L) %in% c("*", "^", "(", "[") ||
                   startsWith(peek(p, 1L), "@") ||
                   (grepl("^[A-Za-z_$]", peek(p, 1L)) &&
                    !is_typedef_name(p, peek(p, 1L)) &&
                    !peek(p, 1L) %in% c(type_kw, qual_kw, storage_kw,
                                        "struct", "union", "enum")))) {
    advance(p)
    inner <- parse_declarator(p)
    expect(p, ")")
    name <- inner$name
  } else if (grepl("^[A-Za-z_$]", t) && !t %in% c(type_kw, qual_kw)) {
    name <- advance(p)
  }
  suffixes <- list()
  repeat {
    while (startsWith(peek(p), "@")) advance(p)
    if (peek(p) == "[") {
      advance(p)
      sz <- collect_until(p, "]")
      expect(p, "]")
      sz <- gsub("\\b(static|const|volatile|restrict)\\b ?", "", sz)
      suffixes[[length(suffixes) + 1L]] <- list(kind = "array", v = trimws(sz))
    } else if (peek(p) == "(") {
      suffixes[[length(suffixes) + 1L]] <- list(kind = "fn", v = parse_params(p))
    } else {
      break
    }
  }
  apply <- function(base) {
    ty <- base
    for (pt in ptrs) {
      ty <- paste0(paste(c(pt$q, ""), collapse = " "), pt$kind, "(", ty, ")")
    }
    for (s in rev(suffixes)) {
      ty <- if (s$kind == "array") paste0("array[", s$v, "](", ty, ")")
            else paste0("fn(", paste(s$v, collapse = ", "), ") -> ", ty)
    }
    if (!is.null(inner)) ty <- inner$apply(ty)
    ty
  }
  list(name = name, apply = apply)
}

parse_params <- function(p) {
  expect(p, "(")
  out <- character()
  if (peek(p) == ")") {
    advance(p)
    return("<unspecified>")
  }
  repeat {
    if (peek(p) == "...") {
      advance(p)
      out <- c(out, "...")
    } else if (grepl("^[A-Za-z_$]", peek(p)) && peek(p, 1L) %in% c(",", ")") &&
               !is_typedef_name(p, peek(p)) && !peek(p) %in% c(type_kw, qual_kw)) {
      out <- c(out, paste0("<kr ", advance(p), ">"))
    } else {
      sp <- parse_specs(p)
      d <- parse_declarator(p)
      ty <- d$apply(sp$type)
      # Parameter adjustment: arrays and functions become pointers.
      if (startsWith(ty, "array[")) ty <- paste0("ptr(", sub("^array\\[[^]]*\\]\\((.*)\\)$", "\\1", ty), ")")
      else if (startsWith(ty, "fn(")) ty <- paste0("ptr(", ty, ")")
      out <- c(out, ty)
    }
    if (peek(p) == ",") {
      advance(p)
      next
    }
    break
  }
  expect(p, ")")
  if (identical(out, "void")) out <- character()
  out
}

parse_top <- function(p) {
  t <- peek(p)
  if (startsWith(t, "#pack:")) {
    pragma_pack(p, advance(p))
    return(invisible())
  }
  if (t == ";") {
    advance(p)
    return(invisible())
  }
  if (t %in% c("_Static_assert", "static_assert")) {
    skip_to_semi(p)
    return(invisible())
  }
  file <- p$file[p$i]
  sp <- parse_specs(p)
  if (peek(p) == ";") {
    advance(p)
    return(invisible())
  }
  repeat {
    d <- parse_declarator(p)
    ty <- d$apply(sp$type)
    while (startsWith(peek(p), "@")) advance(p)
    if (peek(p) == "{") {
      skip_balanced(p)
      add_row(p, "function", d$name, ty, file)
      return(invisible())
    }
    if (peek(p) == "=") {
      advance(p)
      collect_until(p, c(",", ";"))
    }
    if ("typedef" %in% sp$storage) {
      assign(d$name, TRUE, envir = p$typedefs)
      add_row(p, "typedef", d$name, ty, file)
    } else if (startsWith(ty, "fn(")) {
      add_row(p, "function", d$name, ty, file)
    } else if (nzchar(d$name)) {
      add_row(p, "variable", d$name, ty, file)
    }
    if (peek(p) == ",") {
      advance(p)
      next
    }
    break
  }
  expect(p, ";")
}

#' @rdname spike_q4
#' @export
spike_decl_table <- function(text) {
  tk <- clean_tokens(tokenize(paste(text, collapse = "\n")))
  p <- new_parser(tk)
  while (p$i <= p$n) {
    start <- p$i
    ok <- tryCatch({
      parse_top(p)
      TRUE
    }, error = function(e) {
      p$errors <- c(p$errors, sprintf("%s: %s near `%s`", p$file[min(start, p$n)],
                                      conditionMessage(e),
                                      paste(p$tok[start:min(p$n, start + 12L)], collapse = " ")))
      FALSE
    })
    if (!ok) {
      # Recover at the next ';' or '}' at depth 0 after the start.
      p$i <- start
      d <- 0L
      while (p$i <= p$n) {
        t <- advance(p)
        if (t %in% c("(", "[", "{")) d <- d + 1L
        if (t %in% c(")", "]", "}")) {
          d <- d - 1L
          if (d == 0L && t == "}" && peek(p) != ";" && !grepl("^[A-Za-z_*(]", peek(p))) break
        }
        if (d <= 0L && t == ";") break
      }
    }
  }
  if (!length(p$rows)) {
    tab <- data.frame(kind = character(), name = character(), type = character(),
                      file = character())
  } else {
    m <- do.call(rbind, p$rows)
    tab <- data.frame(kind = m[, 1], name = m[, 2], type = m[, 3], file = m[, 4])
  }
  # One row per kind and name; redeclarations with other types are joined.
  key <- paste(tab$kind, tab$name)
  tab <- tab[!duplicated(paste(key, tab$type)), , drop = FALSE]
  key <- paste(tab$kind, tab$name)
  if (anyDuplicated(key)) {
    ty <- tapply(tab$type, factor(key, unique(key)), function(x) paste(sort(x), collapse = " | "))
    tab <- tab[!duplicated(key), , drop = FALSE]
    tab$type <- unname(ty[paste(tab$kind, tab$name)])
  }
  rownames(tab) <- NULL
  attr(tab, "errors") <- unique(p$errors)
  tab
}

#' @rdname spike_q4
#' @export
spike_compare_tables <- function(a, b) {
  ka <- paste(a$kind, a$name)
  kb <- paste(b$kind, b$name)
  keys <- union(ka, kb)
  ta <- a$type[match(keys, ka)]
  tb <- b$type[match(keys, kb)]
  fa <- a$file[match(keys, ka)]
  fb <- b$file[match(keys, kb)]
  diff <- is.na(ta) | is.na(tb) | ta != tb
  sp <- regexpr(" ", keys[diff], fixed = TRUE)
  ra <- resolve_types(ta[diff], a)
  rb <- resolve_types(tb[diff], b)
  data.frame(kind = substr(keys[diff], 1L, sp - 1L),
             name = substr(keys[diff], sp + 1L, nchar(keys[diff])),
             a = ta[diff], b = tb[diff],
             same_resolved = !is.na(ra) & !is.na(rb) & ra == rb,
             file = ifelse(is.na(fa[diff]), fb[diff], fa[diff]))
}

# Replace typedef names by what they name, through the table's own
# typedefs, so that `int_least8_t: int8_t` and `int_least8_t: signed char`
# compare equal. Struct, union and enum tags and field names are kept.
resolve_types <- function(types, tab) {
  td <- tab[tab$kind == "typedef", , drop = FALSE]
  map <- stats::setNames(sub(" [|] .*$", "", td$type), td$name)
  one <- function(x) {
    if (is.na(x)) return(NA_character_)
    x <- sub(" [|] .*$", "", x)
    for (k in 1:12) {
      parts <- regmatches(x, gregexpr("[A-Za-z_$][A-Za-z0-9_$]*|[^A-Za-z_$]+", x))[[1]]
      prev <- c("", parts[-length(parts)])
      nxt <- c(parts[-1], "")
      hit <- parts %in% names(map) & !grepl("(struct|union|enum) $", prev) &
        !startsWith(nxt, ":")
      if (!any(hit)) break
      parts[hit] <- map[parts[hit]]
      x <- paste(parts, collapse = "")
    }
    x
  }
  vapply(types, one, character(1), USE.NAMES = FALSE)
}

#' @rdname spike_q4
#' @export
spike_packed_check <- function(text) {
  tk <- tokenize(paste(text, collapse = "\n"))
  lines <- unlist(strsplit(paste(text, collapse = "\n"), "\n", fixed = TRUE))
  files <- unique(tk$file[!is.na(tk$file)])
  files <- files[file.exists(files)]
  pat <- "packed|pragma[[:space:]]+pack"
  fired <- character()
  # The output attributed to each file: tokens, plus its #pragma pack lines.
  for (f in files) {
    raw <- readLines(f, warn = FALSE)
    if (!any(grepl(pat, raw))) next
    out <- tk$tok[!is.na(tk$file) & tk$file == f]
    if (!any(grepl("packed", out)) && !any(startsWith(out, "#pack:"))) {
      fired <- c(fired, f)
    }
  }
  fired
}
