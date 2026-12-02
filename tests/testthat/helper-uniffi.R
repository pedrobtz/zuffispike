# The fixture crate in tools/uniffi-fixture, built by cargo outside
# R CMD check; tools/ci/platform.sh sets ZUFFISPIKE_UNIFFI_LIB.
uniffi_fixture <- function() {
  path <- Sys.getenv("ZUFFISPIKE_UNIFFI_LIB")
  testthat::skip_if(!nzchar(path), "ZUFFISPIKE_UNIFFI_LIB not set")
  spike_uniffi_open(path)
}

# The serialised wire format, written by hand from UniFFI's format: at
# the top level a String is its UTF-8 bytes with no length; inside a
# buffer, integers are big-endian and a sequence is an i32 count first.
wire_string <- function(x) charToRaw(enc2utf8(x))
wire_i32s <- function(x) {
  writeBin(as.integer(c(length(x), x)), raw(), size = 4, endian = "big")
}
read_i32 <- function(x) readBin(x, "integer", size = 4, endian = "big")
