import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/devtools_models.dart';

/// Raw extension event emitted by the connected Dart VM service.
class CommanderExtensionEvent {
  const CommanderExtensionEvent({
    required this.extensionKind,
    required this.data,
    this.timestamp,
  });

  final String extensionKind;
  final Map<String, Object?> data;
  final DateTime? timestamp;
}

/// Abstract VM service bridge used by [CommanderDevToolsController].
///
/// Decoupled from `serviceManager` so controller logic can be unit tested
/// directly with in-memory fakes.
abstract class CommanderServiceClient {
  /// Whether a VM service connection is currently active.
  ValueListenable<bool> get connectedState;

  /// Stream of extension events emitted by the debugged app.
  Stream<CommanderExtensionEvent> get onExtensionEvent;

  /// Invokes a VM service extension registered on the main isolate.
  Future<Map<String, Object?>> callExtension(
    String method, {
    Map<String, String>? args,
  });
}

/// State controller powering the `flutter_commander` DevTools extension UI.
class CommanderDevToolsController extends ChangeNotifier {
  CommanderDevToolsController({
    required CommanderServiceClient client,
    this.maxEvents = 250,
  }) : _client = client {
    _client.connectedState.addListener(_onConnectionChanged);
    _eventSubscription = _client.onExtensionEvent.listen(_onExtensionEvent);
    if (_client.connectedState.value) {
      unawaited(refresh());
    }
  }

  final CommanderServiceClient _client;

  /// Maximum number of timeline events retained in memory.
  final int maxEvents;

  final ListQueue<TimelineEventEntry> _events = ListQueue<TimelineEventEntry>();
  StreamSubscription<CommanderExtensionEvent>? _eventSubscription;
  Timer? _debouncedRefreshTimer;
  Timer? _debouncedInspectTimer;
  bool _isDisposed = false;

  bool _isRefreshing = false;
  bool _isPerformingUndoRedo = false;
  String? _lastError;
  List<LiveCommanderSummary> _commanders = const <LiveCommanderSummary>[];
  String? _selectedCommanderId;
  CommanderDetails? _selectedDetails;
  TimelineEventEntry? _selectedEvent;
  TimelineEventFilter _activeFilter = TimelineEventFilter.all;
  String _searchQuery = '';
  String? _lastOldState;
  String? _lastNewState;
  List<StateDiffLine>? _cachedDiff;
  TimelineEventEntry? _cachedDiffEvent;
  String? _cachedDiffOld;
  String? _cachedDiffNew;
  String? _cachedDiffFallbackState;

  /// Whether a VM service connection is currently available.
  bool get isConnected => _client.connectedState.value;

  /// Whether a refresh request is currently in flight.
  bool get isRefreshing => _isRefreshing;

  /// Whether an undo or redo extension call is currently in flight.
  bool get isPerformingUndoRedo => _isPerformingUndoRedo;

  /// Most recent error message from a VM service call, if any.
  String? get lastError => _lastError;

  /// All live commanders returned by the last `list` call.
  List<LiveCommanderSummary> get commanders => _commanders;

