import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:analyzer/error/listener.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

import '../utils/commander_ast_utils.dart';

/// Flags `dispatch(...)` or `dispatchSystem(...)` calls inside the constructor
/// body of a class extending `Commander` (or `SimpleCommander`).
///
/// Constructors run before subclasses finish initializing `late final` fields
/// and before listeners attach. Move initial dispatches to `override void onInit()`.
class AvoidDispatchInCommanderConstructor extends DartLintRule {
  /// Creates the [AvoidDispatchInCommanderConstructor] rule.
  const AvoidDispatchInCommanderConstructor() : super(code: lintCode);

  /// Diagnostic metadata for this rule.
  static const LintCode lintCode = LintCode(
    name: 'avoid_dispatch_in_commander_constructor',
    problemMessage:
        'Avoid calling dispatch() or dispatchSystem() inside a Commander constructor.',
    correctionMessage:
        'Move this call into `override void onInit()` so subclass fields and '
        'registrations are ready before the intent runs.',
    errorSeverity: DiagnosticSeverity.WARNING,
  );

  /// Returns all offending `dispatch` / `dispatchSystem` invocations inside
  /// [unit].
  static List<MethodInvocation> findViolations(CompilationUnit unit) {
    final violations = <MethodInvocation>[];
    for (final declaration in unit.declarations) {
      if (declaration is ClassDeclaration) {
        violations.addAll(findViolationsInClass(declaration));
      }
    }
    return violations;
  }

  /// Returns all offending `dispatch` / `dispatchSystem` invocations inside
  /// constructors of [node].
  static List<MethodInvocation> findViolationsInClass(ClassDeclaration node) {
    if (!isCommanderClass(node)) {
      return const <MethodInvocation>[];
    }
    final violations = <MethodInvocation>[];
    for (final member in node.members) {
      if (member is! ConstructorDeclaration) continue;
      final visitor = _ConstructorDispatchVisitor();
      member.body.accept(visitor);
      violations.addAll(visitor.violations);
    }
    return violations;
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

class _ConstructorDispatchVisitor extends RecursiveAstVisitor<void> {
  final List<MethodInvocation> violations = <MethodInvocation>[];

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Do not flag dispatches inside deferred callbacks such as
    // `on<Intent>((scope, intent) { ... })` or `listenTo(...)`.
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    if (methodName == 'dispatch' || methodName == 'dispatchSystem') {
      final target = node.target?.unParenthesized;
      if (target == null ||
          target is ThisExpression ||
          target is SuperExpression) {
        violations.add(node);
      }
    }
    super.visitMethodInvocation(node);
  }
}
