//! What the sync engine reported last, and what of it the app has to draw again.

use std::collections::{BTreeSet, HashMap, HashSet, VecDeque};
use std::sync::Arc;

use chat_api::models::{EmbedKind, Emoji, NameFormat, OpenGraph, Post, User, display_name_as};
use chat_api::ws::ConnectionState;
use chat_model::custom_status;
use chat_model::emoji;
use chat_model::sidebar::{SidebarChannel, SidebarSection};
use chat_model::threads::ThreadSummary;
use chat_notify::{AppState, ChannelPrefs, UserPrefs, decide};
use chat_sync::{ChangeSet, Command, Connection, DownloadState, ImageSize, Listing, Picture};
use jiff::tz::TimeZone;

use crate::changes::{ListChanges, diff};
use crate::emoji::EmojiChoice;
use crate::files::{Attached, FileRow, LocalFile};
use crate::places::{BotForm, OpenChannel, ThreadRow};
use crate::profile::{AccountTask, AllowedApp, Device, MfaKey, Profile};
use crate::rows::{Context, MessageRow, rows};
use crate::text::{Names, plain};

/// How the connection stands.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum Link {
    Connecting,
    /// Connected; what was missed is being fetched.
    Loading,
    Online,
    Offline,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, uniffi::Enum)]
pub enum Presence {
    Online,
    Away,
    Busy,
    #[default]
    Offline,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, uniffi::Enum)]
pub enum ChannelKind {
    #[default]
    Public,
    Private,
    Direct,
    Group,
}

#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct Person {
    pub id: String,
    pub username: String,
    pub name: String,
    pub position: String,
    /// Changes with the picture.
    pub picture: i64,
    pub is_bot: bool,
    /// What they say about themselves now; nothing without a status or once it is over.
    pub status: Option<StatusRow>,
    /// First and last name, and what they want to be called. Empty when they did not say.
    pub full_name: String,
    pub nickname: String,
    /// Empty when the server keeps it to itself.
    pub email: String,
    /// The name of the zone their clock is in, such as `Asia/Ho_Chi_Minh`.
    pub time_zone: String,
    pub rank: Rank,
}

/// What somebody is on the server.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, uniffi::Enum)]
pub enum Rank {
    #[default]
    Member,
    Guest,
    Admin,
}

impl Rank {
    fn of(roles: &str) -> Self {
        match roles {
            roles if roles.split(' ').any(|role| role == "system_admin") => Self::Admin,
            roles if roles.split(' ').any(|role| role == "system_guest") => Self::Guest,
            _ => Self::Member,
        }
    }
}

/// The zone somebody chose, or the one their computer is in.
fn time_zone(of: &User) -> String {
    let is_automatic = of
        .timezone
        .get("useAutomaticTimezone")
        .is_none_or(|word| word != "false");
    of.timezone
        .get(if is_automatic {
            "automaticTimezone"
        } else {
            "manualTimezone"
        })
        .cloned()
        .unwrap_or_default()
}

/// A status somebody wrote.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct StatusRow {
    /// The name of its emoji.
    pub emoji: String,
    /// The character, empty for one of the server's own.
    pub glyph: String,
    /// The server's own emoji, by id.
    pub picture: Option<String>,
    pub text: String,
    /// When it ends, in seconds; nothing for never.
    pub until: Option<i64>,
}

#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct ChannelRow {
    pub id: String,
    pub kind: ChannelKind,
    pub name: String,
    /// What stands in its address and after `~`.
    pub short_name: String,
    pub purpose: String,
    /// The other person of a direct conversation.
    pub person_id: Option<String>,
    pub is_unread: bool,
    pub mentions: u32,
    pub is_muted: bool,
    pub last_ms: i64,
    /// The newest message of a conversation, for the list of chats.
    pub preview: String,
}

#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct Section {
    pub id: String,
    pub name: String,
    pub is_favorites: bool,
    pub is_direct: bool,
    /// Made by the person, so any channel may go there.
    pub is_own: bool,
    pub is_collapsed: bool,
    pub channels: Vec<ChannelRow>,
}

#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct Team {
    pub id: String,
    /// What stands in its address.
    pub short_name: String,
    pub name: String,
    pub is_unread: bool,
    pub mentions: u32,
}

/// A message as it once was.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct Version {
    pub time_ms: i64,
    pub text: String,
}

/// What may come next in a line that starts with `/`.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct CommandRow {
    /// The whole line with it, from its `/`.
    pub line: String,
    pub hint: String,
    pub about: String,
}

/// How the person wants to be told, as Mattermost keeps it for all their devices.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct OwnPrefs {
    /// `all`, `mention` or `none`.
    pub desktop: String,
    pub has_sound: bool,
    pub counts_first_name: bool,
    pub counts_everyone: bool,
}

/// A page that waits for the server.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum Page {
    Directory,
    Versions { post_id: String },
    Devices,
    Pins,
    Files,
    Found,
    Channels,
    Members,
    Outsiders,
    Threads,
    Saved,
}

/// Which messages of a channel stand beside its conversation.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum ShelfKind {
    Pins,
    Found,
    /// Of every channel, as `Everywhere`.
    Saved,
    Everywhere,
}

/// A file of a channel, with who gave it and when.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct SharedFile {
    pub file: FileRow,
    /// The message it is attached to.
    pub post_id: String,
    pub author: String,
    pub time_ms: i64,
}

/// A thread with its first message and its newest reply, as far as this Mac has them.
type ThreadParts = (ThreadSummary, Option<Post>, Option<Post>);

/// The messages that are shown beside a conversation. Names may come after them, so they are kept.
struct Shelf {
    channel_id: String,
    kind: ShelfKind,
    words: String,
    /// Which search is waited for; answers to earlier ones are too late.
    search: u64,
    posts: Option<Vec<Post>>,
}

impl Page {
    fn of(error: &chat_sync::CommandError) -> Option<Self> {
        use chat_sync::CommandError::{Offline, Server};
        let (Offline { action, target } | Server { action, target, .. }) = error else {
            return None;
        };
        Some(match *action {
            "find people" => Self::Directory,
            "load edit history" => Self::Versions {
                post_id: target.clone(),
            },
            "load pinned messages" => Self::Pins,
            "load channel files" => Self::Files,
            "browse channels" => Self::Channels,
            "load saved messages" => Self::Saved,
            "load channel members" | "add members" | "remove member" => Self::Members,
            "find people to add" => Self::Outsiders,
            "list your sessions" | "sign out a session" => Self::Devices,
            _ => return None,
        })
    }
}

