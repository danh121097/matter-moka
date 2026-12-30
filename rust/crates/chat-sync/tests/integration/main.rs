//! The sync engine against a real Mattermost server, such as the seeded
//! dev server (docs/dev-server.md):
//!
//! ```text
//! CHAT_TEST_SERVER=http://localhost:8065 CHAT_TEST_PASSWORD='Password1!' \
//!     cargo test -p chat-sync --test integration
//! ```
//!
//! Without `CHAT_TEST_SERVER` every test returns at once. Each test makes
//! its own team, users and channel through the admin account, so the tests run in
//! parallel without seeing each other's posts or read state.
#![allow(clippy::unwrap_used)] // Tests unwrap.

#[path = "../../../chat-api/tests/common/mod.rs"]
mod common;
mod crt;
mod load;
mod reconnect;
mod world;
mod writes;
