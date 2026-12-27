---
title: Time-Travel & Undo / Redo
description: Composable history navigation with UndoRedoMixin<I, S, E>, shouldRecordState, context.undo<C>(), and dispatchSystem.
---

Built on Dart 3's mixin architecture, **`UndoRedoMixin<I, S, E>`** adds full history navigation and time-travel capabilities to any `Commander<I, S, E>`, composing cleanly with `SavedStateMixin<I, S, E>`.

---

## 1. Basic Mixin Usage

```dart
class CanvasCommander extends Commander<CanvasIntent, CanvasState, CanvasEffect>
    with UndoRedoMixin<CanvasIntent, CanvasState, CanvasEffect> {
  CanvasCommander() : super(const CanvasState.initial()) {
    on<DrawShapeIntent>((scope, intent) {
      scope.updateState((s) => s.addShape(intent.shape));
    });
  }

  @override
  int? get historyLimit => 25;

  // Filter out transient / loading states from history:
  @override
  bool shouldRecordState(CanvasState oldState, CanvasState newState) {
    return !newState.isDragging;
  }
}
```

---

## 2. Direct UI Invocation & Context Helpers

```dart
class CanvasToolbar extends StatelessWidget {
  const CanvasToolbar({super.key});

  @override
  Widget build(BuildContext context) {
    final commander = context.watch<CanvasCommander>();

    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.undo),
          onPressed: commander.canUndo ? () => context.undo<CanvasCommander>() : null,
          tooltip: 'Undo',
        ),
        IconButton(
          icon: const Icon(Icons.redo),
          onPressed: commander.canRedo ? () => context.redo<CanvasCommander>() : null,
          tooltip: 'Redo',
        ),
      ],
    );
  }
}
```

You can also invoke `commander.undo()`, `commander.redo()`, `undoSteps(n)`, or `redoSteps(n)` directly.

---

## 3. System Intent Dispatch (`dispatchSystem`)

Because v2.0.0 commanders are strictly typed to `I`, dispatch built-in system intents via `dispatchSystem(...)`:

```dart
final commander = context.commander<CanvasCommander>();

commander.dispatchSystem(const UndoIntent());
commander.dispatchSystem(const UndoIntent(3));
commander.dispatchSystem(const RedoIntent());
commander.dispatchSystem(const ClearHistoryIntent());
```
