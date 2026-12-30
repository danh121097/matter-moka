//! Where one can go besides an open conversation: channels to join, their people, the threads one
//! follows. And what integrations put into messages.

use std::collections::HashMap;

use chat_api::models::{
    Channel, Dialog, DialogElement, MessageAttachment, OpenDialogRequest, Post, PostAction,
};
use chat_model::threads::ThreadSummary;
use serde_json::Value;

use crate::text::{Names, TextBlock, blocks};

/// A channel of the team that anybody may join, or that the person is in.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct OpenChannel {
    pub id: String,
    pub name: String,
    pub purpose: String,
    pub people: u32,
    pub is_joined: bool,
    pub last_ms: i64,
}

impl OpenChannel {
    /// Those that can be joined; archived ones only stay for their history.
    pub(crate) fn all(
        channels: &[Channel],
        people: &HashMap<String, i64>,
        joined: &dyn Fn(&str) -> bool,
    ) -> Vec<Self> {
        let mut all: Vec<Self> = channels
            .iter()
            .filter(|channel| channel.delete_at == 0 && channel.kind == "O")
            .map(|channel| Self {
                id: channel.id.clone(),
                name: channel.display_name.clone(),
                purpose: if channel.purpose.is_empty() {
                    &channel.header
                } else {
                    &channel.purpose
                }
                .clone(),
                people: people
                    .get(&channel.id)
                    .map_or(0, |count| u32::try_from(*count).unwrap_or(0)),
                is_joined: joined(&channel.id),
                last_ms: channel.last_post_at,
            })
            .collect();
        all.sort_by_cached_key(|channel| channel.name.to_lowercase());
        all
    }
}

/// A thread the person follows, as one line of a list.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct ThreadRow {
    /// The id of its first message.
    pub id: String,
    pub channel_id: String,
    pub place: String,
    pub author_id: String,
    pub author: String,
    /// The first message, and the newest reply if this Mac has it, each in one line.
    pub first: String,
    pub last_author: String,
    pub last: String,
    pub replies: u32,
    pub unread: u32,
    pub mentions: u32,
    pub last_ms: i64,
    pub people: Vec<String>,
}

impl ThreadRow {
    pub(crate) fn of(
        thread: &ThreadSummary,
        root: Option<&Post>,
        newest: Option<&Post>,
        place: String,
        name: &dyn Fn(&str) -> String,
    ) -> Self {
        let line = |post: &Post| {
            let words = crate::text::plain(&post.message);
            let words = words.split_whitespace().collect::<Vec<_>>().join(" ");
            match (words.is_empty(), post.metadata.files.first()) {
                (true, Some(file)) => file.name.clone(),
                _ => words.chars().take(240).collect(),
            }
        };
        let count = |number: i64| u32::try_from(number).unwrap_or(0);
        // An older one than the last would be shown as if it were the last.
        let newest = newest.filter(|post| post.create_at >= thread.last_reply_at);
        Self {
            id: thread.id.clone(),
            channel_id: thread.channel_id.clone(),
            place,
            author_id: root.map_or_else(String::new, |post| post.user_id.clone()),
            author: root.map_or_else(String::new, |post| name(&post.user_id)),
            first: root.map(line).unwrap_or_default(),
            last_author: newest.map_or_else(String::new, |post| name(&post.user_id)),
            last: newest.map(line).unwrap_or_default(),
            replies: count(thread.reply_count),
            unread: count(thread.unread_replies),
            mentions: count(thread.unread_mentions),
            last_ms: thread.last_reply_at,
            people: thread.participants.iter().take(4).cloned().collect(),
        }
    }
}

/// What to choose from, with what is sent for it.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct BotOption {
    pub title: String,
    pub value: String,
}

/// A button of a bot's message, or a menu when it has `options`.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct BotAction {
    pub id: String,
    pub title: String,
    pub is_menu: bool,
    /// The bot wants people of the server to choose from, or its channels.
    pub source: String,
    pub options: Vec<BotOption>,
    /// The title of what a menu starts on.
    pub chosen: String,
    pub is_main: bool,
    pub is_red: bool,
    pub is_disabled: bool,
    pub cookie: String,
}

/// What an integration attached to a message.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct BotCard {
    /// Of the bar beside it, as `rrggbb`; empty for the app's own.
    pub color: String,
    pub blocks: Vec<TextBlock>,
    pub actions: Vec<BotAction>,
}

