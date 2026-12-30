//! The only part of the Rust side that Swift sees. It turns what the sync engine reports into
//! rows that are ready to draw, and hands the engine what the person does. What Mattermost data
//! means is decided in `chat-model`; how it looks, in Swift.

mod changes;
mod emoji;
mod files;
mod places;
mod profile;
mod rows;
mod sample;
mod sign_in;
mod state;
mod text;
mod workspace;
mod workspace_places;

pub use changes::{ListChanges, PlacedRow, diff};
pub use emoji::{EmojiChoice, EmojiGroup, EmojiTone, emoji_groups, emoji_name};
pub use files::{FileKind, FileRow, LocalFile};
pub use places::{
    BotAction, BotCard, BotForm, BotOption, FieldKind, FormField, OpenChannel, ThreadRow,
};
pub use profile::{AccountTask, AllowedApp, Device, MfaKey, Profile};
pub use rows::{LinkCard, MessageRow, Reaction, Replies, RowKind, SendState};
pub use sample::sample_rows;
pub use sign_in::{AccountInfo, ServerInfo, SignInAnswer, account_info, check_server, sign_in};
pub use state::{
    ChannelKind, ChannelRow, CommandRow, CoreEvent, Link, OwnPrefs, Page, Person, Presence, Rank,
    Section, SharedFile, ShelfKind, StatusRow, Team, Version,
};
pub use text::{BlockKind, Span, TextBlock};
pub use workspace::{Clears, Workspace, WorkspaceListener};

uniffi::setup_scaffolding!();

/// Why something could not be done, as a sentence for the person.
#[derive(Debug, thiserror::Error, uniffi::Error)]
#[uniffi(flat_error)]
pub enum BridgeError {
    /// The sentence.
    #[error("{0}")]
    Told(String),
}
