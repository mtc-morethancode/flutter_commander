// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_commander/flutter_commander.dart';

import '../commander/shop_commander.dart';
import '../commander/shop_effect.dart';
import '../commander/shop_state.dart';
import '../intents/shop_intents.dart';
import 'widgets/analytics_section.dart';
import 'widgets/checkout_section.dart';
import 'widgets/search_section.dart';
import 'widgets/vip_discount_section.dart';

/// Main screen for the Shop feature.
class ShopPage
    extends CommanderView<ShopCommander, ShopIntent, ShopState, ShopEffect> {
  const ShopPage({super.key});

  @override
  bool shouldRebuild(ShopState previous, ShopState current) =>
      previous.cartItemCount != current.cartItemCount;

  @override
  void onEffect(BuildContext context, ShopEffect effect) {
    switch (effect) {
      case ShowSnackbarEffect(:final message):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );

      case OrderConfirmedEffect(:final confirmation):
        showDialog<void>(
          context: context,
          builder: (dialogCtx) => AlertDialog(
            icon: const Icon(Icons.check_circle, color: Colors.green, size: 48),
            title: const Text('Order Confirmed!'),
            content: Text(
              'Order #${confirmation.orderId} was processed for '
              '\$${confirmation.totalAmount.toStringAsFixed(2)}.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('Great!'),
              ),
            ],
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context, ShopState state) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('flutter_commander Enterprise Store'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: Badge(
              label: Text('${state.cartItemCount}'),
              isLabelVisible: state.cartItemCount > 0,
              child: const Icon(Icons.shopping_cart_outlined),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          SearchSection(),
          SizedBox(height: 16),
          VipDiscountSection(),
          SizedBox(height: 16),
          CheckoutSection(),
          SizedBox(height: 16),
          AnalyticsSection(),
        ],
      ),
    );
  }
}
