import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/generated/app_localizations.dart';
import 'package:zeni/core/ui/visible_on.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';

/// The icons a category can have, by Material Symbols name.
const categoryIcons = <String, IconData>{
  'payments': Icons.payments_outlined,
  'savings': Icons.savings_outlined,
  'sync_alt': Icons.sync_alt,
  'help_outline': Icons.help_outline,
  'home': Icons.home_outlined,
  'restaurant': Icons.restaurant,
  'directions_car': Icons.directions_car_outlined,
  'medical_services': Icons.medical_services_outlined,
  'sports_esports': Icons.sports_esports_outlined,
  'shopping_bag': Icons.shopping_bag_outlined,
  'account_balance': Icons.account_balance_outlined,
  'school': Icons.school_outlined,
  'local_atm': Icons.local_atm,
  'category': Icons.category_outlined,
  'key': Icons.key,
  'real_estate_agent': Icons.real_estate_agent_outlined,
  'bolt': Icons.bolt,
  'water_drop': Icons.water_drop_outlined,
  'wifi': Icons.wifi,
  'shield': Icons.shield_outlined,
  'handyman': Icons.handyman_outlined,
  'shopping_cart': Icons.shopping_cart_outlined,
  'local_gas_station': Icons.local_gas_station_outlined,
  'local_parking': Icons.local_parking,
  'directions_bus': Icons.directions_bus_outlined,
  'train': Icons.train_outlined,
  'build': Icons.build_outlined,
  'local_hospital': Icons.local_hospital_outlined,
  'local_pharmacy': Icons.local_pharmacy_outlined,
  'health_and_safety': Icons.health_and_safety_outlined,
  'local_activity': Icons.local_activity_outlined,
  'fitness_center': Icons.fitness_center,
  'beach_access': Icons.beach_access_outlined,
  'subscriptions': Icons.subscriptions_outlined,
  'menu_book': Icons.menu_book_outlined,
  'checkroom': Icons.checkroom,
  'devices': Icons.devices,
  'chair': Icons.chair_outlined,
  'card_giftcard': Icons.card_giftcard,
  'receipt_long': Icons.receipt_long_outlined,
  'gavel': Icons.gavel,
  'request_quote': Icons.request_quote_outlined,
  'casino': Icons.casino_outlined,
  'pets': Icons.pets,
  'child_care': Icons.child_care,
  'local_cafe': Icons.local_cafe_outlined,
  'flight': Icons.flight,
  'music_note': Icons.music_note_outlined,
  'movie': Icons.movie_outlined,
  'park': Icons.park_outlined,
  'spa': Icons.spa_outlined,
  'volunteer_activism': Icons.volunteer_activism_outlined,
  'work': Icons.work_outline,
  'phone_android': Icons.phone_android,
};

/// The colors a category can have.
const categoryColors = [
  '#E53935',
  '#D81B60',
  '#8E24AA',
  '#5E35B1',
  '#3949AB',
  '#1E88E5',
  '#00ACC1',
  '#00897B',
  '#43A047',
  '#C0CA33',
  '#FDD835',
  '#FB8C00',
  '#6D4C41',
  '#757575',
];

/// The icon of [category], or a generic one.
IconData categoryIcon(Category? category) =>
    categoryIcons[category?.icon] ?? Icons.label_outline;

/// The color of an `#RRGGBB` [hex] string, or `null`.
Color? categoryColor(String? hex) {
  if (hex == null || hex.length != 7) return null;
  final value = int.tryParse(hex.substring(1), radix: 16);
  return value == null ? null : Color(0xFF000000 | value);
}

/// The name of [category]: the one given by the user, else the translated
/// default name.
String categoryName(AppLocalizations l10n, Category category) =>
    category.name ?? defaultCategoryName(l10n, category.nameKey ?? '');

/// The translated name of the default category [key].
String defaultCategoryName(AppLocalizations l10n, String key) => switch (key) {
  'income' => l10n.categoryNameIncome,
  'savings' => l10n.categoryNameSavings,
  'transfer' => l10n.categoryNameTransfer,
  'uncategorized' => l10n.categoryNameUncategorized,
  'housing' => l10n.categoryNameHousing,
  'food' => l10n.categoryNameFood,
  'transport' => l10n.categoryNameTransport,
  'health' => l10n.categoryNameHealth,
  'leisure' => l10n.categoryNameLeisure,
  'shopping' => l10n.categoryNameShopping,
  'finance' => l10n.categoryNameFinance,
  'education' => l10n.categoryNameEducation,
  'cash' => l10n.categoryNameCash,
  'other' => l10n.categoryNameOther,
  'rent' => l10n.categoryNameRent,
  'mortgage' => l10n.categoryNameMortgage,
  'energy' => l10n.categoryNameEnergy,
  'water' => l10n.categoryNameWater,
  'internet_phone' => l10n.categoryNameInternetPhone,
  'home_insurance' => l10n.categoryNameHomeInsurance,
  'home_maintenance' => l10n.categoryNameHomeMaintenance,
  'groceries' => l10n.categoryNameGroceries,
  'restaurants' => l10n.categoryNameRestaurants,
  'fuel' => l10n.categoryNameFuel,
  'tolls_parking' => l10n.categoryNameTollsParking,
  'public_transport' => l10n.categoryNamePublicTransport,
  'train_plane' => l10n.categoryNameTrainPlane,
  'vehicle_maintenance' => l10n.categoryNameVehicleMaintenance,
  'vehicle_insurance' => l10n.categoryNameVehicleInsurance,
  'doctor' => l10n.categoryNameDoctor,
  'pharmacy' => l10n.categoryNamePharmacy,
  'health_insurance' => l10n.categoryNameHealthInsurance,
  'outings' => l10n.categoryNameOutings,
  'sport' => l10n.categoryNameSport,
  'holidays' => l10n.categoryNameHolidays,
  'subscriptions' => l10n.categoryNameSubscriptions,
  'culture' => l10n.categoryNameCulture,
  'clothing' => l10n.categoryNameClothing,
  'electronics' => l10n.categoryNameElectronics,
  'home_goods' => l10n.categoryNameHomeGoods,
  'gifts' => l10n.categoryNameGifts,
  'bank_fees' => l10n.categoryNameBankFees,
  'insurance' => l10n.categoryNameInsurance,
  'taxes' => l10n.categoryNameTaxes,
  'loans' => l10n.categoryNameLoans,
  _ => l10n.categoryNameOther,
};

/// A round badge with the icon and color of [category].
class CategoryAvatar extends StatelessWidget {
  /// Creates the badge.
  const new({required this.category, this.radius = 20, super.key});

  /// The category, `null` for a split transaction.
  final Category? category;

  /// The badge radius.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = categoryColor(category?.color);
    final background = color == null
        ? scheme.surfaceContainerHighest
        : Color.alphaBlend(
            color.withValues(alpha: 0.18),
            scheme.surfaceContainerLow,
          );
    return CircleAvatar(
      radius: radius,
      backgroundColor: background,
      foregroundColor: color == null
          ? scheme.onSurfaceVariant
          : visibleOn(background, color),
      child: Icon(
        category == null ? Icons.call_split : categoryIcon(category),
        size: radius,
      ),
    );
  }
}
