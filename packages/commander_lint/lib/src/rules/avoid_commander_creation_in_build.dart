import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:analyzer/error/listener.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

import '../utils/commander_ast_utils.dart';

/// Flags instantiating a `Commander` / `SimpleCommander` directly inside a
/// widget `build(BuildContext context)` method (for example,
/// `final c = MyCommander()` or `CommanderScope.value(value: MyCommander())`).
///
/// Creating a `Commander` during `build()` instantiates a fresh commander on
/// every rebuild, losing state and leaking subscriptions/timers. Construct it
/// inside `CommanderScope(create: ...)` / `CommanderProvider(create: ...)` or
/// in `State.initState()`.
class AvoidCommanderCreationInBuild extends DartLintRule {
  /// Creates the [AvoidCommanderCreationInBuild] rule.
  const AvoidCommanderCreationInBuild() : super(code: lintCode);

  /// Diagnostic metadata for this rule.
  static const LintCode lintCode = LintCode(
    name: 'avoid_commander_creation_in_build',
    problemMessage:
        'Avoid creating a Commander instance directly inside build().',
    correctionMessage: 'Use `CommanderScope(create: (_) => ...)` / '
        '`CommanderProvider(create: (_) => ...)` or create the Commander in '
        '`State.initState()` and pass the existing instance via `.value`.',
    errorSeverity: DiagnosticSeverity.WARNING,
  );

  /// Returns all offending Commander instantiation AST nodes inside `build()`
  /// methods/functions in [unit].
  static List<AstNode> findViolations(CompilationUnit unit) {
    final visitor = _BuildMethodCollector();
    unit.accept(visitor);
    return visitor.violations;
  }

  /// Returns all offending Commander instantiation AST nodes inside a
  /// `build(BuildContext context)` [MethodDeclaration].
  static List<AstNode> findViolationsInMethod(MethodDeclaration node) {
    if (node.isStatic || node.isGetter || node.isSetter) {
      return const <AstNode>[];
    }
    if (!isWidgetBuildMethod(node.name.lexeme, node.parameters)) {
      return const <AstNode>[];
    }
    return _findViolationsInBody(node.body);
  }

  /// Returns all offending Commander instantiation AST nodes inside a
  /// top-level `build(BuildContext context)` [FunctionDeclaration].
  static List<AstNode> findViolationsInFunction(FunctionDeclaration node) {
    if (node.isGetter || node.isSetter) {
      return const <AstNode>[];
    }
    if (!isWidgetBuildMethod(
      node.name.lexeme,
      node.functionExpression.parameters,
    )) {
      return const <AstNode>[];
    }
    return _findViolationsInBody(node.functionExpression.body);
  }

  static List<AstNode> _findViolationsInBody(FunctionBody body) {
    final visitor = _CommanderCreationInBuildVisitor();
    body.accept(visitor);
    return visitor.violations;
  }

  @override
  void run(
    CustomLintResolver resolver,
    DiagnosticReporter reporter,
    CustomLintContext context,
  ) {
    context.registry.addMethodDeclaration((node) {
      for (final violation in findViolationsInMethod(node)) {
        reporter.atNode(violation, code);
      }
    });
    context.registry.addFunctionDeclaration((node) {
      for (final violation in findViolationsInFunction(node)) {
        reporter.atNode(violation, code);
      }
    });
  }
}

class _BuildMethodCollector extends RecursiveAstVisitor<void> {
  final List<AstNode> violations = <AstNode>[];

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    violations.addAll(
      AvoidCommanderCreationInBuild.findViolationsInMethod(node),
    );
    super.visitMethodDeclaration(node);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    violations.addAll(
      AvoidCommanderCreationInBuild.findViolationsInFunction(node),
    );
    super.visitFunctionDeclaration(node);
  }
}

class _CommanderCreationInBuildVisitor extends RecursiveAstVisitor<void> {
  final List<AstNode> violations = <AstNode>[];

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Allow instantiating Commanders inside `create:` factory callbacks such as
    // `CommanderScope(create: (_) => MyCommander(), ...)` or
    // `CommanderProvider(create: (_) => MyCommander())`.
    final parent = node.parent;
    if (parent is NamedExpression && parent.name.label.name == 'create') {
      return;
    }
    super.visitFunctionExpression(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (isCommanderInstantiation(node)) {
      violations.add(node);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (isCommanderInstantiation(node)) {
      violations.add(node);
    }
    super.visitMethodInvocation(node);
  }
}
