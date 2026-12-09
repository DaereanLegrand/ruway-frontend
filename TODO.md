# TODO — Ruway publishing: Open Testing + PROD (Apple + Google)

Start a fresh session with **"Check TODO.md"**. This is the handoff for getting
Ruway (`com.qallariy.ruway`, Flutter frontend, backend-less) published to Apple
**TestFlight/Open Testing + App Store** and Google **Open Testing + Production**.

**Rules of engagement:** never touch the vault store from the Mac except via the
read-only broker (`unlock` / `fetch …`). Never run commands against the vault
host unless explicitly asked. Nothing secret is committed.

Where vault facts live: `Admin/infra/TODO-RUWAY-PUBLISHING.md` (detailed, includes
the typo fix and the reusable "for all future apps" contract),
`KEY-ACQUISITION.md`, `PROD-READINESS.md`, `DOCUMENTATION.md`.

---

## STATUS — Apple profile generation WORKS

Verified end-to-end on this machine:
```
APP=ruway BUNDLE_ID=com.qallariy.ruway NAME=Ruway TYPE=AppStore make signing PLATFORM=apple
APP=ruway BUNDLE_ID=com.qallariy.ruway NAME=Ruway TYPE=Adhoc    make signing PLATFORM=apple
```
Produces `~/Downloads/Ruway-AppStore.mobileprovision` and
`~/Downloads/Ruway-Adhoc.mobileprovision` via the shared team ASC key + the
Samay-identical fastlane auth. Requires the vault to be unlocked once (you type
the GPG prompt); the tool never stores anything on the Mac beyond `~/Downloads`.

### How it works (so it is not re-litigated)
1. `make signing PLATFORM=apple` (Admin/infra) → `tools/signing-profile.sh`.
2. It `ssh -t <vault> unlock`, then `ssh -T <vault> 'fetch applesign'` — the
   **shared, app-agnostic** broker profile that serves ONLY
   `qallariy/general/apple/*` (team-id, asc-key-id, asc-issuer-id,
   asc-api-key.p8, distribution cert). (The app-scoped `fetch apple` is unusable
   for a backend-less app: it demands `public/supabase-url` first and dies.)
3. Material lands in a RAM temp dir; it runs
   `BUNDLE exec fastlane ios signing_profile` with the **same** env Samay/Hakuy
   use (`APP_STORE_CONNECT_API_KEY_ID/_ISSUER_ID/_KEY`, `SIGNING_TEAM_ID`).
4. The `signing_profile` lane (Ruway/frontend/fastlane/Fastfile) calls
   `app_store_connect_key` → `app_store_connect_api_key(key_filepath:)` — the
   proven call — then `sigh(… adhoc:, output_path:, filename:)` to `~/Downloads`.
5. RAM dir wiped on exit.

### Committed (this work)
- `qallariy-vault-brokers` — `applesign` shared profile + arm + SHARED_PROFILES.
- `Admin/infra/tools/signing-profile.sh` — broker→RAM→fastlane→`~/Downloads`.
- `Admin/infra/Makefile` — `make signing … PLATFORM=apple` wires it.
- `Ruway/frontend/fastlane/Fastfile` — `signing_profile` lane.
- `Admin/infra/test/opt-051-app-signing-static.sh` — pins it; `make check` green.
- **Bundler gotcha (fixed):** use Homebrew Ruby — `/opt/homebrew/opt/ruby/bin/bundle`
  AND `/opt/homebrew/opt/ruby/bin` on `PATH` (system `/usr/bin/bundle` is Ruby 2.6
  and cannot load the Gemfile.lock → "Could not find 'bundler' (4.0.16)").

### Decisions locked
- ASC keys are **team-scoped** — existing `XN93858FBS` (samay-admin) + issuer
  `c21cc7f8-3195-4af3-be33-ec53866c7e31` sign for Ruway. **No new keys.**
- Only provisioning profiles are per-app.
- App records for `com.qallariy.ruway` exist in **App Store Connect** and
  **Google Play Console**.

---

## DONE — vault path + Apple profiles stored

The `raway` typo is fixed. On the vault host (`vault`, master `9dcd91f`):
- `qallariy/ruway/signing/apple/provisioning-profile.mobileprovision.b64` ✅
- `qallariy/ruway/signing/apple/adhoc-provisioning-profile.mobileprovision.b64` ✅
- `qallariy/raway/**` removed ✅

(Still missing under `qallariy/ruway/`: `public/apple-bundle-id` if it was only
ever under `raway` — verify: `pass show qallariy/ruway/public/apple-bundle-id`
should print `com.qallariy.ruway`; if empty, insert it.)

---

## TO DO — to publish Open Testing + PROD

### ~~A. Fix the `raway`→`ruway` vault path~~ — DONE (see above).

### A2. Confirm `qallariy/ruway/public/apple-bundle-id` = `com.qallariy.ruway`
The signing-only `fetch ruway apple` arm **emits** this vault entry (no hardcoded
const), so it must exist under `ruway/`: `pass show qallariy/ruway/public/apple-bundle-id`.

### B. Broker `fetch ruway apple|android` arm — DONE in repo (vault install pending)
`Admin/infra/tools/vault/qallariy-vault-general` now has `ruway` in
`APP_ALLOWLIST` and an explicit `NO_BACKEND_APPS="ruway"`. The `"fetch apple")`
and `"fetch android")` arms branch on `is_no_backend` and serve signing material
**only** (no supabase/oauth/firebase):
- apple: `apple-bundle-id` (vault entry), team-id, asc-key-id, issuer,
  `asc-api-key.p8`, `distribution-cert.p12`+password, both provisioning profiles.
