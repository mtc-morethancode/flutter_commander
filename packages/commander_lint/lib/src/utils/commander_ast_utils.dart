import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// Base class names recognized as `flutter_commander` commanders.
const Set<String> commanderBaseClassNames = <String>{
  'Commander',
  'SimpleCommander',
};

/// Base class names recognized as `flutter_commander` commands.
const Set<String> commandBaseClassNames = <String>{
  'Command',
};

/// Type names recognized as `CommandScope` or test scope doubles.
const Set<String> commandScopeTypeNames = <String>{
  'CommandScope',
  'TestCommandScope',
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
  'addEntries',
  'clear',
  'fillRange',
  'insert',
  'insertAll',
  'putIfAbsent',
  'remove',
  'removeAt',
  'removeLast',
  'removeRange',
  'removeWhere',
  'replaceRange',
  'retainWhere',
  'setAll',
  'setRange',
  'shuffle',
  'sort',
  'update',
  'updateAll',
};

/// Named callback parameters commonly used for Flutter UI event handlers.
const Set<String> uiEventCallbackNames = <String>{
  'onPressed',
  'onTap',
  'onTapDown',
  'onTapUp',
  'onTapCancel',
  'onDoubleTap',
  'onLongPress',
  'onChanged',
  'onSubmitted',
  'onFieldSubmitted',
  'onEditingComplete',
  'onSaved',
  'onRefresh',
  'onDismissed',
  'onSelected',
  'onHover',
  'onFocusChange',
  'onDeleted',
};

/// Describes an inline `on<I>((scope, intent) { ... }, policy: ExecutionPolicy.restart)`
/// (or `onSystem<I>`) registration inside a `Commander` class.
class InlineRestartHandler {
  /// Creates an [InlineRestartHandler].
  const InlineRestartHandler({
    required this.invocation,
    required this.handler,
    required this.scopeParamName,
  });

  /// The `on(...)` or `onSystem(...)` invocation AST node.
  final MethodInvocation invocation;

  /// The inline handler closure passed as the first positional argument.
  final FunctionExpression handler;

  /// Name of the first parameter (`scope`) in [handler], if present.
  final String? scopeParamName;
}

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

/// Returns `true` if [element] is `Commander`, `SimpleCommander`, or a subtype.
bool isCommanderInterfaceElement(InterfaceElement element) {
  if (commanderBaseClassNames.contains(element.name)) {
    return true;
  }
  for (final supertype in element.allSupertypes) {
    if (commanderBaseClassNames.contains(supertype.element.name)) {
      return true;
    }
  }
  return false;
}

/// Returns `true` if [element] is `CommandScope`, `TestCommandScope`, or a
/// subtype.
bool isCommandScopeInterfaceElement(InterfaceElement element) {
  if (commandScopeTypeNames.contains(element.name)) {
    return true;
  }
  for (final supertype in element.allSupertypes) {
    if (commandScopeTypeNames.contains(supertype.element.name)) {
      return true;
    }
  }
  return false;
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
    return isRestartPolicyExpression(body.expression);
  }
  if (body is BlockFunctionBody) {
    final finder = _ReturnExpressionFinder();
    body.block.accept(finder);
    for (final expr in finder.expressions) {
      if (isRestartPolicyExpression(expr)) {
        return true;
      }
    }
  }
  return false;
}

