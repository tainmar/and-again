# & again: guide for agents

& again keeps one or more daily photos per track (a person, a child, a pet) and plays them back as
a timelapse. Treat people's pictures as private: never publish them or send them to another service
unless they ask.

## Connect

Streamable HTTP MCP server at `https://<host>/api/mcp`. The person signs in with Apple in their browser
(OAuth 2.1, found through the server's `401` answer) and chooses what you may do. There is no key or
password to ask them for. They need an & again account, which starts in the iPhone app.

If you can't add the server yourself, walk the person through it, one step at a time. Checked in December
2026; menus move, so trust what they see over this table:

| Assistant | Where the person adds it |
|---|---|
| Claude | claude.ai/customize/connectors → Add → Add custom connector. Sign-in method: OAuth. Then Connect. On a Team or Enterprise plan, an owner adds it first |
| ChatGPT | On the website only: chatgpt.com/plugins → + → Add custom MCP server. Authentication: OAuth. Then install it and pick it with @ in a new chat. OpenAI documents this for Business, Enterprise and Edu; other plans may not have it |
| Gemini | On the website only: gemini.google.com → Settings → Connected Apps → Add a custom app. Then pick it with @. Google documents this for adults in the US, in English, with a personal account and History on |
| Claude Code | `claude mcp add --transport http and-again https://<host>/api/mcp`, then `claude mcp login and-again` |
| Codex | `codex mcp add and-again --url https://<host>/api/mcp`, then `codex mcp login and-again` |
| Anything else | Look for "MCP", "connectors" or "custom apps" in its settings: a remote (streamable HTTP) server with OAuth, and no client ID or secret |

If the assistant or the person's plan can't add one, say so. Don't act as if you were connected.

| Tool | What it does |
|---|---|
| `list_tracks` | Tracks, how many photos, first and last day, where the pictures are |
| `list_photos` | A track's photos in order: day, time, note |
| `view_photos` | Shows up to 6 pictures, reduced |
| `export_photos` | Prepares a period for download: one picture per day (default) or all of them |
| `get_export` | Progress, then links to the zip files |
| `create_track` | A new track, for a person or pet that has none |
| `add_photos` | A link to send picture files to |

The person can disconnect you in the app at any time. That also ends your exports and upload links.

## Look at photos and make videos

Unless a track is on & again Cloud, its pictures are on the person's phone. `export_photos` then
sends them a request, and nothing is available until they approve it in the app. Ask them to do so
instead of polling. An export is erased after 24 hours, or as soon as the person stops it.

A finished export is one or more zips of up to about 500 MB. Their links work for anyone, so share them
with nobody but the person. Unpack them all into one folder:

```bash
curl -fsSo part.zip "$ZIP_URL" && python3 -m zipfile -e part.zip and-again    # once per zip
```

- `photos/` holds the pictures, numbered in playback order: `00001_2025-03-14.jpg`. A missing number is a
  picture that was deleted, or that the phone could not find. A track on & again Cloud gives the
  originals, any other track 1440-pixel copies.
- `photos.json` lists them in the same order: `frames`, each with `file`, `taken_on`, `captured_at`, `note`
  and `alignment` (eye positions as fractions of the upright picture), plus the track's `guides` (the lines
  shown on the camera).
- `make-video.py` makes an MP4 with the face held in place, as in the app. The video has the photos' own
  shape and shows them whole; `--size 1080x1920` fills a phone's screen instead, which cuts their sides. It
  needs ffmpeg and Pillow:

```bash
python3 and-again/make-video.py -o timelapse.mp4 --fps 12 --dates --music song.mp3
```

A download that stops halfway fails instead of leaving a zip that looks complete: start that zip again.

## Add old photos

1. Find the track with `list_tracks`, and match its name with the person. The list includes tracks other
   people share with them: photos you add there are credited to them, so confirm first. If there is no
   such track, make one with `create_track`.
2. Call `add_photos`. It gives an `upload_url` for that track, good for 24 hours.
3. Send one picture per request:

```bash
curl -fsS "$UPLOAD_URL" -H "Accept: application/json" \
  -F photo=@IMG_2041.HEIC -F taken_on=2016-05-01 -F captured_at=2016-05-01T08:14:00Z -F id=$(uuidgen)
```

| Field | |
|---|---|
| `photo` | JPEG, PNG, WebP or HEIC, 20 MB at most |
| `taken_on` | Required. The calendar day the photo represents |
| `captured_at` | The exact moment. Keeps photos of the same day in the right order |
| `id` | A UUID you choose. Sending the same one again returns the stored photo instead of a duplicate |
| `note` | Up to 500 characters |

- A day can hold **any number of photos**: send every one that belongs to the track.
- Take `taken_on` and `captured_at` from EXIF `DateTimeOriginal` in the photo's local time, not from
  file modification dates.
- Derive `id` from the source file (a UUIDv5 of its path or hash), so the whole import can be run again safely.
- You do not need to crop or align faces: the app detects landmarks and aligns every frame at playback.
- Check the result with `list_photos`.

If the track stores photos on & again's servers, your upload lands there. Otherwise it waits in an inbox
until the person's iPhone copies it into their storage and deletes the server copy. Either way, tell them
to open the app once after a large import. Photos dated before yesterday send no notifications to the
other people on a shared track, so a large import stays quiet.

## Limits

- 120 tool calls a minute and 10,000 a day per person, and 120 uploads a minute. On `429`, wait for the
  `Retry-After` seconds, then continue. Don't send more than about 2 uploads at a time.
- You cannot delete anything, change settings or invite people. Those need the app.
