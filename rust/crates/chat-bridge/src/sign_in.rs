//! Finding a server and signing in to it.

use std::future::Future;

use chat_api::models::{NameFormat, display_name_as};
use chat_api::{ApiError, Client, Credentials, ProbeError};
use serde::{Deserialize, Serialize};

use crate::BridgeError;

/// A session to open again. Swift keeps it in the Keychain as one string.
#[derive(Clone, Serialize, Deserialize)]
pub(crate) struct Account {
    pub server: String,
    pub user_id: String,
    pub username: String,
    pub name: String,
    pub token: String,
}

impl Account {
    pub fn read(account: &str) -> Option<Self> {
        serde_json::from_str(account).ok()
    }

    pub fn client(&self) -> Result<Client, ApiError> {
        Ok(Client::new(&self.server)?.with_token(self.token.clone()))
    }
}

/// What to call a kept account.
#[derive(Clone, Debug, PartialEq, uniffi::Record)]
pub struct AccountInfo {
    /// Names the account's files; the same after signing in again.
    pub key: String,
    pub host: String,
    pub username: String,
    pub name: String,
}

/// `None` for text that is no account.
#[uniffi::export]
pub fn account_info(account: String) -> Option<AccountInfo> {
    let account = Account::read(&account)?;
    let client = Client::new(&account.server).ok()?;
    Some(AccountInfo {
        key: chat_sync::account_key(client.base_url(), &account.user_id),
        host: host(&account.server).to_owned(),
        username: account.username,
        name: account.name,
    })
}

/// A server that answered.
#[derive(Clone, Debug, PartialEq, uniffi::Record)]
pub struct ServerInfo {
    /// Its address, without the page someone pasted.
    pub url: String,
    pub host: String,
    pub name: String,
    pub version: String,
    /// It takes a name and a password. The app offers no other way in.
    pub takes_password: bool,
    /// Where a forgotten password is reset.
    pub reset_page: String,
}

/// How signing in went.
#[derive(Clone, Debug, PartialEq, uniffi::Enum)]
pub enum SignInAnswer {
    Done {
        account: String,
    },
    /// The server wants the code of an authenticator app.
    NeedsCode,
    Failed {
        message: String,
    },
}

const STOPPED: &str = "The network thread could not start. Quit the app and open it again.";

/// Runs a request on the core's network thread.
async fn run<T: Send + 'static>(request: impl Future<Output = T> + Send + 'static) -> Option<T> {
    chat_sync::io::run(request).recv().await.ok()
}

#[uniffi::export]
pub async fn check_server(address: String) -> Result<ServerInfo, BridgeError> {
    let url = server_url(&address).map_err(BridgeError::Told)?;
    let client = Client::new(&url).map_err(|error| BridgeError::Told(unreached(&url, &error)))?;
    let found = run(async move { client.probe().await })
        .await
        .ok_or_else(|| BridgeError::Told(STOPPED.into()))?
        .map_err(|error| BridgeError::Told(probe_error(&url, &error)))?;
    found
        .minimum_supported()
        .map_err(|old| BridgeError::Told(old.to_string()))?;
    Ok(ServerInfo {
        host: host(&url).to_owned(),
        name: found.site_name.clone().unwrap_or_default(),
        version: found.version.to_string(),
        takes_password: found.email_login || found.username_login,
        reset_page: format!("{url}/reset_password"),
        url,
    })
}

/// `code` is empty until the server has asked for one.
#[uniffi::export]
pub async fn sign_in(url: String, login: String, password: String, code: String) -> SignInAnswer {
    let failed = |message: String| SignInAnswer::Failed { message };
    let client = match Client::new(&url) {
        Ok(client) => client,
        Err(error) => return failed(unreached(&url, &error)),
    };
    let credentials = Credentials {
        login_id: login.trim().to_owned(),
        password,
        mfa_token: Some(code.trim().to_owned()).filter(|code| !code.is_empty()),
        ..Default::default()
    };
    let had_code = credentials.mfa_token.is_some();
    match run(async move { client.login(&credentials).await }).await {
        None => failed(STOPPED.into()),
        Some(Ok(signed_in)) => match signed_in.client.token_value() {
            Some(token) => {
                let account = Account {
                    server: url,
                    user_id: signed_in.user.id.clone(),
                    username: signed_in.user.username.clone(),
                    name: display_name_as(&signed_in.user, NameFormat::default()),
                    token: token.to_owned(),
                };
                match serde_json::to_string(&account) {
                    Ok(account) => SignInAnswer::Done { account },
                    Err(_) => failed("The session could not be kept. Try again.".into()),
                }
            }
            None => failed("The server did not start a session. Try again.".into()),
        },
        Some(Err(ApiError::MfaRequired)) if had_code => {
            failed("That code was not right. Enter the one your app shows now.".into())
        }
        Some(Err(ApiError::MfaRequired)) => SignInAnswer::NeedsCode,
        Some(Err(error)) => failed(refused(&url, &error)),
    }
}

