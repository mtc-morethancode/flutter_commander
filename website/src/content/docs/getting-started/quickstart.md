---
title: Overview & Quickstart
description: Get started with flutter_commander v2.2 in 3 minutes.
---

## Installation

Add `flutter_commander` to your dependencies, `commander_test` to your `dev_dependencies`, and optionally `custom_lint` + `commander_lint` for static analysis:

```bash
flutter pub add flutter_commander
flutter pub add --dev commander_test

# Optional: static analysis lint rules
flutter pub add --dev custom_lint commander_lint
```

Or manually in `pubspec.yaml`:

```yaml
dependencies:
  flutter_commander: ^2.2.0

dev_dependencies:
  commander_test: ^2.1.0
  # Optional: static analysis lint rules
  custom_lint: ^0.8.1
  commander_lint: ^2.2.0
```

---

## 3-Minute Quickstart

Here is the complete, strictly typed unidirectional MVI flow in a single self-contained snippet using **`Commander<I, S, E>`** and **`CommanderView<C, I, S, E>`**:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_commander/flutter_commander.dart';

// 1. Presentation State & One-Shot SideEffect
class CounterState {
  final int count;
  const CounterState([this.count = 0]);
}

sealed class CounterEffect {
  const CounterEffect();
}

class ShowToastEffect extends CounterEffect {
  final String message;
  const ShowToastEffect(this.message);
}

// 2. Strictly Typed Sealed Intent Hierarchy
sealed class CounterIntent extends CommandIntent {
  const CounterIntent();
}

class IncrementIntent extends CounterIntent {
  const IncrementIntent();
}

// 3. Commander Orchestrator (Inline DSL)
class CounterCommander
    extends Commander<CounterIntent, CounterState, CounterEffect> {
  CounterCommander() : super(const CounterState()) {
    on<IncrementIntent>((scope, intent) {
      scope.updateState((s) => CounterState(s.count + 1));
      if (state.count % 5 == 0) {
        scope.emitSideEffect(
          ShowToastEffect('Milestone reached: ${state.count}!'),
        );
      }
    });
  }
}

// 4. Reactive UI with CommanderView (Zero nested builders!)
class CounterPage extends CommanderView<CounterCommander, CounterIntent,
    CounterState, CounterEffect> {
  const CounterPage({super.key});

  @override
  void onEffect(BuildContext context, CounterEffect effect) {
    if (effect is ShowToastEffect) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(effect.message)));
    }
  }

  @override
  Widget build(BuildContext context, CounterState state) {
    return Scaffold(
      appBar: AppBar(title: const Text('Commander Counter')),
      body: Center(
        child: Text(
          'Count: ${state.count}',
          style: const TextStyle(fontSize: 32),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => dispatch(context, const IncrementIntent()),
        child: const Icon(Icons.add),
      ),
    );
  }
}

void main() {
  runApp(
    MaterialApp(
      home: CommanderScope<CounterCommander>(
        create: (_) => CounterCommander(),
        child: const CounterPage(),
      ),
    ),
  );
}
```

> **Tip:** For features without one-shot side effects, extend `SimpleCommander<I, S>` and pair it with `SimpleCommanderView<C, I, S>`. For `StatefulWidget` screens with local controllers (`TextEditingController`, `ScrollController`), mix in `CommanderViewMixin<W, C, I, S, E>`.
