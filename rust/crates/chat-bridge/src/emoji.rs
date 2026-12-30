//! Every emoji there is to choose from.

use chat_model::emoji;

/// An emoji by the name Mattermost has for it.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct EmojiChoice {
    pub name: String,
    /// The character, empty for one of the server's own.
    pub glyph: String,
    /// The server's own emoji, by id.
    pub id: Option<String>,
    /// What a search finds it by, besides its name.
    pub words: String,
    /// The same in other skin tones, lightest first, or none.
    pub tones: Vec<EmojiTone>,
}

#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct EmojiTone {
    pub name: String,
    pub glyph: String,
}

#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct EmojiGroup {
    /// Mattermost's name for it, such as `food-drink`.
    pub id: String,
    pub emoji: Vec<EmojiChoice>,
}

/// The standard emoji by group, in the order Mattermost shows them.
#[uniffi::export]
pub fn emoji_groups() -> Vec<EmojiGroup> {
    let mut groups: Vec<EmojiGroup> = Vec::new();
    for entry in emoji::entries() {
        let choice = EmojiChoice {
            name: entry.names[0].to_owned(),
            glyph: entry.glyph.to_owned(),
            id: None,
            words: format!("{} {}", entry.names.join(" "), entry.label),
            tones: entry
                .tones
                .iter()
                .filter_map(|name| {
                    Some(EmojiTone {
                        name: (*name).to_owned(),
                        glyph: emoji::glyph(name)?.to_owned(),
                    })
                })
                .collect(),
        };
        match groups.iter_mut().find(|group| group.id == entry.category) {
            Some(group) => group.emoji.push(choice),
            None => groups.push(EmojiGroup {
                id: entry.category.to_owned(),
                emoji: vec![choice],
            }),
        }
    }
    groups
}

/// The name a picture gets as an emoji: what Mattermost allows of its file's name, and never the
/// name of a standard one.
#[uniffi::export]
pub fn emoji_name(file_name: String) -> String {
    let stem = file_name
        .rsplit_once('.')
        .map_or(file_name.as_str(), |(stem, _)| stem)
        .to_lowercase();
    let name: String = stem
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || "-+_".contains(c) {
                c
            } else {
                '_'
            }
        })
        .take(60)
        .collect();
    let name = name.trim_matches('_').to_owned();
    match name.as_str() {
        "" => "emoji".into(),
        taken if emoji::glyph(taken).is_some() => format!("{taken}_2"),
        _ => name,
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_file_names_its_emoji() {
        for (file, name) in [
            ("Pepe Sad.PNG", "pepe_sad"),
            ("fire.gif", "fire_2"),
            ("buồn.png", "bu_n"),
            ("???.png", "emoji"),
        ] {
            assert_eq!(super::emoji_name(file.into()), name);
        }
    }

    #[test]
    fn every_emoji_can_be_drawn_and_toned() {
        let groups = super::emoji_groups();
        assert_eq!(groups.len(), 9);
        let all: Vec<_> = groups.iter().flat_map(|group| &group.emoji).collect();
        assert!(all.len() > 1_800 && all.iter().all(|emoji| !emoji.glyph.is_empty()));
        let thumb = all
            .iter()
            .find(|emoji| emoji.name == "+1")
            .expect("a thumb");
        assert_eq!((thumb.glyph.as_str(), thumb.tones.len()), ("👍", 5));
        assert!(thumb.words.contains("thumbsup"));
    }
}
