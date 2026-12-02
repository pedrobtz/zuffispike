//! Each function exercises one part of the UniFFI ABI that zuffi's runtime
//! must handle in C: a `RustBuffer` in and out by value, the serialised
//! wire format, a typed error and a panic through `RustCallStatus`.
uniffi::setup_scaffolding!();

/// A string in, a string out: one `RustBuffer` each way.
#[uniffi::export]
pub fn greet(name: String) -> String {
    format!("Hello, {name}!")
}

/// The Rust side checks the bytes it received, non-ASCII included.
#[uniffi::export]
pub fn check_text(s: String) -> bool {
    s == "h\u{e9}llo, w\u{f6}rld \u{1F980}"
}

/// A sequence in the serialised wire format: an i32 count, then each
/// element, big-endian.
#[uniffi::export]
pub fn sum(xs: Vec<i32>) -> i64 {
    xs.iter().map(|&x| x as i64).sum()
}

#[derive(Debug, uniffi::Error)]
pub enum MathError {
    DivideByZero,
    Overflow,
}

impl std::fmt::Display for MathError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}

impl std::error::Error for MathError {}

/// A typed error: `RustCallStatus` code 1 and the error, serialised.
#[uniffi::export]
pub fn checked_div(a: i32, b: i32) -> Result<i32, MathError> {
    if b == 0 {
        return Err(MathError::DivideByZero);
    }
    a.checked_div(b).ok_or(MathError::Overflow)
}

/// A panic: `RustCallStatus` code 2 and the message.
#[uniffi::export]
pub fn panics(msg: String) -> i32 {
    panic!("{msg}")
}
