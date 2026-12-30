/// Example demonstrating all 7 `commander_lint` static analysis rules and their
/// IDE quick fixes.
///
/// Enable in `analysis_options.yaml`:
/// ```yaml
/// analyzer:
///   plugins:
///     - custom_lint
/// ```
library;

import 'package:commander_lint/commander_lint.dart';
import 'package:custom_lint_builder/custom_lint_builder.dart';

void main() {
  final plugin = createPlugin();
  // ignore: invalid_use_of_internal_member
  final rules = plugin.getLintRules(CustomLintConfigs.empty);

  // ignore: avoid_print
  print('Loaded ${plugin.runtimeType} with ${rules.length} rules:');
  for (final rule in rules) {
    final fixes = rule.getFixes();
    final fixSummary = fixes.isEmpty ? '' : ' [${fixes.length} quick fix]';
    // ignore: avoid_print
    print(
      '  - ${rule.code.name} (${rule.code.errorSeverity.name})$fixSummary',
    );
  }
}
