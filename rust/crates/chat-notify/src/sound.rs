//! The sounds a person can pick in Mattermost, and the macOS sound that stands in for each.

/// One of the web app's notification sounds, by its `notify_props` name.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum Sound {
    /// Mattermost's default.
    #[default]
    Bing,
    /// Crackle.
    Crackle,
    /// Down.
    Down,
    /// Hello.
    Hello,
    /// Ripple.
    Ripple,
    /// Upstairs.
    Upstairs,
}

impl Sound {
    /// Every sound, in the order the web app lists them.
    pub const ALL: [Sound; 6] = [
        Sound::Bing,
        Sound::Crackle,
        Sound::Down,
        Sound::Hello,
        Sound::Ripple,
        Sound::Upstairs,
    ];

    /// Reads `desktop_notification_sound`: a name the web app writes, in
    /// any case. Missing or unknown is the default, Bing.
    pub fn from_prop(value: Option<&str>) -> Self {
        let value = value.unwrap_or("").trim();
        Self::ALL
            .into_iter()
            .find(|sound| sound.prop().eq_ignore_ascii_case(value))
            .unwrap_or_default()
    }

    /// The value for `desktop_notification_sound`, which is also its label.
    pub fn prop(self) -> &'static str {
        match self {
            Sound::Bing => "Bing",
            Sound::Crackle => "Crackle",
            Sound::Down => "Down",
            Sound::Hello => "Hello",
            Sound::Ripple => "Ripple",
            Sound::Upstairs => "Upstairs",
        }
    }

    /// The macOS system sound (`/System/Library/Sounds`) that stands in for
    /// it with the system's sounds chosen: the closest in character.
    pub fn system_name(self) -> &'static str {
        match self {
            Sound::Bing => "Glass",
            Sound::Crackle => "Frog",
            Sound::Down => "Bottle",
            Sound::Hello => "Hero",
            Sound::Ripple => "Submarine",
            Sound::Upstairs => "Purr",
        }
    }
}

