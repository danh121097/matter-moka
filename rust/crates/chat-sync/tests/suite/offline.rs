//! What works from the cache with no server, and how commands that need
//! one are refused.

use std::time::Duration;

use crate::common::{ME, connect, get, next, opened, server_unpooled, wait_for};
use chat_store::demo::DemoAccount;
use chat_sync::{Answered, ChangeSet, Command, CommandError, Listing, Request, SyncHandle};
use serde_json::json;
use wiremock::MockServer;

/// A server whose channel holds a pinned post and a post the user saved.
async fn cached_server() -> MockServer {
    let server = server_unpooled().await;
    get(
        &format!("users/{ME}/channels/c1/posts/unread"),
        json!({"order": ["p2", "p1"], "posts": {
            "p1": {"id": "p1", "channel_id": "c1", "user_id": "u2", "create_at": 100,
                   "update_at": 100, "message": "pinned `saved`", "is_pinned": true},
            "p2": {"id": "p2", "channel_id": "c1", "user_id": "u2", "create_at": 200,
                   "update_at": 200, "message": "saved-bot is up"},
        }}),
    )
    .with_priority(1)
    .mount(&server)
    .await;
    get(
        "users/me/preferences",
        json!([{"user_id": ME, "category": "flagged_post", "name": "p2", "value": "true"}]),
    )
    .with_priority(1)
    .mount(&server)
    .await;
    server
}

fn ids(change: &ChangeSet) -> Vec<&str> {
    match change {
        ChangeSet::Listing { posts, .. }
        | ChangeSet::Posts { posts, .. }
        | ChangeSet::Search { posts, .. } => posts.iter().map(|post| post.id.as_str()).collect(),
        _ => Vec::new(),
    }
}

fn listed(want: Listing) -> impl Fn(&ChangeSet) -> bool {
    move |c| matches!(c, ChangeSet::Listing { listing, .. } if *listing == want)
}