/// The address to ask from what someone typed or pasted: `https://` unless they said otherwise,
/// and without the page of a channel or a message.
pub(crate) fn server_url(typed: &str) -> Result<String, String> {
    const INVALID: &str = "That does not look like a server address.";
    let typed = typed.split(['?', '#']).next().unwrap_or_default().trim();
    if typed.is_empty() {
        return Err("Enter your server’s address, such as chat.example.com.".into());
    }
    let full = if typed.contains("://") {
        typed.to_owned()
    } else {
        format!("https://{typed}")
    };
    let url = url::Url::parse(&full).map_err(|_| INVALID)?;
    if !matches!(url.scheme(), "https" | "http") {
        return Err("The address has to start with https://.".into());
    }
    let named = match url.host() {
        Some(url::Host::Domain(name)) => name.contains('.') || name == "localhost",
        Some(_) => true,
        None => false,
    };
    if !named || !url.username().is_empty() || url.password().is_some() {
        return Err(INVALID.into());
    }
    let mut path: Vec<&str> = url
        .path()
        .split('/')
        .filter(|part| !part.is_empty())
        .collect();
    if let Some(page) = path
        .iter()
        .position(|part| matches!(*part, "channels" | "messages" | "pl"))
    {
        path.truncate(page.saturating_sub(1));
    } else if path.last() == Some(&"login") {
        path.pop();
    }
    let port = url.port().map_or(String::new(), |port| format!(":{port}"));
    let place: String = path.iter().map(|part| format!("/{part}")).collect();
    Ok(format!(
        "{}://{}{port}{place}",
        url.scheme(),
        url.host_str().unwrap_or_default()
    ))
}

/// `chat.example.com` from `https://chat.example.com/sub`.
fn host(url: &str) -> &str {
    let rest = url.split_once("://").map_or(url, |(_, rest)| rest);
    rest.split('/').next().unwrap_or(rest)
}

fn refused(url: &str, error: &ApiError) -> String {
    match (error, error.id()) {
        (_, Some(id)) if id.contains("too_many") => {
            "This account is locked after too many failed tries. Reset the password, or ask an administrator to unlock it.".into()
        }
        (_, Some("api.user.login.inactive.app_error")) => {
            "This account is deactivated. Ask an administrator to turn it on again.".into()
        }
        (_, Some("api.user.login.not_verified.app_error")) => {
            "Confirm your email address first, with the link the server sent you.".into()
        }
        (ApiError::Server { status: 401, .. }, _) => "Wrong email, username or password.".into(),
        (ApiError::Server { status, .. }, _) if *status >= 500 => trouble(host(url)),
        (ApiError::Server { message, .. }, _) if !message.is_empty() => message.clone(),
        (ApiError::RateLimited, _) => "Too many tries in a row. Wait a moment.".into(),
        _ => unreached(url, error),
    }
}

fn trouble(host: &str) -> String {
    format!("{host} is having trouble right now. Try again later.")
}

fn probe_error(url: &str, error: &ProbeError) -> String {
    let host = host(url);
    match error {
        ProbeError::Ping(ApiError::Server { status, .. })
        | ProbeError::Config(ApiError::Server { status, .. })
            if *status >= 500 =>
        {
            trouble(host)
        }
        ProbeError::Unhealthy(_) => trouble(host),
        ProbeError::Ping(ApiError::Server { .. } | ApiError::Decode(_)) => {
            format!("{host} answered, but it is not a Mattermost server. Check the address.")
        }
        ProbeError::Config(ApiError::Server { .. } | ApiError::Decode(_)) => {
            format!(
                "{host} did not share its sign-in settings. Try again, or ask an administrator."
            )
        }
        ProbeError::Ping(error) | ProbeError::Config(error) => unreached(url, error),
    }
}

/// For a request that never got an answer from Mattermost.
fn unreached(url: &str, error: &ApiError) -> String {
    let host = host(url);
    match error {
        ApiError::Tls(text) => text.clone(),
        ApiError::Timeout => {
            format!("{host} did not answer in time. Check the address and try again.")
        }
        _ => format!("{host} could not be reached. Check the address and your connection."),
    }
}

#[cfg(test)]
mod tests {
    use super::server_url;

    #[test]
    fn a_pasted_page_leads_to_its_server() {
        for (typed, url) in [
            ("chat.example.com", "https://chat.example.com"),
            (" https://chat.example.com/ ", "https://chat.example.com"),
            (
                "https://chat.example.com/team/channels/town-square",
                "https://chat.example.com",
            ),
            (
                "https://chat.example.com/team/pl/abc?x=1",
                "https://chat.example.com",
            ),
            (
                "https://example.com/chat/team/messages/@ana",
                "https://example.com/chat",
            ),
            ("https://chat.example.com/login", "https://chat.example.com"),
            ("http://localhost:8065", "http://localhost:8065"),
        ] {
            assert_eq!(server_url(typed).as_deref(), Ok(url), "{typed}");
        }
        for typed in [
            "",
            "chat",
            "ftp://chat.example.com",
            "https://me:pw@chat.example.com",
        ] {
            assert!(server_url(typed).is_err(), "{typed}");
        }
    }
}
