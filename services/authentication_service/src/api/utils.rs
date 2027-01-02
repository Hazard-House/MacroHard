use crate::api::context::ApiContext;
use cookie::{Cookie, SameSite};
use macro_auth::constant::{MACRO_ACCESS_TOKEN_COOKIE, MACRO_REFRESH_TOKEN_COOKIE};
use macro_env::Environment;
use macro_env_var::maybe_env_vars;
use rand::{RngExt, seq::SliceRandom};
use url::Url;
use {email_core::ports::FirstInboxProvisionOutcome, email_core::ports::FirstInboxProvisioner};

maybe_env_vars! {
    struct FrontendPort;
    struct FrontendOrigin;
    struct CookieDomain;
}

/// Generates a random 25 character session code
pub fn generate_session_code() -> String {
    const CHARSET_LOWER: &[u8] = b"abcdefghijklmnopqrstuvwxyz";
    const CHARSET_UPPER: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    const CHARSET_NUMBERS: &[u8] = b"0123456789";

    let mut rng = rand::rng();
    let mut code = String::with_capacity(25);

    // Ensure at least one character from each set
    code.push(CHARSET_LOWER[rng.random_range(0..CHARSET_LOWER.len())] as char);
    code.push(CHARSET_UPPER[rng.random_range(0..CHARSET_UPPER.len())] as char);
    code.push(CHARSET_NUMBERS[rng.random_range(0..CHARSET_NUMBERS.len())] as char);

    // Combine all charsets for remaining characters
    let combined_charset: Vec<u8> = CHARSET_LOWER
        .iter()
        .chain(CHARSET_UPPER)
        .chain(CHARSET_NUMBERS)
        .copied()
        .collect();

    // Fill the remaining 22 characters
    for _ in 0..22 {
        let idx = rng.random_range(0..combined_charset.len());
        code.push(combined_charset[idx] as char);
    }

    // Shuffle the entire code to avoid predictable character positions
    let mut code_chars: Vec<char> = code.chars().collect();
    code_chars.shuffle(&mut rng);

    code_chars.into_iter().collect()
}

fn resolve_default_redirect_url(
    environment: Environment,
    frontend_origin: Option<&str>,
    frontend_port: Option<&str>,
    self_hosted: bool,
) -> Url {
    let parse_origin = |origin: &str, append_app_path: bool| -> Url {
        let mut url = origin
            .parse::<Url>()
            .unwrap_or_else(|_| panic!("FRONTEND_ORIGIN must be a URL, got {origin}"));
        if append_app_path && url.path() == "/" {
            url.set_path("/app");
        }
        url
    };

    match environment {
        Environment::Local => {
            if let Some(origin) = frontend_origin {
                return parse_origin(origin, self_hosted);
            }
            let port = frontend_port.unwrap_or("3000");
            format!("http://localhost:{port}").parse().unwrap()
        }
        Environment::Develop => "https://dev.macro.com/app".parse().unwrap(),
        Environment::Production => {
            if let Some(origin) = frontend_origin {
                return parse_origin(origin, true);
            }
            "https://macro.com/app".parse().unwrap()
        }
    }
}

/// Returns the default redirect url based on the environment
pub fn default_redirect_url() -> Url {
    let origin = FrontendOrigin::new();
    let port = FrontendPort::new();
    resolve_default_redirect_url(
        Environment::new_or_prod(),
        origin.as_ref().map(|o| o.as_ref()),
        port.as_ref().map(|p| p.as_ref()),
        macro_env::self_hosted(),
    )
}

fn domain() -> Option<String> {
    if let Some(domain) = CookieDomain::new() {
        let domain = domain.as_ref().trim();
        if domain.is_empty() || domain.eq_ignore_ascii_case("none") {
            return None;
        }
        return Some(domain.to_string());
    }
    if macro_env::self_hosted() {
        return None;
    }
    match Environment::new_or_prod() {
        Environment::Local => None,
        Environment::Production | Environment::Develop => Some("macro.com".to_string()),
    }
}

fn same_site() -> SameSite {
    match Environment::new_or_prod() {
        Environment::Production => SameSite::Strict,
        Environment::Local | Environment::Develop => SameSite::None,
    }
}

