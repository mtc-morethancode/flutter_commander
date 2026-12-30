import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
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

/// Resolves [source] in an isolated temporary directory so element/type
/// resolution and `DartFix.testRun` execute against a real [ResolvedUnitResult].
Future<T> _withResolvedUnit<T>(
  String source,
  Future<T> Function(ResolvedUnitResult result) callback,
) async {
  final tempDir = await Directory.systemTemp.createTemp('commander_lint_test_');
  try {
    final file = File('${tempDir.path}/fixture.dart');
    await file.writeAsString(source);
    final resolved = await resolveFile(path: file.path);
    expect(
      resolved,
      isA<ResolvedUnitResult>(),
      reason: 'Fixture file must resolve cleanly',
    );
    return await callback(resolved as ResolvedUnitResult);
  } finally {
    await tempDir.delete(recursive: true);
  }
}

/// Applies text [edits] (as offset/length/replacement records) to [source].
String _applyEdits(
  String source,
  Iterable<({int offset, int length, String replacement})> edits,
) {
  final sorted = edits.toList()..sort((a, b) => b.offset.compareTo(a.offset));
  var updated = source;
  for (final edit in sorted) {
    updated = updated.replaceRange(
      edit.offset,
      edit.offset + edit.length,
      edit.replacement,
    );
  }
  return updated;
}

