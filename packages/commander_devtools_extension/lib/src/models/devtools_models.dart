import 'dart:convert';

/// Filter options for the Execution Timeline panel.
enum TimelineEventFilter {
  /// Show all recorded events.
  all('All'),

  /// Show completed command executions.
  completed('Completed'),

  /// Show emitted one-shot side effects.
  effects('Effects'),

  /// Show dropped intents (drop policy or throttle).
  dropped('Dropped'),

  /// Show restarted command executions.
  restarted('Restarted'),

  /// Show command executions that finished with an error.
  errors('Errors');

  const TimelineEventFilter(this.label);

  /// Display label for filter chips.
  final String label;
}

/// Normalized event categories emitted by `flutter_commander` v2.2.0.
enum TimelineEventKind {
  created,
  disposed,
  stateChanged,
  effectEmitted,
  intentDropped,
  commandStarted,
  commandRestarted,
  commandFinished,
  unknown,
}

/// Summary metadata for a live `Commander` returned by `ext.flutter_commander.list`.
class LiveCommanderSummary {
  const LiveCommanderSummary({
    required this.id,
    required this.type,
    required this.activeExecutions,
    required this.commandCount,
    this.hasUndoRedo = false,
    this.canUndo = false,
    this.canRedo = false,
    this.undoCount = 0,
    this.redoCount = 0,
  });

  /// Unique debug inspection ID (e.g. `commander_1`).
  final String id;

  /// Runtime class name of the commander.
  final String type;

  /// Number of currently running command executions.
  final int activeExecutions;

  /// Number of registered commands on this commander.
  final int commandCount;

  /// Whether this commander mixes in `UndoRedoMixin`.
  final bool hasUndoRedo;

  /// Whether undo is currently available.
  final bool canUndo;

  /// Whether redo is currently available.
  final bool canRedo;

  /// Number of entries in the undo history stack.
  final int undoCount;

  /// Number of entries in the redo history stack.
  final int redoCount;

