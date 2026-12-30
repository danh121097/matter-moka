//! What the app asks for about channels, their people, threads, saved messages and integrations.

use std::collections::HashMap;

use chat_sync::{Command, Listing, Request};

use crate::places::BotForm;
use crate::state::ShelfKind;
use crate::workspace::{Workspace, lock};

#[uniffi::export]
impl Workspace {
    /// `Channels` answers.
    pub fn browse_channels(&self) {
        let team_id = lock(&self.state).team().to_owned();
        self.tell(Command::Browse { team_id });
    }

    /// `Ready` follows, as after every way into a new conversation.
    pub fn join_channel(&self, channel_id: String) {
        self.tell(Command::Request(Request::JoinChannel { channel_id }));
    }

    /// `handle` is what its address ends with.
    pub fn create_channel(&self, name: String, handle: String, purpose: String, is_private: bool) {
        let team_id = lock(&self.state).team().to_owned();
        self.tell(Command::Request(Request::CreateChannel {
            team_id,
            name: handle,
            display_name: name,
            purpose,
            private: is_private,
        }));
    }

    /// `Members` answers.
    pub fn load_members(&self, channel_id: String) {
        self.tell(Command::Request(Request::ChannelMembers { channel_id }));
    }

    /// Who is in the team and not in the channel; `Outsiders` answers.
    pub fn load_outsiders(&self, channel_id: String) {
        let team_id = lock(&self.state).team().to_owned();
        self.tell(Command::Request(Request::NonMembers {
            team_id,
            channel_id,
            group_constrained: false,
        }));
    }

    pub fn add_members(&self, channel_id: String, person_ids: Vec<String>) {
        self.tell(Command::Request(Request::AddMembers {
            channel_id,
            user_ids: person_ids,
        }));
    }

    pub fn remove_member(&self, channel_id: String, person_id: String) {
        self.tell(Command::Request(Request::RemoveMember {
            channel_id,
            user_id: person_id,
        }));
    }

    /// `Threads` answers, and again whenever one of them changes, until `close_threads`.
    pub fn open_threads(&self) {
        let team_id = lock(&self.state).open_threads();
        self.tell(Command::OpenThreadList { team_id });
    }

    pub fn close_threads(&self) {
        if let Some(team_id) = lock(&self.state).close_threads() {
            self.tell(Command::CloseThreadList { team_id });
        }
    }

    pub fn load_more_threads(&self) {
        let team_id = lock(&self.state).team().to_owned();
        self.tell(Command::LoadMoreThreads { team_id });
    }

    pub fn read_all_threads(&self) {
        let team_id = lock(&self.state).team().to_owned();
        self.tell(Command::ReadAllThreads { team_id });
    }

    /// The messages the person saved; `Shelf` answers, with no channel.
    pub fn show_saved(&self) {
        lock(&self.state).open_shelf("", ShelfKind::Saved, "");
        self.tell(Command::LoadListing(Listing::Saved));
    }

    pub fn set_saved(&self, post_id: String, is_saved: bool) {
        self.tell(Command::SetSaved {
            post_id,
            saved: is_saved,
        });
    }

    /// Messages with these words in every channel; `Shelf` answers, with no channel.
    pub fn find_everywhere(&self, words: String) {
        let (id, team_id) = {
            let mut state = lock(&self.state);
            let id = state.open_shelf("", ShelfKind::Everywhere, &words);
            (id, state.team().to_owned())
        };
        self.tell(Command::Search {
            id,
            team_id,
            terms: words,
            time_zone_offset: jiff::Zoned::now().offset().seconds(),
            page: 0,
            all_teams: false,
            cached_first: true,
        });
    }

    /// Presses a button of a bot's message, or chooses `option` in its menu.
    pub fn press(
        &self,
        post_id: String,
        action_id: String,
        option: Option<String>,
        cookie: String,
    ) {
        self.tell(Command::Request(Request::RunPostAction {
            post_id,
            action_id,
            selected_option: option,
            cookie,
        }));
    }

    /// `FormAnswered` or `FormFailed` answers. With `is_cancelled` the bot only hears that the form was closed.
    pub fn answer_form(
        &self,
        form: BotForm,
        channel_id: String,
        values: HashMap<String, String>,
        is_cancelled: bool,
    ) {
        let team_id = lock(&self.state).team_of(&channel_id);
        self.tell(Command::Request(Request::SubmitDialog {
            number: form.number,
            submission: if is_cancelled {
                HashMap::new()
            } else {
                form.values(&values)
            },
            url: form.url,
            callback_id: form.callback,
            state: form.state,
            channel_id,
            team_id,
            cancelled: is_cancelled,
            refresh: false,
        }));
    }
}
