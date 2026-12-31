//! A conversation's messages as rows: who stands above which, where a day begins, what is new.

use std::borrow::Borrow;
use std::collections::HashMap;

use chat_api::models::{Post, User};
use chat_model::authors::{from_webhook, webhook_name};
use chat_model::emoji;
use chat_model::messages::within_group;
use chat_model::previews::{LinkPreview, is_web_page, link_preview};
use chat_model::system::{People, system_text};
use jiff::tz::TimeZone;

use crate::files::{Attached, FileRow};
use crate::places::BotCard;
use crate::text::{Names, TextBlock, blocks};

/// What stands in a row.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, uniffi::Enum)]
pub enum RowKind {
    #[default]
    Message,
    /// Joined, left, renamed: one quiet line.
    Notice,
    /// The day of the messages below it, from `time_ms`.
    Day,
    /// Everything below it is new.
    New,
    /// Stands between the first message of a thread and its `replies`.
    Replies,
}

/// Where a message of the person's own stands.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Enum)]
pub enum SendState {
    #[default]
    Sent,
    Sending,
    Failed {
        reason: String,
    },
}

#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct Reaction {
    pub name: String,
    /// The character, empty for one of the server's own.
    pub glyph: String,
    /// The server's own emoji, by id.
    pub emoji: Option<String>,
    pub count: u32,
    pub is_mine: bool,
    /// Who, as many as a tooltip shows.
    pub people: Vec<String>,
}

/// What the first link of a message leads to, as its page or picture describes itself.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct LinkCard {
    pub url: String,
    pub site: String,
    /// Empty when the link is a picture itself.
    pub title: String,
    pub about: String,
    /// The address of its picture, empty without one.
    pub picture: String,
    pub width: i32,
    pub height: i32,
}

/// The thread below a message.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct Replies {
    pub count: u32,
    pub last_ms: i64,
    /// Ids of a few who wrote in it, and their names.
    pub people: Vec<String>,
    pub names: Vec<String>,
    pub is_following: bool,
}

#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct MessageRow {
    /// Stays the same when a message that was being sent gets its id from the server.
    pub key: String,
    pub id: String,
    pub root_id: String,
    pub kind: RowKind,
    pub author_id: String,
    pub author: String,
    pub is_mine: bool,
    /// The first message of a thread that is open.
    pub is_root: bool,
    pub is_bot: bool,
    pub time_ms: i64,
    /// The first of its author's run, which shows the face and the name.
    pub starts_group: bool,
    pub ends_group: bool,
    pub blocks: Vec<TextBlock>,
    /// There is more of it than `blocks` holds.
    pub is_cut: bool,
    pub is_edited: bool,
    pub is_pinned: bool,
    /// Empty, `important` or `urgent`.
    pub priority: String,
    pub reactions: Vec<Reaction>,
    pub files: Vec<FileRow>,
    pub link: Option<LinkCard>,
    pub replies: Option<Replies>,
    pub state: SendState,
    /// What a bot attached.
    pub cards: Vec<BotCard>,
    /// Where it stands, by id and by name; only among messages of many channels.
    pub channel_id: String,
    pub place: String,
}

/// What rows need to know besides the messages.
pub(crate) struct Context<'a> {
    pub me: &'a str,
    pub users: &'a HashMap<String, User>,
    pub name: &'a dyn Fn(&User) -> String,
    pub names: Names<'a>,
    /// Keys of messages sent from here, by their id on the server.
    pub sent: &'a HashMap<String, String>,
    /// The files of messages that are on their way, by their pending id.
    pub attached: &'a HashMap<String, Attached>,
    /// Why messages were not sent, by their pending id.
    pub failed: &'a HashMap<String, String>,
    /// Messages newer than this are new; `None` when nothing is.
    pub read_until: Option<i64>,
    /// Messages the person opened to their full length.
    pub opened: &'a dyn Fn(&str) -> bool,
    pub zone: &'a TimeZone,
    /// The rows are a thread, so replies are not marked as such.
    pub is_thread: bool,
}

/// A channel needs just the previous post to group messages. A thread
/// also counts the replies before placing the line under its root.
pub(crate) fn rows<P: Borrow<Post>>(
    posts: impl Iterator<Item = P> + Clone,
    context: &Context<'_>,
) -> Vec<MessageRow> {
    make_rows(posts, context, None)
}

