use std::collections::HashMap;

use laravel::db;
use laravel::http::NoContent;
use laravel::model::update;
use laravel::prelude::*;
use laravel::str::Uuid;

use crate::exports;
use crate::http::handlers::tracks::authorize_owner;
use crate::models::{Photo, Storage, Track, User};

#[laravel::input]
#[validate(authenticated)]
pub struct TrackMove {
    pub storage: Storage,
    /// Where the phone put each photo in the new storage...
    pub device_refs: HashMap<Uuid, String>,
}

/// The phone copied a track's photos from one of its owner's storages to another, for example from Apple
/// Photos to iCloud, and the server never saw them. All of them or none: a photo without a new place
/// would be lost, so one added meanwhile from another phone makes the move fail, and the app tries again.
pub async fn store(
    Authenticated(user): Authenticated<User>,
    mut track: Track,
    Valid(input): Valid<TrackMove>,
) -> laravel::Result<NoContent> {
    authorize_owner(&user, &track).await?;
    // A retry after a lost answer...
    if track.storage == input.storage {
        return Ok(NoContent);
    }
    if track.storage.is_on_server() || input.storage.is_on_server() {
        laravel::abort!(422, "Photos move to and from and-again Cloud by upload.");
    }
    if input
        .device_refs
        .values()
        .any(|place| place.is_empty() || place.len() > 255)
    {
        laravel::abort!(422, "The device refs must have 1 to 255 characters.");
    }

    let places = serde_json::json!(input.device_refs);
    let (track_id, storage) = (track.id, input.storage);
    db::transaction(async |_| {
        // The old ones point into the old storage. Agent imports still in the inbox have none, and the app
        // saves those in the new storage...
        track.photos().update().device_ref(None::<String>).await?;
        db::query!(
            "UPDATE photos SET device_ref = moved.place, updated_at = now()
             FROM jsonb_each_text({places}) AS moved (id, place)
             WHERE photos.id = moved.id::uuid AND photos.track_id = {track_id} AND photos.deleted_at IS NULL"
        )
        .update()
        .await?;
        let left_behind = track
            .live_photos()
            .filter(Photo::device_ref.is_null() & Photo::blob_path.is_null())
            .count()
            .await?;
        if left_behind > 0 {
            laravel::abort!(
                422,
                "{left_behind} photos still need copying before this track can move."
            );
        }
        update!(track { storage }).await?;
        // What the owner approved was about the old storage: the agent asks again...
        exports::erase_copies_of_track(&track).await
    })
    .await?;
    Ok(NoContent)
}
