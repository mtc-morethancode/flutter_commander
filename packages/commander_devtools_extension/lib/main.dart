import 'dart:async';

import 'package:devtools_extensions/devtools_extensions.dart';
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:vm_service/vm_service.dart';

import 'src/controller/commander_devtools_controller.dart';
import 'src/views/commander_devtools_screen.dart';

void main() {
  runApp(const CommanderDevToolsExtensionApp());
}

/// Root widget registering the `flutter_commander` DevTools extension.
class CommanderDevToolsExtensionApp extends StatelessWidget {
  const CommanderDevToolsExtensionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const DevToolsExtension(
      child: _CommanderDevToolsHost(),
    );
  }
}

class _CommanderDevToolsHost extends StatefulWidget {
  const _CommanderDevToolsHost();

  @override
  State<_CommanderDevToolsHost> createState() => _CommanderDevToolsHostState();
}

class _CommanderDevToolsHostState extends State<_CommanderDevToolsHost> {
  late final _VmServiceCommanderClient _client;
  late final CommanderDevToolsController _controller;

  @override
  void initState() {
    super.initState();
    _client = _VmServiceCommanderClient();
    _controller = CommanderDevToolsController(client: _client);
  }

  @override
  void dispose() {
    _controller.dispose();
    _client.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CommanderDevToolsScreen(controller: _controller);
  }
}

class _VmServiceCommanderClient implements CommanderServiceClient {
  _VmServiceCommanderClient() {
    _connectedNotifier = ValueNotifier<bool>(
      serviceManager.connectedState.value.connected,
    );
    serviceManager.connectedState.addListener(_handleConnectedChanged);
    _attachStreamIfConnected();
  }

  late final ValueNotifier<bool> _connectedNotifier;
  final StreamController<CommanderExtensionEvent> _eventController =
      StreamController<CommanderExtensionEvent>.broadcast();
  StreamSubscription<Event>? _vmEventSubscription;
  VmService? _attachedService;

  @override
  ValueListenable<bool> get connectedState => _connectedNotifier;

  @override
  Stream<CommanderExtensionEvent> get onExtensionEvent =>
      _eventController.stream;

  void _handleConnectedChanged() {
    final connected = serviceManager.connectedState.value.connected;
    if (connected) {
      _attachStreamIfConnected();
    } else {
      unawaited(_vmEventSubscription?.cancel());
      _vmEventSubscription = null;
      _attachedService = null;
    }
    _connectedNotifier.value = connected;
  }

  void _attachStreamIfConnected() {
    final service = serviceManager.service;
    if (service == null || identical(service, _attachedService)) return;
    _attachedService = service;
    unawaited(_vmEventSubscription?.cancel());
    unawaited(
      service
          .streamListen(EventStreams.kExtension)
          .then<void>((_) {})
          .catchError((Object _) {}),
    );
    _vmEventSubscription = service.onExtensionEvent.listen((Event event) {
      final kind = event.extensionKind;
      if (kind == null || !kind.startsWith('flutter_commander:')) return;
      final data = event.extensionData?.data ?? const <String, Object?>{};
      _eventController.add(
        CommanderExtensionEvent(
          extensionKind: kind,
          data: data.map<String, Object?>(
            (k, v) => MapEntry<String, Object?>(k.toString(), v),
          ),
          timestamp: event.timestamp != null
              ? DateTime.fromMillisecondsSinceEpoch(event.timestamp!)
              : null,
        ),
      );
    });
  }

  @override
  Future<Map<String, Object?>> callExtension(
    String method, {
    Map<String, String>? args,
  }) async {
    final response = await serviceManager.callServiceExtensionOnMainIsolate(
      method,
      args: args,
    );
    return CommanderDevToolsController.decodeExtensionPayload(response.json);
  }

  void dispose() {
    serviceManager.connectedState.removeListener(_handleConnectedChanged);
    unawaited(_vmEventSubscription?.cancel());
    unawaited(_eventController.close());
    _connectedNotifier.dispose();
  }
}
