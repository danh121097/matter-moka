//! Made-up messages, to look at the app and to measure it without a server.

use std::collections::HashMap;
use std::sync::Arc;

use chat_api::models::{
    EmbedKind, FileInfo, NameFormat, Post, PostEmbed, PostMetadata, Reaction, User, display_name_as,
};
use jiff::tz::TimeZone;

use crate::rows::{Context, MessageRow, make_rows};
use crate::text::Names;

const PEOPLE: [(&str, &str, &str); 6] = [
    ("alex", "Alex", "Morgan"),
    ("lena", "Lena", "Hart"),
    ("marco", "Marco", "Rossi"),
    ("nina", "Nina", "Patel"),
    ("ben", "Ben", "Walker"),
    ("hugo", "Hugo", "Martin"),
];

const LINES: [&str; 12] = [
    "Good morning, everyone ☀️",
    "Two banners for the home page. @marco, could you check the colours?",
    "Lovely, the sunset one is my favourite! The list now draws only what changed:\n```rust\nlet posts = store.posts_since(channel, cursor)?;\nui.apply(posts.diff());\n```",
    "10,000 messages and it still scrolls smoothly.",
    "For today:\n1. Freeze the features\n2. Test on macOS 26\n   - an older Mac\n   - a new one\n3. Write the release notes",
    "> Is the main button's colour right?\n\nYes, this blue reads well on both backgrounds.",
    "There is more on [the docs page](https://docs.example.com/guide), see **Getting started** and `config.toml`.",
    "@alex please send the dark version here too. This one has the new space between the columns, the corners of the cards and the colour of the smaller text, so have a look before the afternoon and we can still send it today.",
    "😍",
    "| Task | Who | When |\n|---|---|---|\n| Translate | Nina | Monday |\n| Test | Ben | Tuesday |",
    "Sure, looking at it now.",
    "Team meeting at 14:00, in the big room.",
];

fn page() -> PostEmbed {
    PostEmbed {
        kind: EmbedKind::OpenGraph,
        url: "https://docs.example.com/guide".into(),
        data: Some(
            serde_json::json!({"title": "The Matter Moka design guide", "site_name": "Example Docs",
            "description": "Colours, type, space and movement, with examples in light and dark."}),
        ),
    }
}

/// `count` messages of a busy channel, the newest a moment ago.
#[uniffi::export]
pub fn sample_rows(count: u32) -> Vec<MessageRow> {
    sample(count, None)
}

#[uniffi::export(with_foreign)]
pub trait SampleListener: Send + Sync {
    fn append(&self, rows: Vec<MessageRow>);
}

/// A long channel uses bounded transfer buffers just like a paged history.
#[uniffi::export]
pub fn sample_channel(count: u32, listener: Arc<dyn SampleListener>) {
    if count > 512 {
        // The caller forwards each batch to Swift while the producer renders
        // the next. With no queue the two can never get further apart.
        let sent = std::thread::scope(|scope| {
            let (send, receive) = std::sync::mpsc::sync_channel(0);
            let produce = move || {
                let deliver = |rows| {
                    let _ = send.send(rows);
                };
                deliver(sample(count, Some(&deliver)));
            };
            if std::thread::Builder::new()
                .spawn_scoped(scope, produce)
                .is_err()
            {
                return false;
            }
            for rows in receive {
                listener.append(rows);
            }
            true
        });
        if sent {
            return;
        }
    }
    let last = sample(count, Some(&|rows| listener.append(rows)));
    listener.append(last);
}

fn sample(count: u32, deliver: Option<&dyn Fn(Vec<MessageRow>)>) -> Vec<MessageRow> {
    let users: HashMap<String, User> = PEOPLE
        .iter()
        .map(|(name, first, last)| {
            let user = User {
                id: (*name).into(),
                username: (*name).into(),
                first_name: (*first).into(),
                last_name: (*last).into(),
                ..Default::default()
            };
            (user.id.clone(), user)
        })
        .collect();
    let count = i64::from(count);
    let now = jiff::Timestamp::now().as_millisecond();
    let posts = (0..count).map(|at| {
        // Scattered, but the same each time.
        let dice = (at.wrapping_mul(2_654_435_761) >> 7) as usize;
        let author = PEOPLE[(at as usize / 3 + dice % 2) % PEOPLE.len()].0;
        let reaction = |user: &str, emoji: &str| Reaction {
            user_id: user.into(),
            emoji_name: emoji.into(),
            create_at: at,
            ..Default::default()
        };
        let file = FileInfo {
            id: format!("picture-{}", dice % 4),
            name: "banner.png".into(),
            mime_type: "image/png".into(),
            size: 1_200_000,
            width: 1200,
            height: 680,
            ..Default::default()
        };
        Post {
            id: format!("sample-{at}"),
            user_id: author.into(),
            create_at: now - (count - at) * 97_000,
            message: LINES[dice % LINES.len()].into(),
            reply_count: if dice.is_multiple_of(19) { 4 } else { 0 },
            participants: users.values().take(2).cloned().collect(),
            metadata: PostMetadata {
                reactions: if dice.is_multiple_of(7) {
                    vec![
                        reaction("alex", "fire"),
                        reaction("lena", "fire"),
                        reaction("ben", "+1"),
                    ]
                } else {
                    Vec::new()
                },
                embeds: if at % 20 == 18 {
                    vec![page()]
                } else {
                    Vec::new()
                },
                files: if dice.is_multiple_of(23) {
                    vec![file]
                } else {
                    Vec::new()
                },
                ..Default::default()
            },
            ..Default::default()
        }
    });
    let name = |user: &User| display_name_as(user, NameFormat::NicknameFullName);
    make_rows(
        posts,
        &Context {
            me: "alex",
            users: &users,
            name: &name,
            names: Names {
                me: "alex",
                person: &|username| users.get(username).map(name),
                channel: &|_| None,
                emoji: &|_| None,
            },
            sent: &HashMap::new(),
            failed: &HashMap::new(),
            attached: &HashMap::new(),
            read_until: Some(now - 5 * 97_000),
            opened: &|_| false,
            zone: &TimeZone::system(),
            is_thread: false,
        },
        deliver,
    )
}
