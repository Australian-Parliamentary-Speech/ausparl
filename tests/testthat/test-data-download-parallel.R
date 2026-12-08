# The parallel download (ausparl#15), with curl's multi interface replaced by a fake server that
# answers each range request from `source`, a raw vector standing in for the file on Zenodo.

local_fake_ranges <- function(source, status = 206L, stop_after = Inf, env = parent.frame()) {
  served <- new.env()
  served$requests <- character()
  served$bytes <- 0
  local_mocked_bindings(
    new_pool = function(...) "pool",
    new_handle = function(url, range, ...) {
      stopifnot(identical(url, "https://example.org/f"))
      list(range = range)
    },
    multi_add = function(handle, pool, data, done, fail) {
      served$requests <- c(served$requests, handle$range)
      bounds <- as.numeric(strsplit(handle$range, "-", fixed = TRUE)[[1]])
      body <- if (status == 200L) source else source[(bounds[1] + 1):(bounds[2] + 1)]
      # Deliver in chunks, so a range is written in several pieces as from a real connection.
      starts <- seq(1, length(body), by = 7)
      for (s in starts) {
        if (served$bytes >= stop_after) {
          fail("Connection reset by peer")
          return(invisible())
        }
        chunk <- body[s:min(length(body), s + 6)]
        data(chunk)
        served$bytes <- served$bytes + length(chunk)
      }
      done(list(status_code = status))
    },
    multi_run = function(...) list(success = 0, error = 0, pending = 0),
    .package = "curl", .env = env
  )
  # Small ranges, so a test file of a few hundred bytes is split into several.
  local_mocked_bindings(min_range_size_value = function() 50, .env = env)
  served
}

source_bytes <- function(n = 1000) as.raw(sample(0:255, n, replace = TRUE))

test_that("plan_ranges covers the whole file with no gaps or overlaps", {
  local_mocked_bindings(min_range_size_value = function() 16 * 1024^2)
  size <- 9448992768
  plan <- plan_ranges(size, 8)
  expect_identical(nrow(plan), 8L)
  expect_identical(plan$from[1], 0)
  expect_identical(plan$to[8], size - 1)
  expect_identical(plan$from[-1], plan$to[-8] + 1)
  # A small file gets fewer ranges, none smaller than the minimum.
  expect_identical(nrow(plan_ranges(40 * 1024^2, 8)), 2L)
})

test_that("a parallel download writes every range into place", {
  withr::local_options(ausparl.download_progress = FALSE)
  src <- source_bytes(1000)
  served <- local_fake_ranges(src)
  part <- withr::local_tempfile()
  download_file("https://example.org/f", part, size = 1000, connections = 4)
  expect_identical(readBin(part, "raw", 2000), src)
  expect_length(served$requests, 4)
  expect_false(file.exists(ranges_path(part)))
})

test_that("an interrupted parallel download resumes each range where it stopped", {
  withr::local_options(ausparl.download_progress = FALSE)
  src <- source_bytes(1000)
  part <- withr::local_tempfile()
  first <- local_fake_ranges(src, stop_after = 400)
  local_mocked_bindings(max_rounds_value = function() 1)
  expect_error(
    download_file("https://example.org/f", part, size = 1000, connections = 4),
    class = "ausparl_db_error"
  )
  # The record counts exactly the bytes that arrived before the connection broke.
  state <- read_ranges(ranges_path(part))
  arrived <- first$bytes
  expect_gte(arrived, 400)
  expect_lt(arrived, 1000)
  expect_identical(sum(state$done), arrived)
  expect_identical(downloaded_bytes(part), arrived)

  served <- local_fake_ranges(src)
  download_file("https://example.org/f", part, size = 1000, connections = 4)
  expect_identical(readBin(part, "raw", 2000), src)
  # Only the missing bytes were asked for again.
  got <- vapply(strsplit(served$requests, "-"), function(b) diff(as.numeric(b)) + 1, numeric(1))
  expect_identical(sum(got), 1000 - arrived)
})

test_that("a server that ignores the ranges is an error, and the partial file is removed", {
  withr::local_options(ausparl.download_progress = FALSE)
  local_fake_ranges(source_bytes(1000), status = 200L)
  part <- withr::local_tempfile()
  expect_error(
    download_file("https://example.org/f", part, size = 1000, connections = 4),
    class = "ausparl_db_error"
  )
  expect_false(file.exists(part))
  expect_false(file.exists(ranges_path(part)))
})

test_that("a partial file from an earlier ausparl is finished over one connection", {
  part <- withr::local_tempfile()
  writeBin(as.raw(1:10), part)
  used <- NULL
  local_mocked_bindings(
    download_file_single = function(url, destfile, call) used <<- "single",
    download_file_parallel = function(...) used <<- "parallel"
  )
  download_file("u", part, size = 1e9, connections = 8)
  expect_identical(used, "single")
  unlink(part)
  download_file("u", part, size = 1e9, connections = 8)
  expect_identical(used, "parallel")
  download_file("u", part, size = 1e9, connections = 1)
  expect_identical(used, "single")
})

test_that("connections must be a whole number from 1 to 32", {
  expect_identical(check_connections(8, rlang::current_env()), 8L)
  expect_error(check_connections(0, rlang::current_env()), class = "ausparl_input_error")
  expect_error(check_connections(1.5, rlang::current_env()), class = "ausparl_input_error")
  expect_error(check_connections("8", rlang::current_env()), class = "ausparl_input_error")
})

test_that("the background script passes connections on", {
  withr::local_envvar(R_USER_DATA_DIR = withr::local_tempdir())
  local_mocked_bindings(R_user_dir = function(...) withr::local_tempdir(.local_envir = globalenv()),
                        .package = "tools")
  script <- write_background_script(FALSE, NULL, progress = FALSE, connections = 12)
  expect_match(readLines(script), "connections = 12L", fixed = TRUE, all = FALSE)
})
