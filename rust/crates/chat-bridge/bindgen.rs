//! Writes the Swift side of the bridge; run by `scripts/build-core.sh`.

fn main() {
    uniffi::uniffi_bindgen_main();
}
