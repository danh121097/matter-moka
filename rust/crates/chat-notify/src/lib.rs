//! Whether an event is worth telling the person, by their Mattermost settings.
//! Showing it is up to the app.

pub mod mention;
pub mod policy;
pub mod sound;

pub use mention::{KeywordList, MentionKeys, add_words, typed_words};
pub use policy::{
    AppState, ChannelKind, ChannelPrefs, Event, Level, Notification, UserPrefs, Why, decide,
    dnd_active, why,
};
pub use sound::Sound;
