//! An account that is open: its engine, its state, and the thread that tells the app.

use std::collections::HashMap;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant};

use chat_api::models::{CustomStatus, PostPriority, User};
use chat_sync::{ChangeSet, Command, Connection, ImageSize, Listing, Request, SyncHandle};

use crate::BridgeError;
use crate::files::LocalFile;
use crate::profile::AccountTask;
use crate::sign_in::Account;
use crate::state::{CoreEvent, OwnPrefs, Presence, ShelfKind, State};

/// When a status goes away by itself.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum Clears {
    Never,
    HalfHour,
    Hour,
    FourHours,
    Today,
    ThisWeek,
}

impl Clears {
    /// Mattermost's word for it, and the time.
    fn ends(self, now: &jiff::Zoned) -> (String, String) {
        use jiff::{ToSpan, civil::Weekday};
        // The last moment of a day.
        let night = |day: &jiff::Zoned| {
            day.date()
                .at(23, 59, 59, 0)
                .to_zoned(day.time_zone().clone())
                .ok()
        };
        let (word, end) = match self {
            Self::Never => return Default::default(),
            Self::HalfHour => ("thirty_minutes", now.checked_add(30.minutes()).ok()),
            Self::Hour => ("one_hour", now.checked_add(1.hour()).ok()),
            Self::FourHours => ("four_hours", now.checked_add(4.hours()).ok()),
            Self::Today => ("today", night(now)),
            Self::ThisWeek => {
                let left = i64::from(now.weekday().until(Weekday::Sunday));
                (
                    "this_week",
                    now.checked_add(left.days()).ok().as_ref().and_then(night),
                )
            }
        };
        end.map_or_else(Default::default, |end| {
            (word.into(), end.timestamp().to_string())
        })
    }
}

/// The app's ear. Called on a thread of the core's, never on the main one.
#[uniffi::export(with_foreign)]
pub trait WorkspaceListener: Send + Sync {
    fn changed(&self, events: Vec<CoreEvent>);
}

#[derive(uniffi::Object)]
pub struct Workspace {
    sync: SyncHandle,
    pub(crate) state: Arc<Mutex<State>>,
    listener: Arc<dyn WorkspaceListener>,
    last_id: Mutex<i64>,
}

pub(crate) fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

fn now_ms() -> i64 {
    jiff::Timestamp::now().as_millisecond()
}

/// How long changes are gathered before the app hears of them: one frame at 120 Hz.
const FRAME: Duration = Duration::from_millis(8);

#[uniffi::export]
impl Workspace {
    /// Shows what this Mac has of the account, and connects. `folder` holds the files, or is
    /// empty for the usual places.
    #[uniffi::constructor]
    pub fn open(
        account: String,
        folder: String,
        listener: Arc<dyn WorkspaceListener>,
    ) -> Result<Arc<Self>, BridgeError> {
        let told = |message: &str| BridgeError::Told(message.into());
        let account = Account::read(&account)
            .ok_or_else(|| told("The saved session could not be read. Sign in again."))?;
        let client = account
            .client()
            .map_err(|error| BridgeError::Told(error.to_string()))?;
        let files = Files::of(&account, client.base_url(), &folder)
            .ok_or_else(|| told("There is no folder for this account."))?;
        files.make().map_err(|_| {
            told("The folder for messages could not be made. Check that the disk has room.")
        })?;
        let sync = chat_sync::spawn_at(files.database.clone(), Some(files.media.clone())).map_err(
            |_| told("The network thread could not start. Quit the app and open it again."),
        )?;
        let changes = sync.subscribe();
        let me = User {
            id: account.user_id,
            username: account.username,
            ..Default::default()
        };
        let state = Arc::new(Mutex::new(State::new(me)));
        let workspace = Arc::new(Self {
            sync,
            state: state.clone(),
            listener: listener.clone(),
            last_id: Mutex::new(0),
        });
        let sync = Arc::downgrade(&workspace);
        std::thread::Builder::new()
            .name("chat-bridge".into())
            .spawn(move || {
                let ended = report(&changes, &state, listener.as_ref(), &|command| {
                    if let Some(workspace) = sync.upgrade() {
                        workspace.sync.send(command);
                    }
                });
                if ended == Some(End::SignedOut) {
                    files.forget();
                }
            })
            .map_err(|_| told("The app could not start a thread. Quit it and open it again."))?;
        workspace.sync.send(Command::ShowPreviews);
        workspace.sync.send(Command::ShowCache);
        workspace.sync.send(Command::Connect { client });
        Ok(workspace)
    }

