# Downloading one large file over several connections at once (ausparl#15).
#
# Zenodo is in Geneva. Far from Europe a single connection is limited by the round trip rather
# than by the user's bandwidth, so the file is fetched as several byte ranges in parallel. Each
# range writes into its own place in the one `.part` file, so no extra disk space is needed.
# `<part>.ranges` records how many bytes of each range are on disk, so an interrupted download
# resumes. A `.part` file without a `.ranges` file (from an earlier ausparl, or from a
# one-connection download) is finished by one connection.

# Files smaller than twice this are fetched over one connection, and no range is made smaller.
# (Functions, so tests can use small files.)
min_range_size_value <- function() 16 * 1024^2
# Download rounds: a range that fails is retried in the next round, up to this many in all.
max_rounds_value <- function() 5

# The number of connections `db_download()` uses by default.
default_connections <- function() {
  getOption("ausparl.download_connections", 8L)
}

check_connections <- function(connections, call) {
  ok <- rlang::is_scalar_integerish(connections) && !is.na(connections) &&
    connections >= 1 && connections <= 32
  if (!ok) {
    abort_input(c(
      "{.arg connections} must be a whole number from 1 to 32.",
      "x" = "It is {.obj_type_friendly {connections}}."
    ), call = call)
  }
  as.integer(connections)
}

# Downloads `url` into `destfile`, resuming a partial file. A failed transfer keeps the partial
# file (and its `.ranges` record) so the next call resumes it.
download_file <- function(url, destfile, size = NA_real_, connections = 1L,
                          call = rlang::caller_env()) {
  ranges <- ranges_path(destfile)
  legacy_part <- file.exists(destfile) && !file.exists(ranges)
  if (connections <= 1 || is.na(size) || size < 2 * min_range_size_value() || legacy_part) {
    unlink(ranges)
    return(download_file_single(url, destfile, call = call))
  }
  download_file_parallel(url, destfile, size, connections, call = call)
}

ranges_path <- function(destfile) paste0(destfile, ".ranges")

# The bytes of `destfile` already downloaded: from its `.ranges` record when there is one (the
# file's own size counts gaps not yet filled), else its size.
downloaded_bytes <- function(destfile) {
  state <- read_ranges(ranges_path(destfile))
  if (!is.null(state)) {
    return(sum(state$done))
  }
  if (file.exists(destfile)) file.size(destfile) else 0
}

# The byte ranges a file of `size` bytes is split into: `n` ranges of almost equal size, none
# smaller than `min_range_size_value()`. Offsets are doubles, since files can exceed 2^31 bytes.
plan_ranges <- function(size, connections) {
  n <- max(1, min(connections, floor(size / min_range_size_value())))
  starts <- floor(seq(0, size, length.out = n + 1))
  data.frame(from = starts[-(n + 1)], to = starts[-1] - 1)
}

# A `.ranges` record: line 1 the file size, then one line per range "from to done".
read_ranges <- function(path) {
  if (!file.exists(path)) {
    return(NULL)
  }
  lines <- tryCatch(readLines(path, warn = FALSE), error = function(e) character())
  if (length(lines) < 2) {
    return(NULL)
  }
  size <- suppressWarnings(as.numeric(lines[1]))
  parts <- strsplit(lines[-1], " ", fixed = TRUE)
  values <- suppressWarnings(lapply(parts, as.numeric))
  if (is.na(size) || any(lengths(values) != 3) || anyNA(unlist(values))) {
    return(NULL)
  }
  m <- do.call(rbind, values)
  list(size = size, from = m[, 1], to = m[, 2], done = m[, 3])
}

write_ranges <- function(path, size, from, to, done) {
  tmp <- paste0(path, ".tmp")
  num <- function(x) format(x, scientific = FALSE, trim = TRUE)
  writeLines(c(num(size), paste(num(from), num(to), num(done))), tmp)
  file.rename(tmp, path)
}

