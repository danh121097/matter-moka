//! The person's own account: what others see of them, and how they sign in.

use chat_api::ProfilePatch;
use chat_api::models::{OAuthApp, Session, User};
use chat_sync::Request;

use crate::workspace::Workspace;

/// What the person can change about themselves.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct Profile {
    pub first_name: String,
    pub last_name: String,
    pub nickname: String,
    pub username: String,
    pub position: String,
    pub email: String,
    /// Another service signs them in, which then owns the password and the address.
    pub is_from_elsewhere: bool,
    pub has_mfa: bool,
    /// Zero when the server does not say.
    pub password_changed_ms: i64,
}

impl Profile {
    pub(crate) fn of(user: &User) -> Self {
        Self {
            first_name: user.first_name.clone(),
            last_name: user.last_name.clone(),
            nickname: user.nickname.clone(),
            username: user.username.clone(),
            position: user.position.clone(),
            email: user.email.clone(),
            is_from_elsewhere: !user.signs_in_with_password(),
            has_mfa: user.mfa_active,
            password_changed_ms: user.last_password_update,
        }
    }

    /// Only what is different from `user`, so that another device's change is not undone. The
    /// server wants the password with a new address.
    pub(crate) fn patch(self, user: &User, password: String) -> ProfilePatch {
        let new = |new: String, old: &str| (new != old).then_some(new);
        let email = new(self.email, &user.email);
        ProfilePatch {
            first_name: new(self.first_name, &user.first_name),
            last_name: new(self.last_name, &user.last_name),
            nickname: new(self.nickname, &user.nickname),
            position: new(self.position, &user.position),
            username: new(self.username, &user.username),
            password: email.is_some().then_some(password),
            email,
            ..Default::default()
        }
    }
}

/// A place the person is signed in at.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct Device {
    pub id: String,
    /// Empty when the server could not tell.
    pub name: String,
    pub is_mobile: bool,
    pub last_ms: i64,
}

impl Device {
    pub(crate) fn of(session: &Session) -> Self {
        Self {
            id: session.id.clone(),
            name: session.device().unwrap_or_default(),
            is_mobile: session.is_mobile(),
            last_ms: session.last_activity_at,
        }
    }
}

/// An app that may act for the person.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct AllowedApp {
    pub id: String,
    pub name: String,
    pub about: String,
}

impl AllowedApp {
    pub(crate) fn of(app: &OAuthApp) -> Self {
        Self {
            id: app.id.clone(),
            name: app.name.clone(),
            about: app.description.clone(),
        }
    }
}

/// Something of the account that is being changed, to tell its form how it went.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum AccountTask {
    Profile,
    Picture,
    Password,
    Mfa,
}

impl AccountTask {
    /// Which one a refused action was; `None` for what has no form.
    pub(crate) fn of(action: &str) -> Option<Self> {
        Some(match action {
            "save your profile" => Self::Profile,
            "change your picture" | "remove your picture" => Self::Picture,
            "change your password" => Self::Password,
            "set up multi-factor authentication"
            | "turn on multi-factor authentication"
            | "turn off multi-factor authentication" => Self::Mfa,
            _ => return None,
        })
    }
}

/// What an authenticator app needs: a key to type, or a picture of it to scan.
#[derive(Clone, PartialEq, uniffi::Record)]
pub struct MfaKey {
    pub key: String,
    /// A PNG in base64, as the server gives it.
    pub picture: String,
}

// The key is a secret, so no log shows it.
impl std::fmt::Debug for MfaKey {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("MfaKey").finish_non_exhaustive()
    }
}

impl MfaKey {
    pub(crate) fn of(secret: &chat_api::MfaSecret) -> Self {
        Self {
            key: secret.secret.clone(),
            picture: secret.qr_code.clone(),
        }
    }
}

#[uniffi::export]
impl Workspace {
    /// `password` is only looked at when the address changes. `AccountChanged` or
    /// `AccountRefused` answers.
    pub fn save_profile(&self, profile: Profile, password: String) {
        self.save(AccountTask::Profile, |state| Request::UpdateProfile {
            patch: profile.patch(state.user(), password),
        });
    }

    pub fn set_picture(&self, image: Vec<u8>, file_name: String) {
        self.save(AccountTask::Picture, |_| Request::SetPicture {
            picture: Some((image, file_name)),
        });
    }

    pub fn remove_picture(&self) {
        self.save(AccountTask::Picture, |_| Request::SetPicture {
            picture: None,
        });
    }

    pub fn change_password(&self, current: String, new: String) {
        self.ask(|_| Request::ChangePassword { current, new });
    }

    /// `MfaKey` answers.
    pub fn ask_for_mfa_key(&self) {
        self.ask(|_| Request::MfaSecret);
    }

    /// `code` is one from the authenticator app; empty turns it off.
    pub fn set_mfa(&self, code: String) {
        self.ask(|_| Request::SetMfa {
            activate: !code.is_empty(),
            code,
        });
    }

    /// `Devices` and `Apps` answer.
    pub fn load_security(&self) {
        self.ask(|_| Request::Sessions);
        self.ask(|_| Request::AuthorizedApps);
    }

    pub fn sign_out_device(&self, id: String) {
        self.ask(|_| Request::RevokeSession { session_id: id });
    }

    pub fn forget_app(&self, id: String) {
        self.ask(|_| Request::DeauthorizeApp { client_id: id });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_what_changed_is_sent_and_the_password_only_with_an_address() {
        let user = User {
            first_name: "An".into(),
            nickname: "a".into(),
            email: "an@example.com".into(),
            ..Default::default()
        };
        let mut profile = Profile::of(&user);
        profile.nickname = String::new();
        let patch = profile.clone().patch(&user, "secret".into());
        assert_eq!(
            (
                patch.nickname.as_deref(),
                patch.first_name,
                patch.email,
                patch.password
            ),
            (Some(""), None, None, None)
        );
        profile.email = "new@example.com".into();
        let patch = profile.patch(&user, "secret".into());
        assert_eq!(
            (patch.email.as_deref(), patch.password.as_deref()),
            (Some("new@example.com"), Some("secret"))
        );
    }
}