/// More would push everything else out of sight.
const MOST_CARDS: usize = 12;

pub(crate) fn cards(post: &Post, names: &Names<'_>, whole: bool) -> Vec<BotCard> {
    post.attachments()
        .iter()
        .take(MOST_CARDS)
        .map(|card| BotCard {
            color: color(&card.color),
            blocks: blocks(&words(card), names, whole).0,
            actions: card
                .actions
                .iter()
                .filter(|action| !action.id.is_empty())
                .map(action)
                .collect(),
        })
        .filter(|card| !card.blocks.is_empty() || !card.actions.is_empty())
        .collect()
}

/// All of a card as one Markdown text, in the order Mattermost shows it.
fn words(card: &MessageAttachment) -> String {
    let link = |words: &str, url: &str| match url.starts_with("http") && !url.contains([' ', ')']) {
        true => format!("[{}]({url})", words.replace(['[', ']'], "")),
        false => words.to_owned(),
    };
    let mut parts = vec![card.pretext.clone()];
    if !card.author_name.is_empty() {
        parts.push(link(&card.author_name, &card.author_link));
    }
    if !card.title.is_empty() {
        parts.push(format!("**{}**", link(&card.title, &card.title_link)));
    }
    parts.push(card.text.clone());
    parts.extend(card.fields.iter().map(|field| {
        let value = match &field.value {
            Value::String(text) => text.clone(),
            Value::Null => String::new(),
            other => other.to_string(),
        };
        if field.title.is_empty() {
            value
        } else {
            format!("**{}:** {value}", field.title)
        }
    }));
    let text = parts
        .into_iter()
        .filter(|part| !part.trim().is_empty())
        .collect::<Vec<_>>()
        .join("\n\n");
    if text.is_empty() && card.actions.is_empty() {
        card.fallback.clone()
    } else {
        text
    }
}

fn color(name: &str) -> String {
    match name {
        "good" | "success" => "2eb67d".into(),
        "warning" => "ecb22e".into(),
        "danger" => "e01e5a".into(),
        _ => {
            let hex = name.trim_start_matches('#');
            if hex.len() == 6 && hex.chars().all(|digit| digit.is_ascii_hexdigit()) {
                hex.to_lowercase()
            } else {
                String::new()
            }
        }
    }
}