- android: keystore-alias/password/key-password, `upload-keystore.jks`,
  `play-upload-service-account.json`, minimal `keystore.properties`.
No manifest/entrypoint is needed (router serves it; manifests are for server
secrets only).

`release-secrets.sh` no longer defaults the app and now requires an explicit
`VAULT_APP` **and** `BACKEND` (`true|false`). Ruway's Makefile exports
`VAULT_APP := ruway`, `BACKEND := false`; Samay/Hakuy export
`VAULT_APP := samay|hakuy`, `BACKEND := true`. With `BACKEND=false` the tool
skips the Supabase/OAuth/Firebase checks and writes an empty `dart_defines.env`.

Still to do ON THE VAULT HOST (human): `cd ~/qallariy-vault-brokers && git pull
&& bash install.sh`.

### C. Android signing entries (missing)
Generate the upload keystore + store the Play SA, on the vault host (`vault`),
under `qallariy/ruway/signing/android/`:
```sh
W=$(mktemp -d)
SP="$(keepassxc-cli generate -L 32 -l -U -n --exclude-similar | tr -d '\n')"
KP="$(keepassxc-cli generate -L 32 -l -U -n --exclude-similar | tr -d '\n')"
keytool -genkeypair -v -keystore "$W/ruway-upload.jks" -alias ruway-upload \
  -keyalg RSA -keysize 4096 -validity 10000 -storepass "$SP" -keypass "$KP" \
  -dname "CN=ruway, O=Qallariy, C=PE"
printf '%s' ruway-upload | pass insert -f -m qallariy/ruway/signing/android/keystore-alias
printf '%s' "$SP"        | pass insert -f -m qallariy/ruway/signing/android/keystore-password
printf '%s' "$KP"        | pass insert -f -m qallariy/ruway/signing/android/key-password
base64 -w0 < "$W/ruway-upload.jks" | pass insert -f -m qallariy/ruway/signing/android/upload-keystore.jks.b64
pass insert -f -m qallariy/ruway/signing/android/play-upload-service-account.json < ~/Downloads/ruway-play-upload.json
rm -rf "$W"; pass git add -A && pass git commit -m 'vault: ruway android signing'
```
`play-upload-service-account.json` is provider-issued: GCP → IAM → Service
Accounts → Keys → JSON, then Play Console → Users and permissions → grant that
SA **Release manager**.

### D. Verify (after A + B)
```
ssh -T vault@laptop-local 'fetch ruway apple'   | base64 -D | tar -tf -
ssh -T vault@laptop-local 'fetch ruway android' | base64 -D | tar -tf -
```

### E. Store-submission content (dashboard, both apps already created)
- **Apple**: App Privacy = "No data collected"; Age rating; Category; Privacy
  Policy URL; Export compliance = no non-exempt encryption.
- **Google**: App content — Data safety = no data collected/shared; content
  rating; ads = none; Privacy Policy URL. Enroll **Play App Signing**; upload the
  §C keystore as upload key. **First AAB must be uploaded manually** in the
  console before API/CI uploads work.

### F. Publish tracks (after A–E)
The Makefile exports `VAULT_APP=ruway`/`BACKEND=false`, so no prefix is needed:
```
make deploy ENV=prod TARGET=ios     TRACK=external TESTFLIGHT_EXTERNAL_GROUPS=<group>  # TestFlight
make deploy ENV=prod TARGET=android TRACK=beta         # Play open testing
make deploy ENV=prod TARGET=ios     TRACK=prod         # App Store
make deploy ENV=prod TARGET=android TRACK=production   # Play production
```

---

## Reusable contract — for ALL future apps

For app `<app>` / bundle `com.qallariy.<app>`:
1. Create the app in App Store Connect + Play Console.
2. Apple profile on the Mac (no vault write):
   `APP=<app> BUNDLE_ID=com.qallariy.<app> NAME=<App> TYPE=AppStore make signing PLATFORM=apple`
   (and `TYPE=Adhoc`). Reuses the shared team ASC key/cert.
3. Store the `~/Downloads` profiles under `qallariy/<app>/signing/apple/`
   (exact app name — no typos).
4. Android keystore + Play SA under `qallariy/<app>/signing/android/` (§C).
5. Broker: add `<app>` to `APP_ALLOWLIST`; for a backend-less app also add it to
   `NO_BACKEND_APPS` (the `fetch <app> apple|android` arms then go signing-only).
   No manifest/entrypoint is needed for a signing-only app. `bash install.sh` on
   the vault host. In the app Makefile set `VAULT_APP := <app>` and
   `BACKEND := true|false` (both required; `release-secrets.sh` fails closed).
6. Dashboard content (§E), then `make deploy … TRACK=…` (§F).

## Do NOT
- Do NOT misspell the app in vault paths (`raway` ≠ `ruway`). Path is exactly
  `qallariy/<app>/`.
- Do NOT hand-build a `--api_key_path` JSON — the `signing_profile` lane +
  `app_store_connect_api_key(key_filepath:)` is the proven path.
- Do NOT use system `/usr/bin/bundle` / `/usr/bin/ruby` (2.6) — Homebrew Ruby.
- Do NOT `pass insert` from the Mac (read-only broker; denied).
- Do NOT regenerate the team distribution cert per app (cap ~3); reuse shared.
- Do NOT commit signing material (`.p8`, `.p12`, `.mobileprovision`, `.jks`,
  service-account JSON) — vault / `~/Downloads` only.
- Do NOT run vault-host commands without being asked.