  factory LiveCommanderSummary.fromJson(Map<String, Object?> json) {
    return LiveCommanderSummary(
      id: json['id'] as String? ?? 'unknown',
      type: (json['type'] ?? json['commander']) as String? ?? 'Commander',
      activeExecutions: _asInt(json['activeExecutions']),
      commandCount: _asInt(json['commandCount']),
      hasUndoRedo: json['hasUndoRedo'] as bool? ?? false,
      canUndo: json['canUndo'] as bool? ?? false,
      canRedo: json['canRedo'] as bool? ?? false,
      undoCount: _asInt(json['undoCount']),
      redoCount: _asInt(json['redoCount']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'type': type,
        'activeExecutions': activeExecutions,
        'commandCount': commandCount,
        'hasUndoRedo': hasUndoRedo,
        'canUndo': canUndo,
        'canRedo': canRedo,
        'undoCount': undoCount,
        'redoCount': redoCount,
      };
}

/// Metadata for a single registered command inside a commander.
class CommandInfo {
  const CommandInfo({
    required this.intentType,
    required this.commandType,
    required this.policy,
    this.debounceMs,
    this.throttleMs,
    this.hasRetry = false,
    this.isRunning = false,
    this.activeCount = 0,
  });

  /// Runtime type name of the handled intent.
  final String intentType;

  /// Runtime type name of the command implementation.
  final String commandType;

  /// Concurrency policy name (`drop`, `restart`, `queue`, `concurrent`).
  final String policy;

  /// Optional debounce duration in milliseconds.
  final int? debounceMs;

  /// Optional leading-edge throttle duration in milliseconds.
  final int? throttleMs;

  /// Whether this command configures a multi-attempt `RetryPolicy`.
  final bool hasRetry;

  /// Whether at least one execution of this command is running.
  final bool isRunning;

  /// Number of active executions for this command.
  final int activeCount;

  factory CommandInfo.fromJson(Map<String, Object?> json) {
    return CommandInfo(
      intentType: json['intentType'] as String? ?? 'UnknownIntent',
      commandType: json['commandType'] as String? ?? 'UnknownCommand',
      policy: json['policy'] as String? ?? 'concurrent',
      debounceMs: json['debounceMs'] is num
          ? (json['debounceMs'] as num).toInt()
          : null,
      throttleMs: json['throttleMs'] is num
          ? (json['throttleMs'] as num).toInt()
          : null,
      hasRetry: json['hasRetry'] as bool? ?? false,
      isRunning: json['isRunning'] as bool? ?? false,
      activeCount: _asInt(json['activeCount']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'intentType': intentType,
        'commandType': commandType,
        'policy': policy,
        if (debounceMs != null) 'debounceMs': debounceMs,
        if (throttleMs != null) 'throttleMs': throttleMs,
        'hasRetry': hasRetry,
        'isRunning': isRunning,
        'activeCount': activeCount,
      };
}

/// Full diagnostic payload returned by `ext.flutter_commander.inspect`,
/// `ext.flutter_commander.undo`, `ext.flutter_commander.redo`, and
/// `ext.flutter_commander.snapshot`.
class CommanderDetails {
  const CommanderDetails({
    required this.id,
    required this.commander,
    this.intentType,
    this.stateType,
    this.effectType,
    this.isInitialized = true,
    this.isDisposed = false,
    this.state = '',
    this.activeExecutions = 0,
    this.commands = const <CommandInfo>[],
    this.hasUndoRedo = false,
    this.canUndo = false,
    this.canRedo = false,
    this.undoCount = 0,
    this.redoCount = 0,
  });

  /// Unique debug inspection ID.
  final String id;

  /// Commander runtime type name.
  final String commander;

  /// Optional intent base type name.
  final String? intentType;

  /// Optional state type name.
  final String? stateType;

  /// Optional effect type name.
  final String? effectType;

  /// Whether `onInit` has completed.
  final bool isInitialized;

  /// Whether the commander has been disposed.
  final bool isDisposed;

  /// Serialized state string (`state.toString()` or JSON string).
  final String state;

  /// Active command execution count.
  final int activeExecutions;

  /// Registered commands and their live counters.
  final List<CommandInfo> commands;

  /// Whether this commander mixes in `UndoRedoMixin`.
  final bool hasUndoRedo;

  /// Whether undo is currently available.
  final bool canUndo;

  /// Whether redo is currently available.
  final bool canRedo;

  /// Number of undo snapshots stored.
  final int undoCount;

  /// Number of redo snapshots stored.
  final int redoCount;

  factory CommanderDetails.fromJson(Map<String, Object?> json) {
    final rawCommands = json['commands'];
    final commands = <CommandInfo>[];
    if (rawCommands is List<Object?>) {
      for (final item in rawCommands) {
        if (item is Map<Object?, Object?>) {
          commands.add(CommandInfo.fromJson(_stringKeyMap(item)));
        }
      }
    }

    return CommanderDetails(
      id: json['id'] as String? ?? 'unknown',
      commander: (json['commander'] ?? json['type']) as String? ?? 'Commander',
      intentType: json['intentType'] as String?,
      stateType: json['stateType'] as String?,
      effectType: json['effectType'] as String?,
      isInitialized: json['isInitialized'] as bool? ?? true,
      isDisposed: json['isDisposed'] as bool? ?? false,
      state: json['state']?.toString() ?? '',
      activeExecutions: _asInt(json['activeExecutions']),
      commands: commands,
      hasUndoRedo: json['hasUndoRedo'] as bool? ?? false,
      canUndo: json['canUndo'] as bool? ?? false,
      canRedo: json['canRedo'] as bool? ?? false,
      undoCount: _asInt(json['undoCount']),
      redoCount: _asInt(json['redoCount']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'commander': commander,
        if (intentType != null) 'intentType': intentType,
        if (stateType != null) 'stateType': stateType,
        if (effectType != null) 'effectType': effectType,
        'isInitialized': isInitialized,
        'isDisposed': isDisposed,
        'state': state,
        'activeExecutions': activeExecutions,
        'commands': commands.map((c) => c.toJson()).toList(),
        'hasUndoRedo': hasUndoRedo,
        'canUndo': canUndo,
        'canRedo': canRedo,
        'undoCount': undoCount,
        'redoCount': redoCount,
      };
}

/// A single extension event recorded in the Execution Timeline ring buffer.
class TimelineEventEntry {
  const TimelineEventEntry({
    required this.timestamp,
    required this.extensionKind,
    required this.kind,
    this.commanderId,
    this.commander,
    this.command,
    this.intent,
    this.policy,
    this.durationMs,
    this.status,
    this.oldState,
    this.newState,
    this.effect,
    this.rawData = const <String, Object?>{},
  });

  final DateTime timestamp;
  final String extensionKind;
  final TimelineEventKind kind;
  final String? commanderId;
  final String? commander;
  final String? command;
  final String? intent;
  final String? policy;
  final int? durationMs;
  final String? status;
  final String? oldState;
  final String? newState;
  final String? effect;
  final Map<String, Object?> rawData;

  factory TimelineEventEntry.fromExtensionEvent({
    required String extensionKind,
    required Map<String, Object?> data,
    DateTime? timestamp,
  }) {
    final kind = switch (extensionKind) {
      'flutter_commander:created' => TimelineEventKind.created,
      'flutter_commander:disposed' => TimelineEventKind.disposed,
      'flutter_commander:state_changed' => TimelineEventKind.stateChanged,
      'flutter_commander:effect_emitted' => TimelineEventKind.effectEmitted,
      'flutter_commander:intent_dropped' => TimelineEventKind.intentDropped,
      'flutter_commander:command_started' => TimelineEventKind.commandStarted,
      'flutter_commander:command_restarted' =>
        TimelineEventKind.commandRestarted,
      'flutter_commander:command_finished' => TimelineEventKind.commandFinished,
      _ => TimelineEventKind.unknown,
    };

    return TimelineEventEntry(
      timestamp: timestamp ?? DateTime.now(),
      extensionKind: extensionKind,
      kind: kind,
      commanderId: data['commanderId'] as String?,
      commander: data['commander'] as String?,
      command: data['command'] as String?,
      intent: data['intent'] as String?,
      policy: data['policy'] as String?,
      durationMs: data['durationMs'] is num
          ? (data['durationMs'] as num).toInt()
          : null,
      status: data['status'] as String?,
      oldState: data['oldState']?.toString(),
      newState: data['newState']?.toString(),
      effect: data['effect']?.toString(),
      rawData: Map<String, Object?>.unmodifiable(data),
    );
  }

  /// Short human-readable label describing the event.
  String get shortLabel {
    return switch (kind) {
      TimelineEventKind.created => 'Created',
      TimelineEventKind.disposed => 'Disposed',
      TimelineEventKind.stateChanged => 'State Changed',
      TimelineEventKind.effectEmitted => 'Effect Emitted',
      TimelineEventKind.intentDropped => 'Dropped',
      TimelineEventKind.commandStarted => 'Started',
      TimelineEventKind.commandRestarted => 'Restarted',
      TimelineEventKind.commandFinished => switch (status) {
          'error' => 'Error',
          'cancelled' => 'Cancelled',
          'dropped' => 'Dropped',
          _ => 'Completed',
        },
      TimelineEventKind.unknown => extensionKind,
    };
  }

  /// Whether this event matches the active [filter].
  bool matchesFilter(TimelineEventFilter filter) {
    return switch (filter) {
      TimelineEventFilter.all => true,
      TimelineEventFilter.completed =>
        kind == TimelineEventKind.commandFinished && status == 'completed',
      TimelineEventFilter.effects => kind == TimelineEventKind.effectEmitted,
      TimelineEventFilter.dropped => kind == TimelineEventKind.intentDropped ||
          (kind == TimelineEventKind.commandFinished && status == 'dropped'),
      TimelineEventFilter.restarted =>
        kind == TimelineEventKind.commandRestarted,
      TimelineEventFilter.errors =>
        kind == TimelineEventKind.commandFinished && status == 'error',
    };
  }

  /// Whether this event matches a case-insensitive search [query].
  bool matchesQuery(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return true;
    return (commander?.toLowerCase().contains(normalized) ?? false) ||
        (commanderId?.toLowerCase().contains(normalized) ?? false) ||
        (command?.toLowerCase().contains(normalized) ?? false) ||
        (intent?.toLowerCase().contains(normalized) ?? false) ||
        (policy?.toLowerCase().contains(normalized) ?? false) ||
        (status?.toLowerCase().contains(normalized) ?? false) ||
        (effect?.toLowerCase().contains(normalized) ?? false) ||
        shortLabel.toLowerCase().contains(normalized);
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'timestamp': timestamp.toIso8601String(),
        'event': extensionKind,
        if (commanderId != null) 'commanderId': commanderId,
        if (commander != null) 'commander': commander,
        if (command != null) 'command': command,
        if (intent != null) 'intent': intent,
        if (policy != null) 'policy': policy,
        if (durationMs != null) 'durationMs': durationMs,
        if (status != null) 'status': status,
        if (effect != null) 'effect': effect,
        if (oldState != null) 'oldState': oldState,
        if (newState != null) 'newState': newState,
      };
}

/// Kind of line inside a computed state diff.
enum StateDiffLineType { unchanged, added, removed }

/// A single rendered line from [computeStateDiff].
class StateDiffLine {
  const StateDiffLine({
    required this.type,
    required this.text,
  });

  final StateDiffLineType type;
  final String text;

  String get prefix => switch (type) {
        StateDiffLineType.added => '+',
        StateDiffLineType.removed => '-',
        StateDiffLineType.unchanged => ' ',
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StateDiffLine &&
          runtimeType == other.runtimeType &&
          type == other.type &&
          text == other.text;

  @override
  int get hashCode => Object.hash(type, text);

  @override
  String toString() => '$prefix $text';
}

/// Computes a readable line/field diff between [oldState] and [newState].
///
/// Supports JSON objects, Dart `ClassName(field: value, ...)` representations,
/// and arbitrary multi-line strings.
List<StateDiffLine> computeStateDiff(String? oldState, String? newState) {
  final oldFormatted = formatStatePretty(oldState);
  final newFormatted = formatStatePretty(newState);

  if (oldFormatted.isEmpty && newFormatted.isEmpty) {
    return const <StateDiffLine>[];
  }
  if (oldFormatted == newFormatted) {
    return newFormatted
        .split('\n')
        .map((line) =>
            StateDiffLine(type: StateDiffLineType.unchanged, text: line))
        .toList(growable: false);
  }
  if (oldFormatted.isEmpty) {
    return newFormatted
        .split('\n')
        .map((line) => StateDiffLine(type: StateDiffLineType.added, text: line))
        .toList(growable: false);
  }
  if (newFormatted.isEmpty) {
    return oldFormatted
        .split('\n')
        .map((line) =>
            StateDiffLine(type: StateDiffLineType.removed, text: line))
        .toList(growable: false);
  }

  final oldLines = oldFormatted.split('\n');
  final newLines = newFormatted.split('\n');

  // Use LCS for accurate minimal diffs on state payloads.
  final m = oldLines.length;
  final n = newLines.length;

  // Guard against extremely large strings falling back to a simple comparison.
  if (m * n > 250000) {
    final result = <StateDiffLine>[];
    final maxLen = m > n ? m : n;
    for (var i = 0; i < maxLen; i++) {
      final a = i < m ? oldLines[i] : null;
      final b = i < n ? newLines[i] : null;
      if (a == b && a != null) {
        result.add(StateDiffLine(type: StateDiffLineType.unchanged, text: a));
      } else {
        if (a != null) {
          result.add(StateDiffLine(type: StateDiffLineType.removed, text: a));
        }
        if (b != null) {
          result.add(StateDiffLine(type: StateDiffLineType.added, text: b));
        }
      }
    }
    return result;
  }

  final dp = List<List<int>>.generate(
    m + 1,
    (_) => List<int>.filled(n + 1, 0),
  );
  for (var i = m - 1; i >= 0; i--) {
    for (var j = n - 1; j >= 0; j--) {
      if (oldLines[i] == newLines[j]) {
        dp[i][j] = 1 + dp[i + 1][j + 1];
      } else {
        dp[i][j] = dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1];
      }
    }
  }

  final diff = <StateDiffLine>[];
  var i = 0;
  var j = 0;
  while (i < m && j < n) {
    if (oldLines[i] == newLines[j]) {
      diff.add(StateDiffLine(
        type: StateDiffLineType.unchanged,
        text: oldLines[i],
      ));
      i++;
      j++;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      diff.add(StateDiffLine(
        type: StateDiffLineType.removed,
        text: oldLines[i],
      ));
      i++;
    } else {
      diff.add(StateDiffLine(
        type: StateDiffLineType.added,
        text: newLines[j],
      ));
      j++;
    }
  }
  while (i < m) {
    diff.add(StateDiffLine(type: StateDiffLineType.removed, text: oldLines[i]));
    i++;
  }
  while (j < n) {
    diff.add(StateDiffLine(type: StateDiffLineType.added, text: newLines[j]));
    j++;
  }
  return diff;
}

/// Formats JSON or Dart `toString()` payloads onto readable indented lines.
String formatStatePretty(String? raw) {
  if (raw == null) return '';
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';

  // 1. Try decoding JSON directly.
  if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
      (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
    try {
      final decoded = jsonDecode(trimmed);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      // Fall through to structured Dart formatting.
    }
  }

  // 2. If it already contains newlines, return normalized text.
  if (trimmed.contains('\n')) return trimmed;

  // 3. Pretty-print top-level Dart `ClassName(a: 1, b: 2)` style strings.
  final openParen = trimmed.indexOf('(');
  if (openParen > 0 && trimmed.endsWith(')')) {
    final name = trimmed.substring(0, openParen).trim();
    final inner = trimmed.substring(openParen + 1, trimmed.length - 1).trim();
    if (inner.isEmpty) return '$name()';

    final parts = _splitTopLevel(inner, ',');
    if (parts.length > 1 || parts.first.contains(':')) {
      final buffer = StringBuffer('$name(\n');
      for (final part in parts) {
        buffer.writeln('  ${part.trim()},');
      }
      buffer.write(')');
      return buffer.toString();
    }
  }

  return trimmed;
}

List<String> _splitTopLevel(String input, String delimiter) {
  final parts = <String>[];
  var depth = 0;
  var start = 0;
  String? quote;
  var escaped = false;

  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (quote != null) {
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == quote) {
        quote = null;
      }
      continue;
    }

    if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == '(' || ch == '[' || ch == '{') {
      depth++;
    } else if (ch == ')' || ch == ']' || ch == '}') {
      if (depth > 0) depth--;
    } else if (ch == delimiter && depth == 0) {
      parts.add(input.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(input.substring(start));
  return parts;
}

/// Builds a compact JSON diagnostic snapshot suitable for pasting directly
/// into AI coding agents.
String buildAiSnapshotJson({
  required List<LiveCommanderSummary> commanders,
  CommanderDetails? selectedCommander,
  List<TimelineEventEntry> recentEvents = const <TimelineEventEntry>[],
  List<StateDiffLine> stateDiff = const <StateDiffLine>[],
  int maxEvents = 30,
  DateTime? generatedAt,
}) {
  final cappedEvents = recentEvents.length > maxEvents
      ? recentEvents.sublist(0, maxEvents)
      : recentEvents;

  final changedLines = stateDiff
      .where((line) => line.type != StateDiffLineType.unchanged)
      .map((line) => line.toString())
      .toList(growable: false);

  final payload = <String, Object?>{
    'tool': 'flutter_commander_devtools',
    'version': '2.2.0',
    'generatedAt': (generatedAt ?? DateTime.now()).toIso8601String(),
    'liveCommanderCount': commanders.length,
    'totalActiveExecutions': commanders.fold<int>(
      0,
      (sum, c) => sum + c.activeExecutions,
    ),
    'commanders': commanders.map((c) => c.toJson()).toList(growable: false),
    if (selectedCommander != null)
      'selectedCommander': selectedCommander.toJson(),
    if (changedLines.isNotEmpty) 'stateDiff': changedLines,
    'recentEvents': cappedEvents.map((e) => e.toJson()).toList(growable: false),
  };

  return const JsonEncoder.withIndent('  ').convert(payload);
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return 0;
}

Map<String, Object?> _stringKeyMap(Map<Object?, Object?> input) {
  return input.map<String, Object?>(
    (key, value) => MapEntry<String, Object?>(key.toString(), value),
  );
}
