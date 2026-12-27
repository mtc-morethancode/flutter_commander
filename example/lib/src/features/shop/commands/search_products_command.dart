import 'dart:async';

import 'package:flutter_commander/flutter_commander.dart';

import '../../../core/services/catalog_service.dart';
import '../commander/shop_effect.dart';
import '../commander/shop_state.dart';
import '../intents/shop_intents.dart';

/// Handles live product queries with [ExecutionPolicy.restart].
///
/// If the user types rapidly, previous in-flight queries are automatically
/// cancelled via [CommandScope.race], ensuring only the latest query mutates
/// presentation state. Also chains [TrackAnalyticsIntent] directly from the
/// command layer.
class SearchProductsCommand
    extends Command<SearchProductsIntent, ShopState, ShopEffect> {
  final CatalogService _catalogService;

  SearchProductsCommand(this._catalogService);

  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(
    CommandScope<ShopState, ShopEffect> scope,
    SearchProductsIntent intent,
  ) async {
    final query = intent.query.trim();

    scope.updateState((s) => s.copyWith(
          searchQuery: query,
          isSearching: query.isNotEmpty,
        ));

    if (query.isEmpty) {
      scope.updateState((s) => s.copyWith(
            searchResults: const [],
            isSearching: false,
          ));
      return;
    }

    // Chain analytics tracking directly inside the command.
    unawaited(scope.dispatch(TrackAnalyticsIntent('search:$query')));

    // Race service call against cancellation so restarts abort immediately.
    final results = await scope.race(_catalogService.searchProducts(query));

    scope.updateState((s) => s.copyWith(
          searchResults: results,
          isSearching: false,
        ));
  }
}