/// Once the next row has decided whether the previous group ended, all
/// earlier rows can cross the bridge without retaining the whole history.
pub(crate) fn make_rows<P: Borrow<Post>>(
    posts: impl Iterator<Item = P> + Clone,
    context: &Context<'_>,
    deliver: Option<&dyn Fn(Vec<MessageRow>)>,
) -> Vec<MessageRow> {
    const BATCH: usize = 256;
    let count = if deliver.is_some() {
        posts.size_hint().0.min(BATCH)
    } else {
        posts.size_hint().0
    };
    // Leave room for day separators even in a long history. A ninth
    // separator used to double the allocation for the whole window.
    let mut out: Vec<MessageRow> = Vec::with_capacity(count + 8 + count / 64);
    // Only the current batch shares name resolution. An index lets a unique
    // post keep its parsed text in just one place.
    let mut parsed = HashMap::new();
    let mut day = None;
    let mut is_new_marked = false;
    let mut before: Option<P> = None;
    let answers = if context.is_thread {
        posts
            .clone()
            .filter(|post| post.borrow().delete_at == 0 && !post.borrow().root_id.is_empty())
            .count()
    } else {
        0
    };
    for item in posts {
        let post = item.borrow();
        if post.delete_at != 0 {
            continue;
        }
        let is_root = context.is_thread && post.root_id.is_empty();
        let date = jiff::Timestamp::from_millisecond(post.create_at)
            .map(|time| context.zone.to_datetime(time).date())
            .ok();
        if date != day {
            day = date;
            before = None;
            // The first message of a thread says its day itself.
            if !is_root {
                out.push(MessageRow {
                    key: format!(
                        "day-{}",
                        date.map_or_else(String::new, |date| date.to_string())
                    ),
                    kind: RowKind::Day,
                    time_ms: post.create_at,
                    ..Default::default()
                });
            }
        }
        let is_new = context
            .read_until
            .is_some_and(|until| post.create_at > until);
        if is_new && !is_new_marked && post.user_id != context.me {
            is_new_marked = true;
            before = None;
            out.push(MessageRow {
                key: "new".into(),
                kind: RowKind::New,
                time_ms: post.create_at,
                ..Default::default()
            });
        }
        let mut row = message(post, context, &out, &mut parsed);
        row.starts_group = row.kind == RowKind::Notice
            || !before
                .as_ref()
                .is_some_and(|before| joins(before.borrow(), post));
        if row.starts_group {
            end_group(&mut out);
        }
        if out.len() >= BATCH
            && let Some(deliver) = deliver
        {
            parsed.clear();
            deliver(std::mem::replace(&mut out, Vec::with_capacity(BATCH + 2)));
        }
        let may_join = row.kind == RowKind::Message && !is_root;
        row.is_root = is_root;
        out.push(row);
        if is_root && answers > 0 {
            end_group(&mut out);
            out.push(MessageRow {
                key: "replies".into(),
                kind: RowKind::Replies,
                time_ms: post.create_at,
                replies: Some(Replies {
                    count: u32::try_from(answers).unwrap_or(u32::MAX),
                    is_following: post.is_following == Some(true),
                    ..Default::default()
                }),
                ..Default::default()
            });
        }
        before = may_join.then_some(item);
    }
    end_group(&mut out);
    out
}

fn end_group(rows: &mut [MessageRow]) {
    if let Some(last) = rows
        .iter_mut()
        .rev()
        .find(|row| matches!(row.kind, RowKind::Message | RowKind::Notice))
    {
        last.ends_group = true;
    }
}

/// Whether `post` goes under the name above `before`.
fn joins(before: &Post, post: &Post) -> bool {
    before.user_id == post.user_id
        && from_webhook(before) == from_webhook(post)
        && webhook_name(before) == webhook_name(post)
        && within_group(before.create_at, post.create_at)
        && priority(post).is_empty()
}

fn priority(post: &Post) -> &str {
    post.metadata
        .priority
        .as_ref()
        .map_or("", |priority| &priority.priority)
}

