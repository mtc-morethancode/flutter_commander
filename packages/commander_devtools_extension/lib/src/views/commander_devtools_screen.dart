// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/commander_devtools_controller.dart';
import '../models/devtools_models.dart';

/// Responsive 3-panel DevTools screen for inspecting `flutter_commander` v2.2.0.
class CommanderDevToolsScreen extends StatefulWidget {
  const CommanderDevToolsScreen({
    super.key,
    required this.controller,
  });

  final CommanderDevToolsController controller;

  @override
  State<CommanderDevToolsScreen> createState() =>
      _CommanderDevToolsScreenState();
}

class _CommanderDevToolsScreenState extends State<CommanderDevToolsScreen>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _searchController;
  late final TabController _inspectorTabController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _inspectorTabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _inspectorTabController.dispose();
    super.dispose();
  }

  Future<void> _copyAiSnapshot(BuildContext context) async {
    final snapshot = widget.controller.buildAiSnapshot();
    await Clipboard.setData(ClipboardData(text: snapshot));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('AI diagnostic snapshot copied to clipboard.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _copyStateText(BuildContext context, String stateText) async {
    await Clipboard.setData(ClipboardData(text: stateText));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('State payload copied to clipboard.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _handleEventTap(TimelineEventEntry entry) {
    final controller = widget.controller;
    if (entry.kind == TimelineEventKind.stateChanged) {
      controller.selectEvent(
        controller.selectedEvent == entry ? null : entry,
      );
      _inspectorTabController.animateTo(0);
    } else if (entry.commanderId != null) {
      controller.selectCommander(entry.commanderId!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;

        return Scaffold(
          backgroundColor: colorScheme.surface,
          body: Column(
            children: <Widget>[
              _Toolbar(
                controller: controller,
                onCopySnapshot: () => _copyAiSnapshot(context),
              ),
              if (controller.lastError != null)
                _ErrorBanner(message: controller.lastError!),
              const Divider(height: 1),
              Expanded(
                child: !controller.isConnected
                    ? const _DisconnectedState()
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          if (constraints.maxWidth >= 960) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                SizedBox(
                                  width: 260,
                                  child: _CommandersPanel(
                                    controller: controller,
                                    searchController: _searchController,
                                  ),
                                ),
                                const VerticalDivider(width: 1),
                                Expanded(
                                  flex: 10,
                                  child: _TimelinePanel(
                                    controller: controller,
                                    onEventTap: _handleEventTap,
                                  ),
                                ),
                                const VerticalDivider(width: 1),
                                Expanded(
                                  flex: 11,
                                  child: _InspectorPanel(
                                    controller: controller,
                                    tabController: _inspectorTabController,
                                    onCopyState: (text) =>
                                        _copyStateText(context, text),
                                  ),
                                ),
                              ],
                            );
                          }

                          return DefaultTabController(
                            length: 3,
                            child: Column(
                              children: <Widget>[
                                TabBar(
                                  tabs: <Widget>[
                                    Tab(
                                      text:
                                          'Commanders (${controller.commanders.length})',
                                    ),
                                    Tab(
                                      text:
                                          'Timeline (${controller.filteredEvents.length})',
                                    ),
                                    const Tab(text: 'Inspector'),
                                  ],
                                ),
                                const Divider(height: 1),
                                Expanded(
                                  child: TabBarView(
                                    children: <Widget>[
                                      _CommandersPanel(
                                        controller: controller,
                                        searchController: _searchController,
                                      ),
                                      _TimelinePanel(
                                        controller: controller,
                                        onEventTap: _handleEventTap,
                                      ),
                                      _InspectorPanel(
                                        controller: controller,
                                        tabController: _inspectorTabController,
                                        onCopyState: (text) =>
                                            _copyStateText(context, text),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.controller,
    required this.onCopySnapshot,
  });

  final CommanderDevToolsController controller;
  final VoidCallback onCopySnapshot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final details = controller.selectedDetails;
    final canUndo = details != null &&
        details.hasUndoRedo &&
        details.canUndo &&
        !controller.isPerformingUndoRedo;
    final canRedo = details != null &&
        details.hasUndoRedo &&
        details.canRedo &&
        !controller.isPerformingUndoRedo;

    return Material(
      color: colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.hub_outlined,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'flutter_commander',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 6),
                _Pill(
                  label: 'v2.2.0',
                  backgroundColor: colorScheme.primaryContainer,
                  foregroundColor: colorScheme.onPrimaryContainer,
                ),
              ],
            ),
            _Pill(
              label: controller.isConnected ? 'Connected' : 'Disconnected',
              backgroundColor: controller.isConnected
                  ? Colors.green.withValues(alpha: 0.16)
                  : colorScheme.errorContainer,
              foregroundColor: controller.isConnected
                  ? Colors.green.shade700
                  : colorScheme.onErrorContainer,
              leadingDotColor:
                  controller.isConnected ? Colors.green : colorScheme.error,
            ),
            _Pill(
              label: '${controller.totalActiveExecutions} active',
              backgroundColor: controller.totalActiveExecutions > 0
                  ? Colors.amber.withValues(alpha: 0.2)
                  : colorScheme.surfaceContainerHighest,
              foregroundColor: controller.totalActiveExecutions > 0
                  ? Colors.amber.shade900
                  : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: details?.hasUndoRedo == true
                  ? 'Undo (${details!.undoCount} available)'
                  : 'Selected commander does not use UndoRedoMixin',
              child: OutlinedButton.icon(
                onPressed: canUndo ? controller.undo : null,
                icon: const Icon(Icons.undo, size: 16),
                label: Text(
                  details?.hasUndoRedo == true
                      ? 'Undo (${details!.undoCount})'
                      : 'Undo',
                ),
              ),
            ),
            Tooltip(
              message: details?.hasUndoRedo == true
                  ? 'Redo (${details!.redoCount} available)'
                  : 'Selected commander does not use UndoRedoMixin',
              child: OutlinedButton.icon(
                onPressed: canRedo ? controller.redo : null,
                icon: const Icon(Icons.redo, size: 16),
                label: Text(
                  details?.hasUndoRedo == true
                      ? 'Redo (${details!.redoCount})'
                      : 'Redo',
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: controller.isConnected ? onCopySnapshot : null,
              icon: const Icon(Icons.auto_awesome, size: 16),
              label: const Text('Copy AI Snapshot'),
            ),
            IconButton(
              tooltip: 'Refresh commanders',
              onPressed: controller.isConnected && !controller.isRefreshing
                  ? controller.refresh
                  : null,
              icon: controller.isRefreshing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: colorScheme.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.error_outline,
            size: 16,
            color: colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _DisconnectedState extends StatelessWidget {
  const _DisconnectedState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.link_off,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'Waiting for a debug app connection…',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Run a Flutter app using flutter_commander v2.2.0 in debug mode.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _CommandersPanel extends StatelessWidget {
  const _CommandersPanel({
    required this.controller,
    required this.searchController,
  });

  final CommanderDevToolsController controller;
  final TextEditingController searchController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final items = controller.filteredCommanders;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  'Live Commanders',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              _Pill(
                label: '${controller.commanders.length}',
                backgroundColor: colorScheme.surfaceContainerHighest,
                foregroundColor: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            controller: searchController,
            onChanged: controller.setSearchQuery,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Filter commanders & events…',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: controller.searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () {
                        searchController.clear();
                        controller.setSearchQuery('');
                      },
                    )
                  : null,
              border: const OutlineInputBorder(),
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Divider(height: 1),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      controller.commanders.isEmpty
                          ? 'No live Commanders registered yet.'
                          : 'No commanders match "${controller.searchQuery}".',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(8),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final isSelected =
                        item.id == controller.selectedCommanderId;
                    return _CommanderCard(
                      summary: item,
                      isSelected: isSelected,
                      onTap: () => controller.selectCommander(item.id),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _CommanderCard extends StatelessWidget {
  const _CommanderCard({
    required this.summary,
    required this.isSelected,
    required this.onTap,
  });

  final LiveCommanderSummary summary;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isSelected
              ? colorScheme.primaryContainer.withValues(alpha: 0.45)
              : colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color:
                isSelected ? colorScheme.primary : colorScheme.outlineVariant,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    summary.type,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (summary.activeExecutions > 0)
                  _Pill(
                    label: '${summary.activeExecutions} running',
                    backgroundColor: Colors.amber.withValues(alpha: 0.2),
                    foregroundColor: Colors.amber.shade900,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              summary.id,
              style: theme.textTheme.labelSmall?.copyWith(
                fontFamily: 'monospace',
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: <Widget>[
                _Pill(
                  label: '${summary.commandCount} cmds',
                  backgroundColor: colorScheme.surfaceContainerHighest,
                  foregroundColor: colorScheme.onSurfaceVariant,
                ),
                if (summary.hasUndoRedo)
                  _Pill(
                    label: 'Undo ${summary.undoCount}/${summary.redoCount}',
                    backgroundColor: colorScheme.secondaryContainer,
                    foregroundColor: colorScheme.onSecondaryContainer,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelinePanel extends StatelessWidget {
  const _TimelinePanel({
    required this.controller,
    required this.onEventTap,
  });

  final CommanderDevToolsController controller;
  final ValueChanged<TimelineEventEntry> onEventTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final events = controller.filteredEvents;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
          child: Row(
            children: <Widget>[
              Text(
                'Execution Timeline',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              _Pill(
                label: '${events.length}',
                backgroundColor: colorScheme.surfaceContainerHighest,
                foregroundColor: colorScheme.onSurfaceVariant,
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: controller.events.isNotEmpty
                    ? controller.clearEvents
                    : null,
                icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                label: const Text('Clear'),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: TimelineEventFilter.values.map((filter) {
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  label: Text(filter.label),
                  selected: controller.activeFilter == filter,
                  onSelected: (_) => controller.setFilter(filter),
                  visualDensity: VisualDensity.compact,
                ),
              );
            }).toList(growable: false),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: events.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      controller.events.isEmpty
                          ? 'Interact with your app to stream live command events.'
                          : 'No events match the active filter.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: events.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final entry = events[index];
                    return _TimelineEventRow(
                      entry: entry,
                      isSelected: controller.selectedEvent == entry,
                      onTap: () => onEventTap(entry),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _TimelineEventRow extends StatelessWidget {
  const _TimelineEventRow({
    required this.entry,
    required this.isSelected,
    required this.onTap,
  });

  final TimelineEventEntry entry;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final style = _eventStyle(entry, colorScheme);

    final subtitleParts = <String>[
      if (entry.commander != null) entry.commander!,
      if (entry.command != null) entry.command!,
      if (entry.intent != null) '← ${entry.intent}',
      if (entry.effect != null) entry.effect!,
    ];

    return InkWell(
      onTap: onTap,
      child: Container(
        color: isSelected
            ? colorScheme.primaryContainer.withValues(alpha: 0.35)
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(style.icon, size: 16, color: style.color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      _Pill(
                        label: entry.shortLabel,
                        backgroundColor: style.color.withValues(alpha: 0.14),
                        foregroundColor: style.color,
                      ),
                      if (entry.policy != null)
                        _Pill(
                          label: entry.policy!,
                          backgroundColor: colorScheme.surfaceContainerHighest,
                          foregroundColor: colorScheme.onSurfaceVariant,
                        ),
                      if (entry.durationMs != null)
                        _Pill(
                          label: '${entry.durationMs}ms',
                          backgroundColor: colorScheme.surfaceContainerHigh,
                          foregroundColor: colorScheme.onSurface,
                        ),
                      Text(
                        _formatTimestamp(entry.timestamp),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontFamily: 'monospace',
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  if (subtitleParts.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      subtitleParts.join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (entry.kind == TimelineEventKind.stateChanged)
              Tooltip(
                message: 'Click to inspect state diff',
                child: Icon(
                  Icons.difference_outlined,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InspectorPanel extends StatelessWidget {
  const _InspectorPanel({
    required this.controller,
    required this.tabController,
    required this.onCopyState,
  });

  final CommanderDevToolsController controller;
  final TabController tabController;
  final ValueChanged<String> onCopyState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final details = controller.selectedDetails;

    if (details == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            controller.commanders.isEmpty
                ? 'No Commander selected.'
                : 'Select a Commander to inspect its state and commands.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                details.commander,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                details.id,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontFamily: 'monospace',
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (details.isDisposed)
                _Pill(
                  label: 'Disposed',
                  backgroundColor: colorScheme.errorContainer,
                  foregroundColor: colorScheme.onErrorContainer,
                )
              else if (details.activeExecutions > 0)
                _Pill(
                  label: '${details.activeExecutions} running',
                  backgroundColor: Colors.amber.withValues(alpha: 0.2),
                  foregroundColor: Colors.amber.shade900,
                ),
            ],
          ),
        ),
        TabBar(
          controller: tabController,
          tabs: <Widget>[
            const Tab(text: 'State Diff'),
            const Tab(text: 'State JSON'),
            Tab(text: 'Commands (${details.commands.length})'),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: TabBarView(
            controller: tabController,
            children: <Widget>[
              _StateDiffTab(controller: controller),
              _StateJsonTab(
                rawState: details.state,
                onCopyState: onCopyState,
              ),
              _CommandsTab(commands: details.commands),
            ],
          ),
        ),
      ],
    );
  }
}

class _StateDiffTab extends StatelessWidget {
  const _StateDiffTab({required this.controller});

  final CommanderDevToolsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final diff = controller.currentStateDiff;

    if (diff.isEmpty) {
      return Center(
        child: Text(
          'No state diff recorded yet.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          color: colorScheme.surfaceContainerLow,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  controller.currentDiffLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (controller.selectedEvent != null)
                TextButton(
                  onPressed: () => controller.selectEvent(null),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('Show latest'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SelectionArea(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: diff.length,
              itemBuilder: (context, index) {
                final line = diff[index];
                final Color? bgColor;
                final Color textColor;
                switch (line.type) {
                  case StateDiffLineType.added:
                    bgColor = Colors.green.withValues(alpha: 0.14);
                    textColor = Colors.green.shade800;
                  case StateDiffLineType.removed:
                    bgColor = Colors.red.withValues(alpha: 0.14);
                    textColor = Colors.red.shade800;
                  case StateDiffLineType.unchanged:
                    bgColor = null;
                    textColor = colorScheme.onSurface;
                }

                return Container(
                  color: bgColor,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 1.5,
                  ),
                  child: Text(
                    '${line.prefix} ${line.text}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: textColor,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _StateJsonTab extends StatelessWidget {
  const _StateJsonTab({
    required this.rawState,
    required this.onCopyState,
  });

  final String rawState;
  final ValueChanged<String> onCopyState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pretty = formatStatePretty(rawState);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          color: theme.colorScheme.surfaceContainerLow,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: <Widget>[
              Text(
                'Formatted state payload',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Copy state',
                onPressed: pretty.isNotEmpty ? () => onCopyState(pretty) : null,
                icon: const Icon(Icons.copy, size: 16),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              pretty.isEmpty ? '<empty state>' : pretty,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                height: 1.45,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CommandsTab extends StatelessWidget {
  const _CommandsTab({required this.commands});

  final List<CommandInfo> commands;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (commands.isEmpty) {
      return Center(
        child: Text(
          'No commands registered on this Commander.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: commands.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final cmd = commands[index];
        return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: cmd.isRunning
                  ? Colors.amber.shade700
                  : colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      cmd.commandType,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (cmd.isRunning)
                    _Pill(
                      label: 'Running (${cmd.activeCount})',
                      backgroundColor: Colors.amber.withValues(alpha: 0.2),
                      foregroundColor: Colors.amber.shade900,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Intent: ${cmd.intentType}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontFamily: 'monospace',
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: <Widget>[
                  _Pill(
                    label: cmd.policy,
                    backgroundColor: colorScheme.primaryContainer,
                    foregroundColor: colorScheme.onPrimaryContainer,
                  ),
                  if (cmd.debounceMs != null)
                    _Pill(
                      label: 'debounce ${cmd.debounceMs}ms',
                      backgroundColor: colorScheme.surfaceContainerHighest,
                      foregroundColor: colorScheme.onSurfaceVariant,
                    ),
                  if (cmd.throttleMs != null)
                    _Pill(
                      label: 'throttle ${cmd.throttleMs}ms',
                      backgroundColor: colorScheme.surfaceContainerHighest,
                      foregroundColor: colorScheme.onSurfaceVariant,
                    ),
                  if (cmd.hasRetry)
                    _Pill(
                      label: 'retry',
                      backgroundColor: colorScheme.tertiaryContainer,
                      foregroundColor: colorScheme.onTertiaryContainer,
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    this.leadingDotColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? leadingDotColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (leadingDotColor != null) ...<Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: leadingDotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: foregroundColor,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}

({IconData icon, Color color}) _eventStyle(
  TimelineEventEntry entry,
  ColorScheme colorScheme,
) {
  return switch (entry.kind) {
    TimelineEventKind.created => (
        icon: Icons.add_circle_outline,
        color: Colors.teal,
      ),
    TimelineEventKind.disposed => (
        icon: Icons.cancel_outlined,
        color: Colors.blueGrey,
      ),
    TimelineEventKind.stateChanged => (
        icon: Icons.sync_alt,
        color: colorScheme.primary,
      ),
    TimelineEventKind.effectEmitted => (
        icon: Icons.bolt_outlined,
        color: Colors.deepPurple,
      ),
    TimelineEventKind.intentDropped => (
        icon: Icons.block,
        color: Colors.orange.shade800,
      ),
    TimelineEventKind.commandStarted => (
        icon: Icons.play_circle_outline,
        color: Colors.cyan.shade700,
      ),
    TimelineEventKind.commandRestarted => (
        icon: Icons.restart_alt,
        color: Colors.indigo,
      ),
    TimelineEventKind.commandFinished => switch (entry.status) {
        'error' => (icon: Icons.error_outline, color: colorScheme.error),
        'dropped' => (icon: Icons.block, color: Colors.orange.shade800),
        'cancelled' => (
            icon: Icons.stop_circle_outlined,
            color: Colors.blueGrey,
          ),
        _ => (icon: Icons.check_circle_outline, color: Colors.green.shade700),
      },
    TimelineEventKind.unknown => (
        icon: Icons.info_outline,
        color: colorScheme.onSurfaceVariant,
      ),
  };
}

String _formatTimestamp(DateTime dt) {
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final ss = dt.second.toString().padLeft(2, '0');
  final ms = dt.millisecond.toString().padLeft(3, '0');
  return '$hh:$mm:$ss.$ms';
}
