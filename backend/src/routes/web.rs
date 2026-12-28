use laravel::cookie::EncryptCookies;
use laravel::http::middleware::{CacheHeaders, PreventRequestForgery};
use laravel::prelude::*;
use laravel::session::StartSession;

use crate::http::handlers::{app_links, home};

pub fn routes(route: &mut Router) {
    // The same page for everyone, so it sets no cookie and a visit writes no session row...
    route
        .get("/", home::show)
        .without_middleware::<EncryptCookies>()
        .without_middleware::<StartSession>()
        .without_middleware::<PreventRequestForgery>()
        .middleware(CacheHeaders::new().public().max_age(5.minutes()).etag());
    route.get("/.well-known/apple-app-site-association", app_links::association);
    route.get("/join/{code}", app_links::join);

    route.fallback(async || laravel::abort(404));
}
