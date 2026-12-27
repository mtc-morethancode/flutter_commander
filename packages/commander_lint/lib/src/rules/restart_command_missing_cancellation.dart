import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:analyzer/error/listener.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

import '../utils/commander_ast_utils.dart';

/// Flags async `Command` classes with `ExecutionPolicy.restart` whose
/// `execute()` body never checks or uses a cancellation helper.
class RestartCommandMissingCancellation extends DartLintRule {
  /// Creates the [RestartCommandMissingCancellation] rule.
  const RestartCommandMissingCancellation() : super(code: lintCode);

  /// Diagnostic metadata for this rule.
  static const LintCode lintCode = LintCode(
    name: 'restart_command_missing_cancellation',
    problemMessage:
        'Async Command with ExecutionPolicy.restart does not reference any cancellation helper.',
    correctionMessage:
        'Use a CommandScope cancellation helper such as scope.race(), '
        'scope.runCancellable(), scope.sleep(), scope.throwIfCancelled(), '
        'scope.isCancelled, scope.listen(), scope.forEach(), scope.attach(), '
        'or scope.cancellationToken.',
    errorSeverity: DiagnosticSeverity.WARNING,
  );

  /// Returns all offending `execute` methods inside [unit].
  static List<MethodDeclaration> findViolations(CompilationUnit unit) {
    final violations = <MethodDeclaration>[];
    for (final declaration in unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      final violation = findViolationInClass(declaration);
      if (violation != null) {
        violations.add(violation);
      }
    }
    return violations;
  }

  /// Returns the offending `execute` method for [node], or `null` if clean.
  static MethodDeclaration? findViolationInClass(ClassDeclaration node) {
    if (!isCommandClass(node) || !hasRestartExecutionPolicy(node)) {
      return null;
    }
    final execute = findExecuteMethod(node);
    if (execute == null || !execute.body.isAsynchronous) {
      return null;
    }
    if (containsAnyIdentifierReference(execute.body, cancellationHelperNames)) {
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
      final violation = findViolationInClass(node);
      if (violation != null) {
        reporter.atToken(violation.name, code);
      }
    });
  }
}
