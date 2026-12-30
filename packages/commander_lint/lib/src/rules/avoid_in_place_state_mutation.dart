import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:analyzer/error/listener.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

import '../utils/commander_ast_utils.dart';

/// Flags `updateState((s) { ... })` closures that mutate `s` (or `s.<field>`)
/// in place.
///
/// Mutating state or its nested collections in place corrupts `UndoRedoMixin`
/// history, breaks `select()` equality comparisons, and skips listener
/// notifications when `s` is returned directly.
class AvoidInPlaceStateMutation extends DartLintRule {
  /// Creates the [AvoidInPlaceStateMutation] rule.
  const AvoidInPlaceStateMutation() : super(code: lintCode);

  /// Diagnostic metadata for this rule.
  static const LintCode lintCode = LintCode(
    name: 'avoid_in_place_state_mutation',
    problemMessage:
        'Avoid mutating state or its fields in place inside updateState().',
    correctionMessage:
        'Create a new collection/copy (for example, `[...s.items, item]`) and '
        'return a new state via `s.copyWith(...)`.',
    errorSeverity: DiagnosticSeverity.WARNING,
  );

  /// Returns all offending `updateState(...)` invocations inside [unit].
  static List<MethodInvocation> findViolations(CompilationUnit unit) {
    final visitor = _UpdateStateVisitor();
    unit.accept(visitor);
    return visitor.violations;
  }

  /// Returns `true` if [node] is a `CommandScope.updateState` call that
  /// mutates its state parameter or nested fields in place.
  static bool isViolation(MethodInvocation node) {
    if (!isCommandScopeUpdateStateInvocation(node)) {
      return false;
    }
    if (node.argumentList.arguments.isEmpty) {
      return false;
    }
    final firstArg = node.argumentList.arguments.first;
    if (firstArg is! FunctionExpression) {
      return false;
    }
    final stateParamName = firstParameterName(firstArg.parameters);
    if (stateParamName == null || stateParamName == '_') {
      return false;
    }

    final body = firstArg.body;
    final analyzer = _InPlaceMutationAnalyzer(stateParamName);
    if (body is BlockFunctionBody) {
      body.block.accept(analyzer);
      return analyzer.mutatesStateInPlace;
    }
    if (body is ExpressionFunctionBody) {
      body.expression.accept(analyzer);
      return analyzer.mutatesStateInPlace;
    }
    return false;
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

class _UpdateStateVisitor extends RecursiveAstVisitor<void> {
  final List<MethodInvocation> violations = <MethodInvocation>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (AvoidInPlaceStateMutation.isViolation(node)) {
      violations.add(node);
    }
    super.visitMethodInvocation(node);
  }
}

class _InPlaceMutationAnalyzer extends RecursiveAstVisitor<void> {
  _InPlaceMutationAnalyzer(this.stateParamName);

  final String stateParamName;
  bool mutatesStateInPlace = false;

  bool _isStatePropertyOrIndexTarget(Expression expr) {
    final unwrapped = expr.unParenthesized;
    if (unwrapped is! PropertyAccess &&
        unwrapped is! PrefixedIdentifier &&
        unwrapped is! IndexExpression) {
      return false;
    }
    return rootIdentifierName(unwrapped) == stateParamName;
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Do not inspect nested closures inside the reducer body.
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (mutatesStateInPlace) return;
    if (_isStatePropertyOrIndexTarget(node.leftHandSide)) {
      mutatesStateInPlace = true;
      return;
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    if (mutatesStateInPlace) return;
    final op = node.operator.lexeme;
    if ((op == '++' || op == '--') &&
        _isStatePropertyOrIndexTarget(node.operand)) {
      mutatesStateInPlace = true;
      return;
    }
    super.visitPostfixExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    if (mutatesStateInPlace) return;
    final op = node.operator.lexeme;
    if ((op == '++' || op == '--') &&
        _isStatePropertyOrIndexTarget(node.operand)) {
      mutatesStateInPlace = true;
      return;
    }
    super.visitPrefixExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (mutatesStateInPlace) return;
    if (mutatingCollectionMethodNames.contains(node.methodName.name)) {
      final target = node.realTarget;
      if (rootIdentifierName(target) == stateParamName) {
        mutatesStateInPlace = true;
        return;
      }
    }
    super.visitMethodInvocation(node);
  }
}
