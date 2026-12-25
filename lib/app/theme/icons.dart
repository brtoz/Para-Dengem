import 'package:material_ui/material_ui.dart';

/// Veritabanında saklanan ikon anahtarları. Sabit harita olması, yayın derlemesinde
/// kullanılmayan ikonların yazı tipinden atılabilmesi için gereklidir.
abstract final class KeseIcons {
  static const Map<String, IconData> category = {
    'cart': Icons.shopping_cart_outlined,
    'restaurant': Icons.restaurant_outlined,
    'coffee': Icons.local_cafe_outlined,
    'transport': Icons.directions_bus_outlined,
    'car': Icons.directions_car_outlined,
    'fuel': Icons.local_gas_station_outlined,
    'home': Icons.home_outlined,
    'receipt': Icons.receipt_long_outlined,
    'phone': Icons.smartphone_outlined,
    'bag': Icons.shopping_bag_outlined,
    'clothes': Icons.checkroom_outlined,
    'health': Icons.favorite_outline,
    'sport': Icons.fitness_center_outlined,
    'movie': Icons.movie_outlined,
    'travel': Icons.flight_outlined,
    'subscription': Icons.subscriptions_outlined,
    'school': Icons.school_outlined,
    'child': Icons.child_care_outlined,
    'pets': Icons.pets_outlined,
    'gift': Icons.card_giftcard_outlined,
    'work': Icons.work_outline,
    'payments': Icons.payments_outlined,
    'percent': Icons.percent,
    'refund': Icons.replay,
    'more': Icons.more_horiz,
  };

  static const Map<String, IconData> account = {
    'wallet': Icons.account_balance_wallet_outlined,
    'bank': Icons.account_balance_outlined,
    'card': Icons.credit_card,
    'savings': Icons.savings_outlined,
  };

  static IconData of(String key) => key == 'transfer' ? transfer : category[key] ?? account[key] ?? Icons.more_horiz;

  // Yön ikonları: renk tek başına anlam taşımaz (§6.1/3).
  static const income = Icons.arrow_downward;
  static const expense = Icons.arrow_upward;
  static const transfer = Icons.swap_horiz;
  static const warning = Icons.warning_amber_rounded;
}