void main() {
  group('Plugin & LintCode metadata', () {
    test('exposes all 7 lint rules with valid metadata and quick fixes', () {
      final plugin = createPlugin();
      // ignore: invalid_use_of_internal_member
      final rules = plugin.getLintRules(CustomLintConfigs.empty);

      expect(rules, hasLength(7));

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
          'avoid_commander_creation_in_build',
          'avoid_watch_or_select_in_callback',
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
      expect(
        byName['avoid_commander_creation_in_build']!.code.errorSeverity,
        DiagnosticSeverity.WARNING,
      );
      expect(
        byName['avoid_watch_or_select_in_callback']!.code.errorSeverity,
        DiagnosticSeverity.WARNING,
      );

      expect(
        byName['prefer_sleep_in_restart_command']!.getFixes(),
        hasLength(1),
      );
      expect(
        byName['avoid_watch_or_select_in_callback']!.getFixes(),
        hasLength(1),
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

    test('flags this..dispatch() but allows otherCommander..dispatch()', () {
      final unit = _parse('''
class CounterCommander extends Commander<CounterIntent, CounterState, CounterEffect> {
  CounterCommander(OtherCommander other) : super(const CounterState()) {
    this..dispatch(const LoadIntent());
    this..dispatchSystem(const UndoIntent());
    other..dispatch(const SyncIntent());
    other..dispatch(const AIntent())..dispatchSystem(const BIntent());
    getOther()..dispatch(const CIntent());
    other.dispatch(const DIntent());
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
      expect((violations.single as MethodDeclaration).name.lexeme, 'execute');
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

    test(
        'does not suppress violation for unrelated listen/sleep/attach/forEach calls',
        () {
      for (final unrelatedCall in <String>[
        'myStream.listen((event) {});',
        'await other.sleep(const Duration(milliseconds: 50));',
        'other.attach(() {});',
        'await other.race(repo.search(intent.query));',
        'scope.state.items.forEach((item) {});',
        'final sleep = 42; print(sleep);',
      ]) {
        final unit = _parse('''
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(CommandScope<SearchState, SearchEffect> scope, SearchIntent intent) async {
    $unrelatedCall
    await repo.search(intent.query);
  }
}
''');
        final violations =
            RestartCommandMissingCancellation.findViolations(unit);
        expect(
          violations,
          hasLength(1),
          reason: 'Expected violation despite unrelated call: $unrelatedCall',
        );
      }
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
      'await fetchWithToken(scope.cancellationToken);',
      'await _load(scope, intent);',
      'await repo.search(intent.query, scope: scope);',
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

    test(
        'inspects inline on<I>(..., policy: ExecutionPolicy.restart) in Commander and SimpleCommander',
        () {
      final unit = _parse('''
class SearchCommander extends Commander<SearchIntent, SearchState, SearchEffect> {
  SearchCommander() : super(const SearchState()) {
    on<QueryIntent>(
      (scope, intent) async {
        myStream.listen((_) {});
        final results = await repo.search(intent.query);
        scope.updateState((s) => s.copyWith(results: results));
      },
      policy: ExecutionPolicy.restart,
    );
    on<SafeQueryIntent>(
      (scope, intent) async {
        final results = await scope.race(repo.search(intent.query));
        scope.updateState((s) => s.copyWith(results: results));
      },
      policy: ExecutionPolicy.restart,
    );
    on<HelperQueryIntent>(
      (scope, intent) async {
        await _load(scope, intent);
      },
      policy: ExecutionPolicy.restart,
    );
    on<SyncIntent>(
      (scope, intent) {
        scope.updateState((s) => s.copyWith(query: intent.query));
      },
      policy: ExecutionPolicy.restart,
    );
    on<DropIntent>(
      (scope, intent) async {
        await repo.submit();
      },
      policy: ExecutionPolicy.drop,
    );
  }
}

class FilterCommander extends SimpleCommander<FilterIntent, FilterState> {
  FilterCommander() : super(const FilterState()) {
    onSystem<ReloadIntent>(
      (ctx, intent) async {
        await repo.reload();
      },
      policy: ExecutionPolicy.restart,
    );
  }
}
''');
      final violations = RestartCommandMissingCancellation.findViolations(unit);
      expect(violations, hasLength(2));
      expect(
        violations.cast<MethodInvocation>().map((v) => v.methodName.name),
        orderedEquals(<String>['on', 'onSystem']),
      );
    });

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
    test('flags all mutating collection methods returning state or copyWith()',
        () {
      for (final mutation in <String>[
        's.items.add(item);',
        's.items.addAll(items);',
        's.items.remove(item);',
        's.items.removeAt(0);',
        's.items.removeLast();',
        's.items.removeRange(0, 1);',
        's.items.removeWhere((e) => e.done);',
        's.items.retainWhere((e) => !e.done);',
        's.items.clear();',
        's.items.sort();',
        's.items.shuffle();',
        's.items.insert(0, item);',
        's.items.insertAll(0, items);',
        's.items.replaceRange(0, 1, items);',
        's.items.fillRange(0, 1, item);',
        's.items.setAll(0, items);',
        's.items.setRange(0, 1, items);',
        "s.map.putIfAbsent('k', () => 1);",
        "s.map.update('k', (v) => v + 1);",
        's.map.updateAll((k, v) => v + 1);',
        's.map.addEntries(entries);',
        's.add(item);',
      ]) {
        final unitReturningSelf = _parse('''
void run() {
  scope.updateState((s) {
    $mutation
    return s;
  });
}
''');
        expect(
          AvoidInPlaceStateMutation.findViolations(unitReturningSelf),
          hasLength(1),
          reason: 'Expected flag (return s) for: $mutation',
        );

        final unitReturningCopyWith = _parse('''
void run() {
  scope.updateState((s) {
    $mutation
    return s.copyWith(count: s.count + 1);
  });
}
''');
        expect(
          AvoidInPlaceStateMutation.findViolations(unitReturningCopyWith),
          hasLength(1),
          reason: 'Expected flag (return s.copyWith) for: $mutation',
        );
      }
    });

    test(
        'flags direct property, index, compound, prefix, and postfix mutations',
        () {
      for (final mutation in <String>[
        "s.items[0] = 'x';",
        "s.map['k'] = v;",
        's.count++;',
        's.count--;',
        '++s.count;',
        '--s.count;',
        's.count += 1;',
        "s.name = 'y';",
        "s.nested.name = 'y';",
        "s.items[0].name = 'y';",
        "s.items..[0] = 'x';",
      ]) {
        final unit = _parse('''
void run() {
  scope.updateState((s) {
    $mutation
    return s.copyWith();
  });
}
''');
        expect(
          AvoidInPlaceStateMutation.findViolations(unit),
          hasLength(1),
          reason: 'Expected flag for direct mutation: $mutation',
        );
      }
    });

    test('flags cascaded in-place mutations in expression and block bodies',
        () {
      final unit = _parse('''
void run() {
  scope.updateState((s) => s..items.add(item));
  scope.updateState((s) => s..name = 'y');
  scope.updateState((s) => s.copyWith(items: s.items..add(item)));
  scope.updateState((s) {
    s.items..add(item);
    return s;
  });
}
''');
      final violations = AvoidInPlaceStateMutation.findViolations(unit);
      expect(violations, hasLength(4));
    });

    test('allows copying collections, local mutations, and reassigning param',
        () {
      final unit = _parse('''
void run() {
  scope.updateState((s) {
    final next = List.of(s.items)..add(item);
    return s.copyWith(items: next);
  });
  scope.updateState((s) {
    final next = Map.of(s.map)..['k'] = v;
    return s.copyWith(map: next);
  });
  scope.updateState((s) {
    final next = [...s.items];
    next[0] = item;
    next.removeWhere((e) => e.done);
    next.shuffle();
    return s.copyWith(items: next);
  });
  scope.updateState((s) {
    final sorted = s.items.toList()..sort();
    var count = s.count;
    count++;
    return s.copyWith(items: sorted, count: count);
  });
  scope.updateState((s) {
    s = s.copyWith(count: s.count + 1);
    return s;
  });
  scope.updateState((s) => s.copyWith(count: s.count + 1));
}
''');
      final violations = AvoidInPlaceStateMutation.findViolations(unit);
      expect(violations, isEmpty);
    });

    test(
        'resolved AST ignores unrelated updateState() and flags CommandScope/TestCommandScope',
        () async {
      const source = '''
class MyState {
  MyState(this.items);
  final List<int> items;
  MyState copyWith({List<int>? items}) => MyState(items ?? this.items);
}

class CommandScope<S, E> {
  void updateState(S Function(S) reducer) {}
}

class TestCommandScope<S, E> {
  void updateState(S Function(S) reducer) {}
}

class CustomScope<S, E> extends CommandScope<S, E> {}

class UnrelatedWidgetController {
  void updateState(MyState Function(MyState) reducer) {}
}

void testAll(
  CommandScope<MyState, void> scope,
  TestCommandScope<MyState, void> testScope,
  CustomScope<MyState, void> customScope,
  UnrelatedWidgetController unrelated,
) {
  scope.updateState((s) {
    s.items.add(1);
    return s.copyWith();
  });
  testScope.updateState((s) {
    s.items[0] = 2;
    return s;
  });
  customScope.updateState((s) {
    s.items.shuffle();
    return s.copyWith();
  });
  unrelated.updateState((s) {
    s.items.add(3);
    return s;
  });
}
''';
      await _withResolvedUnit(source, (resolved) async {
        const rule = AvoidInPlaceStateMutation();
        // ignore: invalid_use_of_visible_for_testing_member
        final errors = await rule.testRun(resolved);
        expect(errors, hasLength(3));
      });
    });
  });

  group('prefer_sleep_in_restart_command', () {
    test('flags Future.delayed() inside restart Command and inline on<I>', () {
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

class SearchCommander extends Commander<SearchIntent, SearchState, SearchEffect> {
  SearchCommander() : super(const SearchState()) {
    on<QueryIntent>(
      (scope, intent) async {
        await Future.delayed(const Duration(milliseconds: 150));
      },
      policy: ExecutionPolicy.restart,
    );
  }
}
''');
      final violations = PreferSleepInRestartCommand.findViolations(unit);
      expect(violations, hasLength(2));
    });

    test(
        'allows scope.sleep() and Future.delayed() in non-restart Command / inline on<I>',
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

class OrderCommander extends Commander<OrderIntent, OrderState, OrderEffect> {
  OrderCommander() : super(const OrderState()) {
    on<RetryIntent>(
      (scope, intent) async {
        await Future.delayed(const Duration(milliseconds: 300));
      },
      policy: ExecutionPolicy.drop,
    );
  }
}
''');
      final violations = PreferSleepInRestartCommand.findViolations(unit);
      expect(violations, isEmpty);
    });

    test('quick fix replaces single-arg Future.delayed with <scope>.sleep',
        () async {
      const source = '''
enum ExecutionPolicy { restart, drop }
abstract class Command<I, S, E> {
  ExecutionPolicy get policy;
  Future<void> execute(CommandScope<S, E> scope, I intent);
}
class CommandScope<S, E> {
  Future<void> sleep(Duration d) async {}
}
abstract class Commander<I, S, E> {
  void on<T>(
    Future<void> Function(CommandScope<S, E> scope, T intent) handler, {
    ExecutionPolicy policy = ExecutionPolicy.drop,
  }) {}
}

class SearchCommand extends Command<String, int, void> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(CommandScope<int, void> scope, String intent) async {
    await Future.delayed(const Duration(milliseconds: 300));
  }
}

class InlineCommander extends Commander<String, int, void> {
  InlineCommander() {
    on<String>(
      (ctx, intent) async {
        await Future.delayed(const Duration(milliseconds: 200));
      },
      policy: ExecutionPolicy.restart,
    );
  }
}

class TwoArgCommand extends Command<String, int, void> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(CommandScope<int, void> scope, String intent) async {
    await Future.delayed(const Duration(milliseconds: 100), () => 42);
  }
}
''';
      await _withResolvedUnit(source, (resolved) async {
        const rule = PreferSleepInRestartCommand();
        // ignore: invalid_use_of_visible_for_testing_member
        final errors = await rule.testRun(resolved);
        expect(errors, hasLength(3));

        final fix = rule.getFixes().single as DartFix;

        // 1. Command.execute -> scope.sleep
        // ignore: invalid_use_of_visible_for_testing_member
        final changes0 = await fix.testRun(resolved, errors[0], errors);
        expect(changes0, hasLength(1));
        expect(
          _applyEdits(source, [
            for (final fileEdit in changes0.single.change.edits)
              for (final edit in fileEdit.edits)
                (
                  offset: edit.offset,
                  length: edit.length,
                  replacement: edit.replacement,
                ),
          ]),
          contains('await scope.sleep(const Duration(milliseconds: 300));'),
        );

        // 2. Inline on<I> with custom param `ctx` -> ctx.sleep
        // ignore: invalid_use_of_visible_for_testing_member
        final changes1 = await fix.testRun(resolved, errors[1], errors);
        expect(changes1, hasLength(1));
        expect(
          _applyEdits(source, [
            for (final fileEdit in changes1.single.change.edits)
              for (final edit in fileEdit.edits)
                (
                  offset: edit.offset,
                  length: edit.length,
                  replacement: edit.replacement,
                ),
          ]),
          contains('await ctx.sleep(const Duration(milliseconds: 200));'),
        );

        // 3. Two-arg Future.delayed(duration, computation) -> no auto-fix
        // ignore: invalid_use_of_visible_for_testing_member
        final changes2 = await fix.testRun(resolved, errors[2], errors);
        expect(changes2, isEmpty);
      });
    });
  });

  group('avoid_commander_creation_in_build', () {
    test('flags Commander creation directly inside build() and .value scopes',
        () {
      final unit = _parse('''
class BadScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = CounterCommander();
    final named = FilterCommander.initial();
    return Column(
      children: [
        CommanderScope.value(
          value: OrderCommander(),
          child: const SizedBox(),
        ),
        MultiCommanderScope(
          scopes: [
            CommanderProvider.value(value: CartCommander()),
          ],
          child: const SizedBox(),
        ),
      ],
    );
  }
}
''');
      final violations = AvoidCommanderCreationInBuild.findViolations(unit);
      expect(violations, hasLength(4));
    });

    test(
        'allows create: callbacks, route builders with create:, initState(), and existing values',
        () {
      final unit = _parse('''
class GoodScreen extends StatefulWidget {
  @override
  State<GoodScreen> createState() => _GoodScreenState();
}

class _GoodScreenState extends State<GoodScreen> {
  late final CounterCommander _commander;

  @override
  void initState() {
    super.initState();
    _commander = CounterCommander();
  }

  @override
  Widget build(BuildContext context) {
    final existing = context.commander<AuthCommander>();
    return MultiCommanderScope(
      scopes: [
        CommanderProvider<AuthCommander>(create: (_) => AuthCommander()),
        CommanderProvider<CartCommander>(
          create: (ctx) {
            return CartCommander(ctx.commander<AuthCommander>());
          },
        ),
      ],
      child: CommanderScope.value(
        value: _commander,
        child: ElevatedButton(
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => CommanderScope<DetailCommander>(
                  create: (_) => DetailCommander(),
                  child: const DetailPage(),
                ),
              ),
            );
          },
          child: Text(existing.toString()),
        ),
      ),
    );
  }
}

