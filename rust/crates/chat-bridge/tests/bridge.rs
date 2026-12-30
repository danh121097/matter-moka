//! The bridge from the app's side, against a mock server on this machine.
#![allow(clippy::unwrap_used)]

#[path = "../../chat-sync/tests/suite/common/mod.rs"]
#[allow(dead_code, unused_imports, unused_macros)]
mod common;

use std::sync::{Arc, Mutex, mpsc};
use std::time::{Duration, Instant};

use chat_bridge::{
    AccountTask, CoreEvent, FileKind, ListChanges, LocalFile, MessageRow, Page, Profile, RowKind,
    SendState, ShelfKind, SignInAnswer, Workspace, WorkspaceListener, check_server, sign_in,
};
use serde_json::json;
use wiremock::ResponseTemplate;

struct Ear(Mutex<mpsc::Sender<CoreEvent>>);

impl WorkspaceListener for Ear {
    fn changed(&self, events: Vec<CoreEvent>) {
        let ear = self.0.lock().unwrap();
        events.into_iter().for_each(|event| drop(ear.send(event)));
    }
}

fn until<T>(
    heard: &mpsc::Receiver<CoreEvent>,
    mut wanted: impl FnMut(CoreEvent) -> Option<T>,
) -> T {
    let limit = Instant::now() + Duration::from_secs(15);
    loop {
        let event = heard
            .recv_timeout(limit.saturating_duration_since(Instant::now()))
            .expect("the event never came");
        if let Some(found) = wanted(event) {
            return found;
        }
    }
}

fn apply(rows: &mut Vec<MessageRow>, changes: ListChanges) {
    for at in changes.removed {
        rows.remove(at as usize);
    }
    for placed in changes.inserted {
        rows.insert(placed.index as usize, placed.row);
    }
    for placed in changes.updated {
        rows[placed.index as usize] = placed.row;
    }
    assert_eq!(rows.len(), changes.count as usize);
}

fn account(server: &str) -> String {
    json!({"server": server, "user_id": common::ME, "username": "me", "name": "Me", "token": "token"}).to_string()
}