download_file_parallel <- function(url, destfile, size, connections, call) {
  fail <- function(detail) {
    abort_db(c(
      "The database download did not finish.",
      "x" = detail,
      "i" = "Run {.code db_download()} again with the same arguments to resume it."
    ), call = call)
  }
  ranges <- ranges_path(destfile)
  state <- read_ranges(ranges)
  plan <- plan_ranges(size, connections)
  # A record for another file size or another split cannot be resumed: start afresh.
  resumable <- !is.null(state) && identical(state$size, size) &&
    identical(state$from, plan$from) && identical(state$to, plan$to) && file.exists(destfile)
  if (!resumable) {
    unlink(c(destfile, ranges))
    state <- list(size = size, from = plan$from, to = plan$to, done = rep(0, nrow(plan)))
  }
  from <- state$from
  to <- state$to
  done <- pmin(state$done, to - from + 1)
  write_ranges(ranges, size, from, to, done)

  con <- file(destfile, if (file.exists(destfile)) "r+b" else "w+b")
  on.exit(close(con), add = TRUE)

  progress <- show_download_progress()
  if (progress) {
    bar <- cli::cli_progress_bar(
      format = paste0(
        "Downloading over {n_open} connection{?s} {cli::pb_bar} {cli::pb_percent} ",
        "| {format_size(cli::pb_current)} of {format_size(cli::pb_total)} | ETA {cli::pb_eta}"
      ),
      total = size, clear = FALSE, .envir = environment()
    )
  }
  n_open <- 0L

  for (round in seq_len(max_rounds_value())) {
    todo <- which(done < to - from + 1)
    if (length(todo) == 0) break
    # multiplex = FALSE: with HTTP/2 curl would otherwise carry every range over one TCP
    # connection, which is no faster than one download.
    pool <- curl::new_pool(total_con = length(todo), host_con = length(todo), multiplex = FALSE)
    status <- rep(NA_integer_, length(from))
    errors <- rep(NA_character_, length(from))
    for (i in todo) {
      local({
        i <- i
        handle <- curl::new_handle(
          url = url,
          range = paste0(format(from[i] + done[i], scientific = FALSE), "-",
                         format(to[i], scientific = FALSE)),
          # A connection that stalls for two minutes is dropped and retried in the next round.
          low_speed_limit = 1, low_speed_time = 120, connecttimeout = 60
        )
        writer <- function(data, final = FALSE) {
          if (length(data)) {
            seek(con, where = from[i] + done[i], rw = "write")
            writeBin(data, con)
            done[i] <<- done[i] + length(data)
          }
        }
        curl::multi_add(
          handle, pool = pool, data = writer,
          done = function(res) status[i] <<- res$status_code,
          fail = function(msg) errors[i] <<- msg
        )
      })
    }
    n_open <- length(todo)
    repeat {
      res <- curl::multi_run(timeout = 1, pool = pool)
      flush(con)
      write_ranges(ranges, size, from, to, done)
      if (progress) cli::cli_progress_update(id = bar, set = sum(done))
      if (res$pending == 0) break
    }
    # A server that ignores the range sends the whole file (200): the pieces would overlap.
    if (any(status[todo] == 200L, na.rm = TRUE)) {
      unlink(c(destfile, ranges))
      fail("The server did not send the byte ranges asked for. Set
            {.code options(ausparl.download_connections = 1)} and try again.")
    }
    bad_status <- todo[!is.na(status[todo]) & !(status[todo] %in% c(206L, 416L))]
    if (length(bad_status)) {
      fail(paste0("HTTP status ", status[bad_status[1]], "."))
    }
  }
  if (progress) cli::cli_progress_done(id = bar)
  if (any(done < to - from + 1)) {
    last_error <- utils::tail(stats::na.omit(errors), 1)
    fail(if (length(last_error)) last_error else "Some parts of the file did not arrive.")
  }
  flush(con)
  if (!isTRUE(file.size(destfile) == size)) {
    fail(paste0("The file is ", file.size(destfile), " bytes; ", format(size, scientific = FALSE),
                " were expected."))
  }
  unlink(ranges)
  invisible(destfile)
}
