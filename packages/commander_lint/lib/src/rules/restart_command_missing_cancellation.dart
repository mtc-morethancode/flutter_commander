import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:analyzer/error/listener.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

import '../utils/commander_ast_utils.dart';

/// Flags async `Command` classes and inline `on<I>(..., policy: ExecutionPolicy.restart)`
/// handlers with `ExecutionPolicy.restart` whose body never references a
/// cancellation helper on `scope` (or passes `scope` / `scope.cancellationToken`
/// to a helper).
class RestartCommandMissingCancellation extends DartLintRule {
  /// Creates the [RestartCommandMissingCancellation] rule.
  const RestartCommandMissingCancellation() : super(code: lintCode);

  /// Diagnostic metadata for this rule.
  static const LintCode lintCode = LintCode(
    name: 'restart_command_missing_cancellation',
    problemMessage:
        'Async Command with ExecutionPolicy.restart does not reference any cancellation helper on scope.',
    correctionMessage:
        'Use a CommandScope cancellation helper such as scope.race(), '
        'scope.runCancellable(), scope.sleep(), scope.throwIfCancelled(), '
        'scope.isCancelled, scope.listen(), scope.forEach(), scope.attach(), '
        'or scope.cancellationToken.',
    errorSeverity: DiagnosticSeverity.WARNING,
  );

  /// Returns all offending `execute` methods and inline `on<I>` restart
  /// registrations inside [unit].
  static List<AstNode> findViolations(CompilationUnit unit) {
    final violations = <AstNode>[];
    for (final declaration in unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      violations.addAll(findViolationsInClass(declaration));
    }
    return violations;
  }

  /// Returns all offending `execute` methods (for `Command` classes) or inline
  /// `on<I>` invocations (for `Commander` classes) inside [node].
  static List<AstNode> findViolationsInClass(ClassDeclaration node) {
    final violations = <AstNode>[];

    final executeViolation = findViolationInClass(node);
    if (executeViolation != null) {
      violations.add(executeViolation);
    }

    for (final inline in findInlineRestartHandlers(node)) {
      if (!inline.handler.body.isAsynchronous) {
        continue;
      }
      if (!usesScopeCancellation(inline.handler.body, inline.scopeParamName)) {
        violations.add(inline.invocation);
      }
    }

    return violations;
  }

  /// Returns the offending `execute` method for a `Command` [node], or `null`
  /// if clean.
  static MethodDeclaration? findViolationInClass(ClassDeclaration node) {
    if (!isCommandClass(node) || !hasRestartExecutionPolicy(node)) {
      return null;
    }
    final execute = findExecuteMethod(node);
    if (execute == null || !execute.body.isAsynchronous) {
      return null;
    }
    final scopeParamName = firstParameterName(execute.parameters);
    if (usesScopeCancellation(execute.body, scopeParamName)) {
      return null;
    }
    return execute;
  }

  @override
  void run(
    CustomLintResolver resolver,
    DiagnosticReporter reporter,
    CustomLintContext context,
  ) {
    context.registry.addClassDeclaration((node) {
      for (final violation in findViolationsInClass(node)) {
        if (violation is MethodDeclaration) {
          reporter.atToken(violation.name, code);
        } else if (violation is MethodInvocation) {
          reporter.atNode(violation.methodName, code);
        } else {
          reporter.atNode(violation, code);
        }
      }
    });
  }
}