fn message(
    post: &Post,
    context: &Context<'_>,
    batch: &[MessageRow],
    parsed: &mut HashMap<String, usize>,
) -> MessageRow {
    let user = context.users.get(&post.user_id);
    let author = webhook_name(post)
        .map(str::to_owned)
        .or_else(|| user.map(context.name))
        .unwrap_or_else(|| "Someone".into());
    let base = MessageRow {
        key: context.sent.get(&post.id).unwrap_or(&post.id).clone(),
        id: post.id.clone(),
        root_id: post.root_id.clone(),
        author_id: post.user_id.clone(),
        author,
        time_ms: post.create_at,
        ..Default::default()
    };
    if post.kind.starts_with("system_") {
        let people = People {
            me: context.me,
            users: context.users,
            name: context.name,
        };
        let text = system_text(post, &people).unwrap_or_else(|| crate::text::plain(&post.message));
        let span = crate::text::Span {
            text,
            ..Default::default()
        };
        return MessageRow {
            kind: RowKind::Notice,
            blocks: vec![TextBlock {
                spans: vec![span],
                ..Default::default()
            }],
            ..base
        };
    }
    let opened = (context.opened)(&post.id);
    // Repeated short messages are common. Longer or expanded text is always
    // parsed directly, and the keys have a fixed budget even in a long history.
    let (blocks, is_cut) = if opened || post.message.len() > 256 {
        blocks(&post.message, &context.names, opened)
    } else if let Some(&index) = parsed.get(&post.message) {
        (batch[index].blocks.clone(), batch[index].is_cut)
    } else {
        if parsed.len() < 32 {
            parsed.insert(post.message.clone(), batch.len());
        }
        blocks(&post.message, &context.names, false)
    };
    let is_pending = !post.pending_post_id.is_empty() && post.pending_post_id == post.id;
    MessageRow {
        is_mine: post.user_id == context.me && !from_webhook(post),
        is_bot: from_webhook(post) || user.is_some_and(|user| user.is_bot),
        blocks,
        is_cut,
        is_edited: post.edit_at > 0,
        is_pinned: post.is_pinned,
        priority: priority(post).to_owned(),
        reactions: reactions(post, context),
        files: match context.attached.get(&post.id) {
            Some(attached) => attached.files.clone(),
            None => post.metadata.files.iter().map(FileRow::of).collect(),
        },
        link: link_card(post),
        cards: crate::places::cards(post, &context.names, opened),
        replies: (!context.is_thread && post.root_id.is_empty() && post.reply_count > 0).then(
            || Replies {
                count: u32::try_from(post.reply_count).unwrap_or(u32::MAX),
                last_ms: post.last_reply_at,
                people: post
                    .participants
                    .iter()
                    .take(3)
                    .map(|user| user.id.clone())
                    .collect(),
                names: post
                    .participants
                    .iter()
                    .take(3)
                    .map(|user| (context.name)(context.users.get(&user.id).unwrap_or(user)))
                    .collect(),
                is_following: post.is_following.unwrap_or(false),
            },
        ),
        state: match context.failed.get(&post.id) {
            Some(reason) => SendState::Failed {
                reason: reason.clone(),
            },
            None if is_pending => SendState::Sending,
            None => SendState::Sent,
        },
        ..base
    }
}

/// Only for pages of the web, and in one line each: whoever made the page wrote it.
fn link_card(post: &Post) -> Option<LinkCard> {
    let line = |text: &str, most: usize| {
        text.split_whitespace()
            .collect::<Vec<_>>()
            .join(" ")
            .chars()
            .take(most)
            .collect::<String>()
    };
    let side = |pixels: u32| i32::try_from(pixels).unwrap_or(i32::MAX);
    match link_preview(post)? {
        LinkPreview::Picture(picture) if is_web_page(&picture.url) => Some(LinkCard {
            url: picture.url.clone(),
            picture: picture.url,
            width: side(picture.width),
            height: side(picture.height),
            ..Default::default()
        }),
        LinkPreview::Page { url, page, picture } if is_web_page(url) => {
            let title = line(&page.title, 200);
            let picture = picture.filter(|picture| is_web_page(&picture.url));
            let host = url::Url::parse(url).ok().and_then(|url| {
                url.host_str()
                    .map(|host| host.trim_start_matches("www.").to_owned())
            });
            (!title.is_empty()).then(|| LinkCard {
                url: url.to_owned(),
                site: if page.site_name.is_empty() {
                    host.unwrap_or_default()
                } else {
                    line(&page.site_name, 80)
                },
                title,
                about: line(&page.description, 400),
                width: picture.as_ref().map_or(0, |picture| side(picture.width)),
                height: picture.as_ref().map_or(0, |picture| side(picture.height)),
                picture: picture.map_or_else(String::new, |picture| picture.url),
            })
        }
        _ => None,
    }
}

