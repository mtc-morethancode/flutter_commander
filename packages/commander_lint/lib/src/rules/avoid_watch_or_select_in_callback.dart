import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:analyzer/error/listener.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

import '../utils/commander_ast_utils.dart';

/// Flags reactive subscription calls (`context.watch<C>()`, `context.select(...)`,
/// `context.selectState(...)`, `CommanderScope.of<C>(context)` without
/// `listen: false`, `CommanderScope.select(...)`, and
/// `CommanderScope.selectState(...)`) inside UI event handler callbacks such as
/// `onPressed`, `onTap`, or `onChanged`.
///
/// Event handlers run outside `build()` where registering an `InheritedModel`
/// dependency causes runtime assertions or spurious rebuilds. Use
/// `context.commander<C>()` or `context.dispatch<C, I>(intent)` instead.
class AvoidWatchOrSelectInCallback extends DartLintRule {
  /// Creates the [AvoidWatchOrSelectInCallback] rule.
  const AvoidWatchOrSelectInCallback() : super(code: lintCode);

  /// Diagnostic metadata for this rule.
  static const LintCode lintCode = LintCode(
    name: 'avoid_watch_or_select_in_callback',
    problemMessage:
        'Avoid calling watch(), select(), selectState(), or listening '
        'CommanderScope.of() inside a UI event callback.',
    correctionMessage:
        'Use `context.commander<C>()`, `context.dispatch<C, I>(intent)`, or '
        '`CommanderScope.of<C>(context, listen: false)` inside event handlers.',
    errorSeverity: DiagnosticSeverity.WARNING,
  );

  /// Returns all offending reactive calls inside UI callbacks in [unit].
  static List<MethodInvocation> findViolations(CompilationUnit unit) {
    final visitor = _CallbackReactiveReadVisitor();
    unit.accept(visitor);
    return visitor.violations;
  }

  /// Returns `true` if [node] is a reactive Commander read invoked inside a UI
  /// event handler callback.
  static bool isViolation(MethodInvocation node) {
    final isReactiveRead = isCommanderWatchInvocation(node) ||
        isCommanderSelectInvocation(node) ||
        isCommanderScopeOfListeningInvocation(node);
    if (!isReactiveRead) {
      return false;
    }
    return isInsideUiEventCallback(node);
  }

  @override
  List<Fix> getFixes() => <Fix>[_ReplaceWatchWithCommander()];

  @override
  void run(
    CustomLintResolver resolver,
    DiagnosticReporter reporter,
    CustomLintContext context,
  ) {
    context.registry.addMethodInvocation((node) {
      if (isViolation(node)) {
        reporter.atNode(node, code);
      }
    });
  }
}

class _CallbackReactiveReadVisitor extends RecursiveAstVisitor<void> {
  final List<MethodInvocation> violations = <MethodInvocation>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (AvoidWatchOrSelectInCallback.isViolation(node)) {
      violations.add(node);
    }
    super.visitMethodInvocation(node);
  }
}

class _ReplaceWatchWithCommander extends DartFix {
  @override
  void run(
    CustomLintResolver resolver,
    ChangeReporter reporter,
    CustomLintContext context,
    Diagnostic analysisError,
    List<Diagnostic> others,
  ) {
    context.registry.addMethodInvocation((node) {
      if (node.offset != analysisError.offset ||
          node.length != analysisError.length) {
        return;
      }
      if (!isCommanderWatchInvocation(node)) {
        return;
      }

      final changeBuilder = reporter.createChangeBuilder(
        message: 'Replace watch() with commander()',
        priority: 30,
      );
      changeBuilder.addDartFileEdit((builder) {
        builder.addSimpleReplacement(
          SourceRange(node.methodName.offset, node.methodName.length),
          'commander',
        );
      });
    });
  }
}
