/// Example demonstrating how to enable `commander_lint` in `analysis_options.yaml`
/// and the patterns its 5 static analysis rules enforce.
///
/// 1. Add to `dev_dependencies` in your `pubspec.yaml`:
/// ```yaml
/// dev_dependencies:
///   custom_lint: ^0.8.1
///   commander_lint: ^2.1.1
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
/// - `prefer_sleep_in_restart_command` (info)
library;

import 'package:commander_lint/commander_lint.dart';

void main() {
  final plugin = createPlugin();
  final ruleNames = <String>[
    const AvoidDispatchInCommanderConstructor().code.name,
    const RestartCommandMissingCancellation().code.name,
    const AvoidConditionalSelectWithoutAspectKey().code.name,
    const AvoidInPlaceStateMutation().code.name,
    const PreferSleepInRestartCommand().code.name,
  ];

  // ignore: avoid_print
  print('Loaded ${plugin.runtimeType} with ${ruleNames.length} rules:');
  for (final name in ruleNames) {
    // ignore: avoid_print
    print('  - $name');
  }
}