/// Something for the app to draw or to do. A `place` is a channel, or a thread by the id of its
/// first message.
#[derive(Clone, Debug, PartialEq, uniffi::Enum)]
pub enum CoreEvent {
    Me {
        person: Person,
        prefs: OwnPrefs,
    },
    Account {
        profile: Profile,
    },
    Teams {
        teams: Vec<Team>,
        chosen: String,
    },
    Sidebar {
        sections: Vec<Section>,
    },
    People {
        people: Vec<Person>,
    },
    Presences {
        of: HashMap<String, Presence>,
        /// When those who are not here were last, in milliseconds.
        last_seen: HashMap<String, i64>,
    },
    Messages {
        place: String,
        changes: ListChanges,
    },
    /// Whether the first and the newest message are loaded.
    History {
        place: String,
        at_start: bool,
        at_end: bool,
        failed: bool,
    },
    /// Who is typing; empty when nobody is any more.
    Typing {
        place: String,
        names: Vec<String>,
    },
    Draft {
        channel_id: String,
        root_id: String,
        text: String,
        revision: u64,
    },
    /// The server's own emoji, by name.
    ServerEmoji {
        emoji: Vec<EmojiChoice>,
    },
    /// What may follow `line`, typed at `place`.
    Commands {
        place: String,
        line: String,
        commands: Vec<CommandRow>,
    },
    /// The server did not run a line that starts with `/`.
    /// `is_kept` when it is a draft there again, since the place is not open any more.
    CommandFailed {
        place: String,
        line: String,
        reason: String,
        is_kept: bool,
    },
    Avatar {
        person_id: String,
        bytes: Option<Vec<u8>>,
    },
    Emoji {
        id: String,
        bytes: Option<Vec<u8>>,
    },
    Image {
        file_id: String,
        bytes: Option<Vec<u8>>,
    },
    Connection {
        link: Link,
    },
    /// Worth a notification, by the person's Mattermost settings.
    Notify {
        title: String,
        body: String,
        channel_id: String,
        post_id: String,
        root_id: String,
        sound: Option<String>,
    },
    /// A conversation the person asked for can be opened.
    Ready {
        channel_id: String,
    },
    Told {
        message: String,
    },
    /// Everybody a conversation may be started with.
    Directory {
        people: Vec<Person>,
    },
    /// What a message said, the newest first.
    Versions {
        post_id: String,
        versions: Vec<Version>,
    },
    /// The server did not take an edit.
    EditRefused {
        post_id: String,
        reason: String,
    },
    /// Messages of a channel beside its conversation, oldest first. `words` is what was searched for.
    Shelf {
        channel_id: String,
        kind: ShelfKind,
        words: String,
        rows: Vec<MessageRow>,
    },
    /// Everything that was attached in a channel, newest first.
    ChannelFiles {
        channel_id: String,
        files: Vec<SharedFile>,
    },
    /// The channels of the team, by name.
    Channels {
        channels: Vec<OpenChannel>,
    },
    /// Who is in a channel, those who lead it first.
    Members {
        channel_id: String,
        people: Vec<Person>,
        admins: Vec<String>,
    },
    /// Who could be added to a channel.
    Outsiders {
        channel_id: String,
        people: Vec<Person>,
    },
    /// The threads the person follows, the latest reply first. `is_whole` when there are no more, and
    /// `has_answered` once the server has said so and not only this Mac.
    Threads {
        threads: Vec<ThreadRow>,
        is_whole: bool,
        has_answered: bool,
    },
    /// The ids of all messages the person saved.
    Saved {
        post_ids: Vec<String>,
    },
    /// A bot answered a button or a command with a form.
    Form {
        form: BotForm,
    },
    /// The bot took the form, unless it has something to say about it or about its fields.
    FormAnswered {
        number: u64,
        problem: String,
        problems: HashMap<String, String>,
    },
    FormFailed {
        reason: String,
    },
    PageFailed {
        page: Page,
        reason: String,
    },
    /// How much of a message with files is on the server, from 0 to 1.
    Sending {
        place: String,
        key: String,
        share: f64,
    },
    /// Files that this Mac has already, by their new ids: what stood in for them can stay.
    Uploaded {
        files: HashMap<String, String>,
    },
    /// A file that was fetched is at `path`, or `reason` says why not.
    Fetched {
        file_id: String,
        path: Option<String>,
        reason: String,
    },
    AccountChanged {
        task: AccountTask,
    },
    AccountRefused {
        task: AccountTask,
        reason: String,
    },
    MfaKey {
        key: MfaKey,
    },
    Devices {
        devices: Vec<Device>,
    },
    Apps {
        apps: Vec<AllowedApp>,
    },
    /// The session is over; `is_expired` when the server ended it.
    Ended {
        is_expired: bool,
    },
}

/// How far the person has read in an open place.
#[derive(Default)]
struct Reading {
    /// Messages newer than this were new when the place was opened.
    new_after: Option<i64>,
    /// The newest message they have seen.
    seen: i64,
    /// Everything was read and the server knows.
    is_read: bool,
}

#[derive(Default)]
pub(crate) struct State {
    me: User,
    names: NameFormat,
    team: String,
    sidebars: HashMap<String, Arc<[SidebarSection]>>,
    previews: HashMap<String, String>,
    users: HashMap<String, User>,
    presences: HashMap<String, Presence>,
    last_seen: HashMap<String, i64>,
    emoji: HashMap<String, Emoji>,
    posts: HashMap<String, Arc<[Post]>>,
    shown: HashMap<String, Vec<MessageRow>>,
    reading: HashMap<String, Reading>,
    threads: HashSet<String>,
    sent: HashMap<String, String>,
    /// Why messages were not sent, by channel. Kept while the channel is closed: the engine says it
    /// before it sends the messages of a channel that opens, and never for a thread.
    failed: HashMap<String, HashMap<String, String>>,
    /// What is written and not sent, by channel and thread, for when the place opens.
    drafts: HashMap<(String, String), String>,
    /// A save can overtake earlier changes in the report batch or in Swift's mailbox.
    saving_drafts: HashMap<(String, String), usize>,
    draft_revision: u64,
    /// Files that go with messages on their way, by pending id, and by id once the server has them.
    attached: HashMap<String, Attached>,
    uploaded: HashMap<String, Attached>,
    /// Lines that started with `/` and have no answer yet, oldest first.
    running: VecDeque<(String, String, String)>,
    /// What of the account is on its way. The server answers with the whole account, also when
    /// nothing in it is different.
    pub saving: Vec<AccountTask>,
    opened: HashSet<String>,
    typing: HashMap<(String, String), i64>,
    pub focus: Option<(String, String)>,
    pub is_active: bool,
    collapsed_threads: bool,
    shelf: Option<Shelf>,
    searches: u64,
    /// The team whose list of threads is open, and what it says.
    thread_list: Option<(String, Vec<ThreadParts>, bool, bool)>,
    /// Counts the forms bots opened, and whence the last one came.
    forms: u64,
    form_url: String,
    /// What the server said of pages it could not read when their messages were sent; `None` when it
    /// still could not.
    pages: HashMap<String, Option<Arc<OpenGraph>>>,
    /// Channels the person silenced or not, until the server says the same.
    muting: HashMap<String, bool>,
    /// Everything there was has been loaded, and nothing was missed since.
    has_loaded: bool,
    was_connected: bool,
}

/// What one burst of changes leads to.
#[derive(Default)]
pub(crate) struct Outcome {
    pub events: Vec<CoreEvent>,
    pub commands: Vec<Command>,
}

impl State {
    pub fn new(me: User) -> Self {
        Self {
            me,
            is_active: true,
            ..Default::default()
        }
    }

    pub fn me(&self) -> &str {
        &self.me.id
    }

    pub fn person(&self, user: &User) -> Person {
        Person {
            id: user.id.clone(),
            username: user.username.clone(),
            name: display_name_as(user, self.names),
            position: user.position.clone(),
            picture: user.last_picture_update,
            is_bot: user.is_bot,
            status: user.custom_status().as_ref().and_then(|status| {
                let shown = custom_status::shown(status, jiff::Timestamp::now())?;
                Some(StatusRow {
                    emoji: shown.emoji.to_owned(),
                    glyph: emoji::glyph(shown.emoji).unwrap_or_default().to_owned(),
                    picture: self.emoji.get(shown.emoji).map(|emoji| emoji.id.clone()),
                    text: shown.text.to_owned(),
                    until: shown.until,
                })
            }),
            full_name: format!("{} {}", user.first_name, user.last_name)
                .trim()
                .to_owned(),
            nickname: user.nickname.clone(),
            email: user.email.clone(),
            time_zone: time_zone(user),
            rank: Rank::of(&user.roles),
        }
    }

    fn own(&self) -> [CoreEvent; 2] {
        let prop = |name: &str| self.me.notify_props.get(name).map(String::as_str);
        let me = CoreEvent::Me {
            person: self.person(&self.me),
            prefs: OwnPrefs {
                desktop: prop("desktop").unwrap_or("mention").to_owned(),
                has_sound: prop("desktop_sound") != Some("false"),
                counts_first_name: prop("first_name") == Some("true"),
                counts_everyone: prop("channel") != Some("false"),
            },
        };
        [
            me,
            CoreEvent::Account {
                profile: Profile::of(&self.me),
            },
        ]
    }