class RequestBuilder {
  Request build() => Request(CounterCommander());
}
''');
      final violations = AvoidCommanderCreationInBuild.findViolations(unit);
      expect(violations, isEmpty);
    });

    test('resolved AST checks actual Commander inheritance hierarchy',
        () async {
      const source = '''
class BuildContext {}
class Widget {}
abstract class Commander<I, S, E> {}
abstract class SimpleCommander<I, S> extends Commander<I, S, Never> {}

class CartStore extends SimpleCommander<String, int> {}
class FakeCommander {}

class CommanderScope<C> extends Widget {
  CommanderScope({required C Function(BuildContext) create, required Widget child});
  CommanderScope.value({required C value, required Widget child});
}

class MyScreen {
  Widget build(BuildContext context) {
    final ok = FakeCommander();
    final bad = CartStore();
    return CommanderScope<CartStore>(
      create: (_) => CartStore(),
      child: CommanderScope<CartStore>.value(
        value: CartStore(),
        child: Widget(),
      ),
    );
  }
}
''';
      await _withResolvedUnit(source, (resolved) async {
        const rule = AvoidCommanderCreationInBuild();
        // ignore: invalid_use_of_visible_for_testing_member
        final errors = await rule.testRun(resolved);
        // Flags `final bad = CartStore()` and `value: CartStore()`,
        // ignores `FakeCommander()` and `create: (_) => CartStore()`.
        expect(errors, hasLength(2));
      });
    });
  });

  group('avoid_watch_or_select_in_callback', () {
    test('flags watch/select/selectState/of inside UI event callbacks', () {
      final unit = _parse('''
