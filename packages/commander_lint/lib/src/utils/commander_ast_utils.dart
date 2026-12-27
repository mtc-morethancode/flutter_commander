import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';

/// Base class names recognized as `flutter_commander` commanders.
const Set<String> commanderBaseClassNames = <String>{
  'Commander',
  'SimpleCommander',
};

/// Base class names recognized as `flutter_commander` commands.
const Set<String> commandBaseClassNames = <String>{
  'Command',
};

/// Cancellation helpers available on `CommandScope` and `CancellationToken`.
const Set<String> cancellationHelperNames = <String>{
  'isCancelled',
  'throwIfCancelled',
  'race',
  'runCancellable',
  'sleep',
  'listen',
  'forEach',
  'attach',
  'cancellationToken',
};

/// Collection-mutating method names commonly invoked in place on state fields.
const Set<String> mutatingCollectionMethodNames = <String>{
  'add',
  'addAll',
  'remove',
  'removeAt',
  'removeWhere',
  'clear',
  'sort',
  'insert',
  'insertAll',
  'replaceRange',
};

/// Returns `true` if [node] directly or transitively extends `Commander` or
/// `SimpleCommander`.
///
/// Falls back cleanly to the AST `extends` clause name when element resolution
/// is unavailable (for example, in fast `parseString`-based tests).
bool isCommanderClass(ClassDeclaration node) {
  return _extendsAny(node, commanderBaseClassNames);
}

/// Returns `true` if [node] directly or transitively extends `Command`.
///
/// Falls back cleanly to the AST `extends` clause name when element resolution
/// is unavailable.
bool isCommandClass(ClassDeclaration node) {
  return _extendsAny(node, commandBaseClassNames);
}

bool _extendsAny(ClassDeclaration node, Set<String> targetNames) {
  final superclass = node.extendsClause?.superclass;
  if (superclass != null && targetNames.contains(superclass.name.lexeme)) {
    return true;
  }

  final element = node.declaredFragment?.element;
  if (element != null) {
    for (final supertype in element.allSupertypes) {
      if (targetNames.contains(supertype.element.name)) {
        return true;
      }
    }
  }

  return false;
}

/// Returns `true` if [node] declares a `policy` getter that returns
/// `ExecutionPolicy.restart`.
bool hasRestartExecutionPolicy(ClassDeclaration node) {
  for (final member in node.members) {
    if (member is! MethodDeclaration) continue;
    if (!member.isGetter || member.isStatic) continue;
    if (member.name.lexeme != 'policy') continue;

    return _bodyReturnsRestartPolicy(member.body);
  }
  return false;
}

bool _bodyReturnsRestartPolicy(FunctionBody body) {
  if (body is ExpressionFunctionBody) {
    return _isRestartPolicyExpression(body.expression);
  }
  if (body is BlockFunctionBody) {
    final finder = _ReturnExpressionFinder();
    body.block.accept(finder);
    for (final expr in finder.expressions) {
      if (_isRestartPolicyExpression(expr)) {
        return true;
      }
    }
  }
  return false;
}

bool _isRestartPolicyExpression(Expression expr) {
  final unwrapped = expr.unParenthesized;
  if (unwrapped is PrefixedIdentifier) {
    return unwrapped.prefix.name == 'ExecutionPolicy' &&
        unwrapped.identifier.name == 'restart';
  }
  if (unwrapped is PropertyAccess) {
    final target = unwrapped.target?.unParenthesized;
    return target is SimpleIdentifier &&
        target.name == 'ExecutionPolicy' &&
        unwrapped.propertyName.name == 'restart';
  }
  return false;
}

/// Finds the non-static `execute` method declaration in [node], if any.
MethodDeclaration? findExecuteMethod(ClassDeclaration node) {
  for (final member in node.members) {
    if (member is! MethodDeclaration) continue;
    if (member.isGetter || member.isSetter || member.isStatic) continue;
    if (member.name.lexeme == 'execute') {
      return member;
    }
  }
  return null;
}

/// Returns `true` if [root] contains any expression/invocation reference to an
/// identifier in [names] (ignoring declarations, named argument labels, and
/// string literals).
bool containsAnyIdentifierReference(AstNode root, Set<String> names) {
  final finder = _IdentifierReferenceFinder(names);
  root.accept(finder);
  return finder.found;
}

