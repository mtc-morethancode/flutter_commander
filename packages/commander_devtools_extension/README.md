# `commander_devtools_extension`

Official Flutter DevTools extension for [`flutter_commander`](../../) v2.1.0.

## Features

- **Live Commanders** panel with search filter and active execution badges.
- **Execution Timeline** with live event streaming, ring buffer (max 250 events), and filter chips (`All`, `Completed`, `Effects`, `Dropped`, `Restarted`, `Errors`).
- **Inspector** with `State Diff`, `State JSON`, and `Commands` tabs.
- **Time-Travel** remote `Undo` / `Redo` controls for commanders using `UndoRedoMixin`.
- **Copy AI Snapshot** button exporting a compact diagnostic JSON payload for AI coding agents.

## Rebuilding & Copying the Web Bundle

From `packages/commander_devtools_extension/`:

```bash
flutter pub get
flutter analyze --fatal-infos
flutter test
dart run devtools_extensions build_and_copy --source=. --dest=../../extension/devtools
```

Verify that both of the following files exist at the repository root after building:

- `extension/devtools/config.yaml`
- `extension/devtools/build/index.html`