Widget build(BuildContext context) {
  return Column(
    children: [
      ElevatedButton(
        onPressed: () {
          context.watch<OrderCommander>().dispatch(const SubmitIntent());
        },
        child: const Text('Submit'),
      ),
      GestureDetector(
        onTap: () {
          final count = context.select((CartCommander c) => c.state.count);
        },
        onDoubleTap: () {
          final x = context.selectState<CartCommander, CartState, int>((s) => s.count);
        },
        onLongPress: () {
          final c = CommanderScope.of<CartCommander>(context);
        },
      ),
      TextField(
        onChanged: (v) {
          final c = CommanderScope.of<CartCommander>(context, listen: true);
        },
        onSubmitted: (v) {
          final x = CommanderScope.select<CartCommander, int>(context, (c) => c.state.count);
        },
        onEditingComplete: () {
          final x = CommanderScope.selectState<CartCommander, CartState, int>(context, (s) => s.count);
        },
      ),
      RefreshIndicator(
        onRefresh: () async {
          context.watch<FeedCommander>().dispatch(const RefreshIntent());
        },
        child: const SizedBox(),
      ),
      Dismissible(
        onDismissed: (_) {
          context.watch<ListCommander>();
        },
        child: const SizedBox(),
      ),
      ChoiceChip(
        onSelected: (_) {
          context.watch<FilterCommander>();
        },
      ),
      InkWell(
        onHover: (_) {
          context.watch<HoverCommander>();
        },
        onFocusChange: (_) {
          context.watch<FocusCommander>();
        },
      ),
      TextFormField(
        onSaved: (_) {
          context.watch<FormCommander>();
        },
      ),
    ],
  );
}
''');
      final violations = AvoidWatchOrSelectInCallback.findViolations(unit);
      expect(violations, hasLength(13));
    });

    test(
        'allows commander(), dispatch(), listen: false, build(), and nested dialog builders',
        () {
      final unit = _parse('''