/// In the order the first of each was given.
fn reactions(post: &Post, context: &Context<'_>) -> Vec<Reaction> {
    let mut given: Vec<_> = post.metadata.reactions.iter().collect();
    given.sort_by_key(|reaction| reaction.create_at);
    let mut out: Vec<Reaction> = Vec::new();
    for reaction in given {
        let at = out
            .iter()
            .position(|row| row.name == reaction.emoji_name)
            .unwrap_or_else(|| {
                let glyph = emoji::glyph(&reaction.emoji_name)
                    .unwrap_or_default()
                    .to_owned();
                out.push(Reaction {
                    emoji: if glyph.is_empty() {
                        (context.names.emoji)(&reaction.emoji_name)
                    } else {
                        None
                    },
                    name: reaction.emoji_name.clone(),
                    glyph,
                    ..Default::default()
                });
                out.len() - 1
            });
        let row = &mut out[at];
        row.count += 1;
        row.is_mine |= reaction.user_id == context.me;
        if row.people.len() < 12 {
            row.people
                .extend(context.users.get(&reaction.user_id).map(context.name));
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const DAY: i64 = 24 * 60 * 60 * 1000;
    const NOON: i64 = 1_767_096_000_000;

    fn post(id: &str, user: &str, at: i64) -> Post {
        Post {
            id: id.into(),
            user_id: user.into(),
            create_at: at,
            message: "hi".into(),
            ..Default::default()
        }
    }

    fn made(
        posts: &[Post],
        read_until: Option<i64>,
        sent: &HashMap<String, String>,
        failed: &HashMap<String, String>,
    ) -> Vec<MessageRow> {
        made_in(false, posts, read_until, sent, failed, &|_| None)
    }

    fn made_in(
        is_thread: bool,
        posts: &[Post],
        read_until: Option<i64>,
        sent: &HashMap<String, String>,
        failed: &HashMap<String, String>,
        person: &dyn Fn(&str) -> Option<String>,
    ) -> Vec<MessageRow> {
        rows(
            posts.iter(),
            &Context {
                me: "me",
                users: &HashMap::new(),
                name: &|user| user.username.clone(),
                names: Names {
                    me: "me",
                    person,
                    channel: &|_| None,
                    emoji: &|_| None,
                },
                sent,
                failed,
                attached: &HashMap::new(),
                read_until,
                opened: &|_| false,
                zone: &TimeZone::UTC,
                is_thread,
            },
        )
    }

    fn kinds(rows: &[MessageRow]) -> Vec<(RowKind, bool, bool)> {
        rows.iter()
            .map(|row| (row.kind, row.starts_group, row.ends_group))
            .collect()
    }

    #[test]
    fn repeated_text_resolves_a_mention_once_per_render() {
        let mut first = post("one", "a", NOON);
        first.message = "@lena".into();
        let mut second = post("two", "me", NOON + DAY);
        second.message = first.message.clone();
        let posts = [first, post("other", "b", NOON + 60_000), second];
        let none = HashMap::new();
        for name in ["Lena", "Linh"] {
            let calls = std::cell::Cell::new(0);
            let rows = made_in(false, &posts, None, &none, &none, &|_| {
                calls.set(calls.get() + 1);
                Some(name.into())
            });
            let last = &rows[4];
            assert_eq!(last.blocks, rows[1].blocks);
            assert_eq!(last.blocks[0].spans[0].text, format!("@{name}"));
            assert!(last.is_mine && !rows[1].is_mine);
            assert_eq!(last.id, "two");
            assert_eq!(calls.get(), 1);
        }
    }

    #[test]
    fn a_run_of_one_author_shares_a_name() {
        let posts = [
            post("1", "a", NOON),
            post("2", "a", NOON + 60_000),
            post("3", "b", NOON + 61_000),
            post("4", "b", NOON + 400_000),
        ];
        let none = HashMap::new();
        use RowKind::{Day, Message};
        assert_eq!(
            kinds(&made(&posts, None, &none, &none)),
            [
                (Day, false, false),
                (Message, true, false),
                (Message, false, true),
                (Message, true, true),
                (Message, true, true),
            ]
        );
    }

    #[test]
    fn a_thread_begins_with_its_message_and_the_replies_follow() {
        let reply = |id: &str, at| Post {
            root_id: "1".into(),
            ..post(id, "a", at)
        };
        let posts = [
            post("1", "a", NOON),
            reply("2", NOON + 1000),
            reply("3", NOON + DAY),
        ];
        let none = HashMap::new();
        let rows = made_in(true, &posts, None, &none, &none, &|_| None);
        let keys: Vec<_> = rows.iter().map(|row| row.key.as_str()).collect();
        assert_eq!(keys, ["1", "replies", "2", "day-2025-12-31", "3"]);
        assert!(
            rows[0].is_root
                && rows[2].starts_group
                && rows[1]
                    .replies
                    .as_ref()
                    .is_some_and(|replies| replies.count == 2)
        );
    }

    #[test]
    fn a_link_shows_what_its_page_says() {
        let mut with_link = post("1", "a", NOON);
        with_link.metadata = serde_json::from_value(serde_json::json!({"embeds": [{"type": "opengraph", "url": "https://www.example.com/a", "data": {
            "title": "A  page\n", "description": "About it", "images": [{"url": "https://example.com/a.png", "width": 600, "height": 300}]}}]}))
        .expect("metadata");
        let none = HashMap::new();
        let card = made(&[with_link.clone()], None, &none, &none)[1]
            .link
            .clone()
            .expect("a card");
        assert_eq!(
            (card.title.as_str(), card.site.as_str(), card.width),
            ("A page", "example.com", 600)
        );
        // Somebody's page cannot make the app open anything but the web.
        with_link.metadata.embeds[0].url = "file:///etc/hosts".into();
        assert_eq!(made(&[with_link], None, &none, &none)[1].link, None);
    }

    #[test]
    fn a_day_and_what_is_new_stand_between() {
        let posts = [
            post("1", "a", NOON),
            post("2", "a", NOON + DAY),
            post("3", "me", NOON + DAY + 1),
            post("4", "a", NOON + DAY + 2),
        ];
        let none = HashMap::new();
        let keys = |until| {
            made(&posts, until, &none, &none)
                .into_iter()
                .map(|row| row.key)
                .collect::<Vec<_>>()
        };
        assert_eq!(
            keys(Some(NOON)),
            [
                "day-2025-12-30",
                "1",
                "day-2025-12-31",
                "new",
                "2",
                "3",
                "4"
            ]
        );
        // One's own message is never new.
        assert_eq!(
            keys(Some(NOON + DAY)),
            [
                "day-2025-12-30",
                "1",
                "day-2025-12-31",
                "2",
                "3",
                "new",
                "4"
            ]
        );
        assert!(!keys(None).contains(&"new".to_owned()));
    }

    #[test]
    fn a_message_keeps_its_row_once_it_is_sent() {
        let mut pending = post("me:1", "me", NOON);
        pending.pending_post_id = "me:1".into();
        let none = HashMap::new();
        let waiting = &made(&[pending.clone()], None, &none, &none)[1];
        assert_eq!(
            (waiting.key.as_str(), &waiting.state),
            ("me:1", &SendState::Sending)
        );
        let failed = HashMap::from([("me:1".to_owned(), "No".to_owned())]);
        assert_eq!(
            made(&[pending], None, &none, &failed)[1].state,
            SendState::Failed {
                reason: "No".into()
            }
        );
        let sent = HashMap::from([("p1".to_owned(), "me:1".to_owned())]);
        let row = &made(&[post("p1", "me", NOON)], None, &sent, &none)[1];
        assert_eq!(
            (row.key.as_str(), row.id.as_str(), &row.state),
            ("me:1", "p1", &SendState::Sent)
        );
    }
}