    pub fn open_channel(&self, channel_id: String) {
        let draft = {
            let mut state = lock(&self.state);
            state.open(&channel_id, false);
            state.draft(&channel_id, "")
        };
        self.listener.changed(draft.into_iter().collect());
        self.sync.send(Command::OpenChannel { channel_id });
    }

    pub fn close_channel(&self, channel_id: String) {
        let left = lock(&self.state).close(&channel_id);
        left.into_iter().for_each(|command| self.tell(command));
        self.sync.send(Command::CloseChannel { channel_id });
    }

    pub fn open_thread(&self, channel_id: String, root_id: String) {
        let draft = {
            let mut state = lock(&self.state);
            state.open(&root_id, true);
            state.draft(&channel_id, &root_id)
        };
        self.listener.changed(draft.into_iter().collect());
        self.sync.send(Command::OpenThread { root_id });
    }

    pub fn close_thread(&self, root_id: String) {
        lock(&self.state).close(&root_id);
        self.sync.send(Command::CloseThread { root_id });
    }

    pub fn load_older(&self, channel_id: String) {
        self.sync.send(Command::LoadOlder { channel_id });
    }

    pub fn load_older_replies(&self, root_id: String) {
        self.sync.send(Command::LoadOlderReplies { root_id });
    }

    /// The pinned messages of a channel, until `close_shelf`; `Shelf` answers, again when they change.
    pub fn show_pins(&self, channel_id: String) {
        lock(&self.state).open_shelf(&channel_id, ShelfKind::Pins, "");
        self.sync
            .send(Command::LoadListing(Listing::Pinned { channel_id }));
    }

    /// The messages of a channel with these words; `Shelf` answers.
    pub fn find_in(&self, channel_id: String, words: String) {
        let (id, team_id) = {
            let mut state = lock(&self.state);
            let id = state.open_shelf(&channel_id, ShelfKind::Found, &words);
            (id, state.team().to_owned())
        };
        self.sync.send(Command::Search {
            id,
            team_id,
            terms: format!("channel:{channel_id} {words}"),
            time_zone_offset: jiff::Zoned::now().offset().seconds(),
            page: 0,
            all_teams: false,
            cached_first: false,
        });
    }

    pub fn close_shelf(&self) {
        lock(&self.state).close_shelf();
    }

    /// Everything attached in a channel; `ChannelFiles` answers.
    pub fn load_files(&self, channel_id: String) {
        // A search needs a team also for a chat, which is in none.
        let team_id = lock(&self.state).team().to_owned();
        self.tell(Command::Request(Request::ChannelFiles {
            team_id,
            channel_id,
        }));
    }

    pub fn set_pinned(&self, post_id: String, is_pinned: bool) {
        self.tell(Command::Request(Request::SetPinned {
            post_id,
            pinned: is_pinned,
        }));
    }

    /// The person has seen the messages of a place up to this time.
    pub fn seen(&self, place: String, time_ms: i64) {
        let commands = lock(&self.state).seen(&place, time_ms);
        commands.into_iter().for_each(|command| self.tell(command));
    }

    /// What the front window shows, so that it needs no notification.
    pub fn look_at(&self, channel_id: String, root_id: String) {
        lock(&self.state).focus = (!channel_id.is_empty()).then_some((channel_id, root_id));
    }

    /// Whether the app is in front.
    pub fn set_active(&self, is_active: bool) {
        lock(&self.state).is_active = is_active;
        self.sync.send(Command::Activity { active: is_active });
    }

    pub fn choose_team(&self, team_id: String) {
        let events = lock(&self.state).choose_team(team_id);
        self.listener.changed(events);
    }

    /// Sends a message, or keeps it until there is a connection. `priority` is empty,
    /// `important` or `urgent`; `files` are uploaded before the message goes.
    /// Gives the key of its row.
    pub fn send(
        &self,
        channel_id: String,
        root_id: String,
        text: String,
        priority: String,
        files: Vec<LocalFile>,
    ) -> String {
        let pending_post_id = self.new_id();
        lock(&self.state).attach(&pending_post_id, &channel_id, &root_id, &files);
        let priority = (!priority.is_empty()).then(|| {
            Box::new(PostPriority {
                priority,
                ..Default::default()
            })
        });
        self.sync.send(Command::SendPost {
            pending_post_id: pending_post_id.clone(),
            channel_id,
            root_id,
            message: text,
            file_ids: Vec::new(),
            local_files: files
                .into_iter()
                .map(|file| PathBuf::from(file.path))
                .collect(),
            props: HashMap::new(),
            priority,
            kind: String::new(),
        });
        pending_post_id
    }