fn refused(change: &ChangeSet) -> Option<&'static str> {
    match change {
        ChangeSet::Failed(CommandError::Offline { action, .. }) => Some(action),
        _ => None,
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn offline_the_cache_answers_and_server_commands_are_refused() {
    let server = cached_server().await;
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("account.sqlite");
    {
        let sync = chat_sync::spawn_at(path.clone(), None).unwrap();
        let changes = sync.subscribe();
        sync.send(Command::OpenChannel {
            channel_id: "c1".into(),
        });
        sync.send(connect(&server));
        next(&changes, |c| ids(c) == ["p1", "p2"]).await;
    }
    tokio::time::sleep(Duration::from_millis(300)).await;
    let before = server.received_requests().await.unwrap().len();

    // starting offline: the cache with no session.
    let sync = chat_sync::spawn_at(path, None).unwrap();
    let changes = sync.subscribe();
    sync.send(Command::ShowCache);
    sync.send(Command::OpenChannel {
        channel_id: "c1".into(),
    });
    next(&changes, |c| ids(c) == ["p1", "p2"]).await;

    // The oldest cached post is not the channel's first: only the server
    // knows whether there are older ones.
    sync.send(Command::LoadOlder {
        channel_id: "c1".into(),
    });
    let page = wait_for!(
        changes, ChangeSet::History { at_start, failed, .. } => (at_start, failed)
    );
    assert_eq!(page, (false, true));

    // Saved and pinned come from the cache instead of loading forever.
    sync.send(Command::LoadListing(Listing::Saved));
    assert_eq!(ids(&next(&changes, listed(Listing::Saved)).await), ["p2"]);
    let pinned = Listing::Pinned {
        channel_id: "c1".into(),
    };
    sync.send(Command::LoadListing(pinned.clone()));
    assert_eq!(ids(&next(&changes, listed(pinned)).await), ["p1"]);
    // Mentions are the cached posts that hold a mention key, read as the
    // notifications read them: `saved-bot` has it, and code does not count.
    let mentions = Listing::Mentions {
        team_id: "t1".into(),
        terms: "@me saved".into(),
        page: 0,
    };
    sync.send(Command::LoadListing(mentions.clone()));
    assert_eq!(ids(&next(&changes, listed(mentions)).await), ["p2"]);
    // Older ones are the server's to tell.
    sync.send(Command::LoadListing(Listing::Mentions {
        team_id: "t1".into(),
        terms: "@me saved".into(),
        page: 1,
    }));
    next(&changes, |change| {
        matches!(change, ChangeSet::Failed(error) if error.action() == Some("load recent mentions"))
    })
    .await;

    // Search is answered from the cache.
    sync.send(Command::Search {
        id: 1,
        team_id: "t1".into(),
        terms: "pinned".into(),
        time_zone_offset: 0,
        page: 0,
        all_teams: true,
        cached_first: true,
    });
    let found = next(&changes, |c| matches!(c, ChangeSet::Search { .. })).await;
    assert_eq!(ids(&found), ["p1"]);
    assert!(
        matches!(
            found,
            ChangeSet::Search {
                by: Answered::Cache,
                ..
            }
        ),
        "it says it is only what this computer has"
    );

    // Each command that needs the server says which it was, and changes
    // nothing here.
    let commands = [
        (
            Command::ToggleReaction {
                post_id: "p1".into(),
                emoji_name: "+1".into(),
            },
            "add reaction",
        ),
        (
            Command::SetSaved {
                post_id: "p1".into(),
                saved: true,
            },
            "save message",
        ),
        (
            Request::SetPinned {
                post_id: "p2".into(),
                pinned: true,
            }
            .into(),
            "pin message",
        ),
        (
            Command::EditPost {
                post_id: "p1".into(),
                message: "changed".into(),
                file_ids: None,
            },
            "edit",
        ),
        (
            Command::DeletePost {
                post_id: "p2".into(),
            },
            "delete",
        ),
    ];
    for (command, action) in commands {
        sync.send(command);
        let change = next(&changes, |c| refused(c).is_some()).await;
        assert_eq!(refused(&change), Some(action));
    }
    // Still as cached: no reaction, not saved, nothing edited or gone.
    sync.send(Command::LoadListing(Listing::Saved));
    assert_eq!(ids(&next(&changes, listed(Listing::Saved)).await), ["p2"]);
    sync.send(Command::OpenChannel {
        channel_id: "c1".into(),
    });
    let ChangeSet::Posts { posts, .. } = next(&changes, |c| ids(c) == ["p1", "p2"]).await else {
        unreachable!()
    };
    assert!(posts[0].metadata.reactions.is_empty());
    assert_eq!(posts[0].message, "pinned `saved`");
    assert_eq!(
        server.received_requests().await.unwrap().len(),
        before,
        "offline made requests"
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_dropped_network_reads_as_offline_and_listings_fall_back_to_the_cache() {
    let server = cached_server().await;
    let (sync, changes) = opened(&server);
    next(&changes, |c| ids(c) == ["p1", "p2"]).await;
    // The network goes: nothing answers at the server's address.
    drop(server);

    sync.send(Command::ToggleReaction {
        post_id: "p2".into(),
        emoji_name: "+1".into(),
    });
    let change = next(&changes, |c| matches!(c, ChangeSet::Failed(_))).await;
    assert_eq!(refused(&change), Some("add reaction"));
    // The reaction shown at once is taken back.
    next(&changes, |c| match c {
        ChangeSet::Posts { posts, .. } => {
            posts.iter().all(|post| post.metadata.reactions.is_empty())
        }
        _ => false,
    })
    .await;

    sync.send(Command::EditPost {
        post_id: "p1".into(),
        message: "changed".into(),
        file_ids: None,
    });
    let change = next(&changes, |c| matches!(c, ChangeSet::Failed(_))).await;
    assert_eq!(refused(&change), Some("edit"));

    let pinned = Listing::Pinned {
        channel_id: "c1".into(),
    };
    sync.send(Command::LoadListing(pinned.clone()));
    assert_eq!(ids(&next(&changes, listed(pinned)).await), ["p1"]);
}


/// A server shown again lists what still waits to be sent in every channel,
/// not only in the one that opens.
#[tokio::test]
async fn showing_the_cache_lists_the_unsent_messages_of_every_channel() {
    let store = chat_store::Store::open_in_memory().unwrap();
    let waiting = chat_store::outbox::Outgoing {
        pending_post_id: "me:1".into(),
        channel_id: "c9".into(),
        message: "hello".into(),
        ..Default::default()
    };
    chat_store::outbox::push(store.conn(), &waiting).unwrap();
    let sync = chat_sync::spawn(store).unwrap();
    let changes = sync.subscribe();
    sync.send(Command::ShowCache);
    let sends = wait_for!(
        changes, ChangeSet::Outbox { channel_id, sends } if channel_id == "c9" => sends
    );
    assert_eq!(sends[0].message, "hello");
}

/// Before the account has loaded, an unfollow is refused and the thread
/// stays in the list.
#[tokio::test]
async fn an_unfollow_without_a_connection_changes_nothing() {
    let dir = tempfile::tempdir().unwrap();
    let store = chat_store::Store::open(&crate::events::cache(dir.path(), ME)).unwrap();
    let thread: chat_api::models::UserThread = serde_json::from_value(json!({
        "id": "root1", "reply_count": 1, "last_reply_at": 300, "last_viewed_at": 300,
        "participants": [],
        "post": {"id": "root1", "channel_id": "c1", "user_id": "ada", "create_at": 100,
                 "update_at": 100, "message": "Plan?"}
    }))
    .unwrap();
    chat_store::posts::upsert_threads(store.conn(), "t1", &[thread]).unwrap();
    let sync = chat_sync::spawn(store).unwrap();
    let changes = sync.subscribe();
    sync.send(Command::FollowThread {
        team_id: "t1".into(),
        root_id: "root1".into(),
        follow: false,
    });
    next(&changes, |c| refused(c) == Some("unfollow thread")).await;
    sync.send(Command::OpenThreadList {
        team_id: "t1".into(),
    });
    let threads = wait_for!(changes, ChangeSet::ThreadList { threads, .. } => threads);
    assert_eq!(threads.len(), 1);
}
