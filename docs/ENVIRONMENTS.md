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
