test_that("libffi is the vendored version on a known target", {
  info <- spike_info()
  expect_identical(info$libffi_version, "3.8.2")
  expect_match(info$target, "^(X86_64|X86_WIN64|AARCH64)")
})

test_that("ffi_call and a call plan agree with the direct call", {
  for (x in c(0, 1.5, -2.25, 1e300, -Inf)) {
    expect_identical(spike_ffi(x), spike_direct(x))
    expect_identical(spike_plan(x), spike_direct(x))
  }
  expect_identical(spike_loop(1, 1000), spike_loop(0, 1000))
  expect_identical(spike_loop(2, 1000), spike_loop(0, 1000))
})

test_that("a closure with a C handler is callable", {
  expect_identical(spike_closure_add(2L, 40L), 42L)
  expect_identical(spike_closure_add(-7L, 7L), 0L)
})

test_that("qsort with an R comparator sorts as sort() does", {
  x <- c(3, 1, 2, -5, 10, 0.5, -1e300, 7)
  expect_identical(spike_qsort(x, function(a, b) sign(a - b)), sort(x))
  expect_identical(
    spike_qsort(x, function(a, b) sign(b - a)),
    sort(x, decreasing = TRUE)
  )
})

test_that("__int128 by value round-trips where libffi supports it", {
  r <- tryCatch(spike_i128(), error = function(e) conditionMessage(e))
  skip_if(!is.list(r), paste("not supported here:", r))
  expect_true(r$equal)
})