  /// Live commanders filtered by [searchQuery].
  List<LiveCommanderSummary> get filteredCommanders {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return _commanders;
    return _commanders
        .where(
          (c) =>
              c.type.toLowerCase().contains(query) ||
              c.id.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  /// Sum of `activeExecutions` across all live commanders.
  int get totalActiveExecutions =>
      _commanders.fold<int>(0, (sum, c) => sum + c.activeExecutions);

  /// Currently selected commander ID in the left panel.
  String? get selectedCommanderId => _selectedCommanderId;

  /// Diagnostic details for [selectedCommanderId].
  CommanderDetails? get selectedDetails => _selectedDetails;

  /// Currently selected event row in the Execution Timeline, if any.
  TimelineEventEntry? get selectedEvent => _selectedEvent;

  /// Active filter chip in the Execution Timeline.
  TimelineEventFilter get activeFilter => _activeFilter;

  /// Current search query filtering both commanders and timeline events.
  String get searchQuery => _searchQuery;

  /// All recorded timeline events, newest first.
  List<TimelineEventEntry> get events => _events.toList(growable: false);

  /// Timeline events filtered by [activeFilter] and [searchQuery], newest first.
  List<TimelineEventEntry> get filteredEvents {
    return _events
        .where(
          (entry) =>
              entry.matchesFilter(_activeFilter) &&
              entry.matchesQuery(_searchQuery),
        )
        .toList(growable: false);
  }

  /// Computes the state diff for the currently selected event or latest transition.
  List<StateDiffLine> get currentStateDiff {
    final event = _selectedEvent;
    final fallbackState = _selectedDetails?.state;
    if (_cachedDiff != null &&
        identical(_cachedDiffEvent, event) &&
        _cachedDiffOld == _lastOldState &&
        _cachedDiffNew == _lastNewState &&
        _cachedDiffFallbackState == fallbackState) {
      return _cachedDiff!;
    }

    final List<StateDiffLine> computed;
    if (event != null && event.kind == TimelineEventKind.stateChanged) {
      computed = computeStateDiff(event.oldState, event.newState);
    } else if (_lastOldState != null || _lastNewState != null) {
      computed = computeStateDiff(_lastOldState, _lastNewState);
    } else if (fallbackState != null && fallbackState.isNotEmpty) {
      computed = computeStateDiff(null, fallbackState);
    } else {
      computed = const <StateDiffLine>[];
    }

    _cachedDiff = computed;
    _cachedDiffEvent = event;
    _cachedDiffOld = _lastOldState;
    _cachedDiffNew = _lastNewState;
    _cachedDiffFallbackState = fallbackState;
    return computed;
  }

  /// Label explaining which transition [currentStateDiff] represents.
  String get currentDiffLabel {
    final event = _selectedEvent;
    if (event != null && event.kind == TimelineEventKind.stateChanged) {
      final name = event.commander ?? event.commanderId ?? 'Commander';
      return 'Selected transition ($name)';
    }
    if (_lastOldState != null || _lastNewState != null) {
      return 'Latest state transition';
    }
    return 'Current state snapshot';
  }

  void _onConnectionChanged() {
    if (_isDisposed) return;
    if (_client.connectedState.value) {
      unawaited(refresh());
    } else {
      _commanders = const <LiveCommanderSummary>[];
      _selectedDetails = null;
      _lastError = null;
      notifyListeners();
    }
  }

  void _onExtensionEvent(CommanderExtensionEvent rawEvent) {
    if (_isDisposed) return;
    if (!rawEvent.extensionKind.startsWith('flutter_commander:')) {
      return;
    }

    final entry = TimelineEventEntry.fromExtensionEvent(
      extensionKind: rawEvent.extensionKind,
      data: rawEvent.data,
      timestamp: rawEvent.timestamp,
    );

    _events.addFirst(entry);
    while (_events.length > maxEvents) {
      _events.removeLast();
    }

    final matchesSelected = _selectedCommanderId != null &&
        (entry.commanderId == _selectedCommanderId ||
            (entry.commanderId == null &&
                _selectedDetails?.commander == entry.commander));

    switch (entry.kind) {
      case TimelineEventKind.created:
      case TimelineEventKind.disposed:
        _scheduleRefresh();
      case TimelineEventKind.stateChanged:
        if (matchesSelected) {
          _lastOldState = entry.oldState;
          _lastNewState = entry.newState;
          _scheduleInspectSelected();
        }
      case TimelineEventKind.commandStarted:
        _adjustCommanderActiveExecutions(entry, 1);
        if (matchesSelected) {
          _scheduleInspectSelected();
        }
      case TimelineEventKind.commandFinished:
        _adjustCommanderActiveExecutions(entry, -1);
        if (matchesSelected) {
          _scheduleInspectSelected();
        }
      case TimelineEventKind.intentDropped:
      case TimelineEventKind.commandRestarted:
      case TimelineEventKind.effectEmitted:
        if (matchesSelected) {
          _scheduleInspectSelected();
        }
      case TimelineEventKind.unknown:
        break;
    }

    notifyListeners();
  }

  void _scheduleRefresh() {
    _debouncedRefreshTimer?.cancel();
    _debouncedRefreshTimer = Timer(const Duration(milliseconds: 120), () {
      if (!_isDisposed && _client.connectedState.value) {
        unawaited(refresh());
      }
    });
  }

  void _scheduleInspectSelected() {
    _debouncedInspectTimer?.cancel();
    _debouncedInspectTimer = Timer(const Duration(milliseconds: 120), () {
      final id = _selectedCommanderId;
      if (!_isDisposed && _client.connectedState.value && id != null) {
        unawaited(_inspectCommander(id));
      }
    });
  }

  /// Refreshes the list of live commanders and re-inspects the selected one.
  Future<void> refresh() async {
    if (_isDisposed || !_client.connectedState.value) return;
    _isRefreshing = true;
    _lastError = null;
    notifyListeners();

    try {
      final response =
          await _client.callExtension('ext.flutter_commander.list');
      final rawList = response['commanders'];
      final parsed = <LiveCommanderSummary>[];
      if (rawList is List<Object?>) {
        for (final item in rawList) {
          if (item is Map<Object?, Object?>) {
            parsed.add(
              LiveCommanderSummary.fromJson(
                item.map<String, Object?>(
                  (k, v) => MapEntry<String, Object?>(k.toString(), v),
                ),
              ),
            );
          }
        }
      }
      _commanders = parsed;

      final selectedStillExists = _selectedCommanderId != null &&
          parsed.any((c) => c.id == _selectedCommanderId);
      if (!selectedStillExists) {
        _selectedCommanderId = parsed.isNotEmpty ? parsed.first.id : null;
        _selectedDetails = null;
        _lastOldState = null;
        _lastNewState = null;
        _selectedEvent = null;
      }

      if (_selectedCommanderId != null) {
        await _inspectCommander(_selectedCommanderId!);
      }
    } catch (error) {
      _lastError = 'Failed to fetch commanders: $error';
    } finally {
      _isRefreshing = false;
      if (!_isDisposed) {
        notifyListeners();
      }
    }
  }

  /// Selects a live commander by [id] and fetches its full details.
  Future<void> selectCommander(String id) async {
    if (_isDisposed || _selectedCommanderId == id) return;
    _selectedCommanderId = id;
    _selectedDetails = null;
    _selectedEvent = null;
    _lastOldState = null;
    _lastNewState = null;

    // Seed last state diff from the most recent recorded event for this commander.
    for (final entry in _events) {
      if (entry.kind == TimelineEventKind.stateChanged &&
          entry.commanderId == id) {
        _lastOldState = entry.oldState;
        _lastNewState = entry.newState;
        break;
      }
    }

    notifyListeners();
    if (_client.connectedState.value) {
      await _inspectCommander(id);
    }
  }

  Future<void> _inspectCommander(String id) async {
    try {
      final response = await _client.callExtension(
        'ext.flutter_commander.inspect',
        args: <String, String>{'id': id},
      );
      if (_isDisposed || _selectedCommanderId != id) return;
      final previousState = _selectedDetails?.state;
      final details = CommanderDetails.fromJson(response);
      _selectedDetails = details;
      if (_lastNewState == null &&
          previousState != null &&
          previousState != details.state) {
        _lastOldState = previousState;
        _lastNewState = details.state;
      }
      _lastError = null;
      _syncSummaryFromDetails(details);
    } catch (error) {
      if (_isDisposed || _selectedCommanderId != id) return;
      _lastError = 'Failed to inspect commander "$id": $error';
    } finally {
      if (!_isDisposed) {
        notifyListeners();
      }
    }
  }

  void _adjustCommanderActiveExecutions(TimelineEventEntry entry, int delta) {
    final index = entry.commanderId != null
        ? _commanders.indexWhere((c) => c.id == entry.commanderId)
        : (entry.commander != null
            ? _commanders.indexWhere((c) => c.type == entry.commander)
            : -1);
    if (index == -1) return;
    final current = _commanders[index];
    final nextActive = current.activeExecutions + delta;
    final clampedActive = nextActive < 0 ? 0 : nextActive;
    if (clampedActive == current.activeExecutions) return;
    final updated = List<LiveCommanderSummary>.from(_commanders);
    updated[index] = LiveCommanderSummary(
      id: current.id,
      type: current.type,
      activeExecutions: clampedActive,
      commandCount: current.commandCount,
      hasUndoRedo: current.hasUndoRedo,
      canUndo: current.canUndo,
      canRedo: current.canRedo,
      undoCount: current.undoCount,
      redoCount: current.redoCount,
    );
    _commanders = updated;
  }

  void _syncSummaryFromDetails(CommanderDetails details) {
    final index = _commanders.indexWhere((c) => c.id == details.id);
    if (index == -1) return;
    final updated = List<LiveCommanderSummary>.from(_commanders);
    updated[index] = LiveCommanderSummary(
      id: details.id,
      type: details.commander,
      activeExecutions: details.activeExecutions,
      commandCount: details.commands.length,
      hasUndoRedo: details.hasUndoRedo,
      canUndo: details.canUndo,
      canRedo: details.canRedo,
      undoCount: details.undoCount,
      redoCount: details.redoCount,
    );
    _commanders = updated;
  }

  /// Selects a timeline event to inspect its transition diff, or clears with `null`.
  void selectEvent(TimelineEventEntry? event) {
    if (_selectedEvent == event) return;
    _selectedEvent = event;
    notifyListeners();
  }

  /// Updates the active timeline filter chip.
  void setFilter(TimelineEventFilter filter) {
    if (_activeFilter == filter) return;
    _activeFilter = filter;
    notifyListeners();
  }

  /// Updates the search query used to filter commanders and timeline events.
  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  /// Clears all recorded timeline events.
  void clearEvents() {
    _events.clear();
    _selectedEvent = null;
    notifyListeners();
  }

  /// Triggers remote `undo()` on the currently selected commander.
  Future<void> undo() => _runUndoRedo('ext.flutter_commander.undo');

  /// Triggers remote `redo()` on the currently selected commander.
  Future<void> redo() => _runUndoRedo('ext.flutter_commander.redo');

  Future<void> _runUndoRedo(String method) async {
    final id = _selectedCommanderId;
    final details = _selectedDetails;
    if (_isDisposed ||
        !_client.connectedState.value ||
        id == null ||
        details == null ||
        !details.hasUndoRedo ||
        _isPerformingUndoRedo) {
      return;
    }

    _isPerformingUndoRedo = true;
    _lastError = null;
    notifyListeners();

    final oldState = details.state;
    try {
      final response = await _client.callExtension(
        method,
        args: <String, String>{'id': id},
      );
      if (_isDisposed || _selectedCommanderId != id) return;
      final updated = CommanderDetails.fromJson(response);
      _selectedDetails = updated;
      _selectedEvent = null;
      _lastOldState = oldState;
      _lastNewState = updated.state;
      _syncSummaryFromDetails(updated);
    } catch (error) {
      if (!_isDisposed) {
        _lastError = 'Time-travel action failed: $error';
      }
    } finally {
      _isPerformingUndoRedo = false;
      if (!_isDisposed) {
        notifyListeners();
      }
    }
  }

  /// Builds a compact JSON diagnostic snapshot for copying into AI agents.
  String buildAiSnapshot({int maxEvents = 30}) {
    return buildAiSnapshotJson(
      commanders: _commanders,
      selectedCommander: _selectedDetails,
      recentEvents: events,
      stateDiff: currentStateDiff,
      maxEvents: maxEvents,
    );
  }

  /// Decodes a raw JSON string payload returned by `Response.json` safely.
  static Map<String, Object?> decodeExtensionPayload(
    Map<String, Object?>? json,
  ) {
    if (json == null) return const <String, Object?>{};
    final result = json['result'];
    if (result is String) {
      final decoded = jsonDecode(result);
      if (decoded is Map<Object?, Object?>) {
        return decoded.map<String, Object?>(
          (k, v) => MapEntry<String, Object?>(k.toString(), v),
        );
      }
    }
    return json;
  }

  @override
  void dispose() {
    _isDisposed = true;
    _debouncedRefreshTimer?.cancel();
    _debouncedInspectTimer?.cancel();
    unawaited(_eventSubscription?.cancel());
    _client.connectedState.removeListener(_onConnectionChanged);
    super.dispose();
  }
}
