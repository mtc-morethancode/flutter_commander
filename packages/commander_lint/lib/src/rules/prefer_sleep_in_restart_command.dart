import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:analyzer/error/listener.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

import '../utils/commander_ast_utils.dart';

/// Flags `Future.delayed(...)` calls inside `execute()` of a `Command` with
/// `ExecutionPolicy.restart`, recommending `scope.sleep(...)` instead.
class PreferSleepInRestartCommand extends DartLintRule {
  /// Creates the [PreferSleepInRestartCommand] rule.
  const PreferSleepInRestartCommand() : super(code: lintCode);

  /// Diagnostic metadata for this rule.
  static const LintCode lintCode = LintCode(
    name: 'prefer_sleep_in_restart_command',
    problemMessage: 'Prefer scope.sleep() over Future.delayed() inside an '
        'ExecutionPolicy.restart command.',
    correctionMessage:
        'Replace Future.delayed(...) with `await scope.sleep(...)` so restarts '
        'cancel immediately without leaking timers.',
    errorSeverity: DiagnosticSeverity.INFO,
  );

  /// Returns all offending `Future.delayed(...)` AST nodes inside [unit].
  static List<AstNode> findViolations(CompilationUnit unit) {
    final violations = <AstNode>[];
    for (final declaration in unit.declarations) {
      if (declaration is ClassDeclaration) {
        violations.addAll(findViolationsInClass(declaration));
      }
    }
    return violations;
  }

  /// Returns all offending `Future.delayed(...)` AST nodes inside `execute()`
  /// of [node].
  static List<AstNode> findViolationsInClass(ClassDeclaration node) {
    if (!isCommandClass(node) || !hasRestartExecutionPolicy(node)) {
      return const <AstNode>[];
    }
    final execute = findExecuteMethod(node);
    if (execute == null) {
      return const <AstNode>[];
    }
    final visitor = _FutureDelayedVisitor();
    execute.body.accept(visitor);
    return visitor.violations;
  }

  @override
  void run(
    CustomLintResolver resolver,
    DiagnosticReporter reporter,
    CustomLintContext context,
  ) {
    context.registry.addClassDeclaration((node) {
      for (final violation in findViolationsInClass(node)) {
        reporter.atNode(violation, code);
      }
    });
  }
}

class _FutureDelayedVisitor extends RecursiveAstVisitor<void> {
  final List<AstNode> violations = <AstNode>[];

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (isFutureDelayedCall(node)) {
      violations.add(node);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (isFutureDelayedCall(node)) {
      violations.add(node);
    }
    super.visitMethodInvocation(node);
  }
}
