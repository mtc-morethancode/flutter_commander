import 'dart:async';

import 'package:commander_devtools_extension/src/controller/commander_devtools_controller.dart';
import 'package:commander_devtools_extension/src/views/commander_devtools_screen.dart';
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _WidgetFakeServiceClient implements CommanderServiceClient {
  _WidgetFakeServiceClient() : _connected = ValueNotifier<bool>(true);

  final ValueNotifier<bool> _connected;
  final StreamController<CommanderExtensionEvent> _events =
      StreamController<CommanderExtensionEvent>.broadcast();

  @override
  ValueListenable<bool> get connectedState => _connected;

  @override
  Stream<CommanderExtensionEvent> get onExtensionEvent => _events.stream;

  void emitEvent(
    String extensionKind,
    Map<String, Object?> data,
  ) {
    _events.add(
      CommanderExtensionEvent(
        extensionKind: extensionKind,
        data: data,
        timestamp: DateTime(2026, 12, 30, 12, 0, 0),
      ),
    );
  }

  @override
  Future<Map<String, Object?>> callExtension(
    String method, {
    Map<String, String>? args,
  }) async {
    if (method == 'ext.flutter_commander.list') {
      return <String, Object?>{
        'commanders': <Object?>[
          <String, Object?>{
            'id': 'commander_1',
            'type': 'AuthCommander',
            'activeExecutions': 0,
            'commandCount': 1,
          },
          <String, Object?>{
            'id': 'commander_2',
            'type': 'FeedCommander',
            'activeExecutions': 0,
            'commandCount': 1,
          },
        ],
      };
    }
    if (method == 'ext.flutter_commander.inspect') {
      final id = args?['id'] ?? 'commander_1';
      return <String, Object?>{
        'id': id,
        'type': id == 'commander_1' ? 'AuthCommander' : 'FeedCommander',
        'state': 'State(ready: true)',
        'activeExecutions': 0,
        'commands': <Object?>[],
      };
    }
    return const <String, Object?>{};
  }

  Future<void> dispose() async {
    await _events.close();
    _connected.dispose();
  }
}

void main() {
  testWidgets(
    'renders v2.2.0 badge, command_started timeline entry, and live running badges',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final client = _WidgetFakeServiceClient();
      addTearDown(client.dispose);

      final controller = CommanderDevToolsController(client: client);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: CommanderDevToolsScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('v2.2.0'), findsOneWidget);
      expect(find.text('0 active'), findsOneWidget);

      // Emit command_started for non-selected commander_2.
      client.emitEvent('flutter_commander:command_started', <String, Object?>{
        'commanderId': 'commander_2',
        'commander': 'FeedCommander',
        'command': 'LoadFeedCommand',
        'intent': 'LoadFeedIntent',
        'policy': 'restart',
      });
      await tester.pumpAndSettle();

      expect(find.text('Started'), findsOneWidget);
      expect(find.byIcon(Icons.play_circle_outline), findsOneWidget);
      expect(find.text('1 running'), findsOneWidget);
      expect(find.text('1 active'), findsOneWidget);

      // Emit command_finished for non-selected commander_2.
      client.emitEvent('flutter_commander:command_finished', <String, Object?>{
        'commanderId': 'commander_2',
        'commander': 'FeedCommander',
        'command': 'LoadFeedCommand',
        'status': 'completed',
        'durationMs': 18,
      });
      await tester.pumpAndSettle();

      expect(find.text('1 running'), findsNothing);
      expect(find.text('0 active'), findsOneWidget);
    },
  );
}
