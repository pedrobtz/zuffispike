test_that("contract version and checksums match the generated bindings", {
  lib <- uniffi_fixture()
  fns <- c("check_text", "checked_div", "greet", "panics", "sum")
  meta <- spike_uniffi_meta(lib, "zuffi_fixture", fns)
  # Oracle: the values UniFFI 0.33's Swift bindings check at load, from
  # `uniffi-bindgen generate --language swift` on the same crate.
  expect_identical(meta$contract_version, 33L)
  expect_identical(
    meta$checksums,
    c(check_text = 56827L, checked_div = 15720L, greet = 39427L,
      panics = 60120L, sum = 56605L)
  )
})

test_that("a RustBuffer goes in and comes out by value", {
  lib <- uniffi_fixture()
  r <- spike_uniffi_call(lib, "zuffi_fixture", "greet",
                         list(wire_string("R")), "rb")
  expect_identical(r$code, 0L)
  expect_identical(rawToChar(r$value), "Hello, R!")
  expect_null(r$error)
})

test_that("Rust sees exactly the bytes R sent", {
  lib <- uniffi_fixture()
  call <- function(s) {
    spike_uniffi_call(lib, "zuffi_fixture", "check_text",
                      list(wire_string(s)), "i8")$value
  }
  # Escapes, so that the string is UTF-8 whatever the session locale.
  expect_identical(call("h\u00e9llo, w\u00f6rld \U0001F980"), 1L)
  expect_identical(call("hello, world"), 0L)
})

test_that("a serialised sequence arrives whole", {
  lib <- uniffi_fixture()
  xs <- c(1L, -2L, .Machine$integer.max, .Machine$integer.max, -7L)
  r <- spike_uniffi_call(lib, "zuffi_fixture", "sum", list(wire_i32s(xs)),
                         "i64")
  expect_identical(r$value, sum(as.double(xs)))
  r <- spike_uniffi_call(lib, "zuffi_fixture", "sum",
                         list(wire_i32s(integer())), "i64")
  expect_identical(r$value, 0)
})

test_that("a typed error comes back through RustCallStatus", {
  lib <- uniffi_fixture()
  div <- function(a, b) {
    spike_uniffi_call(lib, "zuffi_fixture", "checked_div", list(a, b), "i32")
  }
  ok <- div(7L, 2L)
  expect_identical(ok$code, 0L)
  expect_identical(ok$value, 3L)
  # Variants are numbered from 1: DivideByZero, Overflow.
  zero <- div(1L, 0L)
  expect_identical(zero$code, 1L)
  expect_identical(read_i32(zero$error), 1L)
  # INT32_MIN is NA_integer_ in R. The spike passes it on unchecked to
  # reach Overflow; zuffi must refuse NA here (design D5).
  over <- div(NA_integer_, -1L)
  expect_identical(over$code, 1L)
  expect_identical(read_i32(over$error), 2L)
})

test_that("a panic is caught and its message returned", {
  lib <- uniffi_fixture()
  r <- spike_uniffi_call(lib, "zuffi_fixture", "panics",
                         list(wire_string("from R")), "i32")
  expect_identical(r$code, 2L)
  expect_identical(rawToChar(r$error), "from R")
  # The library is usable after a panic.
  r <- spike_uniffi_call(lib, "zuffi_fixture", "greet",
                         list(wire_string("again")), "rb")
  expect_identical(rawToChar(r$value), "Hello, again!")
})