/// Returns the root [SimpleIdentifier] name of a property-access chain such as
/// `s`, `s.items`, or `s.nested.items`.
///
/// Returns `null` if the chain does not start at a simple identifier (for
/// example, `List.of(s.items)` or `getList()`).
String? rootIdentifierName(Expression? expr) {
  var current = expr?.unParenthesized;
  while (current != null) {
    if (current is SimpleIdentifier) {
      return current.name;
    }
    if (current is PrefixedIdentifier) {
      return current.prefix.name;
    }
    if (current is PropertyAccess) {
      current = current.realTarget.unParenthesized;
      continue;
    }
    if (current is IndexExpression) {
      current = current.realTarget.unParenthesized;
      continue;
    }
    if (current is PostfixExpression && current.operator.lexeme == '!') {
      current = current.operand.unParenthesized;
      continue;
    }
    return null;
  }
  return null;
}

/// Returns `true` if [node] is nested inside a conditional or loop construct
/// within the same [FunctionBody].
///
/// Stops walking at enclosing [FunctionBody] boundaries so nested widget
/// builder callbacks (which receive their own `BuildContext`/`Element`) do
/// not produce false positives.
bool isInsideConditionalOrLoop(AstNode node) {
  var current = node.parent;
  while (current != null) {
    if (current is FunctionBody) {
      return false;
    }
    if (current is IfStatement ||
        current is ConditionalExpression ||
        current is SwitchStatement ||
        current is SwitchExpression ||
        current is ForStatement ||
        current is WhileStatement ||
        current is DoStatement ||
        current is IfElement ||
        current is ForElement) {
      return true;
    }
    current = current.parent;
  }
  return false;
}

/// Returns `true` if [target] is a `MethodInvocation` receiver that refers to
/// the `flutter_commander` `select` / `selectState` API.
bool isCommanderSelectInvocation(MethodInvocation node) {
  final name = node.methodName.name;
  if (name != 'select' && name != 'selectState') {
    return false;
  }

  final target = node.target?.unParenthesized;
  if (target == null) {
    return false;
  }

  // If element resolution is available, verify the exact enclosing API.
  final methodElement = node.methodName.element;
  if (methodElement != null) {
    final enclosing = methodElement.enclosingElement;
    if (enclosing is ExtensionElement &&
        enclosing.name == 'CommanderBuildContextX') {
      return true;
    }
    if (enclosing is ClassElement && enclosing.name == 'CommanderScope') {
      return true;
    }
    return false;
  }

  // Fallback for unresolved ASTs (e.g., fast parseString unit tests).
  if (target is SimpleIdentifier) {
    return const <String>{
      'CommanderScope',
      'context',
      'ctx',
      'buildContext',
    }.contains(target.name);
  }
  return false;
}

/// Returns `true` if [node] is a `Future.delayed(...)` call in either resolved
/// or unresolved form.
bool isFutureDelayedCall(AstNode node) {
  if (node is InstanceCreationExpression) {
    final typeName = node.constructorName.type.name.lexeme;
    final ctorName = node.constructorName.name?.name;
    return typeName == 'Future' && ctorName == 'delayed';
  }
  if (node is MethodInvocation) {
    final target = node.target?.unParenthesized;
    return target is SimpleIdentifier &&
        target.name == 'Future' &&
        node.methodName.name == 'delayed';
  }
  return false;
}

class _ReturnExpressionFinder extends RecursiveAstVisitor<void> {
  final List<Expression> expressions = <Expression>[];

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Do not collect returns from nested closures.
  }

  @override
  void visitReturnStatement(ReturnStatement node) {
    final expr = node.expression;
    if (expr != null) {
      expressions.add(expr);
    }
    super.visitReturnStatement(node);
  }
}

class _IdentifierReferenceFinder extends RecursiveAstVisitor<void> {
  _IdentifierReferenceFinder(this.names);

  final Set<String> names;
  bool found = false;

  void _checkName(String name) {
    if (names.contains(name)) {
      found = true;
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (found) return;
    _checkName(node.methodName.name);
    if (!found) {
      super.visitMethodInvocation(node);
    }
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (found) return;
    _checkName(node.propertyName.name);
    if (!found) {
      super.visitPropertyAccess(node);
    }
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (found) return;
    _checkName(node.prefix.name);
    _checkName(node.identifier.name);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (found) return;
    // Skip declarations and named parameter labels.
    if (node.inDeclarationContext()) return;
    final parent = node.parent;
    if (parent is Label) return;
    _checkName(node.name);
  }

  @override
  void visitNamedExpression(NamedExpression node) {
    if (found) return;
    // Only inspect the argument value, not the label name.
    node.expression.accept(this);
  }
}