    /// All of the person's settings with these changed: the server replaces the whole map. `None`
    /// before they are known, or the others would be lost.
    pub fn notify_props(&self, prefs: &OwnPrefs) -> Option<HashMap<String, String>> {
        let mut props = self.me.notify_props.clone();
        if props.is_empty() {
            return None;
        }
        let flag = |on: bool| if on { "true" } else { "false" }.to_owned();
        props.extend([
            ("desktop".to_owned(), prefs.desktop.clone()),
            ("desktop_sound".to_owned(), flag(prefs.has_sound)),
            ("first_name".to_owned(), flag(prefs.counts_first_name)),
            ("channel".to_owned(), flag(prefs.counts_everyone)),
        ]);
        Some(props)
    }

    /// The person opens a place. What is unread now stays marked as new while it is open.
    pub fn open(&mut self, place: &str, is_thread: bool) {
        let mut reading = Reading {
            is_read: true,
            ..Default::default()
        };
        if is_thread {
            self.threads.insert(place.to_owned());
        } else if let Some(channel) = self.channel(place) {
            reading.seen = channel.last_viewed_at;
            if channel.unreads.messages > 0 {
                reading.new_after = Some(channel.last_viewed_at);
                reading.is_read = false;
            }
        }
        self.reading.insert(place.to_owned(), reading);
        self.shown.remove(place);
    }

    /// What was being written in a place that opens.
    pub fn draft(&self, channel_id: &str, root_id: &str) -> Option<CoreEvent> {
        let text = self
            .drafts
            .get(&(channel_id.to_owned(), root_id.to_owned()))?
            .clone();
        Some(CoreEvent::Draft {
            channel_id: channel_id.to_owned(),
            root_id: root_id.to_owned(),
            text,
            revision: self.draft_revision,
        })
    }

    pub fn keep_draft(&mut self, channel_id: &str, root_id: &str, text: &str) -> u64 {
        let place = (channel_id.to_owned(), root_id.to_owned());
        *self.saving_drafts.entry(place.clone()).or_default() += 1;
        self.store_draft(place, text);
        self.draft_revision += 1;
        self.draft_revision
    }

    fn store_draft(&mut self, place: (String, String), text: &str) {
        if text.is_empty() {
            self.drafts.remove(&place);
        } else {
            self.drafts.insert(place, text.to_owned());
        }
    }

    pub fn runs(&mut self, channel_id: &str, root_id: &str, line: &str) {
        self.running
            .push_back((channel_id.to_owned(), root_id.to_owned(), line.to_owned()));
    }

    /// Gives a line back that did not run: to the box it was typed in, or as the draft of a place
    /// that was closed since.
    fn give_back(
        &mut self,
        (channel_id, root_id, line): (String, String, String),
        reason: String,
        out: &mut Outcome,
    ) {
        let at = place(channel_id.clone(), root_id.clone());
        let is_kept = !self.reading.contains_key(&at)
            && !self
                .drafts
                .contains_key(&(channel_id.clone(), root_id.clone()));
        if is_kept {
            self.keep_draft(&channel_id, &root_id, &line);
            out.commands.push(Command::SaveDraft {
                channel_id,
                root_id,
                message: line.clone(),
                file_ids: Vec::new(),
            });
        }
        out.events.push(CoreEvent::CommandFailed {
            place: at,
            line,
            reason,
            is_kept,
        });
    }

    pub fn close(&mut self, place: &str) -> Vec<Command> {
        let left = self.leave(place);
        self.reading.remove(place);
        self.posts.remove(place);
        self.shown.remove(place);
        self.threads.remove(place);
        left
    }

    /// The person has seen the messages of a place up to `time_ms`.
    pub fn seen(&mut self, place: &str, time_ms: i64) -> Vec<Command> {
        let newest = self.newest(place);
        let Some(reading) = self.reading.get_mut(place) else {
            return Vec::new();
        };
        reading.seen = reading.seen.max(time_ms);
        if reading.is_read
            || self.threads.contains(place)
            || newest.is_none_or(|newest| reading.seen < newest)
        {
            return Vec::new();
        }
        reading.is_read = true;
        vec![Command::ViewChannel {
            channel_id: place.to_owned(),
            prev_channel_id: String::new(),
        }]
    }

    /// Leaving a channel that was read in part: it stays unread from the first unseen message.
    fn leave(&self, place: &str) -> Vec<Command> {
        let Some(reading) = self.reading.get(place) else {
            return Vec::new();
        };
        let has_read_some = reading.new_after.is_some_and(|after| reading.seen > after);
        if reading.is_read || !has_read_some {
            return Vec::new();
        }
        let posts = self.posts.get(place).map_or(&[][..], |posts| posts);
        posts
            .iter()
            .find(|post| {
                post.create_at > reading.seen && post.user_id != self.me.id && post.delete_at == 0
            })
            .map(|post| Command::MarkUnread {
                post_id: post.id.clone(),
            })
            .into_iter()
            .collect()
    }

    fn newest(&self, place: &str) -> Option<i64> {
        self.posts
            .get(place)?
            .iter()
            .rev()
            .find(|post| post.delete_at == 0)
            .map(|post| post.create_at)
    }

    pub fn team(&self) -> &str {
        &self.team
    }

    pub fn user(&self) -> &User {
        &self.me
    }

    /// What a message says as it was written, with its Markdown.
    pub fn text_of(&self, post_id: &str) -> Option<String> {
        let mut posts = self.posts.values().flat_map(|posts| posts.iter());
        posts
            .find(|post| post.id == post_id)
            .map(|post| post.message.clone())
    }

    /// The section a channel stands in.
    pub fn section_of(&self, channel_id: &str) -> Option<String> {
        let sections = self.sidebars.get(&self.team)?;
        sections
            .iter()
            .find(|section| {
                section
                    .channels
                    .iter()
                    .any(|channel| channel.id == channel_id)
            })
            .map(|section| section.id.clone())
    }

    /// Shows a long message in full.
    pub fn expand(&mut self, post_id: String) -> Vec<CoreEvent> {
        self.opened.insert(post_id);
        let places: Vec<String> = self.posts.keys().cloned().collect();
        places.iter().filter_map(|place| self.draw(place)).collect()
    }

    /// The team a command runs in: none for a direct or group conversation.
    pub fn team_of(&self, channel_id: &str) -> String {
        match self
            .channel(channel_id)
            .map(|channel| channel.kind.as_str())
        {
            Some("D" | "G") => String::new(),
            _ => self.team.clone(),
        }
    }

    /// Shows a channel as silenced or not before the server has answered.
    pub fn mute(&mut self, channel_id: &str, is_muted: bool) -> CoreEvent {
        self.muting.insert(channel_id.to_owned(), is_muted);
        self.sidebar()
    }

    pub fn choose_team(&mut self, team_id: String) -> Vec<CoreEvent> {
        self.team = team_id;
        vec![self.sidebar()]
    }

    /// Swift coalesces requests until the answer. It may need the same
    /// version again after the decoded picture has left its cache.
    pub fn wants_avatar(&self, person_id: String) -> Command {
        Command::LoadPicture {
            picture: Picture::Avatar,
            version: self
                .users
                .get(&person_id)
                .map(|user| user.last_picture_update),
            id: person_id,
        }
    }

    pub fn wants_emoji(&self, id: String) -> Command {
        let version = self
            .emoji
            .values()
            .find(|emoji| emoji.id == id)
            .map(|emoji| emoji.update_at);
        Command::LoadPicture {
            picture: Picture::Emoji,
            id,
            version,
        }
    }

    fn channel(&self, id: &str) -> Option<&SidebarChannel> {
        self.sidebars
            .values()
            .flat_map(|sections| sections.iter())
            .flat_map(|section| &section.channels)
            .find(|channel| channel.id == id)
    }

