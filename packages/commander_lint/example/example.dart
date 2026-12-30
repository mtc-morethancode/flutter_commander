/// Example demonstrating how to enable `commander_lint` in `analysis_options.yaml`
/// and the patterns its 7 static analysis rules and quick fixes enforce.
///
/// 1. Add to `dev_dependencies` in your `pubspec.yaml`:
/// ```yaml
/// dev_dependencies:
///   custom_lint: ^0.8.1
///   commander_lint: ^2.2.0
/// ```
///
/// 2. Enable the plugin in `analysis_options.yaml`:
/// ```yaml
/// analyzer:
///   plugins:
///     - custom_lint
/// ```
///
/// 3. Run in terminal or CI:
/// ```bash
/// dart run custom_lint
/// ```
///
/// Rules included:
/// - `avoid_dispatch_in_commander_constructor` (warning)
/// - `restart_command_missing_cancellation` (warning)
/// - `avoid_conditional_select_without_aspect_key` (warning)
/// - `avoid_in_place_state_mutation` (warning)
/// - `prefer_sleep_in_restart_command` (info, with quick fix)
/// - `avoid_commander_creation_in_build` (warning)
/// - `avoid_watch_or_select_in_callback` (warning, with quick fix)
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
    final fixCount = rule.getFixes().length;
    final fixLabel = fixCount > 0 ? ' ($fixCount quick fix)' : '';
    // ignore: avoid_print
    print('  - ${rule.code.name}$fixLabel');
  }
}
