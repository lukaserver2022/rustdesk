# lbrsilva/rustdesk fork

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

Setup: sign in at https://codemagic.io with GitHub, add `lbrsilva/rustdesk` and
select the `codemagic.yaml` configuration, then add `MACOS_SIGNING_P12` and
`MACOS_SIGNING_P12_PASSWORD` as secure environment variables. The artifact is
`rustdesk-1.5.5-aarch64.dmg`. The script can also be run locally on an Apple
Silicon Mac (reads the same environment variables; falls back to ad-hoc signing
when `MACOS_SIGNING_P12` is unset).