    pub fn apply(&mut self, burst: Vec<ChangeSet>, now_ms: i64) -> Outcome {
        let mut out = Outcome::default();
        let mut redraw = BTreeSet::new();
        let mut is_sidebar_new = false;
        for change in burst {
            match change {
                ChangeSet::Me(me) => {
                    self.me = (*me).clone();
                    self.users.insert(me.id.clone(), (*me).clone());
                    out.events.extend(self.own());
                }
                ChangeSet::Config(config) => {
                    let format = config
                        .teammate_name_display
                        .as_deref()
                        .and_then(NameFormat::from_server);
                    self.names = format.unwrap_or_default();
                    redraw.extend(self.posts.keys().cloned());
                    is_sidebar_new = true;
                }
                ChangeSet::Unreads { teams } => {
                    if !teams.iter().any(|team| team.id == self.team)
                        && let Some(first) = teams.first()
                    {
                        self.team = first.id.clone();
                        is_sidebar_new = true;
                    }
                    let teams = teams.iter().map(|team| Team {
                        id: team.id.clone(),
                        short_name: team.name.clone(),
                        name: team.display_name.clone(),
                        is_unread: team.has_unreads,
                        mentions: count(team.mentions),
                    });
                    out.events.push(CoreEvent::Teams {
                        teams: teams.collect(),
                        chosen: self.team.clone(),
                    });
                }
                ChangeSet::Sidebar { team_id, sections } => {
                    for channel in sections.iter().flat_map(|section| &section.channels) {
                        if self.muting.get(&channel.id) == Some(&channel.muted) {
                            self.muting.remove(&channel.id);
                        }
                    }
                    if self.team.is_empty() {
                        self.team = team_id.clone();
                    }
                    self.sidebars.insert(team_id, sections);
                    is_sidebar_new = true;
                }
                ChangeSet::Previews(posts) => {
                    for post in posts.iter() {
                        let text = if post.message.is_empty() && !post.file_ids.is_empty() {
                            "Sent a file".into()
                        } else {
                            plain(&post.message)
                        };
                        let text = if post.user_id == self.me.id {
                            format!("You: {text}")
                        } else {
                            text
                        };
                        self.previews.insert(post.channel_id.clone(), text);
                    }
                    is_sidebar_new = true;
                }
                ChangeSet::Users(users) => {
                    let mut new = Vec::new();
                    for user in users.iter() {
                        if user.id == self.me.id {
                            out.events.extend(
                                self.saving
                                    .drain(..)
                                    .map(|task| CoreEvent::AccountChanged { task }),
                            );
                            self.me = user.clone();
                            out.events.extend(self.own());
                        }
                        if self.users.insert(user.id.clone(), user.clone()).as_ref() != Some(user) {
                            new.push(self.person(user));
                        }
                    }
                    if !new.is_empty() {
                        redraw.extend(self.posts.keys().cloned());
                        out.events.push(CoreEvent::People { people: new });
                        out.events.extend(self.shelf());
                        out.events.extend(self.threads());
                    }
                }
                ChangeSet::Presence(statuses) => {
                    let (mut of, mut last_seen) = (HashMap::new(), HashMap::new());
                    for status in statuses.iter() {
                        let presence = match status.status.as_str() {
                            "online" => Presence::Online,
                            "away" => Presence::Away,
                            "dnd" | "ooo" => Presence::Busy,
                            _ => Presence::Offline,
                        };
                        let before = self.presences.insert(status.user_id.clone(), presence);
                        if before != Some(presence) {
                            of.insert(status.user_id.clone(), presence);
                        }
                        // Somebody who leaves is told of without a time, and then it is now.
                        let seen = match (status.last_activity_at, before) {
                            (at @ 1.., _) => at,
                            (_, Some(Presence::Online)) => now_ms,
                            _ => continue,
                        };
                        if presence != Presence::Online
                            && self.last_seen.insert(status.user_id.clone(), seen) != Some(seen)
                        {
                            last_seen.insert(status.user_id.clone(), seen);
                        }
                    }
                    if !of.is_empty() || !last_seen.is_empty() {
                        out.events.push(CoreEvent::Presences { of, last_seen });
                    }
                }
                ChangeSet::CustomEmoji(all) => {
                    self.emoji = all
                        .iter()
                        .map(|emoji| (emoji.name.clone(), emoji.clone()))
                        .collect();
                    redraw.extend(self.posts.keys().cloned());
                    let mut emoji: Vec<EmojiChoice> = self
                        .emoji
                        .values()
                        .map(|emoji| EmojiChoice {
                            name: emoji.name.clone(),
                            words: emoji.name.replace(['_', '-'], " "),
                            id: Some(emoji.id.clone()),
                            ..Default::default()
                        })
                        .collect();
                    emoji.sort_by(|one, other| one.name.cmp(&other.name));
                    out.events.push(CoreEvent::ServerEmoji { emoji });
                    // Those who have one of them as their status can be drawn now.
                    let people = self
                        .users
                        .values()
                        .filter(|user| user.custom_status().is_some())
                        .map(|user| self.person(user));
                    out.events.push(CoreEvent::People {
                        people: people.collect(),
                    });
                }
                ChangeSet::CommandSuggestions {
                    channel_id,
                    root_id,
                    user_input,
                    suggestions,
                } => {
                    let commands = suggestions.iter().map(|command| CommandRow {
                        line: format!("/{}", command.complete),
                        hint: command.hint.clone(),
                        about: command.description.clone(),
                    });
                    out.events.push(CoreEvent::Commands {
                        place: place(channel_id, root_id),
                        line: user_input,
                        commands: commands.collect(),
                    });
                }
                ChangeSet::CommandRan {
                    channel_id,
                    root_id,
                    command,
                    outcome,
                } => {
                    let line = (channel_id, root_id, command);
                    if let Some(at) = self.running.iter().position(|running| *running == line) {
                        self.running.remove(at);
                    }
                    if let Err(reason) = outcome {
                        self.give_back(line, reason, &mut out);
                    }
                }
                ChangeSet::Sending {
                    pending_post_id,
                    path,
                    sent,
                    total,
                } => {
                    if let Some(attached) = self.attached.get_mut(&pending_post_id) {
                        let share = attached.moved(&path, sent, total);
                        out.events.push(CoreEvent::Sending {
                            place: attached.place.clone(),
                            key: pending_post_id,
                            share,
                        });
                    }
                }
                ChangeSet::Posts { channel_id, posts }
                    if self.reading.contains_key(&channel_id) =>
                {
                    out.events.extend(self.uploads_in(&posts));
                    self.posts.insert(channel_id.clone(), posts);
                    self.arrived_in(&channel_id);
                    redraw.insert(channel_id);
                }
                ChangeSet::Thread {
                    root_id,
                    posts,
                    older,
                    failed,
                } if self.reading.contains_key(&root_id) => {
                    out.events.extend(self.uploads_in(&posts));
                    self.posts.insert(root_id.clone(), posts);
                    out.events.push(CoreEvent::History {
                        place: root_id.clone(),
                        at_start: !older,
                        at_end: true,
                        failed,
                    });
                    redraw.insert(root_id);
                }
                ChangeSet::Outbox { channel_id, sends } => {
                    for send in sends.iter().filter(|send| !send.local_files.is_empty()) {
                        if self.attached.contains_key(&send.pending_post_id) {
                            continue;
                        }
                        let files: Vec<_> = send
                            .local_files
                            .iter()
                            .map(|path| LocalFile::at(path))
                            .collect();
                        self.attached.insert(
                            send.pending_post_id.clone(),
                            Attached::new(
                                place(send.channel_id.clone(), send.root_id.clone()),
                                &files,
                            ),
                        );
                    }
                    let failed = sends.iter().filter_map(|send| {
                        Some((send.pending_post_id.clone(), send.last_error.clone()?))
                    });
                    let failed: HashMap<_, _> = failed.collect();
                    let is_here = |posts: &Arc<[Post]>| {
                        posts
                            .first()
                            .is_some_and(|post| post.channel_id == channel_id)
                    };
                    redraw.extend(
                        self.posts
                            .iter()
                            .filter(|(_, posts)| is_here(posts))
                            .map(|(place, _)| place.clone()),
                    );
                    self.failed.insert(channel_id, failed);
                }
                ChangeSet::Sent {
                    pending_post_id,
                    post_id,
                } => {
                    if let Some(attached) = self.attached.remove(&pending_post_id) {
                        self.uploaded.insert(post_id.clone(), attached);
                    }
                    self.sent.insert(post_id, pending_post_id);
                }
                ChangeSet::History {
                    channel_id,
                    at_start,
                    at_end,
                    failed,
                } => {
                    out.events.push(CoreEvent::History {
                        place: channel_id,
                        at_start,
                        at_end,
                        failed,
                    });
                }
                // One saved here is known since it was saved.
                ChangeSet::Draft {
                    channel_id,
                    root_id,
                    draft,
                    saved_here,
                } => {
                    let place = (channel_id.clone(), root_id.clone());
                    if let Some(pending) = self.saving_drafts.get_mut(&place) {
                        if saved_here {
                            *pending -= 1;
                            if *pending == 0 {
                                self.saving_drafts.remove(&place);
                            }
                        }
                        continue;
                    }
                    if saved_here {
                        continue;
                    }
                    let text = draft.map_or_else(String::new, |draft| draft.message.clone());
                    self.store_draft(place, &text);
                    out.events.push(CoreEvent::Draft {
                        channel_id,
                        root_id,
                        text,
                        revision: self.draft_revision,
                    });
                }
                ChangeSet::Typing {
                    user_id,
                    channel_id,
                    parent_id,
                } if user_id != self.me.id => {
                    let place = place(channel_id, parent_id);
                    self.typing
                        .insert((place.clone(), user_id), now_ms + TYPING_MS);
                    out.events.push(self.typing_in(place, now_ms));
                }
                ChangeSet::Picture {
                    picture: Picture::Avatar,
                    id,
                    image,
                    ..
                } => out.events.push(CoreEvent::Avatar {
                    person_id: id,
                    bytes: image.map(|(bytes, _)| bytes.to_vec()),
                }),
                ChangeSet::Picture {
                    picture: Picture::Emoji,
                    id,
                    image,
                    ..
                } => out.events.push(CoreEvent::Emoji {
                    id,
                    bytes: image.map(|(bytes, _)| bytes.to_vec()),
                }),
                ChangeSet::Image {
                    file_id,
                    size: ImageSize::Preview | ImageSize::Original,
                    bytes,
                    ..
                } => {
                    out.events.push(CoreEvent::Image {
                        file_id,
                        bytes: Some(bytes.to_vec()),
                    });
                }
                ChangeSet::ImageMissing { file_id, .. } => out.events.push(CoreEvent::Image {
                    file_id,
                    bytes: None,
                }),
                ChangeSet::RemoteImage { url, bytes, .. } => out.events.push(CoreEvent::Image {
                    file_id: url,
                    bytes: Some(bytes.to_vec()),
                }),
                ChangeSet::RemoteImageMissing { url } => out.events.push(CoreEvent::Image {
                    file_id: url,
                    bytes: None,
                }),
                ChangeSet::ChannelReady { channel_id, .. } => {
                    out.events.push(CoreEvent::Ready { channel_id })
                }
                ChangeSet::People { users, .. } => {
                    let people = users
                        .iter()
                        .filter(|user| user.id != self.me.id)
                        .map(|user| self.person(user))
                        .collect();
                    self.users
                        .extend(users.iter().map(|user| (user.id.clone(), user.clone())));
                    out.events.push(CoreEvent::Directory { people });
                }
                ChangeSet::Listing {
                    listing: Listing::EditHistory { post_id },
                    posts,
                } => {
                    let versions = posts.iter().map(|post| Version {
                        time_ms: post.edit_at.max(post.create_at),
                        text: post.message.clone(),
                    });
                    out.events.push(CoreEvent::Versions {
                        post_id,
                        versions: versions.collect(),
                    });
                }
                ChangeSet::Listing {
                    listing: Listing::Pinned { channel_id },
                    posts,
                } => {
                    if let Some(shelf) = &mut self.shelf
                        && (shelf.kind, &shelf.channel_id) == (ShelfKind::Pins, &channel_id)
                    {
                        shelf.posts = Some(posts.to_vec());
                        out.events.extend(self.shelf());
                    }
                }
                ChangeSet::Listing {
                    listing: Listing::Saved,
                    posts,
                } => {
                    if let Some(shelf) = &mut self.shelf
                        && shelf.kind == ShelfKind::Saved
                    {
                        shelf.posts = Some(posts.to_vec());
                        out.events.extend(self.shelf());
                    }
                }
                ChangeSet::Saved(ids) => out.events.push(CoreEvent::Saved {
                    post_ids: ids.to_vec(),
                }),
                ChangeSet::ThreadList {
                    team_id,
                    threads,
                    roots,
                    newest,
                    more,
                    answered,
                    failed,
                } => {
                    let find = |posts: &[Post], is: &dyn Fn(&Post) -> bool| {
                        posts.iter().find(|post| is(post)).cloned()
                    };
                    if let Some(list) = &mut self.thread_list
                        && list.0 == team_id
                    {
                        let parts = threads.iter().map(|thread| {
                            (
                                thread.clone(),
                                find(&roots, &|post| post.id == thread.id),
                                find(&newest, &|post| post.root_id == thread.id),
                            )
                        });
                        (list.1, list.2, list.3) = (parts.collect(), !more, answered);
                        out.events.extend(self.threads());
                        if failed {
                            out.events.push(CoreEvent::PageFailed {
                                page: Page::Threads,
                                reason: "The rest of the threads could not be loaded.".into(),
                            });
                        }
                    }
                }
                ChangeSet::Directory {
                    team_id,
                    channels,
                    members,
                } => {
                    if team_id == self.team {
                        out.events.push(CoreEvent::Channels {
                            channels: OpenChannel::all(&channels, &members, &|id| {
                                self.channel(id).is_some()
                            }),
                        });
                    }
                }
                ChangeSet::ChannelMembers {
                    channel_id,
                    users,
                    admins,
                } => out.events.push(CoreEvent::Members {
                    channel_id,
                    people: users.iter().map(|user| self.person(user)).collect(),
                    admins: admins.to_vec(),
                }),
                ChangeSet::NonMembers { channel_id, users } => {
                    out.events.push(CoreEvent::Outsiders {
                        channel_id,
                        people: users.iter().map(|user| self.person(user)).collect(),
                    });
                }
                ChangeSet::OpenDialog(asked) => {
                    self.forms += 1;
                    self.form_url = asked.url.clone();
                    out.events.push(CoreEvent::Form {
                        form: BotForm::of(self.forms, &asked),
                    });
                }
                ChangeSet::DialogSubmitted {
                    number,
                    cancelled: false,
                    answer,
                    ..
                } => {
                    out.events.push(CoreEvent::FormAnswered {
                        number,
                        problem: answer.error.clone(),
                        problems: answer.errors.clone(),
                    });
                    if let Some(next) = answer.next_form() {
                        self.forms += 1;
                        out.events.push(CoreEvent::Form {
                            form: BotForm::new(self.forms, self.form_url.clone(), next),
                        });
                    }
                }
                ChangeSet::LinkPreview {
                    url,
                    graph: Some(graph),
                } => {
                    let places = self.posts.iter().filter(|(_, posts)| {
                        posts.iter().any(|post| unread_page(post) == Some(&url))
                    });
                    redraw.extend(places.map(|(place, _)| place.clone()));
                    self.pages.insert(url, Some(graph));
                }
                ChangeSet::PinCount { channel_id, .. } => {
                    if let Some(shelf) = &self.shelf
                        && (shelf.kind, &shelf.channel_id) == (ShelfKind::Pins, &channel_id)
                    {
                        out.commands
                            .push(Command::LoadListing(Listing::Pinned { channel_id }));
                    }
                }
                ChangeSet::Search { id, posts, .. } => {
                    if let Some(shelf) = &mut self.shelf
                        && shelf.search == id
                    {
                        shelf.posts = Some(posts.to_vec());
                        out.events.extend(self.shelf());
                    }
                }
                ChangeSet::SearchFailed { id, error } => {
                    let is_wanted = self.shelf.as_ref().is_some_and(|shelf| shelf.search == id);
                    if let (true, Some(CoreEvent::Told { message: reason })) =
                        (is_wanted, told(&error))
                    {
                        let page = Page::Found;
                        out.events.push(CoreEvent::PageFailed { page, reason });
                    }
                }
                ChangeSet::ChannelFiles { channel_id, files } => {
                    let files = files.iter().map(|file| SharedFile {
                        file: FileRow::of(file),
                        post_id: file.post_id.clone(),
                        author: self
                            .users
                            .get(&file.user_id)
                            .map_or_else(String::new, |user| display_name_as(user, self.names)),
                        time_ms: file.create_at,
                    });
                    out.events.push(CoreEvent::ChannelFiles {
                        channel_id,
                        files: files.collect(),
                    });
                }
                ChangeSet::Download {
                    file_id,
                    state: DownloadState::Done(path),
                } => {
                    out.events.push(CoreEvent::Fetched {
                        file_id,
                        path: Some(path.to_string_lossy().into_owned()),
                        reason: String::new(),
                    });
                }
                ChangeSet::Download {
                    file_id,
                    state: DownloadState::Failed(reason),
                } => {
                    out.events.push(CoreEvent::Fetched {
                        file_id,
                        path: None,
                        reason,
                    });
                }
                ChangeSet::PictureChanged => out.events.extend(
                    self.saving
                        .drain(..)
                        .map(|task| CoreEvent::AccountChanged { task }),
                ),
                ChangeSet::PasswordChanged => out.events.push(CoreEvent::AccountChanged {
                    task: AccountTask::Password,
                }),
                ChangeSet::Mfa(is_on) => {
                    self.me.mfa_active = is_on;
                    out.events.extend(self.own());
                    out.events.push(CoreEvent::AccountChanged {
                        task: AccountTask::Mfa,
                    });
                }
                ChangeSet::MfaSecret(secret) => out.events.push(CoreEvent::MfaKey {
                    key: MfaKey::of(&secret),
                }),
                ChangeSet::Sessions(sessions) => out.events.push(CoreEvent::Devices {
                    devices: sessions.iter().map(Device::of).collect(),
                }),
                ChangeSet::AuthorizedApps(apps) => out.events.push(CoreEvent::Apps {
                    apps: apps.iter().map(AllowedApp::of).collect(),
                }),
                ChangeSet::CollapsedThreads(on) => self.collapsed_threads = on,
                ChangeSet::Arrived(arrived) => {
                    // Whoever has written is not typing any more.
                    let post = &arrived.post;
                    let place = if post.root_id.is_empty() {
                        &post.channel_id
                    } else {
                        &post.root_id
                    };
                    if self
                        .typing
                        .remove(&(place.clone(), post.user_id.clone()))
                        .is_some()
                    {
                        out.events.push(self.typing_in(place.clone(), now_ms));
                    }
                    out.events.extend(self.notice(&arrived));
                }
                ChangeSet::Connection(connection) => {
                    if matches!(connection, Connection::Loaded | Connection::Resynced) {
                        // Without a connection nobody heard the question, so it is asked again.
                        self.pages.retain(|_, page| page.is_some());
                        redraw.extend(self.posts.keys().cloned());
                    }
                    self.connection(connection, &mut out.events);
                }
                // Only the person sees it, and the server does not keep it.
                ChangeSet::Ephemeral(post) if post.delete_at == 0 => {
                    out.events.push(CoreEvent::Told {
                        message: plain(&post.message),
                    })
                }
                ChangeSet::Failed(error) => {
                    let event = told(&error);
                    if let Some(task) = error.action().and_then(AccountTask::of) {
                        self.saving.retain(|saving| *saving != task);
                    }
                    if error.action() == Some("change notifications") {
                        self.muting.clear();
                        is_sidebar_new = true;
                    }
                    match (error.action(), self.running.is_empty()) {
                        (Some("run command"), false) => {
                            if let (Some(line), Some(CoreEvent::Told { message })) =
                                (self.running.pop_front(), event)
                            {
                                self.give_back(line, message, &mut out);
                            }
                        }
                        _ => out.events.extend(failure(&error, event)),
                    }
                }
                _ => {}
            }
        }
        if is_sidebar_new {
            out.events.push(self.sidebar());
        }
        for place in redraw {
            out.events.extend(self.draw(&place));
            out.commands.extend(self.wants_pages(&place, now_ms));
        }
        out
    }

