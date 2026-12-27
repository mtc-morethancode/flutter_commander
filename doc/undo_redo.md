# Composable Time-Travel & Undo / Redo (`UndoRedoMixin`) ⏪⏩

Built on Dart 3's idiomatic mixin architecture, **`UndoRedoMixin<I, S, E>`** adds full history navigation and time-travel capabilities to any `Commander<I, S, E>`. Because it is a mixin rather than a rigid base class, it composes seamlessly with `SavedStateMixin<I, S, E>` and custom mixins with zero type conflicts.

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

  // Optional: customize the history limit (defaults to 50, FIFO eviction)
  @override
  int? get historyLimit => 25;

  // Optional: filter out transient / loading states from history
  @override
  bool shouldRecordState(CanvasState oldState, CanvasState newState) {
    return !newState.isDragging;
  }
}
```

> **Fix from earlier docs:** The real hook name is **`shouldRecordState(oldState, newState)`** (not `shouldRecordHistory`).

---

## 2. Direct UI Invocation & Reactive Helpers

Trigger undo/redo directly with `commander.undo()` / `commander.redo()` or via the new v2.0.0 `BuildContext` helpers **`context.undo<C>()`** and **`context.redo<C>()`**:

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

You can also call `commander.undo()` / `commander.redo()` (or `undoSteps(n)` / `redoSteps(n)`) directly when you already hold the commander reference.

---

## 3. System Intent Dispatch (`dispatchSystem`)

Because v2.0.0 commanders are strictly typed to their feature intent `I` (e.g. `CanvasIntent`), built-in system intents (`UndoIntent`, `RedoIntent`, `ClearHistoryIntent`) are dispatched via **`dispatchSystem(...)`**:

```dart
final commander = context.commander<CanvasCommander>();

// Undo 1 step:
commander.dispatchSystem(const UndoIntent());

// Undo 3 steps at once:
commander.dispatchSystem(const UndoIntent(3));

// Redo 1 step:
commander.dispatchSystem(const RedoIntent());

// Clear history:
commander.dispatchSystem(const ClearHistoryIntent());
```

`UndoRedoMixin` automatically registers handlers for `UndoIntent`, `RedoIntent`, and `ClearHistoryIntent` during `onInit()` when `autoRegisterUndoRedoIntents` is `true` (the default).
