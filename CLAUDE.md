# Zeni — notes for Claude Code

Zeni is an Android budget app (Flutter + Supabase), usable alone or shared.
The full specification is `docs/SPECS.md`: read the relevant
section before working on a milestone, and `docs/app.md` before adding or
changing a screen: navigation, sync, offline mode, building blocks, tests of
the whole app. Everything written in the repository (code, comments, docs,
commit messages, every `.md` file) is in **English**, with no French outside the
translations of the product (`app_fr.arb`, `values-fr`, the French texts of the
pushes and of the legal pages); talk to the user in French.

## Layout

```
app/                 Flutter app (package `zeni`)
  android/           the Kotlin side of lib/core/platform/, and the widget of
                     the home screen (zeni/widget/)
  config/            dart-define files per flavor (public values only)
  l10n/              ARB files (app_en.arb is the template, app_fr.arb)
  lib/app/           bootstrap, router (typed go_router routes), shell (tabs,
                     sheets), sync, lock, theme
  lib/core/          cross-cutting: Money, Result/Failure, config, l10n,
                     encrypted drift cache, Supabase helpers, platform/ (what
                     the phone offers), ui/ (shared widgets)
  lib/features/<f>/  domain/ data/ presentation/
  test/journeys/     the whole app on a fake server and a fake phone, screens
                     compared with images, accessibility, monkeys
  test/contract/     checks the fake server against the real schema
  tool/              check_coverage.dart (domain coverage gate)
packages/zeni_lints/ analyzer plugin (avoid_hardcoded_ui_strings)
supabase/            config.jsonc, migrations/, functions/, tests/ (pgTAP)
  functions/_shared/bank/           BankDataProvider + Enable Banking (Deno)
  functions/_shared/notifications/  texts and sending of the pushes
hosting/             Firebase Hosting: bank return App Link pages, assetlinks,
                     legal pages
docs/app.md          how the app works, and how to test all of it
docs/banks.md        bank setup (secrets, Vault) and per-bank capabilities
docs/notifications.md  alerts: how they work, set-up, how to test a push
.github/workflows/   ci.yml (checks), distribute.yml (App Distribution)
```

## Architecture rules

- **By feature, three layers.**
  - `domain`: pure Dart (no Flutter, Supabase, drift or Riverpod imports):
    entities, repository interfaces, use cases. **100 % test coverage,
    enforced in CI** (`tool/check_coverage.dart`; also covers
    `lib/core/money` and `lib/core/result`).
  - `data`: repository implementations, drift tables, Supabase data sources,
    DTOs (freezed + json_serializable, snake_case via `build.yaml`), and the
    Riverpod providers exposing the repositories (`*_data_providers.dart`).
  - `presentation`: widgets, Riverpod controllers and providers.
- **The UI only reads the local drift database.** Repositories fetch from
  Supabase, write to drift, and expose `Stream`s. Never display data straight
  from a network response.
- **Calculations live in Postgres** (views/functions), not in Dart, so the app
  and the server alerts always agree. Only series that show and decide nothing
  (month ring, balance curve, last months) are computed in the Dart domain,
  anchored on the figures of the server.
- **Money is integer minor units**: `Money` (`int cents` + `Currency`) in Dart,
  `bigint` `*_cents` columns in Postgres. Never `double` for amounts
  (`Money.majorUnits` is for display only). Format with
  `AppLocalizations.formatMoney`.
- **No exception crosses a layer**: repositories return
  `Result<T, Failure>` (`Ok`/`Err`, sealed). Wrap Supabase calls with
  `guardRemote`. `Failure` is a sealed hierarchy in `core/result`; the UI maps
  it to text with `AppLocalizations.failureMessage` (exhaustive switch).
- **No hardcoded user-visible text.** Every string goes through the ARB files
  (`context.l10n.xxx`); the `avoid_hardcoded_ui_strings` lint enforces it in
  `lib/`. Add each key to both `app_en.arb` (with a description) and
  `app_fr.arb`.
- **Riverpod 3 with code generation only** (`@riverpod`), no manual
  providers. Controllers expose `AsyncValue<void>` whose error is a `Failure`.
- **Navigation**: typed routes in `lib/app/router/routes.dart`
  (go_router_builder): `go` to a tab, `openInTab(context, route)` for a page
  of a tab, `push` one that covers the tabs, `openForm(context, route)` for
  every form, `openAccount(context, id)` for an account. Never `push` a route
  of the tabs from a full-screen page.
- **Offline is read-only**: whatever starts a change first asks
  `ReadOnly.refuses(context)` (`openForm` and `askText` do).
- **What the phone offers goes through `lib/core/platform/`**, a class and a
  provider for each: never call a plugin from a widget, the tests of the whole
  app would break.
- **Material**: Flutter 3.50 moved Material to the `material_ui` package:
  import `package:material_ui/material_ui.dart`, not
  `package:flutter/material.dart`.
- **Dart 3.14 syntax**: constructors are declared with `new(...)` /
  `new named(...)` (lint `unnecessary_type_name_in_constructor`);
  `dart fix --apply` converts old code.

## Database rules (Supabase)

- RLS on **every** table, no exception; `anon` gets nothing. Clients get
  column-level `update` grants only where needed.
- Sensitive writes (shared settings, approvals, trust_all, memberships) go
  through `SECURITY DEFINER` RPC functions with `set search_path = ''`, never
  through direct `insert`/`update`.
- Every access rule gets a pgTAP test in `supabase/tests/database/`
  (one scenario per visibility level, role and leave-the-space case).
- Migrations are append-only: never edit a migration that has been pushed to
  a remote project; add a new one (`supabase migration new <name>`).