    /// The person sends these files with a message.
    pub fn attach(
        &mut self,
        pending_id: &str,
        channel_id: &str,
        root_id: &str,
        files: &[LocalFile],
    ) {
        if !files.is_empty() {
            self.attached.insert(
                pending_id.to_owned(),
                Attached::new(place(channel_id.to_owned(), root_id.to_owned()), files),
            );
        }
    }

    pub fn forget_attached(&mut self, pending_id: &str) {
        self.attached.remove(pending_id);
    }

    /// Messages that came back with the files that went from here, in the same order.
    fn uploads_in(&mut self, posts: &[Post]) -> Option<CoreEvent> {
        if self.uploaded.is_empty() {
            return None;
        }
        let mut files = HashMap::new();
        for post in posts.iter().filter(|post| !post.metadata.files.is_empty()) {
            if let Some(attached) = self.uploaded.remove(&post.id) {
                files.extend(
                    post.metadata
                        .files
                        .iter()
                        .zip(attached.files)
                        .map(|(file, local)| (file.id.clone(), local.id)),
                );
            }
        }
        (!files.is_empty()).then_some(CoreEvent::Uploaded { files })
    }

    /// New messages in an open channel that was read are unread again until they are seen.
    fn arrived_in(&mut self, place: &str) {
        let newest = self.newest(place);
        if let Some(reading) = self.reading.get_mut(place)
            && newest.is_some_and(|newest| newest > reading.seen)
        {
            reading.is_read = false;
        }
    }