Widget build(BuildContext context) {
  final watched = context.watch<OrderCommander>();
  final selected = context.select((OrderCommander c) => c.state.total);
  return Column(
    children: [
      Builder(
        builder: (ctx) {
          final inner = ctx.watch<OrderCommander>();
          return Text(inner.toString());
        },
      ),
      ElevatedButton(
        onPressed: () {
          context.commander<OrderCommander>().dispatch(const SubmitIntent());
          context.dispatch<OrderCommander, OrderIntent>(const SubmitIntent());
          CommanderScope.of<OrderCommander>(context, listen: false);
          query.select((row) => row.id);
          Theme.of(context);
          showDialog(
            context: context,
            builder: (dialogContext) {
              final title = dialogContext.watch<OrderCommander>().state.title;
              return Text(title);
            },
          );
        },
        child: Text('\$watched \$selected'),
      ),
    ],
  );
}
''');
      final violations = AvoidWatchOrSelectInCallback.findViolations(unit);
      expect(violations, isEmpty);
    });

    test('quick fix replaces context.watch<C>() with context.commander<C>()',
        () async {
      const source = '''
class BuildContext {}
abstract class Commander<I, S, E> {
  void dispatch(I intent) {}
}
class OrderCommander extends Commander<String, int, void> {}

class CommanderScope {
  static C of<C>(BuildContext context, {bool listen = false}) => throw '';
  static R select<C, R>(BuildContext context, R Function(C) selector) => throw '';
}