#[tokio::test(flavor = "multi_thread")]
async fn a_server_is_found_and_signed_in_to() {
    let server = common::server().await;
    common::get("system/ping", json!({"status": "OK"}))
        .mount(&server)
        .await;
    let found = check_server(format!("{}/team/channels/town-square", server.uri()))
        .await
        .unwrap();
    assert_eq!(found.url, server.uri());
    assert!(found.takes_password);

    let refusal = |id: &str| {
        ResponseTemplate::new(401)
            .set_body_json(json!({"id": id, "message": "no", "status_code": 401}))
    };
    common::request("POST", "users/login")
        .respond_with(refusal("mfa.validate_token.authenticate.app_error"))
        .up_to_n_times(1)
        .mount(&server)
        .await;
    let try_with =
        |code: &str| sign_in(found.url.clone(), "me".into(), "secret".into(), code.into());
    assert_eq!(try_with("").await, SignInAnswer::NeedsCode);
    common::request("POST", "users/login")
        .respond_with(refusal("api.user.login.invalid_credentials_email_username"))
        .up_to_n_times(1)
        .mount(&server)
        .await;
    assert_eq!(
        try_with("").await,
        SignInAnswer::Failed {
            message: "Wrong email, username or password.".into()
        }
    );
    common::request("POST", "users/login")
        .respond_with(
            ResponseTemplate::new(200)
                .insert_header("Token", "t")
                .set_body_json(json!({"id": "me", "username": "me"})),
        )
        .mount(&server)
        .await;
    assert!(
        matches!(try_with("123456").await, SignInAnswer::Done { account } if account.contains("\"token\":\"t\""))
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_message_is_sent_and_keeps_its_row() {
    let server = common::server().await;
    // The server answers with the pending id it was given, as Mattermost does.
    common::request("POST", "posts")
        .respond_with(|request: &wiremock::Request| {
            let mut post: serde_json::Value = request.body_json().unwrap();
            post["id"] = json!("server1");
            post["user_id"] = json!(common::ME);
            post["create_at"] = json!(1_767_096_000_000_i64);
            post["update_at"] = json!(1_767_096_000_000_i64);
            ResponseTemplate::new(201)
                .set_body_json(post)
                .set_delay(Duration::from_millis(300))
        })
        .mount(&server)
        .await;
    let folder = tempfile::tempdir().unwrap();
    let (tell, heard) = mpsc::channel();
    let ear = Arc::new(Ear(Mutex::new(tell)));
    let workspace = Workspace::open(
        account(&server.uri()),
        folder.path().to_str().unwrap().into(),
        ear,
    )
    .unwrap();
    let channel = until(&heard, |event| match event {
        CoreEvent::Sidebar { sections } => sections
            .first()?
            .channels
            .first()
            .map(|channel| channel.id.clone()),
        _ => None,
    });
    assert_eq!(channel, "c1");
    workspace.open_channel(channel.clone());
    let key = workspace.send(
        channel,
        String::new(),
        "hello **there**".into(),
        String::new(),
        Vec::new(),
    );

    let mut rows = Vec::new();
    let mut was_sending = false;
    let sent = until(&heard, |event| {
        if let CoreEvent::Messages { changes, .. } = event {
            apply(&mut rows, changes);
        }
        let row = rows.iter().find(|row| row.kind == RowKind::Message)?;
        assert_eq!(row.key, key);
        was_sending |= row.state == SendState::Sending;
        (row.state == SendState::Sent).then(|| row.clone())
    });
    assert!(was_sending, "it never showed as on its way");
    assert!(sent.is_mine);
    assert_eq!(sent.id, "server1");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_session_the_server_ended_says_so_and_keeps_the_messages() {
    let server = wiremock::MockServer::start().await;
    common::request("GET", "users/me")
        .respond_with(ResponseTemplate::new(401).set_body_json(json!({"id": "api.context.session_expired.app_error", "message": "no", "status_code": 401})))
        .mount(&server)
        .await;
    let folder = tempfile::tempdir().unwrap();
    let (tell, heard) = mpsc::channel();
    let _workspace = Workspace::open(
        account(&server.uri()),
        folder.path().to_str().unwrap().into(),
        Arc::new(Ear(Mutex::new(tell))),
    )
    .unwrap();
    assert!(until(&heard, |event| match event {
        CoreEvent::Ended { is_expired } => Some(is_expired),
        _ => None,
    }));
    assert!(std::fs::read_dir(folder.path()).unwrap().any(|file| {
        file.unwrap()
            .path()
            .extension()
            .is_some_and(|kind| kind == "sqlite")
    }));
}

/// An account on a port where nobody answers.
fn offline(folder: &std::path::Path) -> (Arc<Workspace>, mpsc::Receiver<CoreEvent>) {
    let (tell, heard) = mpsc::channel();
    let ear = Arc::new(Ear(Mutex::new(tell)));
    (
        Workspace::open(
            account("http://127.0.0.1:9"),
            folder.to_str().unwrap().into(),
            ear,
        )
        .unwrap(),
        heard,
    )
}

fn draft(event: CoreEvent) -> Option<String> {
    match event {
        CoreEvent::Draft { text, .. } => Some(text),
        _ => None,
    }
}

#[test]
fn a_draft_is_there_again_when_its_place_opens() {
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = offline(folder.path());
    workspace.open_channel("c1".into());
    workspace.save_draft("c1".into(), String::new(), "half a thought".into());
    workspace.save_draft("c1".into(), "root".into(), "a reply".into());
    workspace.close_channel("c1".into());
    workspace.open_channel("c1".into());
    assert_eq!(until(&heard, draft), "half a thought");
    workspace.open_thread("c1".into(), "root".into());
    assert_eq!(until(&heard, draft), "a reply");

    // And after a quit right behind the last key.
    workspace.save_draft("c1".into(), String::new(), "a whole thought".into());
    workspace.flush();
    drop(workspace);
    let (workspace, heard) = offline(folder.path());
    // The engine tells of it before anybody has opened the channel.
    assert!(["a reply", "a whole thought"].contains(&until(&heard, draft).as_str()));
    std::thread::sleep(Duration::from_millis(300));
    while heard.try_recv().is_ok() {}
    workspace.open_channel("c1".into());
    assert_eq!(until(&heard, draft), "a whole thought");
}

#[test]
fn a_command_that_cannot_run_is_given_back() {
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = offline(folder.path());
    let failed = |event| match event {
        CoreEvent::CommandFailed { line, is_kept, .. } => Some((line, is_kept)),
        _ => None,
    };
    workspace.open_channel("c1".into());
    workspace.run_command("c1".into(), String::new(), "/remind me".into());
    assert_eq!(until(&heard, failed), ("/remind me".into(), false));
    // The person has gone elsewhere: it waits there as a draft.
    workspace.close_channel("c1".into());
    workspace.run_command("c1".into(), String::new(), "/away".into());
    assert_eq!(until(&heard, failed), ("/away".into(), true));
    workspace.open_channel("c1".into());
    assert_eq!(until(&heard, draft), "/away");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_refused_message_says_so_also_when_its_channel_opens_again() {
    let server = common::server().await;
    common::request("POST", "posts")
        .respond_with(ResponseTemplate::new(403).set_body_json(
            json!({"id": "x", "message": "This channel is read-only", "status_code": 403}),
        ))
        .mount(&server)
        .await;
    let folder = tempfile::tempdir().unwrap();
    let (tell, heard) = mpsc::channel();
    let workspace = Workspace::open(
        account(&server.uri()),
        folder.path().to_str().unwrap().into(),
        Arc::new(Ear(Mutex::new(tell))),
    )
    .unwrap();
    until(&heard, |event| {
        matches!(event, CoreEvent::Sidebar { .. }).then_some(())
    });
    let state = |rows: &mut Vec<MessageRow>, event| {
        if let CoreEvent::Messages { changes, .. } = event {
            if changes.starts_over {
                rows.clear();
            }
            apply(rows, changes);
        }
        rows.iter().find_map(|row| {
            matches!(row.state, SendState::Failed { .. }).then(|| row.state.clone())
        })
    };
    workspace.open_channel("c1".into());
    workspace.send(
        "c1".into(),
        String::new(),
        "hello".into(),
        String::new(),
        Vec::new(),
    );
    let mut rows = Vec::new();
    let first = until(&heard, |event| state(&mut rows, event));
    workspace.close_channel("c1".into());
    while heard.try_recv().is_ok() {}
    workspace.open_channel("c1".into());
    let mut rows = Vec::new();
    assert_eq!(until(&heard, |event| state(&mut rows, event)), first);
}

/// An account on the mock server whose first channel is open and has one message, `p1`.
async fn with_a_message(
    server: &wiremock::MockServer,
    folder: &std::path::Path,
) -> (Arc<Workspace>, mpsc::Receiver<CoreEvent>) {
    common::request("POST", "posts")
        .respond_with(|request: &wiremock::Request| {
            let mut post: serde_json::Value = request.body_json().unwrap();
            post["id"] = json!("p1");
            post["user_id"] = json!(common::ME);
            post["create_at"] = json!(1_767_096_000_000_i64);
            post["update_at"] = json!(1_767_096_000_000_i64);
            ResponseTemplate::new(201).set_body_json(post)
        })
        .mount(server)
        .await;
    let (tell, heard) = mpsc::channel();
    let workspace = Workspace::open(
        account(&server.uri()),
        folder.to_str().unwrap().into(),
        Arc::new(Ear(Mutex::new(tell))),
    )
    .unwrap();
    until(&heard, |event| {
        matches!(event, CoreEvent::Sidebar { .. }).then_some(())
    });
    workspace.open_channel("c1".into());
    workspace.send(
        "c1".into(),
        String::new(),
        "hello **there**".into(),
        String::new(),
        Vec::new(),
    );
    let mut rows = Vec::new();
    until(&heard, |event| {
        if let CoreEvent::Messages { changes, .. } = event {
            apply(&mut rows, changes);
        }
        rows.iter().any(|row| row.id == "p1").then_some(())
    });
    (workspace, heard)
}

#[tokio::test(flavor = "multi_thread")]
async fn an_edit_the_server_refuses_is_told_with_its_message() {
    let server = common::server().await;
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = with_a_message(&server, folder.path()).await;
    // What is edited is the text as it was written, not as it is shown.
    assert_eq!(
        workspace.text_of("p1".into()).as_deref(),
        Some("hello **there**")
    );
    common::request("PUT", "posts/p1/patch")
        .respond_with(
            ResponseTemplate::new(403).set_body_json(
                json!({"id": "x", "message": "Too late to edit", "status_code": 403}),
            ),
        )
        .mount(&server)
        .await;
    workspace.edit("p1".into(), "bye".into());
    let refused = until(&heard, |event| match event {
        CoreEvent::EditRefused { post_id, reason } => Some((post_id, reason)),
        _ => None,
    });
    assert_eq!(refused.0, "p1");
    assert!(!refused.1.is_empty());
}

#[test]
fn an_edit_and_a_page_without_a_connection_are_answered() {
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = offline(folder.path());
    workspace.edit("p1".into(), "new words".into());
    let post = until(&heard, |event| match event {
        CoreEvent::EditRefused { post_id, .. } => Some(post_id),
        _ => None,
    });
    assert_eq!(post, "p1");
    workspace.load_security();
    let page = until(&heard, |event| match event {
        CoreEvent::PageFailed { page, .. } => Some(page),
        _ => None,
    });
    assert_eq!(page, Page::Devices);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_profile_that_comes_back_the_same_is_saved_too() {
    let server = common::server().await;
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = with_a_message(&server, folder.path()).await;
    common::request("PUT", format!("users/{}/patch", common::ME).as_str())
        .respond_with(
            ResponseTemplate::new(200).set_body_json(json!({"id": common::ME, "username": "me"})),
        )
        .mount(&server)
        .await;
    for _ in 0..2 {
        workspace.save_profile(
            Profile {
                username: "ME".into(),
                ..Default::default()
            },
            String::new(),
        );
        until(&heard, |event| {
            matches!(
                event,
                CoreEvent::AccountChanged {
                    task: AccountTask::Profile
                }
            )
            .then_some(())
        });
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn what_a_message_said_before_comes_newest_first() {
    let server = common::server().await;
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = with_a_message(&server, folder.path()).await;
    let post = |text: &str, at: i64| json!({"id": "p1", "channel_id": "c1", "user_id": common::ME, "message": text, "create_at": 1, "edit_at": at});
    common::get(
        "posts/p1/edit_history",
        json!([post("second", 2), post("first", 0)]),
    )
    .mount(&server)
    .await;
    common::get("posts/p1", post("third", 3))
        .mount(&server)
        .await;
    workspace.load_versions("p1".into());
    let said = until(&heard, |event| match event {
        CoreEvent::Versions { versions, .. } => Some(
            versions
                .into_iter()
                .map(|version| version.text)
                .collect::<Vec<_>>(),
        ),
        _ => None,
    });
    assert_eq!(said, ["third", "second", "first"]);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_form_of_the_account_hears_how_it_went() {
    let server = common::server().await;
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = with_a_message(&server, folder.path()).await;
    let password = format!("users/{}/password", common::ME);
    common::request("PUT", &password)
        .respond_with(ResponseTemplate::new(400).set_body_json(
            json!({"id": "x", "message": "The password is wrong", "status_code": 400}),
        ))
        .up_to_n_times(1)
        .mount(&server)
        .await;
    workspace.change_password("wrong".into(), "a new one".into());
    let task = until(&heard, |event| match event {
        CoreEvent::AccountRefused { task, .. } => Some(task),
        _ => None,
    });
    assert_eq!(task, AccountTask::Password);
    common::request("PUT", &password)
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"status": "OK"})))
        .mount(&server)
        .await;
    workspace.change_password("right".into(), "a new one".into());
    let task = until(&heard, |event| match event {
        CoreEvent::AccountChanged {
            task: task @ AccountTask::Password,
        } => Some(task),
        _ => None,
    });
    assert_eq!(task, AccountTask::Password);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_file_is_put_where_it_is_wanted() {
    let server = common::server().await;
    common::request("GET", "files/f1")
        .respond_with(ResponseTemplate::new(200).set_body_bytes(b"a page".to_vec()))
        .mount(&server)
        .await;
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = with_a_message(&server, folder.path()).await;
    let place = tempfile::tempdir().unwrap();
    // A name from somebody else must not lead out of the folder.
    workspace.fetch(
        "f1".into(),
        place.path().to_str().unwrap().into(),
        "../plan.txt".into(),
    );
    let path = until(&heard, |event| match event {
        CoreEvent::Fetched { path, .. } => path,
        _ => None,
    });
    assert_eq!(std::path::Path::new(&path).parent(), Some(place.path()));
    assert_eq!(std::fs::read(path).unwrap(), b"a page");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_picture_shows_at_once_and_stays_when_it_is_sent() {
    let server = common::server().await;
    let info = json!({"id": "f1", "post_id": "p1", "name": "night.png", "mime_type": "image/png", "size": 300_000, "width": 40, "height": 30});
    let answer = info.clone();
    common::request("POST", "files")
        .respond_with(
            ResponseTemplate::new(201)
                .set_body_json(json!({"file_infos": [answer]}))
                .set_delay(Duration::from_millis(200)),
        )
        .mount(&server)
        .await;
    common::request("POST", "posts")
        .respond_with(move |request: &wiremock::Request| {
            let mut post: serde_json::Value = request.body_json().unwrap();
            assert_eq!(post["file_ids"], json!(["f1"]));
            post["id"] = json!("p1");
            post["user_id"] = json!(common::ME);
            post["create_at"] = json!(1_767_096_000_000_i64);
            post["update_at"] = json!(1_767_096_000_000_i64);
            post["metadata"] = json!({"files": [info]});
            ResponseTemplate::new(201).set_body_json(post)
        })
        .mount(&server)
        .await;
    let folder = tempfile::tempdir().unwrap();
    let picture = folder.path().join("night.png");
    std::fs::write(&picture, vec![7; 300_000]).unwrap();
    let path = picture.to_str().unwrap().to_owned();
    let (tell, heard) = mpsc::channel();
    let workspace = Workspace::open(
        account(&server.uri()),
        folder.path().to_str().unwrap().into(),
        Arc::new(Ear(Mutex::new(tell))),
    )
    .unwrap();
    until(&heard, |event| {
        matches!(event, CoreEvent::Sidebar { .. }).then_some(())
    });
    workspace.open_channel("c1".into());
    let file = LocalFile {
        path: path.clone(),
        size: 300_000,
        width: 40,
        height: 30,
    };
    let key = workspace.send(
        "c1".into(),
        String::new(),
        String::new(),
        String::new(),
        vec![file],
    );
    let (mut rows, mut was_shown, mut share, mut stands_for) = (Vec::new(), false, 0.0, None);
    let sent = until(&heard, |event| {
        match event {
            CoreEvent::Messages { changes, .. } => apply(&mut rows, changes),
            CoreEvent::Sending {
                place,
                key: of,
                share: now,
            } => {
                assert_eq!((place.as_str(), &of), ("c1", &key));
                assert!(now >= share);
                share = now;
            }
            CoreEvent::Uploaded { files } => stands_for = files.get("f1").cloned(),
            _ => {}
        }
        let row = rows.iter().find(|row| row.kind == RowKind::Message)?;
        if row.state == SendState::Sending {
            assert_eq!(
                (
                    row.files[0].id.clone(),
                    row.files[0].kind,
                    row.files[0].width
                ),
                (format!("local:{path}"), FileKind::Image, 40)
            );
            was_shown = true;
        }
        (row.state == SendState::Sent && !row.files.is_empty()).then(|| row.clone())
    });
    assert!(was_shown);
    assert!(share > 0.99, "{share}");
    assert_eq!(sent.files[0].id, "f1");
    assert_eq!(stands_for, Some(format!("local:{path}")));
}

#[tokio::test(flavor = "multi_thread")]
async fn pins_files_and_a_search_stand_beside_a_channel() {
    let server = common::server().await;
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = with_a_message(&server, folder.path()).await;
    let post = |id: &str, at: i64| json!({"id": id, "channel_id": "c1", "user_id": common::ME, "message": id, "create_at": at, "is_pinned": true});
    let list = json!({"order": ["new", "old"], "posts": {"new": post("new", 2_000), "old": post("old", 1_000)}});
    common::get("channels/c1/pinned", list.clone())
        .mount(&server)
        .await;
    common::request("POST", "teams/t1/posts/search")
        .respond_with(ResponseTemplate::new(200).set_body_json(list))
        .mount(&server)
        .await;
    common::request("POST", "teams/t1/files/search")
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "order": ["f1"],
            "file_infos": {"f1": {"id": "f1", "post_id": "p1", "user_id": common::ME, "channel_id": "c1", "create_at": 5, "name": "coins.xlsx", "size": 6}}
        })))
        .mount(&server)
        .await;
    let shelf = |wanted: ShelfKind| {
        until(&heard, |event| match event {
            CoreEvent::Shelf {
                kind, words, rows, ..
            } if kind == wanted => {
                let ids = rows.into_iter().filter(|row| row.kind == RowKind::Message);
                Some((words, ids.map(|row| row.id).collect::<Vec<_>>()))
            }
            _ => None,
        })
    };
    workspace.show_pins("c1".into());
    assert_eq!(
        shelf(ShelfKind::Pins),
        (String::new(), vec!["old".into(), "new".into()])
    );
    workspace.find_in("c1".into(), "coins".into());
    assert_eq!(shelf(ShelfKind::Found).0, "coins");
    let asked = common::sent(&server, "POST", "teams/t1/posts/search").await;
    assert!(
        asked[0]["terms"].as_str().unwrap().contains("coins")
            && asked[0]["terms"].as_str().unwrap().contains("c1"),
        "{asked:?}"
    );
    workspace.load_files("c1".into());
    let files = until(&heard, |event| match event {
        CoreEvent::ChannelFiles { files, .. } => Some(files),
        _ => None,
    });
    assert_eq!(
        (
            files[0].file.name.as_str(),
            files[0].file.kind,
            files[0].time_ms,
            files[0].post_id.as_str()
        ),
        ("coins.xlsx", FileKind::Pages, 5, "p1")
    );
}

/// A chat is in no team, but the server only searches in one.
#[tokio::test(flavor = "multi_thread")]
async fn a_chat_has_files_and_a_search_too() {
    let server = common::server().await;
    let answers = [
        (
            "users/me/teams/t1/channels",
            json!([{"id": "d1", "team_id": "", "type": "D", "name": "me__you", "display_name": "", "create_at": 1, "last_post_at": 5, "total_msg_count": 1}]),
        ),
        (
            "users/me/teams/t1/channels/members",
            json!([{"channel_id": "d1", "user_id": common::ME, "last_viewed_at": 1, "notify_props": {}}]),
        ),
        (
            "users/me/teams/t1/channels/categories",
            json!({"categories": [{"id": "talks", "team_id": "t1", "type": "direct_messages", "display_name": "Direct Messages", "channel_ids": ["d1"]}], "order": ["talks"]}),
        ),
        (
            "users/me/preferences",
            json!([{"user_id": common::ME, "category": "direct_channel_show", "name": "you", "value": "true"}]),
        ),
    ];
    for (route, body) in answers {
        common::get(route, body)
            .with_priority(1)
            .mount(&server)
            .await;
    }
    for what in ["posts", "files"] {
        common::request("POST", format!("teams/t1/{what}/search"))
            .respond_with(
                ResponseTemplate::new(200)
                    .set_body_json(json!({"order": [], "posts": {}, "file_infos": {}})),
            )
            .mount(&server)
            .await;
    }
    let you = json!([{"id": "you", "username": "you"}]);
    common::request("POST", "users/ids")
        .respond_with(ResponseTemplate::new(200).set_body_json(you))
        .mount(&server)
        .await;
    let folder = tempfile::tempdir().unwrap();
    let (tell, heard) = mpsc::channel();
    let workspace = Workspace::open(
        account(&server.uri()),
        folder.path().to_str().unwrap().into(),
        Arc::new(Ear(Mutex::new(tell))),
    )
    .unwrap();
    until(&heard, |event| match event {
        CoreEvent::Sidebar { sections } => sections
            .iter()
            .flat_map(|section| &section.channels)
            .any(|channel| channel.id == "d1")
            .then_some(()),
        _ => None,
    });
    let answer = || {
        until(&heard, |event| match event {
            CoreEvent::ChannelFiles { .. } | CoreEvent::Shelf { .. } => Some(Ok(())),
            CoreEvent::PageFailed { reason, .. } => Some(Err(reason)),
            _ => None,
        })
    };
    workspace.load_files("d1".into());
    assert_eq!(answer(), Ok(()));
    workspace.find_in("d1".into(), "coins".into());
    assert_eq!(answer(), Ok(()));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_channel_is_silent_at_once_and_loud_again_when_the_server_refuses() {
    let server = common::server().await;
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = with_a_message(&server, folder.path()).await;
    let muted = || {
        until(&heard, |event| match event {
            CoreEvent::Sidebar { sections } => Some(sections[0].channels[0].is_muted),
            _ => None,
        })
    };
    // The mock server knows no such request, so it answers with a refusal.
    workspace.set_muted("c1".into(), true);
    assert!(muted());
    while muted() {}
}

#[tokio::test(flavor = "multi_thread")]
async fn channels_are_listed_and_a_channel_shows_its_people() {
    let server = common::server().await;
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = with_a_message(&server, folder.path()).await;
    common::get(
        "teams/t1/channels",
        json!([
            {"id": "c1", "team_id": "t1", "type": "O", "name": "one", "display_name": "One"},
            {"id": "c9", "team_id": "t1", "type": "O", "name": "books", "display_name": "Books", "purpose": "What to read"},
        ]),
    )
    .with_priority(1)
    .mount(&server)
    .await;
    common::get(
        "channels/c1/members",
        json!([{"channel_id": "c1", "user_id": common::ME, "scheme_admin": true, "roles": "channel_user channel_admin"}]),
    )
    .with_priority(1)
    .mount(&server)
    .await;
    common::get("users", json!([{"id": common::ME, "username": "me"}]))
        .mount(&server)
        .await;
    workspace.browse_channels();
    let channels = until(&heard, |event| match event {
        CoreEvent::Channels { channels } => Some(channels),
        CoreEvent::PageFailed { reason, .. } => panic!("{reason}"),
        _ => None,
    });
    let seen: Vec<_> = channels
        .iter()
        .map(|channel| (channel.name.as_str(), channel.is_joined))
        .collect();
    assert_eq!(seen, [("Books", false), ("One", true)]);
    workspace.load_members("c1".into());
    let (people, admins) = until(&heard, |event| match event {
        CoreEvent::Members { people, admins, .. } => Some((people, admins)),
        CoreEvent::PageFailed { reason, .. } => panic!("{reason}"),
        _ => None,
    });
    assert_eq!(people.len(), 1);
    assert_eq!(admins, [common::ME]);
}

#[tokio::test(flavor = "multi_thread")]
async fn what_is_found_everywhere_says_where_it_stands() {
    let server = common::server().await;
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = with_a_message(&server, folder.path()).await;
    common::request("POST", "teams/t1/posts/search")
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"order": ["f1"], "posts": {
            "f1": {"id": "f1", "channel_id": "c1", "user_id": common::ME, "message": "coins", "create_at": 5}
        }})))
        .mount(&server)
        .await;
    workspace.find_everywhere("coins".into());
    let rows = until(&heard, |event| match event {
        CoreEvent::Shelf {
            kind: ShelfKind::Everywhere,
            rows,
            ..
        } if !rows.is_empty() => Some(rows),
        _ => None,
    });
    let found = rows.iter().find(|row| row.id == "f1").unwrap();
    assert_eq!(found.channel_id, "c1");
    assert!(!found.place.is_empty());
    assert!(rows.iter().all(|row| row.kind != RowKind::Day));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_button_of_a_bot_reaches_the_server() {
    let server = common::server().await;
    let folder = tempfile::tempdir().unwrap();
    let (workspace, heard) = with_a_message(&server, folder.path()).await;
    common::request("POST", "posts/p1/actions/a1")
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"status": "OK"})))
        .expect(1)
        .mount(&server)
        .await;
    workspace.press("p1".into(), "a1".into(), None, String::new());
    // One the server does not know is refused, and the person hears it.
    workspace.press("p1".into(), "gone".into(), None, String::new());
    until(&heard, |event| match event {
        CoreEvent::Told { .. } => Some(()),
        _ => None,
    });
}

