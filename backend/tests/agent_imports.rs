use app::models::{AccessToken, Photo, Source, Storage, Track, User};
use app::testing::connect_agent;
use laravel::http::client::Attachment;
use laravel::storage;
use laravel::testing::prelude::*;
use serde_json::Value;

const ALL: &str = "photos:read photos:add";

async fn call(app: &Application, token: &str, tool: &str, arguments: Value) -> Value {
    let response = app
        .post("/api/mcp")
        .token(token)
        .json(json!({ "jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": { "name": tool, "arguments": arguments } }))
        .header("accept", "application/json, text/event-stream")
        .await;
    response.assert_ok();
    response.json()["result"].clone()
}

async fn upload_link(app: &Application, token: &str, track: &Track) -> String {
    let result = call(app, token, "add_photos", json!({ "track_id": track.id })).await;
    let answer: Value = serde_json::from_str(result["content"][0]["text"].as_str().unwrap()).unwrap();
    let url = answer["upload_url"].as_str().unwrap();
    url[url.find("/api/").unwrap()..].to_owned()
}

#[laravel::test]
async fn an_agent_imports_historical_photos(app: Application) -> laravel::Result<()> {
    let disk = storage::fake("local")?;
    let track = Track::factory().on_server().create().await?;
    let user = User::find_or_fail(track.user_id).await?;
    let (_, token) = connect_agent(&user, "Claude Code", ALL).await?;
    let link = upload_link(&app, &token, &track).await;
    let id = laravel::str::uuid7().to_string();

    // Sent twice, as after a dropped connection...
    for _ in 0..2 {
        app.post(&link)
            .attach("photo", Attachment::fake_image("2016-05-01.png", 64, 64))
            .form([("taken_on", "2016-05-01"), ("id", &id)])
            .await
            .assert_created()
            .assert_json_path("id", id.clone())
            .assert_json_missing_path("download_url");
    }

    assert_eq!(Photo::query().count().await?, 1);
    let photo = Photo::first_where(Photo::track_id.eq(track.id)).await?.unwrap();
    assert_eq!(photo.source, Source::Api);
    assert_eq!(photo.uploaded_by, Some(user.id));
    disk.assert_exists(photo.blob_path.as_deref().unwrap()).await;

    Ok(())
}

#[laravel::test]
async fn an_upload_link_opens_one_track_until_the_agent_is_disconnected(app: Application) -> laravel::Result<()> {
    let _disk = storage::fake("local")?;
    let track = Track::factory().on_server().create().await?;
    let user = User::find_or_fail(track.user_id).await?;
    let other = Track::factory().create().await?;
    let (agent, token) = connect_agent(&user, "Claude Code", ALL).await?;
    let link = upload_link(&app, &token, &track).await;

    app.post(&link)
        .header("accept", "application/json")
        .form([("taken_on", "2016-05-01")])
        .await
        .assert_unprocessable();
    app.post(link.replace(&track.id.to_string(), &other.id.to_string()))
        .attach("photo", Attachment::fake_image("p.png", 64, 64))
        .form([("taken_on", "2016-05-01")])
        .await
        .assert_forbidden();

    app.delete(format!("/api/v1/connections/{}", agent.id))
        .acting_as(&user)
        .await
        .assert_no_content();
    app.post(&link)
        .attach("photo", Attachment::fake_image("p.png", 64, 64))
        .form([("taken_on", "2016-05-01")])
        .await
        .assert_not_found();
    assert_eq!(Photo::query().count().await?, 0);

    Ok(())
}

#[laravel::test]
async fn agents_create_tracks_but_not_on_a_strangers_behalf(app: Application) -> laravel::Result<()> {
    let user = User::factory().create().await?;
    let stranger = Track::factory().on_server().create().await?;
    let (_, token) = connect_agent(&user, "Claude", ALL).await?;

    let made = call(&app, &token, "create_track", json!({ "name": "Rex", "subject": "pet" })).await;
    assert_ne!(made["isError"], true, "{made}");
    app.get("/api/v1/tracks")
        .acting_as(&user)
        .await
        .assert_json_count(1)
        .assert_json_path("0.name", "Rex")
        .assert_json_path("0.subject", "pet");

    let refused = call(&app, &token, "add_photos", json!({ "track_id": stranger.id })).await;
    assert_eq!(refused["isError"], true);

    Ok(())
}