extension CommanderBuildContextX on BuildContext {
  C watch<C extends Commander<dynamic, dynamic, dynamic>>() => throw '';
  C commander<C extends Commander<dynamic, dynamic, dynamic>>() => throw '';
  R select<C extends Commander<dynamic, dynamic, dynamic>, R>(
    R Function(C) selector,
  ) => throw '';
}

void button({void Function()? onPressed, void Function()? onTap}) {}

void build(BuildContext context) {
  button(
    onPressed: () {
      context.watch<OrderCommander>().dispatch('submit');
    },
    onTap: () {
      context.select((OrderCommander c) => c.hashCode);
    },
  );
}
''';
      await _withResolvedUnit(source, (resolved) async {
        const rule = AvoidWatchOrSelectInCallback();
        // ignore: invalid_use_of_visible_for_testing_member
        final errors = await rule.testRun(resolved);
        expect(errors, hasLength(2));

        final fix = rule.getFixes().single as DartFix;

        // 1. context.watch<OrderCommander>() -> context.commander<OrderCommander>()
        // ignore: invalid_use_of_visible_for_testing_member
        final changes0 = await fix.testRun(resolved, errors[0], errors);
        expect(changes0, hasLength(1));
        expect(
          _applyEdits(source, [
            for (final fileEdit in changes0.single.change.edits)
              for (final edit in fileEdit.edits)
                (
                  offset: edit.offset,
                  length: edit.length,
                  replacement: edit.replacement,
                ),
          ]),
          contains("context.commander<OrderCommander>().dispatch('submit');"),
        );

        // 2. context.select(...) -> no watch->commander fix emitted
        // ignore: invalid_use_of_visible_for_testing_member
        final changes1 = await fix.testRun(resolved, errors[1], errors);
        expect(changes1, isEmpty);
      });
    });
  });
}
