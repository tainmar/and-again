use laravel::http::{Created, UploadedFile};
use laravel::prelude::*;
use laravel::str::Uuid;
use laravel::time::Timestamp;
use laravel::time::civil::Date;
use serde::Serialize;

use crate::http::handlers::photos::{self, NewPhoto};
use crate::models::{AccessToken, TokenKind, Track, User};

#[laravel::input]
#[validate(anyone)]
pub struct ImportedPhoto {
    #[validate(required, mimes("jpg", "png", "webp", "heic", "heif"), max_kilobytes(20480))]
    pub photo: Option<UploadedFile>,
    #[validate(required, date)]
    pub taken_on: Date,
    pub captured_at: Option<Timestamp>,
    pub id: Option<Uuid>,
    #[validate(max_length(500))]
    pub note: Option<String>,
}

#[derive(Serialize)]
pub struct Imported {
    pub id: Uuid,
    pub taken_on: Date,
}

/// Reached through the signed link `add_photos` gives: an agent's shell can send files, but never
/// holds the agent's own token. The link stops working when it expires or the agent is disconnected.
pub async fn store(
    track: Track,
    access_token: AccessToken,
    Valid(input): Valid<ImportedPhoto>,
) -> laravel::Result<Created<Imported>> {
    laravel::abort_if(access_token.kind != TokenKind::Agent, 404)?;
    let user = User::find_or_fail(access_token.user_id).await?;
    let photo = NewPhoto {
        photo: input.photo,
        taken_on: input.taken_on,
        captured_at: input.captured_at,
        id: input.id,
        source: None,
        device_ref: None,
        note: input.note,
    };
    let stored = photos::add(&user, &track, photo, true).await?;

    Ok(Created(Imported {
        id: stored.id,
        taken_on: stored.taken_on,
    }))
}
