import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:analyzer/error/listener.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

import '../utils/commander_ast_utils.dart';

/// Flags `Future.delayed(...)` calls inside `execute()` of a `Command` with
/// `ExecutionPolicy.restart` or inline `on<I>(..., policy: ExecutionPolicy.restart)`
/// handlers, recommending `scope.sleep(...)` instead.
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
  /// of a restart `Command` or inline restart `on<I>` handlers of a `Commander`.
  static List<AstNode> findViolationsInClass(ClassDeclaration node) {
    final violations = <AstNode>[];

    if (isCommandClass(node) && hasRestartExecutionPolicy(node)) {
      final execute = findExecuteMethod(node);
      if (execute != null) {
        final visitor = _FutureDelayedVisitor();
        execute.body.accept(visitor);
        violations.addAll(visitor.violations);
      }
    }

    for (final inline in findInlineRestartHandlers(node)) {
      final visitor = _FutureDelayedVisitor();
      inline.handler.body.accept(visitor);
      violations.addAll(visitor.violations);
    }

    return violations;
  }

  @override
  List<Fix> getFixes() => <Fix>[_ReplaceFutureDelayedWithScopeSleep()];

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

class _ReplaceFutureDelayedWithScopeSleep extends DartFix {
  @override
  void run(
    CustomLintResolver resolver,
    ChangeReporter reporter,
    CustomLintContext context,
    Diagnostic analysisError,
    List<Diagnostic> others,
  ) {
    void maybeFix(AstNode node, ArgumentList argumentList) {
      if (node.offset != analysisError.offset ||
          node.length != analysisError.length) {
        return;
      }
      if (!isFutureDelayedCall(node)) {
        return;
      }
      // Only offer an auto-fix when Future.delayed has exactly 1 positional
      // duration argument (no computation callback).
      if (argumentList.arguments.length != 1 ||
          argumentList.arguments.first is NamedExpression) {
        return;
      }
      final scopeParamName = findEnclosingRestartScopeParamName(node);
      if (scopeParamName == null ||
          scopeParamName.isEmpty ||
          scopeParamName == '_') {
        return;
      }

      final prefixRange = SourceRange(
        node.offset,
        argumentList.leftParenthesis.offset - node.offset,
      );

      final changeBuilder = reporter.createChangeBuilder(
        message: 'Replace Future.delayed() with $scopeParamName.sleep()',
        priority: 30,
      );
      changeBuilder.addDartFileEdit((builder) {
        builder.addSimpleReplacement(prefixRange, '$scopeParamName.sleep');
      });
    }

    context.registry.addInstanceCreationExpression((node) {
      maybeFix(node, node.argumentList);
    });
    context.registry.addMethodInvocation((node) {
      maybeFix(node, node.argumentList);
    });
  }
}
