/// Official static analysis lint rules for `flutter_commander`.
library;

import 'package:custom_lint_builder/custom_lint_builder.dart';

import 'src/rules/avoid_conditional_select_without_aspect_key.dart';
import 'src/rules/avoid_dispatch_in_commander_constructor.dart';
import 'src/rules/avoid_in_place_state_mutation.dart';
import 'src/rules/prefer_sleep_in_restart_command.dart';
import 'src/rules/restart_command_missing_cancellation.dart';

export 'src/rules/avoid_conditional_select_without_aspect_key.dart';
export 'src/rules/avoid_dispatch_in_commander_constructor.dart';
export 'src/rules/avoid_in_place_state_mutation.dart';
export 'src/rules/prefer_sleep_in_restart_command.dart';
export 'src/rules/restart_command_missing_cancellation.dart';

/// Entry point discovered by `custom_lint`.
PluginBase createPlugin() => _CommanderLintPlugin();

class _CommanderLintPlugin extends PluginBase {
  @override
  List<LintRule> getLintRules(CustomLintConfigs configs) => const <LintRule>[
        AvoidDispatchInCommanderConstructor(),
        RestartCommandMissingCancellation(),
        AvoidConditionalSelectWithoutAspectKey(),
        AvoidInPlaceStateMutation(),
        PreferSleepInRestartCommand(),
      ];
}