#[laravel::test]
async fn an_agent_allowed_to_look_cannot_add(app: Application) -> laravel::Result<()> {
    let track = Track::factory().on_server().create().await?;
    let user = User::find_or_fail(track.user_id).await?;
    let (_, token) = connect_agent(&user, "Claude", "photos:read").await?;

    assert_ne!(call(&app, &token, "list_tracks", json!({})).await["isError"], true);
    for (tool, arguments) in [
        ("create_track", json!({ "name": "Rex" })),
        ("add_photos", json!({ "track_id": track.id })),
    ] {
        assert_eq!(call(&app, &token, tool, arguments).await["isError"], true, "{tool}");
    }

    Ok(())
}

#[laravel::test]
async fn an_agents_token_opens_the_mcp_server_and_nothing_else(app: Application) -> laravel::Result<()> {
    let track = Track::factory().create().await?;
    let user = User::find_or_fail(track.user_id).await?;
    let (_, token) = connect_agent(&user, "Claude", ALL).await?;

    for path in ["/api/v1/me", "/api/v1/tracks", "/api/v1/connections"] {
        app.get(path).token(&token).await.assert_unauthorized();
    }
    app.delete(format!("/api/v1/tracks/{}", track.id))
        .token(&token)
        .json(json!({}))
        .await
        .assert_unauthorized();

    Ok(())
}

#[laravel::test]
async fn agents_are_throttled_per_person(app: Application) -> laravel::Result<()> {
    let user = User::factory().create().await?;
    let (_, first) = connect_agent(&user, "Claude", ALL).await?;
    let (_, second) = connect_agent(&user, "Claude Code", ALL).await?;

    // Quota comes back gradually, so a slow run would earn an extra call...
    app.freeze_time();
    for _ in 0..120 {
        app.get("/api/mcp").token(&first).await.assert_status(405);
    }
    app.get("/api/mcp").token(&second).await.assert_status(429);
    app.travel(1.minutes());
    app.get("/api/mcp").token(&second).await.assert_status(405);

    Ok(())
}

#[laravel::test]
async fn people_see_and_disconnect_only_their_own_agents(app: Application) -> laravel::Result<()> {
    let user = User::factory().create().await?;
    let stranger = User::factory().create().await?;
    let (agent, token) = connect_agent(&user, "Claude", ALL).await?;
    let phone = AccessToken::issue_device(&user, "iPhone").await?;

    app.get("/api/v1/connections")
        .acting_as(&user)
        .await
        .assert_ok()
        .assert_json_count(1)
        .assert_json_path("0.name", "Claude");
    app.delete(format!("/api/v1/connections/{}", agent.id))
        .acting_as(&stranger)
        .await
        .assert_not_found();
    app.delete(format!("/api/v1/connections/{}", phone.token.id))
        .acting_as(&user)
        .await
        .assert_not_found();

    app.delete(format!("/api/v1/connections/{}", agent.id))
        .acting_as(&user)
        .await
        .assert_no_content();
    app.get("/api/mcp").token(&token).await.assert_unauthorized();

    Ok(())
}

#[laravel::test]
async fn agent_imports_into_device_tracks_wait_in_the_inbox(app: Application) -> laravel::Result<()> {
    let disk = storage::fake("local")?;
    let track = Track::factory().create().await?;
    assert_eq!(track.storage, Storage::Photos);
    let user = User::find_or_fail(track.user_id).await?;
    let (_, token) = connect_agent(&user, "Claude Code", ALL).await?;

    app.post(upload_link(&app, &token, &track).await)
        .attach("photo", Attachment::fake_image("old.png", 64, 64))
        .form([("taken_on", "2016-05-01")])
        .await
        .assert_created();
    let photo = Photo::first_where(Photo::track_id.eq(track.id)).await?.unwrap();
    let path = photo.blob_path.clone().unwrap();

    app.get("/api/v1/inbox")
        .acting_as(&user)
        .await
        .assert_ok()
        .assert_json_path("remaining", 1)
        .assert_json_path("data.0.id", photo.id.to_string());

    app.delete(format!("/api/v1/tracks/{}/photos/{}/blob", track.id, photo.id))
        .acting_as(&user)
        .json(json!({ "device_ref": "PHAsset/XYZ" }))
        .await
        .assert_ok()
        .assert_json_path("has_blob", false)
        .assert_json_path("device_ref", "PHAsset/XYZ");

    disk.assert_missing(&path).await;
    app.get("/api/v1/inbox")
        .acting_as(&user)
        .await
        .assert_json_path("remaining", 0);

    Ok(())
}
