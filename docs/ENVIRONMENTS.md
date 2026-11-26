# Environments — Ruway

Ruway has **no backend today**. The environment vocabulary exists so a backend
drops in without renaming anything, exactly as in Samay and Hakuy.

| ENV | Backend | Model downloads | Signing |
|---|---|---|---|
| `testing-local` | local Docker stack, once `../backend` exists | on device, from the public URL in the manifest | debug |
| `testing` | hosted testing API | on device | store-grade, vault-gated |
| `staging` | vault-gated | on device | vault-gated |
| `prod` | vault-gated | on device | vault-gated |

## What never enters the repo

Release secrets and signing material: Android keystore, App Store Connect key,
provisioning profile, Google OAuth client secret. `tools/release-secrets.sh`
fetches them from the vault into `/Volumes/QallariyRAM`, the build consumes
them, and a trap wipes the disk on any exit (success, error, signal).

## iOS build artifacts

Three names, and each says what it is. Nothing is ever called a bare
`<app>.ipa` again — an ambiguous name is how a stale build once reached a
device after the app icon had been regenerated.

| Artifact | Produced by | Installable |
|---|---|---|
| `build/ios/ipa/ruway-adhoc.ipa` | `TARGET=ios-adhoc`, or `TARGET=ios MODE=adhoc` | yes (signed) |
| `build/ios/ipa/ruway-unsigned.ipa` | `TARGET=ios` with `MODE=store` on a local ENV | no — inspection only |
| `build/ios/ipa/*.ipa` (store export) | `ENV=staging\|prod TARGET=ios MODE=store` | via TestFlight / App Store |

Rules the Makefile now enforces:

- `install TARGET=ios` and `TARGET=ios-adhoc` force `MODE=adhoc` (`override`),
  because installing a *store* IPA on a device is not a thing.
- `build-install` passes `MODE` to both halves. Dropping it made `build` take
  the unsigned path while `install` looked for the signed file.
- `install` refuses an IPA older than anything in `IPA_INPUTS`
  (`lib/ assets/ pubspec.yaml ios/Runner ios/Flutter`). A stale artifact fails
  loudly with the exact rebuild command instead of installing silently.
- After every signed build the artifact is `touch`ed, so the staleness check
  compares against the real build time rather than a file's preserved mtime.

## What is public by design

- `assets/models/manifest.json` — model URLs and SHA-256. Public files; the hash
  is the integrity check, not a secret.
- `com.qallariy.ruway` bundle id and app name.

## Backend readiness

When `../backend` appears:

1. `make init ENV=testing-local` reads `../backend/supabase/.env` the way the
   siblings do (the reserved keys are already in `.env.example`).
2. `ENV_DEFINES` in the Makefile gains the backend dart-defines.
3. `tools/doctor.sh` starts reporting the backend as `present`.

No rule, target, or file needs renaming for that to work.