pub fn create_access_token_cookie(token: &str) -> Cookie<'static> {
    let same_site = same_site();
    let access_token_cookie_name = match Environment::new_or_prod() {
        Environment::Production => MACRO_ACCESS_TOKEN_COOKIE.to_string(),
        Environment::Develop => format!("dev-{MACRO_ACCESS_TOKEN_COOKIE}"),
        Environment::Local => format!("local-{MACRO_ACCESS_TOKEN_COOKIE}"),
    };

    let mut cookie = Cookie::new(
        access_token_cookie_name,
        token.to_owned(), // Convert the borrowed str to an owned String
    );
    cookie.set_secure(true);
    cookie.set_http_only(true);
    cookie.set_same_site(same_site);
    if let Some(domain) = domain() {
        cookie.set_domain(domain);
    }
    cookie.set_path("/");
    cookie.set_expires(Some(
        time::OffsetDateTime::now_utc() + time::Duration::days(365),
    ));
    cookie
}

pub fn create_refresh_token_cookie(token: &str) -> Cookie<'static> {
    let same_site = same_site();
    let refresh_token_cookie_name = match Environment::new_or_prod() {
        Environment::Production => MACRO_REFRESH_TOKEN_COOKIE.to_string(),
        Environment::Develop => format!("dev-{MACRO_REFRESH_TOKEN_COOKIE}"),
        Environment::Local => format!("local-{MACRO_REFRESH_TOKEN_COOKIE}"),
    };
    let mut cookie = Cookie::new(
        refresh_token_cookie_name,
        token.to_owned(), // Convert the borrowed str to an owned String
    );
    cookie.set_secure(true);
    cookie.set_http_only(true);
    cookie.set_same_site(same_site);
    if let Some(domain) = domain() {
        cookie.set_domain(domain);
    }
    cookie.set_path("/");
    cookie.set_expires(Some(
        time::OffsetDateTime::now_utc() + time::Duration::days(365),
    ));
    cookie
}

/// If this account was created during the auth flow that is completing (the
/// create-user webhook marks it in the cache), appends `signed_up=true` to the
/// redirect URL so the app can attribute the session as a signup for
/// analytics. Best-effort: never fails the login.
pub async fn append_signed_up_param_if_new_user(
    macro_cache_client: &macro_cache_client::MacroCache,
    email: &str,
    redirect_url: &mut Url,
) -> bool {
    match macro_cache_client.take_user_just_signed_up(email).await {
        Ok(true) => {
            redirect_url
                .query_pairs_mut()
                .append_pair("signed_up", "true");
            true
        }
        Ok(false) => false,
        Err(e) => {
            tracing::error!(error=?e, "unable to check just-signed-up marker");
            false
        }
    }
}

/// Provisions the user's primary inbox as a side effect of authentication,
/// the moment a fresh access token exists. Fire-and-forget so the login
/// response is never delayed. The email service arbitrates: a login without a
/// usable Gmail grant is an expected no-op, and init is idempotent and recurs
/// on every login, so a lost attempt only delays provisioning until the next one.
pub fn spawn_first_inbox_provision(ctx: &ApiContext, access_token: &str) {
    let email_service_client = ctx.email_service_client.clone();
    let access_token = access_token.to_string();

    tokio::spawn(async move {
        match email_service_client
            .provision_first_inbox(&access_token)
            .await
        {
            Ok(FirstInboxProvisionOutcome::Provisioned) => {
                tracing::info!("first-inbox provision: inbox initialized on login");
            }
            Ok(FirstInboxProvisionOutcome::Skipped) => {}
            Err(e) => {
                tracing::warn!(error=?e, "first-inbox provision: init failed");
            }
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_redirect_url_appends_app_path_for_bare_origin_in_production_and_self_host() {
        assert_eq!(
            resolve_default_redirect_url(
                Environment::Production,
                Some("https://macrohard.example"),
                None,
                false,
            )
            .as_str(),
            "https://macrohard.example/app"
        );
        assert_eq!(
            resolve_default_redirect_url(
                Environment::Production,
                Some("https://macrohard.example/app"),
                None,
                false,
            )
            .as_str(),
            "https://macrohard.example/app"
        );
        assert_eq!(
            resolve_default_redirect_url(
                Environment::Local,
                Some("https://macrohard.example"),
                None,
                true,
            )
            .as_str(),
            "https://macrohard.example/app"
        );
        assert_eq!(
            resolve_default_redirect_url(
                Environment::Local,
                Some("http://localhost:3000"),
                None,
                false,
            )
            .as_str(),
            "http://localhost:3000/"
        );
    }
}
