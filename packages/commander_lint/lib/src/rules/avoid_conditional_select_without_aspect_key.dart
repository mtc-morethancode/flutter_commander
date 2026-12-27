import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:analyzer/error/listener.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

import '../utils/commander_ast_utils.dart';

/// Flags `.select(...)` / `CommanderScope.select(...)` / `selectState(...)`
/// calls inside conditional branches or loops without an explicit `aspectKey:`.
///
/// Without `aspectKey:`, slot-based aspect tracking can shift between rebuilds
/// when branches change, causing stale or mismatched widget rebuilds.
class AvoidConditionalSelectWithoutAspectKey extends DartLintRule {
  /// Creates the [AvoidConditionalSelectWithoutAspectKey] rule.
  const AvoidConditionalSelectWithoutAspectKey() : super(code: lintCode);

  /// Diagnostic metadata for this rule.
  static const LintCode lintCode = LintCode(
    name: 'avoid_conditional_select_without_aspect_key',
    problemMessage:
        'Calling select() or selectState() inside a conditional or loop without '
        'an explicit `aspectKey` can shift slot-based rebuild tracking.',
    correctionMessage:
        'Pass a stable `aspectKey:` named argument (for example, '
        '`aspectKey: #itemCount`) or hoist the select() call outside the branch.',
    errorSeverity: DiagnosticSeverity.WARNING,
  );

  /// Returns all offending `select` / `selectState` invocations in [unit].
  static List<MethodInvocation> findViolations(CompilationUnit unit) {
    final visitor = _ConditionalSelectVisitor();
    unit.accept(visitor);
    return visitor.violations;
  }

  /// Returns `true` if [node] violates this rule.
  static bool isViolation(MethodInvocation node) {
    if (!isCommanderSelectInvocation(node)) {
      return false;
    }
    if (_hasNonNullAspectKey(node.argumentList)) {
      return false;
    }
    return isInsideConditionalOrLoop(node);
  }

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

bool _hasNonNullAspectKey(ArgumentList argumentList) {
  for (final arg in argumentList.arguments) {
    if (arg is NamedExpression && arg.name.label.name == 'aspectKey') {
      return arg.expression.unParenthesized is! NullLiteral;
    }
  }
  return false;
}

class _ConditionalSelectVisitor extends RecursiveAstVisitor<void> {
  final List<MethodInvocation> violations = <MethodInvocation>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (AvoidConditionalSelectWithoutAspectKey.isViolation(node)) {
      violations.add(node);
    }
    super.visitMethodInvocation(node);
  }
}