    /// Asks again about pages the server knew nothing of. Its answer may have come too late for the
    /// message, as with a site that was slow just then. Old ones are more likely gone.
    fn wants_pages(&mut self, place: &str, now_ms: i64) -> Vec<Command> {
        const LATELY: i64 = 30 * 24 * 60 * 60 * 1000;
        let Some(posts) = self.posts.get(place) else {
            return Vec::new();
        };
        let urls: Vec<String> = posts
            .iter()
            .filter(|post| post.create_at > now_ms - LATELY)
            .filter_map(unread_page)
            .filter(|url| !self.pages.contains_key(*url))
            .map(str::to_owned)
            .collect();
        for url in &urls {
            self.pages.insert(url.clone(), None);
        }
        urls.into_iter()
            .map(|url| Command::LoadLinkPreview { url })
            .collect()
    }

    fn draw(&mut self, place: &str) -> Option<CoreEvent> {
        let posts = self.posts.get(place)?.clone();
        let read_until = self
            .reading
            .get(place)
            .and_then(|reading| reading.new_after);
        let new = self.rows_of(&posts, read_until, self.threads.contains(place));
        let old = self.shown.entry(place.to_owned()).or_default();
        let changes = diff(old, &new);
        *old = new;
        (!changes.is_empty() || changes.count == 0).then(|| CoreEvent::Messages {
            place: place.to_owned(),
            changes,
        })
    }

    fn rows_of(&self, posts: &[Post], read_until: Option<i64>, is_thread: bool) -> Vec<MessageRow> {
        let knows = |post: &Post| {
            let page = self.pages.get(unread_page(post)?)?.as_ref()?;
            serde_json::to_value(page.as_ref()).ok()
        };
        let mut filled = std::borrow::Cow::Borrowed(posts);
        for (index, post) in posts.iter().enumerate() {
            if let Some(page) = knows(post) {
                let embed = &mut filled.to_mut()[index].metadata.embeds[0];
                (embed.kind, embed.data) = (EmbedKind::OpenGraph, Some(page));
            }
        }
        let posts = &filled[..];
        let usernames: HashMap<&str, &User> = self
            .users
            .values()
            .map(|user| (user.username.as_str(), user))
            .collect();
        let name = |user: &User| display_name_as(user, self.names);
        let zone = TimeZone::system();
        let none = HashMap::new();
        rows(
            posts.iter(),
            &Context {
                me: &self.me.id,
                users: &self.users,
                name: &name,
                names: Names {
                    me: &self.me.username,
                    person: &|username| usernames.get(username).map(|user| name(user)),
                    channel: &|short| self.named(short),
                    emoji: &|short| self.emoji.get(short).map(|emoji| emoji.id.clone()),
                },
                sent: &self.sent,
                attached: &self.attached,
                failed: posts
                    .first()
                    .and_then(|post| self.failed.get(&post.channel_id))
                    .unwrap_or(&none),
                read_until,
                opened: &|id| self.opened.contains(id),
                zone: &zone,
                is_thread,
            },
        )
    }