fn action(action: &PostAction) -> BotAction {
    let options: Vec<BotOption> = action
        .options
        .iter()
        .map(|option| BotOption {
            title: option.text.clone(),
            value: option.value.clone(),
        })
        .collect();
    BotAction {
        id: action.id.clone(),
        title: action.name.clone(),
        is_menu: action.kind == "select",
        source: action.data_source.clone(),
        chosen: options
            .iter()
            .find(|option| {
                !action.default_option.is_empty() && option.value == action.default_option
            })
            .map_or_else(String::new, |option| option.title.clone()),
        options,
        is_main: action.style == "primary",
        is_red: action.style == "danger",
        is_disabled: action.disabled,
        cookie: action.cookie.clone(),
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FieldKind {
    Line,
    Lines,
    Password,
    Menu,
    Choices,
    Switch,
}

/// One thing a form asks for.
#[derive(Clone, Debug, PartialEq, uniffi::Record)]
pub struct FormField {
    pub name: String,
    pub title: String,
    pub hint: String,
    pub help: String,
    pub kind: FieldKind,
    /// `users` or `channels` when the options are the server's own.
    pub source: String,
    pub options: Vec<BotOption>,
    pub value: String,
    pub is_optional: bool,
    pub is_number: bool,
}

impl FormField {
    fn of(element: &DialogElement) -> Self {
        Self {
            name: element.name.clone(),
            title: element.display_name.clone(),
            hint: element.placeholder.clone(),
            help: element.help_text.clone(),
            kind: match (element.kind.as_str(), element.subtype.as_str()) {
                ("textarea", _) => FieldKind::Lines,
                ("select", _) => FieldKind::Menu,
                ("radio", _) => FieldKind::Choices,
                ("bool", _) => FieldKind::Switch,
                (_, "password") => FieldKind::Password,
                _ => FieldKind::Line,
            },
            source: element.data_source.clone(),
            options: element
                .options
                .iter()
                .map(|option| BotOption {
                    title: option.text.clone(),
                    value: option.value.clone(),
                })
                .collect(),
            value: element.default.clone(),
            is_optional: element.optional,
            is_number: element.subtype == "number",
        }
    }
}

/// A form an integration asks the person to fill in.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct BotForm {
    /// Tells this form from others in the answer to it.
    pub number: u64,
    pub url: String,
    pub callback: String,
    pub state: String,
    pub title: String,
    pub about: String,
    pub fields: Vec<FormField>,
    pub action: String,
    pub tells_cancel: bool,
}

impl BotForm {
    pub(crate) fn of(number: u64, asked: &OpenDialogRequest) -> Self {
        Self::new(number, asked.url.clone(), &asked.dialog)
    }

    pub(crate) fn new(number: u64, url: String, form: &Dialog) -> Self {
        Self {
            number,
            url,
            callback: form.callback_id.clone(),
            state: form.state.clone(),
            title: form.title.clone(),
            about: crate::text::plain(&form.introduction_text),
            fields: form.elements.iter().map(FormField::of).collect(),
            action: if form.submit_label.is_empty() {
                "Submit".into()
            } else {
                form.submit_label.clone()
            },
            tells_cancel: form.notify_on_cancel,
        }
    }

    /// As the integration wants them: a switch as yes or no, a number as a number.
    pub(crate) fn values(&self, given: &HashMap<String, String>) -> HashMap<String, Value> {
        self.fields
            .iter()
            .filter_map(|field| {
                let text = given.get(&field.name).unwrap_or(&field.value);
                let value = match field.kind {
                    FieldKind::Switch => Value::Bool(text == "true"),
                    _ if text.is_empty() => {
                        return field.is_optional.then(|| (field.name.clone(), Value::Null));
                    }
                    _ if field.is_number => text
                        .parse::<i64>()
                        .map(Value::from)
                        .or_else(|_| text.parse::<f64>().map(Value::from))
                        .unwrap_or_else(|_| text.clone().into()),
                    _ => text.clone().into(),
                };
                Some((field.name.clone(), value))
            })
            .collect()
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;
    use serde_json::json;

    fn named<'a>() -> Names<'a> {
        Names {
            me: "an",
            person: &|_| None,
            channel: &|_| None,
            emoji: &|_| None,
        }
    }

    #[test]
    fn a_card_shows_all_of_its_words_and_buttons() {
        let post: Post = serde_json::from_value(json!({"id": "p", "props": {"attachments": [{
            "color": "#FF8800", "pretext": "Before", "title": "Build 7", "title_link": "https://ci.test/7", "text": "It **failed**",
            "fields": [{"title": "Branch", "value": "main", "short": true}, {"title": "Tries", "value": 3}],
            "actions": [{"id": "a1", "name": "Run again", "style": "primary"}, {"id": "a2", "name": "Who", "type": "select", "default_option": "b", "options": [{"text": "Linh", "value": "a"}, {"text": "Minh", "value": "b"}]}, {"name": "no id"}]
        }, {"color": "danger"}]}}))
        .unwrap();
        let cards = cards(&post, &named(), false);
        assert_eq!(cards.len(), 1);
        let words: String = cards[0]
            .blocks
            .iter()
            .flat_map(|block| &block.spans)
            .map(|span| span.text.as_str())
            .collect();
        for part in ["Before", "Build 7", "failed", "Branch:", "main", "3"] {
            assert!(words.contains(part), "{part} in {words}");
        }
        assert!(
            cards[0]
                .blocks
                .iter()
                .flat_map(|block| &block.spans)
                .any(|span| span.link.as_deref() == Some("https://ci.test/7"))
        );
        assert_eq!(
            (cards[0].color.as_str(), cards[0].actions.len()),
            ("ff8800", 2)
        );
        assert!(
            cards[0].actions[0].is_main
                && cards[0].actions[1].is_menu
                && cards[0].actions[1].chosen == "Minh"
        );
    }

    #[test]
    fn a_form_gives_values_as_the_integration_wants_them() {
        let form: Dialog = serde_json::from_value(json!({"title": "T", "elements": [
            {"name": "days", "type": "text", "subtype": "number"}, {"name": "sure", "type": "bool", "default": "true"}, {"name": "note", "type": "textarea", "optional": true}, {"name": "who", "type": "select", "default": "a"}
        ]}))
        .unwrap();
        let form = BotForm::new(1, "https://bot.test".into(), &form);
        let values = form.values(&HashMap::from([("days".into(), "3".into())]));
        assert_eq!(
            serde_json::to_value(values).unwrap(),
            json!({"days": 3, "sure": true, "note": null, "who": "a"})
        );
    }
}