- Personal space = a space of kind `personal` with one member, created with
  the profile by the `on_auth_user_created` trigger. Its `name` is `null`; the
  app shows a translated label.

## Commands

Run from `app/` unless stated otherwise. The Dart MCP server (`.mcp.json`)
offers the same analyze/test/run operations.

```sh
flutter pub get
dart run build_runner build          # or `watch`; generated files are not committed
dart format lib test tool
flutter analyze --fatal-infos        # zero issues required
flutter test --coverage && dart run tool/check_coverage.dart   # one run at a time
flutter test --update-goldens test/journeys/screens_test.dart  # then look at each image
flutter test --update-goldens test/contract                    # after a change of FakeSupabase
flutter run --flavor dev --dart-define-from-file=config/dev.json
flutter build apk --release --flavor dev --dart-define-from-file=config/dev.json
(cd android && ./gradlew :app:testDevDebugUnitTest)            # the Kotlin tests
(cd android && UPDATE_PICTURES=1 ./gradlew :app:testDevDebugUnitTest --rerun --tests '*Pictures*')  # then look at the widget
```

Lint plugin (from `packages/zeni_lints/`): `dart test`, `dart analyze`.

Edge Functions (from `supabase/functions/`; `npx deno@2` works if Deno is not
installed): `deno fmt`, `deno lint`, `deno check */index.ts`, `deno test`.
`deno.lock` pins every package they import, and CI runs with `--frozen`: a new
or updated import comes with the change of that file, reviewed.
Deploy with `supabase functions deploy --remote=<ref>` (`--project-ref` is
deprecated); add `--use-api` on a machine without Docker.

Hosting (from `hosting/`): `npx firebase-tools deploy --only hosting`.

Database (from the repo root; `npx supabase@3.6.0` works if the CLI is not
installed). Without Docker, `node supabase/tests/local/run.mjs` runs the pgTAP
tests in seconds (`supabase/tests/local/README.md`):

```sh
supabase start                       # local stack, applies migrations
supabase test db                     # pgTAP
supabase db reset                    # re-apply migrations from scratch
supabase migration new <name>
supabase login && supabase link --project-ref <ref>
# Deploy to the linked project (CLI 3 targets the local stack without
# --remote). First what it would do, then for good:
supabase db push --remote --skip-vault --dry-run
supabase db push --remote --skip-vault --yes
```

## Flavors and configuration

- `dev`: `io.github.quentinemusee.zeni.dev`, label "Zeni Dev", DEV banner,
  test Supabase project, Enable Banking sandbox. Config: `config/dev.json`.
- `prod`: `io.github.quentinemusee.zeni`, label "Zeni". Config:
  `config/prod.json` (create it from `prod.json.example` when the prod
  project exists).
- Bank access: Enable Banking keys are Edge Function secrets, the provider
  session ids live in Vault; see `docs/banks.md`. Bank data is written only
  by the Edge Functions through `service_role` RPCs (`bank_*`).
- Config files only hold public values (Supabase URL, publishable key, Google
  web client id). The `service_role` key, Enable Banking keys and signing
  keys never enter the repository.
- Release signing: env vars `ZENI_KEYSTORE_PATH`, `ZENI_KEYSTORE_PASSWORD`,
  `ZENI_KEY_ALIAS`, `ZENI_KEY_PASSWORD`, or `android/key.properties`
  (git-ignored). Without them, release builds use the debug key.

## CI

- `ci.yml` (PRs and main): app format/codegen/analyze/tests/coverage gate,
  lint plugin checks, Edge Functions (Deno fmt/lint/check/test),
  `supabase db start` + `supabase test db`, dev and prod APK builds.
- `distribute.yml` (main, or manual run from any branch): signed dev APK
  uploaded to Firebase App Distribution, group `testers`. One job builds and
  signs, another uploads: neither holds the secrets of the other.
  `firebase-tools` comes from `.github/firebase-tools/package-lock.json`.
  Manual runs (`gh workflow run distribute.yml --ref <branch>`) need the
  workflow to exist on `main`.
  Secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
  `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`,
  `FIREBASE_SERVICE_ACCOUNT_JSON`; variable: `FIREBASE_APP_ID_DEV`.
- Both workflows pin every action to a commit (the tag follows in a comment)
  and only read the repository.

## Workflow

- One milestone per session, on a `feat/<milestone>` branch, small commits
  (Conventional Commits: `feat(scope): ...`, `test`, `ci`, `docs`, `chore`,
  `build`), then a pull request into `main`.
- Claude merges the PR itself once every check is green
  (`gh pr merge <n> --merge`, keeping the small commits). The repository is
  private on a free plan: no branch protection, so GitHub auto-merge is not
  available and nothing blocks a red merge; wait for the checks first.
- Remote projects: `zeni-dev` (ref `srdcaelwempircdyrcil`, EU), Firebase /
  Google Cloud project `zeni-83bc3`. Google sign-in only works for the test
  users listed in Google Auth Platform (app in "Testing").
- A debug build (PC debug key) and an App Distribution build (CI key) of the
  dev flavor cannot replace each other: uninstall first.
- Test everything automatically, without waiting for the user to try: a
  journey for each feature, its screens in `screens_test.dart` and in
  `accessibility_test.dart`.
- Before committing: format, analyze (zero issues), tests, coverage gate, and
  `supabase test db` when SQL changed.
- Every push to `main` reaches the testers: the app must do without what the
  server does not have yet (deploy the server first when it cannot).
- Pinned toolchain: Flutter 3.50.3 (Dart 3.14.3), Supabase CLI 3.6.0. Update
  `FLUTTER_VERSION` in both workflows together with `pubspec.yaml`, and
  `NDK_VERSION` to the new `flutter.ndkVersion` (CI installs the NDK itself).