    /// Asks the server what may follow a line that starts with `/`.
    pub fn suggest_commands(&self, channel_id: String, root_id: String, line: String) {
        let team_id = lock(&self.state).team_of(&channel_id);
        self.sync.send(Request::SuggestCommands {
            team_id,
            channel_id,
            root_id,
            user_input: line,
        });
    }

    /// Runs a line that starts with `/`.
    pub fn run_command(&self, channel_id: String, root_id: String, line: String) {
        let team_id = {
            let mut state = lock(&self.state);
            state.runs(&channel_id, &root_id, &line);
            state.team_of(&channel_id)
        };
        self.sync.send(Request::ExecuteCommand {
            team_id,
            channel_id,
            root_id,
            command: line,
        });
    }

    /// Gives the server an emoji for everybody on it.
    pub fn add_emoji(&self, name: String, image: Vec<u8>, file_name: String) {
        self.sync.send(Request::AddEmoji {
            name,
            image: (image, file_name),
        });
    }

    pub fn retry(&self, pending_id: String) {
        self.sync.send(Command::Retry {
            pending_post_id: pending_id,
        });
    }

    pub fn discard(&self, pending_id: String) {
        lock(&self.state).forget_attached(&pending_id);
        self.sync.send(Command::Discard {
            pending_post_id: pending_id,
        });
    }

    pub fn edit(&self, post_id: String, text: String) {
        self.sync.send(Command::EditPost {
            post_id,
            message: text,
            file_ids: None,
        });
    }

    pub fn delete(&self, post_id: String) {
        self.sync.send(Command::DeletePost { post_id });
    }

    pub fn react(&self, post_id: String, emoji_name: String) {
        self.sync.send(Command::ToggleReaction {
            post_id,
            emoji_name,
        });
    }

    pub fn typing(&self, channel_id: String, root_id: String) {
        self.sync.send(Command::Typing {
            channel_id,
            parent_id: root_id,
        });
    }

    pub fn save_draft(&self, channel_id: String, root_id: String, text: String) {
        lock(&self.state).keep_draft(&channel_id, &root_id, &text);
        self.sync.send(Command::SaveDraft {
            channel_id,
            root_id,
            message: text,
            file_ids: Vec::new(),
        });
    }

    pub fn expand(&self, post_id: String) {
        let events = lock(&self.state).expand(post_id);
        self.listener.changed(events);
    }

    /// `false` when the settings have not come from the server yet, and nothing was changed.
    pub fn set_prefs(&self, prefs: OwnPrefs) -> bool {
        let props = lock(&self.state).notify_props(&prefs);
        let is_known = props.is_some();
        if let Some(notify_props) = props {
            self.sync.send(Request::SetNotifyProps { notify_props });
        }
        is_known
    }

    /// `minutes` ends "do not disturb" by itself; 0 is until the person ends it.
    pub fn set_presence(&self, presence: Presence, minutes: u32) {
        let status = match presence {
            Presence::Online => "online",
            Presence::Away => "away",
            Presence::Busy => "dnd",
            Presence::Offline => "offline",
        };
        let ends = (minutes > 0).then(|| now_ms() / 1000 + i64::from(minutes) * 60);
        self.sync.send(Request::SetStatus {
            status: status.into(),
            dnd_end_time: ends,
        });
    }

    /// A status in the person's own words. Without emoji and text it is taken away.
    pub fn set_status(&self, emoji: String, text: String, clears: Clears) {
        let status = (!emoji.is_empty() || !text.is_empty()).then(|| {
            let (duration, expires_at) = clears.ends(&jiff::Zoned::now());
            CustomStatus {
                emoji: if emoji.is_empty() {
                    "speech_balloon".into()
                } else {
                    emoji
                },
                text,
                duration,
                expires_at,
            }
        });
        self.sync.send(Request::SetCustomStatus { status });
    }

    pub fn mark_read(&self, channel_id: String) {
        self.sync.send(Command::ViewChannel {
            channel_id,
            prev_channel_id: String::new(),
        });
    }

    pub fn mark_unread(&self, channel_id: String) {
        self.sync.send(Command::MarkChannelUnread {
            channel_id,
            after_ms: 0,
        });
    }

    pub fn set_favorite(&self, channel_id: String, is_favorite: bool) {
        self.sync.send(Command::SetFavorite {
            channel_id,
            favorite: is_favorite,
        });
    }

