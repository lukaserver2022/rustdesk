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

GitHub Actions: run the **Sync with upstream** workflow manually or wait for the
weekly schedule. It rebases `luka` onto `rustdesk/master` and force-pushes with
`--force-with-lease`. On conflicts the job fails; run the script locally, resolve
the conflicts, and push.

## Building

See the upstream CI (`.github/workflows/flutter-build.yml`) for the toolchain
versions (macOS arm64: Rust 1.81, Flutter 3.44.9, vcpkg libvpx/libyuv/opus/aom).

## Building

Workflow `.github/workflows/build-macos-fork.yml` builds the unsigned macOS
arm64 DMG on GitHub Actions (`workflow_dispatch`, and on every push to `luka`).
Download the artifact `rustdesk-fork-macos-aarch64` from the run. No signing
secrets are used: the app is unsigned, so macOS will ask to re-authorize TCC
permissions (Screen Recording, Input Monitoring, etc.) on first run.
