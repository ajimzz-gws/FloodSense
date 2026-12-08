# FloodSense web version (GitHub Pages, evaluation build)

A temporary browser build of the Flutter app, so evaluators and SUS respondents
can use FloodSense from a link without installing the APK. It lives on the
`web-evaluation` branch and is published by `.github/workflows/deploy.yml`
to `https://<owner>.github.io/<repo>/` (for this repository:
`https://ajimzz-gws.github.io/FloodSense/`).

## What works in a browser

| Feature | Web | Notes |
| --- | --- | --- |
| Home, Stations, Map, Settings, Demo controls, About | Yes | Same UI and code as Android |
| Live readings (Bukit Tumbuh, Drawbridge) | Yes | Supabase REST with the anon key (CORS allowed) |
| 12 h LSTM forecast | Yes, while the laptop publishes | The browser reads the numbers the laptop's hourly `predict.py` writes to Supabase. No Python server is called. If the laptop is off, the app shows the last published forecast with its "Updated" time |
| MET Malaysia weather | Yes | api.data.gov.my sends `Access-Control-Allow-Origin: *` |
| Map (OpenStreetMap tiles) | Yes | OSM tiles allow cross-origin use |
| English / Bahasa Melayu, text size | Yes | Saved in the browser (localStorage) |
| Location ("Track my location") | Yes, while the page is open | Browser Geolocation API; needs HTTPS (GitHub Pages is HTTPS) and the user's permission |
| In-app full-screen alert | Yes, while the page is open | |
| System notifications | **No** | Turned off on web (see below) |
| Background location | **No** | Browsers stop location when the page is closed or hidden |

Why notifications are off on web: browser notifications need a service worker
and a user gesture, iPhone Safari allows them only for a home-screen app, and
the Android notification options (vibration pattern, drawable stage icons)
do not exist in a browser. Settings shows a note explaining this. The Android
app is unchanged.

## Configuration

Same build-time variables as Android (`lib/config.dart`): `SUPABASE_URL` and
`SUPABASE_ANON_KEY`. In GitHub Actions they come from repository **secrets**,
written to a temporary `env.json` during the build and deleted afterwards.
The workflow refuses a key whose role is not `anon` (or an `sb_secret_` key).

The anon key is public by design: it is inside the APK, and it is inside the
web build's `main.dart.js`. Row Level Security (`supabase/schema.sql`) lets it
only `SELECT` from `predictions` and `station_readings`. Never put the
service_role key in a secret used by this workflow.

## Build locally

```sh
cd mobile_flutter
flutter build web --release --base-href /FloodSense/ --dart-define-from-file=env.json
```

In Git Bash, prefix with `MSYS_NO_PATHCONV=1`, or `/FloodSense/` is rewritten to
a Windows path. To try it, serve a folder that contains `build/web` copied as
`FloodSense/` (for example `python -m http.server 8790`) and open
`http://127.0.0.1:8790/FloodSense/`.

## Publish (manual steps)

1. Repository **Settings > Secrets and variables > Actions**: add
   `SUPABASE_URL` and `SUPABASE_ANON_KEY` (the values in `env.json`).
2. **Settings > Pages > Build and deployment > Source: GitHub Actions**.
3. Push the `web-evaluation` branch (or run the workflow by hand from the
   Actions tab, choosing `web-evaluation`).
4. **Settings > Environments > github-pages**: if the deploy is refused with
   "Branch is not allowed to deploy", add `web-evaluation` to the allowed
   branches.
5. Keep the laptop's hourly forecast task running during the evaluation, or
   the forecast will show an old "Updated" time.

## Take it down

Settings > Pages > Unpublish site (or disable the workflow). The Android app
and `main` are not affected either way.