    pub fn set_muted(&self, channel_id: String, is_muted: bool) {
        let event = lock(&self.state).mute(&channel_id, is_muted);
        self.listener.changed(vec![event]);
        let level = if is_muted { "mention" } else { "all" };
        self.sync.send(Request::SetChannelNotifications {
            channel_id,
            props: HashMap::from([("mark_unread".into(), level.into())]),
        });
    }

    /// Puts a channel at the top of another section.
    pub fn move_channel(&self, channel_id: String, section_id: String) {
        let source = lock(&self.state).section_of(&channel_id);
        if let Some(source_id) = source {
            self.sync.send(Command::PlaceChannel {
                source_id,
                channel_id,
                category_id: section_id,
                index: 0,
            });
        }
    }

    /// Takes a conversation out of the sidebar until somebody writes in it. Nothing is deleted.
    pub fn close_direct(&self, channel_id: String) {
        self.sync.send(Command::CloseDirect { channel_id });
    }

    pub fn leave_channel(&self, channel_id: String) {
        self.sync.send(Request::LeaveChannel { channel_id });
    }

    /// The conversation with one person or a few. `Ready` tells when it can be opened.
    pub fn message_people(&self, person_ids: Vec<String>) {
        self.sync.send(Request::OpenDirect {
            user_ids: person_ids,
        });
    }

    /// `Directory` answers.
    pub fn load_directory(&self) {
        let team_id = lock(&self.state).team().to_owned();
        self.sync.send(Command::FindPeople { team_id });
    }

    /// A message as it was written, while its place is open.
    pub fn text_of(&self, post_id: String) -> Option<String> {
        lock(&self.state).text_of(&post_id)
    }

    /// `Versions` answers.
    pub fn load_versions(&self, post_id: String) {
        self.sync
            .send(Command::LoadListing(chat_sync::Listing::EditHistory {
                post_id,
            }));
    }

    /// A thread of a direct conversation is listed in every team, so the one on screen will do.
    pub fn follow(&self, root_id: String, is_following: bool) {
        let team_id = lock(&self.state).team().to_owned();
        self.sync.send(Command::FollowThread {
            team_id,
            root_id,
            follow: is_following,
        });
    }

    /// Puts a file of the server into `folder`. `Fetched` answers.
    pub fn fetch(&self, file_id: String, folder: String, name: String) {
        self.sync.send(Command::Download {
            file_id,
            folder: PathBuf::from(folder),
            name,
        });
    }

    pub fn load_avatar(&self, person_id: String) {
        let command = lock(&self.state).wants_avatar(&person_id);
        command.into_iter().for_each(|command| self.tell(command));
    }

    pub fn load_emoji(&self, id: String) {
        let command = lock(&self.state).wants_emoji(&id);
        command.into_iter().for_each(|command| self.tell(command));
    }

    /// A file of the server, or a picture on the web by its address. That one comes through the
    /// server's image proxy when it has one, and never from this Mac's own network.
    pub fn load_image(&self, id: String) {
        self.sync.send(if chat_model::previews::is_web_page(&id) {
            Command::LoadPublicImage { url: id }
        } else {
            Command::LoadImage {
                file_id: id,
                size: ImageSize::Preview,
            }
        });
    }

    /// The Mac woke up, or the network changed.
    pub fn reconnect(&self) {
        self.sync.send(Command::Reconnect);
    }

    /// Waits until everything asked for so far is in the database, for a second at most. For
    /// quitting: what is only on its way to the engine is gone with the app.
    pub fn flush(&self) {
        // The engine answers in order, and only after it has written.
        const MARK: &str = "flush";
        let changes = self.sync.subscribe();
        self.sync.send(Command::OpenChannel {
            channel_id: MARK.into(),
        });
        let limit = Instant::now() + Duration::from_secs(1);
        while Instant::now() < limit {
            match changes.try_recv() {
                Ok(ChangeSet::Posts { channel_id, .. }) if channel_id == MARK => break,
                Ok(_) => {}
                Err(async_channel::TryRecvError::Closed) => return,
                Err(async_channel::TryRecvError::Empty) => {
                    std::thread::sleep(Duration::from_millis(1))
                }
            }
        }
        self.sync.send(Command::CloseChannel {
            channel_id: MARK.into(),
        });
    }

    /// Ends the session on the server and removes everything of it from this Mac.
    pub fn sign_out(&self) {
        self.sync.send(Command::SignOut);
    }
}

impl Workspace {
    /// Like `ask`, for what is answered with the whole account.
    pub(crate) fn save(&self, task: AccountTask, request: impl FnOnce(&State) -> Request) {
        lock(&self.state).saving.push(task);
        self.ask(request);
    }