    /// The person opens the pins of a channel, or searches it. Gives the number of the search.
    pub fn open_shelf(&mut self, channel_id: &str, kind: ShelfKind, words: &str) -> u64 {
        self.searches += 1;
        self.shelf = Some(Shelf {
            channel_id: channel_id.to_owned(),
            kind,
            words: words.to_owned(),
            search: self.searches,
            posts: None,
        });
        self.searches
    }

    pub fn open_threads(&mut self) -> String {
        self.thread_list = Some((self.team.clone(), Vec::new(), false, false));
        self.team.clone()
    }

    pub fn close_threads(&mut self) -> Option<String> {
        self.thread_list.take().map(|(team, ..)| team)
    }

    /// The open list of threads. Names may come after them, so it is made again then.
    fn threads(&self) -> Option<CoreEvent> {
        let (_, parts, is_whole, has_answered) = self.thread_list.as_ref()?;
        let name = |id: &str| {
            self.users.get(id).map_or_else(
                || "Someone".to_owned(),
                |user| display_name_as(user, self.names),
            )
        };
        let threads = parts.iter().map(|(thread, root, newest)| {
            ThreadRow::of(
                thread,
                root.as_ref(),
                newest.as_ref(),
                self.place_of(&thread.channel_id),
                &name,
            )
        });
        Some(CoreEvent::Threads {
            threads: threads.collect(),
            is_whole: *is_whole,
            has_answered: *has_answered,
        })
    }

    /// The name of a channel, or of whom one writes with; empty when it is not known.
    fn place_of(&self, channel_id: &str) -> String {
        self.channel(channel_id)
            .map_or_else(String::new, |channel| self.channel_row(channel).name)
    }

    pub fn close_shelf(&mut self) {
        self.shelf = None;
    }

    /// What is on the shelf, once it came.
    fn shelf(&self) -> Option<CoreEvent> {
        let shelf = self.shelf.as_ref()?;
        let mut posts = shelf.posts.clone()?;
        posts.sort_by_key(|post| post.create_at);
        let mut rows = self.rows_of(&posts, None, false);
        if shelf.channel_id.is_empty() {
            // Of many channels, so each says where it stands and by whom.
            let places: HashMap<&str, &str> = posts
                .iter()
                .map(|post| (post.id.as_str(), post.channel_id.as_str()))
                .collect();
            for row in &mut rows {
                if let Some(channel) = places.get(row.id.as_str()) {
                    row.channel_id = (*channel).to_owned();
                    row.place = self.place_of(channel);
                    row.starts_group = true;
                    row.ends_group = true;
                }
            }
            rows.retain(|row| !row.channel_id.is_empty());
        }
        Some(CoreEvent::Shelf {
            channel_id: shelf.channel_id.clone(),
            kind: shelf.kind,
            words: shelf.words.clone(),
            rows,
        })
    }

    fn named(&self, short: &str) -> Option<String> {
        let sections = self.sidebars.get(&self.team)?;
        let mut channels = sections.iter().flat_map(|section| &section.channels);
        channels
            .find(|channel| channel.name == short)
            .map(|channel| channel.display_name.clone())
    }

    fn sidebar(&self) -> CoreEvent {
        let sections = self
            .sidebars
            .get(&self.team)
            .map_or(&[][..], |sections| sections);
        let sections = sections.iter().map(|section| Section {
            id: section.id.clone(),
            name: section.display_name.clone(),
            is_favorites: section.kind == "favorites",
            is_direct: section.kind == "direct_messages",
            is_own: section.kind == "custom",
            is_collapsed: section.collapsed,
            channels: section
                .channels
                .iter()
                .map(|channel| self.channel_row(channel))
                .collect(),
        });
        CoreEvent::Sidebar {
            sections: sections.collect(),
        }
    }

    fn channel_row(&self, channel: &SidebarChannel) -> ChannelRow {
        let is_muted = self
            .muting
            .get(&channel.id)
            .copied()
            .unwrap_or(channel.muted);
        let user = channel
            .dm_user
            .as_ref()
            .or_else(|| self.users.get(channel.dm_user_id.as_ref()?));
        let name = match (channel.kind.as_str(), user) {
            ("D", Some(user)) if user.id == self.me.id => {
                format!("{} (you)", display_name_as(user, self.names))
            }
            ("D", Some(user)) => display_name_as(user, self.names),
            _ => channel.display_name.clone(),
        };
        ChannelRow {
            id: channel.id.clone(),
            kind: match channel.kind.as_str() {
                "P" => ChannelKind::Private,
                "D" => ChannelKind::Direct,
                "G" => ChannelKind::Group,
                _ => ChannelKind::Public,
            },
            name,
            short_name: channel.name.clone(),
            purpose: channel.purpose.clone(),
            person_id: channel.dm_user_id.clone(),
            is_unread: !is_muted && channel.unreads.is_unread(),
            mentions: count(channel.unreads.mentions),
            is_muted,
            last_ms: channel.last_post_at,
            preview: self.previews.get(&channel.id).cloned().unwrap_or_default(),
        }
    }

    fn typing_in(&mut self, place: String, now_ms: i64) -> CoreEvent {
        self.typing.retain(|_, until| *until > now_ms);
        let mut names: Vec<String> = self
            .typing
            .keys()
            .filter(|(at, _)| *at == place)
            .filter_map(|(_, id)| {
                self.users
                    .get(id)
                    .map(|user| display_name_as(user, self.names))
            })
            .collect();
        names.sort();
        CoreEvent::Typing { place, names }
    }

    /// The places where someone stopped typing without a message.
    pub fn stopped_typing(&mut self, now_ms: i64) -> Vec<CoreEvent> {
        let over: BTreeSet<String> = self
            .typing
            .iter()
            .filter(|(_, until)| **until <= now_ms)
            .map(|((place, _), _)| place.clone())
            .collect();
        over.into_iter()
            .map(|place| self.typing_in(place, now_ms))
            .collect()
    }

    pub fn is_someone_typing(&self) -> bool {
        !self.typing.is_empty()
    }

    fn notice(&self, arrived: &chat_sync::Arrived) -> Option<CoreEvent> {
        let event = arrived.event(&self.me.id);
        let user = UserPrefs::from_props(
            &self.me.username,
            &self.me.first_name,
            &self.me.notify_props,
        );
        let channel = ChannelPrefs::from_props(&arrived.channel_props);
        let looks_at = self.is_active.then_some(self.focus.as_ref()).flatten();
        let app = AppState {
            me: self.me.id.clone(),
            dnd: self.presences.get(&self.me.id) == Some(&Presence::Busy),
            focused: self.is_active,
            visible_channel: looks_at.map(|(channel, _)| channel.clone()),
            visible_thread: looks_at
                .map(|(_, thread)| thread.clone())
                .filter(|thread| !thread.is_empty()),
            collapsed_threads: self.collapsed_threads,
            show_preview: true,
            ..Default::default()
        };
        let notice = decide(&event, &user, &channel, &app)?;
        Some(CoreEvent::Notify {
            title: notice.title,
            body: notice.body,
            channel_id: notice.channel_id,
            post_id: notice.post_id,
            root_id: notice.root_id,
            sound: notice.sound.map(|sound| sound.system_name().to_owned()),
        })
    }