#[tokio::test(flavor = "multi_thread")]
async fn a_page_the_server_missed_is_asked_for_again() {
    let server = common::server().await;
    let url = "https://slow.example.com/a";
    common::request("POST", "opengraph")
        .respond_with(ResponseTemplate::new(200).set_body_json(
            json!({"type": "object", "url": url, "title": "Slow page", "site_name": "Slow"}),
        ))
        .expect(2)
        .mount(&server)
        .await;
    let now = i64::try_from(
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_millis(),
    )
    .unwrap();
    common::get(&format!("users/{}/channels/c1/posts/unread", common::ME), json!({"order": ["p1"], "posts": {"p1": {
        "id": "p1", "channel_id": "c1", "user_id": common::ME, "message": url, "create_at": now, "update_at": now,
        "metadata": {"embeds": [{"type": "link", "url": url, "data": null}]}
    }}}))
    .with_priority(1)
    .mount(&server)
    .await;
    let folder = tempfile::tempdir().unwrap();
    // The second time the message is on this Mac already, and shows before there is a connection.
    for is_known in [false, true] {
        if is_known {
            common::request("GET", "users/me")
                .respond_with(
                    ResponseTemplate::new(200)
                        .set_body_json(json!({"id": common::ME, "username": "me"}))
                        .set_delay(Duration::from_millis(700)),
                )
                .with_priority(1)
                .mount(&server)
                .await;
        }
        let (tell, heard) = mpsc::channel();
        let workspace = Workspace::open(
            account(&server.uri()),
            folder.path().to_str().unwrap().into(),
            Arc::new(Ear(Mutex::new(tell))),
        )
        .unwrap();
        if !is_known {
            until(&heard, |event| match event {
                CoreEvent::Sidebar { sections } => sections
                    .iter()
                    .any(|one| !one.channels.is_empty())
                    .then_some(()),
                _ => None,
            });
        }
        workspace.open_channel("c1".into());
        let mut rows = Vec::new();
        let card = until(&heard, |event| match event {
            CoreEvent::Messages { changes, .. } => {
                apply(&mut rows, changes);
                rows.iter().find_map(|row| row.link.clone())
            }
            _ => None,
        });
        assert_eq!((card.title.as_str(), card.url.as_str()), ("Slow page", url));
        workspace.flush();
    }
}
