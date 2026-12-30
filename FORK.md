# lukaserver2022/rustdesk fork

Custom branch: `luka` (upstream `master` + our patches).

## Patches

- `flutter/lib/main.dart`
  - Main window shortcut: `Cmd+W` on macOS (and `Ctrl+W` on other desktop platforms)
    calls `windowManager.close()`, the same path as the window close button, and
    consumes the key event so no system beep is played. The background server
    agent (`RustDesk --server`) keeps running.
  - On macOS, the first launch of the installed app automatically triggers the
    system service installation (`mainIsInstalledDaemon(prompt: true)`), which
    installs the LaunchDaemon service and the LaunchAgent `--server` (tray icon,
    incoming connections). The admin password prompt appears once; the manual
    Install card remains as fallback.

## Updating from upstream

Local:

```bash
scripts/sync-upstream.sh
```

GitHub Actions: use the **Run workflow** button on the
[Sync with upstream](../../actions/workflows/sync-upstream.yml) workflow, or wait
for the weekly schedule. It runs `scripts/sync-upstream.sh luka`, which rebases
`luka` onto `rustdesk/master` and force-pushes with `--force-with-lease`. On
conflicts the job fails; run the script locally, resolve the conflicts, and push.

## Building

Workflow `.github/workflows/build-macos-fork.yml` builds the macOS arm64 DMG on
GitHub Actions (`workflow_dispatch`, and on every push to `luka`). Download the
artifact `rustdesk-fork-macos-aarch64` from the run.

The app is signed with a stable self-signed identity (`RustDesk Fork Signer`)
stored in the `MACOS_SIGNING_P12` and `MACOS_SIGNING_P12_PASSWORD` Actions
secrets. Because the identity does not change between builds, macOS keeps the
Screen Recording, Accessibility, Input Monitoring and Local Network grants
after an update. Without the secrets the workflow falls back to ad-hoc signing.

### Codemagic (free macOS M2 runner)

`codemagic.yaml` runs the same build on a Codemagic Mac mini M2 by calling
`scripts/build-macos-fork.sh` — GitHub-hosted macOS arm64 runners are often
queued on capacity. The free plan includes 250 macOS M2 minutes per month and a
120-minute build limit.

The workflow triggers on tags matching `v*-luka` (for example `v1.5.6-luka`)
and publishes `rustdesk-1.5.6-aarch64.dmg` to a GitHub Release for that tag.
Tags end in `-luka` with no counter: each release bumps the patch version of
the newest of upstream `Cargo.toml` and existing `v*-luka` tags. During the tag
build, `scripts/build-macos-fork.sh` overrides `Cargo.toml`, `Cargo.lock` and
`flutter/pubspec.yaml` in the checkout only (not committed). To cut a release,
run the **Release fork** workflow (or tag manually):

```bash
git tag v1.5.6-luka
git push origin v1.5.6-luka
```

Install link: `https://github.com/lukaserver2022/rustdesk/releases/latest` (or
`.../releases/download/v1.5.6-luka/rustdesk-1.5.6-aarch64.dmg`).

Setup: sign in at https://codemagic.io with GitHub, add `lukaserver2022/rustdesk` and
select the `codemagic.yaml` configuration, then add these secure environment
variables:

- `MACOS_SIGNING_P12` — base64 of the signing identity `.p12`
- `MACOS_SIGNING_P12_PASSWORD` — its password
- `GH_TOKEN` — GitHub token with Contents read/write on `lukaserver2022/rustdesk`
  (used by `gh release` to publish the DMG)

The script can also be run locally on an Apple Silicon Mac (reads the same
environment variables; falls back to ad-hoc signing when `MACOS_SIGNING_P12` is
unset). The GitHub Actions macOS workflow is manual (`workflow_dispatch`) and
serves as a fallback.

Each tag build derives the version from the tag, embeds `RustDeskForkTag` in
`Contents/Info.plist` and bundles the updater script in
`Contents/Resources/rustdesk-fork-updater.sh`.

## Auto updater

`scripts/macos-updater/rustdesk-fork-updater.sh` checks
`/releases/latest` on GitHub for a newer `vX.Y.Z-luka` tag, downloads the
`rustdesk-<version>-aarch64.dmg`, verifies the GitHub asset sha256 and the
`RustDesk Fork Signer` certificate fingerprint
(`E2:F5:78:6A:84:6D:6D:67:13:7A:71:B7:86:CC:EE:7D:86:00:78:2C:FD:96:12:8F:22:FA:4E:70:43:CA:FD:D9`),
replaces `/Applications/RustDesk.app` and restarts
`com.carriez.RustDesk_server`. Status is written to
`~/Library/Application Support/RustDeskForkUpdater/status`.

Install the helper and the 15-minute LaunchAgent:

```bash
bash scripts/macos-updater/install.sh
```

The app's home page shows a **Fork update** card when the status file reports a
newer release; its **Update** button runs the same helper synchronously and
shows the output. The upstream update card is hidden on macOS so the official
app can never overwrite the fork build. Uninstall the agent with
`bash ~/Library/Application\ Support/RustDeskForkUpdater/install.sh uninstall`.

## Release from upstream

The **Release fork** workflow (`.github/workflows/release-fork.yml`, manual
`workflow_dispatch`) rebases `luka` onto `rustdesk/master`, reads the upstream
version from `Cargo.toml` and pushes the next `vX.Y.(Z+1)-luka` tag, which triggers
Codemagic and the GitHub Release. It requires a `RELEASE_TOKEN` repository
secret (fine-grained PAT with Contents read/write).
