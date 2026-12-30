import 'package:custom_lint_builder/custom_lint_builder.dart';

import 'rules/avoid_commander_creation_in_build.dart';
import 'rules/avoid_conditional_select_without_aspect_key.dart';
import 'rules/avoid_dispatch_in_commander_constructor.dart';
import 'rules/avoid_in_place_state_mutation.dart';
import 'rules/avoid_watch_or_select_in_callback.dart';
import 'rules/prefer_sleep_in_restart_command.dart';
import 'rules/restart_command_missing_cancellation.dart';

/// `custom_lint` plugin registering all `flutter_commander` static analysis
/// rules and quick fixes.
class CommanderLintPlugin extends PluginBase {
  @override
  List<LintRule> getLintRules(CustomLintConfigs configs) => const <LintRule>[
        AvoidDispatchInCommanderConstructor(),
        RestartCommandMissingCancellation(),
        AvoidConditionalSelectWithoutAspectKey(),
        AvoidInPlaceStateMutation(),
        PreferSleepInRestartCommand(),
        AvoidCommanderCreationInBuild(),
        AvoidWatchOrSelectInCallback(),
      ];
}