/// Returns `true` if [expr] evaluates to `ExecutionPolicy.restart`.
bool isRestartPolicyExpression(Expression expr) {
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

/// Returns `true` if [node] is an inline `on<I>(...)` or `onSystem<I>(...)`
/// call on the current `Commander` with `policy: ExecutionPolicy.restart`.
bool isInlineRestartRegistration(MethodInvocation node) {
  final name = node.methodName.name;
  if (name != 'on' && name != 'onSystem') {
    return false;
  }
  if (!isSelfOrImplicitTarget(node)) {
    return false;
  }
  final args = node.argumentList.arguments;
  if (args.isEmpty || args.first is! FunctionExpression) {
    return false;
  }
  for (final arg in args) {
    if (arg is NamedExpression &&
        arg.name.label.name == 'policy' &&
        isRestartPolicyExpression(arg.expression)) {
      return true;
    }
  }
  return false;
}

/// Finds all inline `on<I>((scope, intent) { ... }, policy: ExecutionPolicy.restart)`
/// (and `onSystem<I>`) registrations inside a `Commander` / `SimpleCommander`
/// class.
List<InlineRestartHandler> findInlineRestartHandlers(ClassDeclaration node) {
  if (!isCommanderClass(node)) {
    return const <InlineRestartHandler>[];
  }
  final finder = _InlineRestartHandlerFinder();
  for (final member in node.members) {
    member.accept(finder);
  }
  return finder.handlers;
}

/// Returns `true` if [node] is invoked implicitly on `this`, explicitly on
/// `this` / `super`, or cascaded onto `this` / `super`.
bool isSelfOrImplicitTarget(MethodInvocation node) {
  if (node.isCascaded) {
    final cascadeTarget = enclosingCascadeTarget(node);
    return cascadeTarget is ThisExpression || cascadeTarget is SuperExpression;
  }
  final target = node.target?.unParenthesized;
  return target == null ||
      target is ThisExpression ||
      target is SuperExpression;
}

/// Returns the unwrapped root target of the enclosing [CascadeExpression] for
/// a cascaded invocation/access, or `null` if none exists.
Expression? enclosingCascadeTarget(AstNode node) {
  var current = node.parent;
  while (current != null) {
    if (current is CascadeExpression) {
      var target = current.target.unParenthesized;
      while (target is CascadeExpression) {
        target = target.target.unParenthesized;
      }
      return target;
    }
    current = current.parent;
  }
  return null;
}

/// Returns the first parameter name of [parameters], or `null` if unavailable.
String? firstParameterName(FormalParameterList? parameters) {
  if (parameters == null || parameters.parameters.isEmpty) {
    return null;
  }
  return parameters.parameters.first.name?.lexeme;
}

/// Returns `true` if [body] references any cancellation helper on
/// [scopeParamName] (or `[scopeParamName].cancellationToken`), or forwards
/// [scopeParamName] / `[scopeParamName].cancellationToken` as an argument to
/// a helper function.
bool usesScopeCancellation(AstNode body, String? scopeParamName) {
  if (scopeParamName == null ||
      scopeParamName.isEmpty ||
      scopeParamName == '_') {
    return false;
  }
  final visitor = _ScopeCancellationVisitor(scopeParamName);
  body.accept(visitor);
  return visitor.found;
}

/// Finds the scope parameter name (`scope`) for the enclosing restart command
/// handler (`execute` method or inline `on<I>(..., policy: ExecutionPolicy.restart)`).
String? findEnclosingRestartScopeParamName(AstNode node) {
  var current = node.parent;
  while (current != null) {
    if (current is FunctionExpression) {
      final parent = current.parent;
      if (parent is ArgumentList &&
          parent.arguments.isNotEmpty &&
          identical(parent.arguments.first, current)) {
        final grandParent = parent.parent;
        if (grandParent is MethodInvocation &&
            isInlineRestartRegistration(grandParent)) {
          return firstParameterName(current.parameters);
        }
      }
    }
    if (current is MethodDeclaration && current.name.lexeme == 'execute') {
      final enclosingClass = current.parent;
      if (enclosingClass is ClassDeclaration &&
          isCommandClass(enclosingClass) &&
          hasRestartExecutionPolicy(enclosingClass)) {
        return firstParameterName(current.parameters);
      }
    }
    current = current.parent;
  }
  return null;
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
    if (current is CascadeExpression) {
      current = current.target.unParenthesized;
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

/// Returns `true` if [node] is an `updateState(...)` invocation on a
/// `CommandScope` (or `TestCommandScope` / subtype).
///
/// When element and type resolution are unavailable (such as in unresolved
/// `parseString` tests), falls back to matching the method name `updateState`.
bool isCommandScopeUpdateStateInvocation(MethodInvocation node) {
  if (node.methodName.name != 'updateState') {
    return false;
  }

  final methodElement = node.methodName.element;
  if (methodElement != null) {
    final enclosing = methodElement.enclosingElement;
    if (enclosing is InterfaceElement) {
      return isCommandScopeInterfaceElement(enclosing);
    }
    return false;
  }

  final targetType = node.realTarget?.staticType;
  if (targetType is InterfaceType) {
    return isCommandScopeInterfaceElement(targetType.element);
  }

  return true;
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

/// Returns `true` if [node] is a `MethodInvocation` that refers to the
/// `flutter_commander` `select` / `selectState` API.
bool isCommanderSelectInvocation(MethodInvocation node) {
  final name = node.methodName.name;
  if (name != 'select' && name != 'selectState') {
    return false;
  }

  final target = node.realTarget?.unParenthesized;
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

/// Returns `true` if [node] is a `context.watch<C>()` invocation referring to
/// `CommanderBuildContextX.watch`.
bool isCommanderWatchInvocation(MethodInvocation node) {
  if (node.methodName.name != 'watch') {
    return false;
  }

  final target = node.realTarget?.unParenthesized;
  if (target == null) {
    return false;
  }

  final methodElement = node.methodName.element;
  if (methodElement != null) {
    final enclosing = methodElement.enclosingElement;
    return enclosing is ExtensionElement &&
        enclosing.name == 'CommanderBuildContextX';
  }

  if (target is SimpleIdentifier) {
    return const <String>{
      'context',
      'ctx',
      'buildContext',
    }.contains(target.name);
  }
  return false;
}

/// Returns `true` if [node] is `CommanderScope.of<C>(context)` without an
/// explicit `listen: false` argument.
bool isCommanderScopeOfListeningInvocation(MethodInvocation node) {
  if (node.methodName.name != 'of') {
    return false;
  }

  final target = node.realTarget?.unParenthesized;
  if (target == null) {
    return false;
  }

  final methodElement = node.methodName.element;
  if (methodElement != null) {
    final enclosing = methodElement.enclosingElement;
    if (enclosing is! ClassElement || enclosing.name != 'CommanderScope') {
      return false;
    }
  } else {
    if (target is! SimpleIdentifier || target.name != 'CommanderScope') {
      return false;
    }
  }

  for (final arg in node.argumentList.arguments) {
    if (arg is NamedExpression && arg.name.label.name == 'listen') {
      final value = arg.expression.unParenthesized;
      if (value is BooleanLiteral && !value.value) {
        return false;
      }
    }
  }

  return true;
}

/// Returns `true` if [node] is nested inside a Flutter UI event handler
/// callback (such as `onPressed`, `onTap`, `onChanged`), without crossing a
/// nested widget `builder:` / `*Builder:` callback or enclosing method
/// declaration.
bool isInsideUiEventCallback(AstNode node) {
  var current = node.parent;
  while (current != null) {
    if (current is MethodDeclaration || current is FunctionDeclaration) {
      return false;
    }
    if (current is FunctionExpression) {
      final parent = current.parent;
      if (parent is NamedExpression) {
        final label = parent.name.label.name;
        if (uiEventCallbackNames.contains(label)) {
          return true;
        }
        if (label == 'builder' || label.endsWith('Builder')) {
          return false;
        }
      }
    }
    current = current.parent;
  }
  return false;
}

/// Returns `true` if a method or function declaration looks like a Flutter
/// `build(BuildContext context)` method.
bool isWidgetBuildMethod(String name, FormalParameterList? parameters) {
  if (name != 'build' || parameters == null || parameters.parameters.isEmpty) {
    return false;
  }
  final first = parameters.parameters.first;
  final typeName = _parameterTypeName(first);
  if (typeName != null) {
    return typeName == 'BuildContext';
  }
  return first.name?.lexeme == 'context';
}

String? _parameterTypeName(FormalParameter param) {
  final actual = param is DefaultFormalParameter ? param.parameter : param;
  if (actual is SimpleFormalParameter) {
    final type = actual.type;
    if (type is NamedType) {
      return type.name.lexeme;
    }
  }
  return null;
}

/// Returns `true` if [node] instantiates a `Commander` / `SimpleCommander`
/// subclass (or matches `*Commander(...)` in unresolved ASTs).
bool isCommanderInstantiation(AstNode node) {
  if (node is InstanceCreationExpression) {
    final type = node.staticType ?? node.constructorName.type.type;
    if (type is InterfaceType) {
      return isCommanderInterfaceElement(type.element);
    }
    if (type != null) {
      return false;
    }
    return looksLikeCommanderClassName(node.constructorName.type.name.lexeme);
  }

  if (node is MethodInvocation) {
    // In resolved ASTs, constructor invocations are represented as
    // InstanceCreationExpression rather than MethodInvocation.
    if (node.methodName.element != null || node.staticType != null) {
      return false;
    }

    final target = node.target?.unParenthesized;
    if (target == null) {
      return looksLikeCommanderClassName(node.methodName.name);
    }
    if (target is SimpleIdentifier) {
      if (looksLikeCommanderClassName(target.name)) {
        return true;
      }
      if (looksLikeCommanderClassName(node.methodName.name)) {
        return true;
      }
    }
  }

  return false;
}

/// Heuristic used only for unresolved ASTs to recognize Commander class names.
bool looksLikeCommanderClassName(String name) {
  if (name.isEmpty || !name.endsWith('Commander')) {
    return false;
  }
  final firstCodeUnit = name.codeUnitAt(0);
  return firstCodeUnit >= 0x41 && firstCodeUnit <= 0x5A; // 'A'..'Z'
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

class _InlineRestartHandlerFinder extends RecursiveAstVisitor<void> {
  final List<InlineRestartHandler> handlers = <InlineRestartHandler>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (isInlineRestartRegistration(node)) {
      final handler = node.argumentList.arguments.first as FunctionExpression;
      handlers.add(
        InlineRestartHandler(
          invocation: node,
          handler: handler,
          scopeParamName: firstParameterName(handler.parameters),
        ),
      );
    }
    super.visitMethodInvocation(node);
  }
}

class _ScopeCancellationVisitor extends RecursiveAstVisitor<void> {
  _ScopeCancellationVisitor(this.scopeParamName);

  final String scopeParamName;
  bool found = false;

  bool _isScopeOrTokenExpression(Expression? expr) {
    var current = expr?.unParenthesized;
    while (current != null) {
      if (current is PostfixExpression && current.operator.lexeme == '!') {
        current = current.operand.unParenthesized;
        continue;
      }
      if (current is CascadeExpression) {
        current = current.target.unParenthesized;
        continue;
      }
      if (current is SimpleIdentifier) {
        return current.name == scopeParamName;
      }
      if (current is PrefixedIdentifier) {
        return current.prefix.name == scopeParamName &&
            current.identifier.name == 'cancellationToken';
      }
      if (current is PropertyAccess) {
        return current.propertyName.name == 'cancellationToken' &&
            _isScopeOrTokenExpression(current.realTarget);
      }
      return false;
    }
    return false;
  }

  bool _passesScopeOrTokenAsArgument(ArgumentList argumentList) {
    for (final arg in argumentList.arguments) {
      final expr = arg is NamedExpression ? arg.expression : arg;
      if (_isScopeOrTokenExpression(expr)) {
        return true;
      }
    }
    return false;
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (found) return;
    final params = node.parameters?.parameters;
    if (params != null) {
      for (final param in params) {
        if (param.name?.lexeme == scopeParamName) {
          // Shadowed parameter name inside nested closure.
          return;
        }
      }
    }
    super.visitFunctionExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (found) return;
    if (cancellationHelperNames.contains(node.methodName.name) &&
        _isScopeOrTokenExpression(node.realTarget)) {
      found = true;
      return;
    }
    if (_passesScopeOrTokenAsArgument(node.argumentList)) {
      found = true;
      return;
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    if (found) return;
    if (_passesScopeOrTokenAsArgument(node.argumentList)) {
      found = true;
      return;
    }
    super.visitFunctionExpressionInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (found) return;
    if (_passesScopeOrTokenAsArgument(node.argumentList)) {
      found = true;
      return;
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (found) return;
    if (node.prefix.name == scopeParamName &&
        cancellationHelperNames.contains(node.identifier.name)) {
      found = true;
      return;
    }
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (found) return;
    if (cancellationHelperNames.contains(node.propertyName.name) &&
        _isScopeOrTokenExpression(node.realTarget)) {
      found = true;
      return;
    }
    super.visitPropertyAccess(node);
  }
}
