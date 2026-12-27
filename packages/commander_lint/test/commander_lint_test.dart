import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:commander_lint/commander_lint.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';
import 'package:test/test.dart';

CompilationUnit _parse(String source) {
  final result = parseString(content: source);
  expect(result.errors, isEmpty, reason: 'Fixture source must parse cleanly');
  return result.unit;
}

void main() {
  group('Plugin & LintCode metadata', () {
    test('exposes all 5 lint rules with valid metadata', () {
      final plugin = createPlugin();
      // ignore: invalid_use_of_internal_member
      final rules = plugin.getLintRules(CustomLintConfigs.empty);

      expect(rules, hasLength(5));

      final byName = <String, LintRule>{
        for (final rule in rules) rule.code.name: rule,
      };

      expect(
        byName.keys,
        containsAll(<String>[
          'avoid_dispatch_in_commander_constructor',
          'restart_command_missing_cancellation',
          'avoid_conditional_select_without_aspect_key',
          'avoid_in_place_state_mutation',
          'prefer_sleep_in_restart_command',
        ]),
      );

      expect(
        byName['avoid_dispatch_in_commander_constructor']!.code.errorSeverity,
        DiagnosticSeverity.WARNING,
      );
      expect(
        byName['restart_command_missing_cancellation']!.code.errorSeverity,
        DiagnosticSeverity.WARNING,
      );
      expect(
        byName['avoid_conditional_select_without_aspect_key']!
            .code
            .errorSeverity,
        DiagnosticSeverity.WARNING,
      );
      expect(
        byName['avoid_in_place_state_mutation']!.code.errorSeverity,
        DiagnosticSeverity.WARNING,
      );
      expect(
        byName['prefer_sleep_in_restart_command']!.code.errorSeverity,
        DiagnosticSeverity.INFO,
      );

      for (final rule in rules) {
        expect(rule.code.problemMessage, isNotEmpty);
        expect(rule.code.correctionMessage, isNotEmpty);
        expect(rule.enabledByDefault, isTrue);
      }
    });
  });

  group('avoid_dispatch_in_commander_constructor', () {
    test('flags dispatch() and dispatchSystem() in Commander constructor', () {
      final unit = _parse('''
class CounterCommander extends Commander<CounterIntent, CounterState, CounterEffect> {
  CounterCommander() : super(const CounterState()) {
    dispatch(const LoadIntent());
    this.dispatchSystem(const UndoIntent());
  }
}
''');
      final violations =
          AvoidDispatchInCommanderConstructor.findViolations(unit);
      expect(violations, hasLength(2));
      expect(
        violations.map((v) => v.methodName.name),
        orderedEquals(<String>['dispatch', 'dispatchSystem']),
      );
    });

    test('flags dispatch() in SimpleCommander constructor', () {
      final unit = _parse('''
class FilterCommander extends SimpleCommander<FilterIntent, FilterState> {
  FilterCommander() : super(const FilterState()) {
    dispatch(const InitIntent());
  }
}
''');
      final violations =
          AvoidDispatchInCommanderConstructor.findViolations(unit);
      expect(violations, hasLength(1));
    });

    test('allows dispatch() in onInit() and inside on<I>() callbacks', () {
      final unit = _parse('''
class CounterCommander extends Commander<CounterIntent, CounterState, CounterEffect> {
  CounterCommander() : super(const CounterState()) {
    on<RefreshIntent>((scope, intent) {
      scope.dispatch(const LoadIntent());
    });
    listenTo(other, (state) {
      dispatch(const SyncIntent());
    });
  }

  @override
  void onInit() {
    dispatch(const LoadIntent());
    dispatchSystem(const UndoIntent());
  }
}
''');
      final violations =
          AvoidDispatchInCommanderConstructor.findViolations(unit);
      expect(violations, isEmpty);
    });

    test('ignores non-Commander classes calling dispatch()', () {
      final unit = _parse('''
class PlainController {
  PlainController() {
    dispatch('event');
  }
  void dispatch(String event) {}
}
''');
      final violations =
          AvoidDispatchInCommanderConstructor.findViolations(unit);
      expect(violations, isEmpty);
    });
  });

  group('restart_command_missing_cancellation', () {
    test('flags async restart Command without cancellation helpers', () {
      final unit = _parse('''
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(CommandScope<SearchState, SearchEffect> scope, SearchIntent intent) async {
    final results = await repo.search(intent.query);
    scope.updateState((s) => s.copyWith(results: results));
  }
}
''');
      final violations = RestartCommandMissingCancellation.findViolations(unit);
      expect(violations, hasLength(1));
      expect(violations.single.name.lexeme, 'execute');
    });

    test('flags block-bodied policy getter returning ExecutionPolicy.restart',
        () {
      final unit = _parse('''
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy {
    return ExecutionPolicy.restart;
  }

  @override
  Future<void> execute(CommandScope<SearchState, SearchEffect> scope, SearchIntent intent) async {
    await repo.search(intent.query);
  }
}
''');
      final violations = RestartCommandMissingCancellation.findViolations(unit);
      expect(violations, hasLength(1));
    });

    for (final helperCall in <String>[
      'if (scope.isCancelled) return;',
      'scope.throwIfCancelled();',
      'await scope.race(repo.search(intent.query));',
      'await scope.runCancellable(() => repo.search(intent.query));',
      'await scope.sleep(const Duration(milliseconds: 50));',
      'scope.listen(stream, onData: (_) {});',
      'await scope.forEach(stream, onData: (_) {});',
      'final dispose = scope.attach(() {}); dispose();',
      'final token = scope.cancellationToken;',
    ]) {
      test('allows restart Command using cancellation helper: $helperCall', () {
        final unit = _parse('''
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(CommandScope<SearchState, SearchEffect> scope, SearchIntent intent) async {
    $helperCall
  }
}
''');
        final violations =
            RestartCommandMissingCancellation.findViolations(unit);
        expect(violations, isEmpty);
      });
    }

    test('ignores non-restart or synchronous Commands', () {
      final unit = _parse('''
class SubmitCommand extends Command<SubmitIntent, OrderState, OrderEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.drop;

  @override
  Future<void> execute(CommandScope<OrderState, OrderEffect> scope, SubmitIntent intent) async {
    await repo.submit();
  }
}

class SyncRestartCommand extends Command<ResetIntent, OrderState, OrderEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  void execute(CommandScope<OrderState, OrderEffect> scope, ResetIntent intent) {
    scope.updateState((s) => OrderState.initial());
  }
}
''');
      final violations = RestartCommandMissingCancellation.findViolations(unit);
      expect(violations, isEmpty);
    });

    test('does not suppress violation for variable named after a helper', () {
      final unit = _parse('''
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(CommandScope<SearchState, SearchEffect> scope, SearchIntent intent) async {
    final sleep = 42;
    await repo.search(intent.query);
  }
}
''');
      final violations = RestartCommandMissingCancellation.findViolations(unit);
      expect(violations, hasLength(1));
    });
  });

  group('avoid_conditional_select_without_aspect_key', () {
    test('flags select() / selectState() in conditional and loop constructs',
        () {
      final unit = _parse('''
Widget build(BuildContext context) {
  if (showHeader) {
    final title = context.select((AppCommander c) => c.state.title);
  }
  final badge = hasBadge
      ? CommanderScope.select<CartCommander, int>(context, (c) => c.state.count)
      : 0;
  switch (tab) {
    case 0:
      final a = context.selectState<AppCommander, AppState, String>((s) => s.a);
      break;
  }
  final label = switch (tab) {
    0 => CommanderScope.selectState<AppCommander, AppState, String>(context, (s) => s.a),
    _ => '',
  };
  for (var i = 0; i < 3; i++) {
    final item = context.select((ListCommander c) => c.state.items[i]);
  }
  while (ready) {
    final x = context.select((AppCommander c) => c.state.x);
    break;
  }
  return const SizedBox.shrink();
}
''');
      final violations =
          AvoidConditionalSelectWithoutAspectKey.findViolations(unit);
      expect(violations, hasLength(6));
    });

    test('allows explicit non-null aspectKey in conditionals', () {
      final unit = _parse('''
Widget build(BuildContext context) {
  if (showHeader) {
    final title = context.select(
      (AppCommander c) => c.state.title,
      aspectKey: #title,
    );
  }
  final badge = hasBadge
      ? CommanderScope.select<CartCommander, int>(
          context,
          (c) => c.state.count,
          aspectKey: 'cart_count',
        )
      : 0;
  return const SizedBox.shrink();
}
''');
      final violations =
          AvoidConditionalSelectWithoutAspectKey.findViolations(unit);
      expect(violations, isEmpty);
    });

    test('flags explicit aspectKey: null inside conditional', () {
      final unit = _parse('''
Widget build(BuildContext context) {
  if (showHeader) {
    final title = context.select(
      (AppCommander c) => c.state.title,
      aspectKey: null,
    );
  }
  return const SizedBox.shrink();
}
''');
      final violations =
          AvoidConditionalSelectWithoutAspectKey.findViolations(unit);
      expect(violations, hasLength(1));
    });

    test('allows unconditional select() and nested Builder callbacks', () {
      final unit = _parse('''
Widget build(BuildContext context) {
  final show = context.select((AppCommander c) => c.state.show);
  final pick = context.select((AppCommander c) => show ? c.state.a : c.state.b);
  if (show) {
    return Builder(
      builder: (context) {
        final nested = context.select((AppCommander c) => c.state.nested);
        return Text(nested);
      },
    );
  }
  return Text(pick);
}
''');
      final violations =
          AvoidConditionalSelectWithoutAspectKey.findViolations(unit);
      expect(violations, isEmpty);
    });

    test('ignores unrelated receiver select() calls', () {
      final unit = _parse('''
void queryData() {
  if (active) {
    final rows = query.select((row) => row.id);
  }
}
''');
      final violations =
          AvoidConditionalSelectWithoutAspectKey.findViolations(unit);
      expect(violations, isEmpty);
    });
  });

  group('avoid_in_place_state_mutation', () {
    test('flags mutating methods on state field followed by returning state',
        () {
      for (final mutation in <String>[
        's.items.add(item);',
        's.items.addAll(items);',
        's.items.remove(item);',
        's.items.removeAt(0);',
        's.items.removeWhere((e) => e.done);',
        's.items.clear();',
        's.items.sort();',
        's.items.insert(0, item);',
        's.items.insertAll(0, items);',
        's.items.replaceRange(0, 1, items);',
        's.add(item);',
      ]) {
        final unit = _parse('''
void run() {
  scope.updateState((s) {
    $mutation
    return s;
  });
}
''');
        final violations = AvoidInPlaceStateMutation.findViolations(unit);
        expect(
          violations,
          hasLength(1),
          reason: 'Expected flag for: $mutation',
        );
      }
    });

    test('flags cascaded in-place mutation returning state', () {
      final unit = _parse('''
void run() {
  scope.updateState((s) => s..items.add(item));
  scope.updateState((s) {
    s.items..add(item);
    return s;
  });
}
''');
      final violations = AvoidInPlaceStateMutation.findViolations(unit);
      expect(violations, hasLength(2));
    });

    test('allows copying collection and returning copyWith()', () {
      final unit = _parse('''
void run() {
  scope.updateState((s) {
    final next = List.of(s.items)..add(item);
    return s.copyWith(items: next);
  });
  scope.updateState((s) {
    final next = [...s.items];
    next.removeWhere((e) => e.done);
    return s.copyWith(items: next);
  });
  scope.updateState((s) => s.copyWith(count: s.count + 1));
}
''');
      final violations = AvoidInPlaceStateMutation.findViolations(unit);
      expect(violations, isEmpty);
    });
  });

  group('prefer_sleep_in_restart_command', () {
    test('flags Future.delayed() inside restart Command execute()', () {
      final unit = _parse('''
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(CommandScope<SearchState, SearchEffect> scope, SearchIntent intent) async {
    await Future.delayed(const Duration(milliseconds: 300));
    await scope.race(repo.search(intent.query));
  }
}
''');
      final violations = PreferSleepInRestartCommand.findViolations(unit);
      expect(violations, hasLength(1));
    });

    test('allows scope.sleep() and Future.delayed() in non-restart Command',
        () {
      final unit = _parse('''
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(CommandScope<SearchState, SearchEffect> scope, SearchIntent intent) async {
    await scope.sleep(const Duration(milliseconds: 300));
  }
}

class RetryCommand extends Command<RetryIntent, OrderState, OrderEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.drop;

  @override
  Future<void> execute(CommandScope<OrderState, OrderEffect> scope, RetryIntent intent) async {
    await Future.delayed(const Duration(milliseconds: 300));
  }
}
''');
      final violations = PreferSleepInRestartCommand.findViolations(unit);
      expect(violations, isEmpty);
    });
  });
}