    fn connection(&mut self, connection: Connection, events: &mut Vec<CoreEvent>) {
        match connection {
            Connection::Loaded | Connection::Resynced => self.has_loaded = true,
            Connection::Loading => self.has_loaded = false,
            Connection::Socket(ConnectionState::Connected { .. }) => self.was_connected = true,
            Connection::Socket(ConnectionState::Connecting) => {}
            // What happens from now on is missed, and caught up with after the next connection.
            Connection::Socket(_) if self.was_connected => self.has_loaded = false,
            _ => {}
        }
        let link = match connection {
            // The socket may open after everything has been loaded. Nothing more comes then.
            Connection::Socket(ConnectionState::Connecting | ConnectionState::Connected { .. })
                if self.has_loaded =>
            {
                Link::Online
            }
            Connection::Socket(ConnectionState::Connecting) => Link::Connecting,
            Connection::Socket(ConnectionState::Connected { .. }) | Connection::Loading => {
                Link::Loading
            }
            Connection::Loaded | Connection::Resynced => Link::Online,
            Connection::Socket(_) | Connection::Failed { .. } => Link::Offline,
            Connection::SignedOut => return events.push(CoreEvent::Ended { is_expired: false }),
            Connection::Expired => return events.push(CoreEvent::Ended { is_expired: true }),
            Connection::MfaRequired => {
                return events.push(CoreEvent::Told {
                    message: "This server wants two-step sign-in. Turn it on in Mattermost first."
                        .into(),
                });
            }
            Connection::ChannelFailed { channel_id, .. } => {
                return events.push(CoreEvent::History {
                    place: channel_id,
                    at_start: false,
                    at_end: true,
                    failed: true,
                });
            }
            Connection::ChannelLoaded { .. } | Connection::TeamFailed { .. } => return,
        };
        events.push(CoreEvent::Connection { link });
    }
}

const TYPING_MS: i64 = 5_000;

/// Where something belongs: a thread, or else its channel.
fn place(channel_id: String, root_id: String) -> String {
    if root_id.is_empty() {
        channel_id
    } else {
        root_id
    }
}

fn count(number: i64) -> u32 {
    u32::try_from(number).unwrap_or(0)
}

/// The page a message leads to, when the server had nothing to say about it.
fn unread_page(post: &Post) -> Option<&str> {
    let embed = post.metadata.embeds.first()?;
    let is_blank =
        embed.kind == EmbedKind::Link && embed.data.as_ref().is_none_or(serde_json::Value::is_null);
    (is_blank && embed.url.starts_with("http")).then_some(embed.url.as_str())
}

/// What a failure means for the one who waits: a form, a page or a message that was edited. The
/// rest is `told`.
fn failure(error: &chat_sync::CommandError, told: Option<CoreEvent>) -> Option<CoreEvent> {
    use chat_sync::CommandError::{NotSentYet, Offline, Server};
    let Some(CoreEvent::Told { message: reason }) = told else {
        return told;
    };
    let action = error.action().unwrap_or_default();
    if let Some(task) = AccountTask::of(action) {
        return Some(CoreEvent::AccountRefused { task, reason });
    }
    if action == "submit dialog" {
        return Some(CoreEvent::FormFailed { reason });
    }
    if let Some(page) = Page::of(error) {
        return Some(CoreEvent::PageFailed { page, reason });
    }
    Some(match error {
        Offline {
            action: "edit",
            target,
        }
        | Server {
            action: "edit",
            target,
            ..
        }
        | NotSentYet { post_id: target } => CoreEvent::EditRefused {
            post_id: target.clone(),
            reason,
        },
        _ => CoreEvent::Told { message: reason },
    })
}

/// What went wrong, as a sentence; nothing for what the app shows elsewhere.
fn told(error: &chat_sync::CommandError) -> Option<CoreEvent> {
    use chat_sync::CommandError;
    let message = match error {
        CommandError::NotSentYet { .. } => {
            "That message is on its way. Try again in a moment.".to_owned()
        }
        CommandError::Offline { .. } => {
            "You are offline. Try again once you are connected.".to_owned()
        }
        CommandError::Server { error, .. } => error.clone(),
    };
    Some(CoreEvent::Told { message })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn edit_history_failures_keep_the_post_id() {
        let store = chat_store::Store::open_in_memory().expect("an in-memory store");
        let sync = chat_sync::spawn(store).expect("a sync engine");
        let changes = sync.subscribe();
        sync.send(Command::LoadListing(Listing::EditHistory {
            post_id: "first".into(),
        }));
        drop(sync);
        let offline = changes.recv_blocking().expect("an offline answer");
        let refused = ChangeSet::Failed(chat_sync::CommandError::Server {
            action: "load edit history",
            target: "second".into(),
            error: "No.".into(),
        });
        let mut state = State::new(User::default());
        for (answer, expected) in [(offline, "first"), (refused, "second")] {
            assert!(matches!(
                state.apply(vec![answer], 0).events.as_slice(),
                [CoreEvent::PageFailed { page: Page::Versions { post_id }, .. }] if post_id == expected
            ));
        }
    }

    #[test]
    fn a_delete_waiting_in_the_report_batch_cannot_clear_a_new_save() {
        let mut state = State::new(User::default());
        let clear = || ChangeSet::Draft {
            channel_id: "c".into(),
            root_id: String::new(),
            draft: None,
            saved_here: false,
        };
        state.keep_draft("c", "", "newer");
        let saved = ChangeSet::Draft {
            channel_id: "c".into(),
            root_id: String::new(),
            draft: Some(Arc::new(chat_api::models::Draft {
                message: "newer".into(),
                ..Default::default()
            })),
            saved_here: true,
        };
        assert!(state.apply(vec![clear(), saved], 0).events.is_empty());
        assert!(
            matches!(state.draft("c", ""), Some(CoreEvent::Draft { text, .. }) if text == "newer")
        );
        state.apply(vec![clear()], 0);
        assert!(state.draft("c", "").is_none());
    }

    #[test]
    fn a_missing_avatar_finishes_the_request() {
        let mut state = State::new(User::default());
        let reply = ChangeSet::Picture {
            picture: Picture::Avatar,
            id: "person".into(),
            version: 1,
            image: None,
        };
        assert!(matches!(
            state.apply(vec![reply], 0).events.as_slice(),
            [CoreEvent::Avatar { person_id, bytes: None }] if person_id == "person"
        ));
    }

    #[test]
    fn a_socket_that_opens_after_the_load_leaves_the_app_online() {
        let mut state = State::new(User::default());
        let mut link = |connection: Connection| {
            let events = state
                .apply(vec![ChangeSet::Connection(connection)], 0)
                .events;
            events.into_iter().find_map(|event| match event {
                CoreEvent::Connection { link } => Some(link),
                _ => None,
            })
        };
        let connected = || {
            Connection::Socket(ConnectionState::Connected {
                connection_id: "c".into(),
            })
        };
        assert_eq!(link(Connection::Loading), Some(Link::Loading));
        assert_eq!(link(Connection::Loaded), Some(Link::Online));
        assert_eq!(link(connected()), Some(Link::Online));
        // After a break there is something to catch up with.
        assert_eq!(
            link(Connection::Socket(ConnectionState::Silent)),
            Some(Link::Offline)
        );
        assert_eq!(link(connected()), Some(Link::Loading));
        assert_eq!(link(Connection::Resynced), Some(Link::Online));
    }

    #[test]
    fn a_person_has_the_clock_they_chose() {
        let zone = |automatic: &str| User {
            timezone: [
                ("useAutomaticTimezone", automatic),
                ("automaticTimezone", "Asia/Ho_Chi_Minh"),
                ("manualTimezone", "Europe/Paris"),
            ]
            .map(|(key, value)| (key.to_owned(), value.to_owned()))
            .into(),
            ..Default::default()
        };
        assert_eq!(time_zone(&zone("true")), "Asia/Ho_Chi_Minh");
        assert_eq!(time_zone(&zone("false")), "Europe/Paris");
        assert_eq!(time_zone(&User::default()), "");
        assert_eq!(Rank::of("system_user system_admin"), Rank::Admin);
        assert_eq!(Rank::of("system_user"), Rank::Member);
    }
}
