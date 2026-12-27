import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:analyzer/error/listener.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

import '../utils/commander_ast_utils.dart';

/// Flags `updateState((s) { ... })` closures that mutate `s` (or `s.<field>`)
/// in place and return `s` directly.
///
/// Returning the same state instance causes `identical(oldState, newState)` to
/// be `true`, skipping listener notifications and breaking Undo/Redo history.
class AvoidInPlaceStateMutation extends DartLintRule {
  /// Creates the [AvoidInPlaceStateMutation] rule.
  const AvoidInPlaceStateMutation() : super(code: lintCode);

  /// Diagnostic metadata for this rule.
  static const LintCode lintCode = LintCode(
    name: 'avoid_in_place_state_mutation',
    problemMessage:
        'Avoid mutating state in place and returning the same instance inside updateState().',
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

  /// Returns `true` if [node] is an `updateState` call that mutates its state
  /// parameter in place and returns that parameter directly.
  static bool isViolation(MethodInvocation node) {
    if (node.methodName.name != 'updateState') {
      return false;
    }
    if (node.argumentList.arguments.isEmpty) {
      return false;
    }
    final firstArg = node.argumentList.arguments.first;
    if (firstArg is! FunctionExpression) {
      return false;
    }
    final params = firstArg.parameters?.parameters;
    if (params == null || params.isEmpty) {
      return false;
    }
    final stateParamName = params.first.name?.lexeme;
    if (stateParamName == null) {
      return false;
    }

    final body = firstArg.body;
    if (body is BlockFunctionBody) {
      final analyzer = _MutationAndReturnAnalyzer(stateParamName);
      body.block.accept(analyzer);
      return analyzer.mutatesStateInPlace && analyzer.returnsStateDirectly;
    }
    if (body is ExpressionFunctionBody) {
      final expr = body.expression.unParenthesized;
      if (expr is CascadeExpression &&
          rootIdentifierName(expr.target) == stateParamName) {
        final analyzer = _MutationAndReturnAnalyzer(stateParamName);
        expr.accept(analyzer);
        return analyzer.mutatesStateInPlace;
      }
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

class _MutationAndReturnAnalyzer extends RecursiveAstVisitor<void> {
  _MutationAndReturnAnalyzer(this.stateParamName);

  final String stateParamName;
  bool mutatesStateInPlace = false;
  bool returnsStateDirectly = false;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Do not inspect nested closures inside the reducer body.
  }

  @override
  void visitReturnStatement(ReturnStatement node) {
    final expr = node.expression?.unParenthesized;
    if (expr is SimpleIdentifier && expr.name == stateParamName) {
      returnsStateDirectly = true;
    }
    super.visitReturnStatement(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (mutatingCollectionMethodNames.contains(node.methodName.name)) {
      final target = _effectiveTarget(node);
      if (rootIdentifierName(target) == stateParamName) {
        mutatesStateInPlace = true;
      }
    }
    super.visitMethodInvocation(node);
  }

  Expression? _effectiveTarget(MethodInvocation node) {
    if (node.isCascaded) {
      final parent = node.parent;
      if (parent is CascadeExpression) {
        return parent.target;
      }
    }
    return node.target;
  }
}
