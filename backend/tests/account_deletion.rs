use app::models::{AccessToken, AccountErasure, Photo, TokenKind, Track, User};
use laravel::http::client::Attachment;
use laravel::model::create;
use laravel::storage;
use laravel::testing::prelude::*;

#[laravel::test]
async fn deleting_the_account_removes_everything(app: Application) -> laravel::Result<()> {
    let disk = storage::fake("local")?;
    let track = Track::factory().on_server().create().await?;
    let user = User::find_or_fail(track.user_id).await?;
    let token = AccessToken::issue(&user, TokenKind::Device, "iPhone").await?.plaintext;
    app.post(format!("/api/v1/tracks/{}/photos", track.id))
        .token(&token)
        .attach("photo", Attachment::fake_image("me.png", 32, 32))
        .form([("taken_on", "2025-03-14")])
        .await
        .assert_created();
    let photo = Photo::first_where(Photo::track_id.eq(track.id)).await?.unwrap();
    let export_copy = format!("exports/{}/copy.jpg", user.id);
    storage::put(&export_copy, "copy").await?;

    app.delete("/api/v1/me").token(&token).await.assert_no_content();

    // Everything but the files is gone with the response...
    app.assert_model_missing(&user).await;
    assert_eq!(Track::query().count().await?, 0);
    assert_eq!(Photo::query().count().await?, 0);
    app.get("/api/v1/me").token(&token).await.assert_unauthorized();

    app.tick("erase-accounts").await?;

    disk.assert_missing(photo.blob_path.as_deref().unwrap()).await;
    disk.assert_missing(&export_copy).await;

    Ok(())
}

#[laravel::test]
async fn an_upload_that_lands_after_the_deletion_is_swept_up(app: Application) -> laravel::Result<()> {
    let disk = storage::fake("local")?;
    let user = User::factory().create().await?;
    app.delete("/api/v1/me").acting_as(&user).await.assert_no_content();
    app.tick("erase-accounts").await?;

    let late = format!("users/{}/tracks/t/late.jpg", user.id);
    storage::put(&late, "late").await?;
    app.travel(2.hours());
    app.tick("erase-accounts").await?;

    disk.assert_missing(&late).await;
    // No such upload can still be running, so nothing about the account is left...
    assert_eq!(AccountErasure::query().count().await?, 0);

    Ok(())
}

#[laravel::test]
async fn an_account_that_cannot_be_erased_is_retried_without_blocking_others(app: Application) -> laravel::Result<()> {
    let disk = storage::fake("local")?;
    // A file where the folder should be, which can't be erased as a folder...
    storage::put("users/901", "in the way").await?;
    storage::put("users/902/photo.jpg", "photo").await?;
    create!(AccountErasure { user_id: 901_u64 }).await?;
    create!(AccountErasure { user_id: 902_u64 }).await?;
    app.travel(2.hours());

    app.tick("erase-accounts").await?;

    disk.assert_missing("users/902/photo.jpg").await;
    let left = AccountErasure::query().get().await?;
    assert_eq!(left.iter().map(|erasure| erasure.user_id).collect::<Vec<_>>(), [901]);

    Ok(())
}