    pub(crate) fn ask(&self, request: impl FnOnce(&State) -> Request) {
        let request = request(&lock(&self.state));
        self.sync.send(request);
    }

    pub(crate) fn tell(&self, command: Command) {
        self.sync.send(command);
    }

    /// `user:milliseconds`, as Mattermost's own apps make them, and never the same twice.
    fn new_id(&self) -> String {
        let mut last = lock(&self.last_id);
        *last = now_ms().max(*last + 1);
        format!("{}:{}", lock(&self.state).me(), *last)
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum End {
    SignedOut,
    Expired,
}

/// Tells the app what changes until the engine stops.
fn report(
    changes: &async_channel::Receiver<ChangeSet>,
    state: &Mutex<State>,
    listener: &dyn WorkspaceListener,
    send: &dyn Fn(Command),
) -> Option<End> {
    loop {
        let first = next(changes, state, listener)?;
        std::thread::sleep(FRAME);
        let mut burst = vec![first];
        while let Ok(more) = changes.try_recv() {
            burst.push(more);
        }
        let ended = burst.iter().find_map(|change| match change {
            ChangeSet::Connection(Connection::SignedOut) => Some(End::SignedOut),
            ChangeSet::Connection(Connection::Expired) => Some(End::Expired),
            _ => None,
        });
        let outcome = lock(state).apply(burst, now_ms());
        outcome.commands.into_iter().for_each(send);
        if !outcome.events.is_empty() {
            listener.changed(outcome.events);
        }
        if ended.is_some() {
            return ended;
        }
    }
}

/// Waits for the next change. While someone types it looks up now and then, since nobody says
/// when they stop.
fn next(
    changes: &async_channel::Receiver<ChangeSet>,
    state: &Mutex<State>,
    listener: &dyn WorkspaceListener,
) -> Option<ChangeSet> {
    while lock(state).is_someone_typing() {
        match changes.try_recv() {
            Ok(change) => return Some(change),
            Err(async_channel::TryRecvError::Closed) => return None,
            Err(async_channel::TryRecvError::Empty) => {
                std::thread::sleep(Duration::from_millis(50))
            }
        }
        let stopped = lock(state).stopped_typing(now_ms());
        if !stopped.is_empty() {
            listener.changed(stopped);
        }
    }
    changes.recv_blocking().ok()
}

/// Where an account keeps what it has loaded.
struct Files {
    database: PathBuf,
    media: PathBuf,
}

impl Files {
    fn of(account: &Account, server: &url::Url, folder: &str) -> Option<Self> {
        let key = chat_sync::account_key(server, &account.user_id);
        if folder.is_empty() {
            return Some(Self {
                database: chat_sync::database_path_for_key(&key)?,
                media: chat_sync::media_dir_for_key(&key)?,
            });
        }
        let folder = Path::new(folder);
        Some(Self {
            database: folder.join(format!("{key}.sqlite")),
            media: folder.join("media").join(key),
        })
    }

    /// Makes the folders, open to this user of the Mac alone.
    fn make(&self) -> std::io::Result<()> {
        for folder in [self.database.parent(), Some(self.media.as_path())]
            .into_iter()
            .flatten()
        {
            std::fs::create_dir_all(folder)?;
            std::fs::set_permissions(folder, std::fs::Permissions::from_mode(0o700))?;
        }
        Ok(())
    }

    fn forget(&self) {
        // The engine closes its file a moment after it says goodbye.
        std::thread::sleep(Duration::from_millis(300));
        if let Err(error) = chat_sync::forget_account(&self.database, Some(&self.media)) {
            tracing::error!(%error, "could not remove a signed-out account's files");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::Clears;

    #[test]
    fn a_status_ends_when_it_says() {
        let now: jiff::Zoned = "2026-12-30T22:15:00+07:00[Asia/Ho_Chi_Minh]"
            .parse()
            .expect("a time");
        let ends = |clears: Clears| clears.ends(&now);
        assert_eq!(ends(Clears::Never), (String::new(), String::new()));
        assert_eq!(
            ends(Clears::Hour),
            ("one_hour".into(), "2026-12-30T16:15:00Z".into())
        );
        assert_eq!(ends(Clears::Today).1, "2026-12-30T16:59:59Z");
        // A Wednesday; the week ends on Sunday the 3rd.
        assert_eq!(ends(Clears::ThisWeek).1, "2027-01-03T16:59:59Z");
    }
}
