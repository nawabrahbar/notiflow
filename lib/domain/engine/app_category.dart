import '../../platform/notification_platform_interface.dart';

// Android ApplicationInfo.CATEGORY_* values.
const _androidCategorySocial = 4;
const _androidCategoryProductivity = 7;

enum AppCategorySort {
  defaultOrder('Default'),
  nameAscending('Name A–Z'),
  nameDescending('Name Z–A'),
  mostApps('Most apps'),
  fewestApps('Fewest apps'),
  custom('Custom order');

  const AppCategorySort(this.label);
  final String label;
}

class AppCategoryItem {
  const AppCategoryItem({
    required this.id,
    required this.label,
    required this.iconId,
    this.isBuiltIn = false,
  });

  final String id;
  final String label;
  final String iconId;
  final bool isBuiltIn;

  AppCategoryItem copyWith({
    String? id,
    String? label,
    String? iconId,
    bool? isBuiltIn,
  }) => AppCategoryItem(
    id: id ?? this.id,
    label: label ?? this.label,
    iconId: iconId ?? this.iconId,
    isBuiltIn: isBuiltIn ?? this.isBuiltIn,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'iconId': iconId,
    'isBuiltIn': isBuiltIn,
  };

  factory AppCategoryItem.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?)?.trim() ?? '';
    final label = (json['label'] as String?)?.trim() ?? '';
    final iconId = (json['iconId'] as String?)?.trim() ?? 'apps';
    final isBuiltIn = json['isBuiltIn'] as bool? ?? false;
    if (id.isEmpty || label.isEmpty) {
      throw const FormatException('Invalid app category item');
    }
    return AppCategoryItem(
      id: id,
      label: label,
      iconId: iconId,
      isBuiltIn: isBuiltIn,
    );
  }
}

const allAppsCategoryItem = AppCategoryItem(
  id: 'all',
  label: 'All apps',
  iconId: 'all',
  isBuiltIn: true,
);

const defaultAssignableAppCategories = <AppCategoryItem>[
  AppCategoryItem(
    id: 'messaging',
    label: 'Messaging',
    iconId: 'messaging',
    isBuiltIn: true,
  ),
  AppCategoryItem(
    id: 'social',
    label: 'Social',
    iconId: 'social',
    isBuiltIn: true,
  ),
  AppCategoryItem(
    id: 'productivity',
    label: 'Work & Productivity',
    iconId: 'productivity',
    isBuiltIn: true,
  ),
  AppCategoryItem(
    id: 'food_shopping',
    label: 'Food & Shopping',
    iconId: 'food_shopping',
    isBuiltIn: true,
  ),
  AppCategoryItem(
    id: 'travel',
    label: 'Travel & Transport',
    iconId: 'travel',
    isBuiltIn: true,
  ),
  AppCategoryItem(
    id: 'finance',
    label: 'Finance',
    iconId: 'finance',
    isBuiltIn: true,
  ),
  AppCategoryItem(
    id: 'entertainment',
    label: 'Entertainment',
    iconId: 'entertainment',
    isBuiltIn: true,
  ),
  AppCategoryItem(
    id: 'games',
    label: 'Games',
    iconId: 'games',
    isBuiltIn: true,
  ),
  AppCategoryItem(
    id: 'system',
    label: 'System',
    iconId: 'system',
    isBuiltIn: true,
  ),
];

const appCategories = <({String id, String label})>[
  (id: 'all', label: 'All apps'),
  (id: 'messaging', label: 'Messaging'),
  (id: 'social', label: 'Social'),
  (id: 'productivity', label: 'Work & Productivity'),
  (id: 'food_shopping', label: 'Food & Shopping'),
  (id: 'travel', label: 'Travel & Transport'),
  (id: 'finance', label: 'Finance'),
  (id: 'entertainment', label: 'Entertainment'),
  (id: 'games', label: 'Games'),
  (id: 'system', label: 'System'),
];

bool isAssignableAppCategory(
  String id, {
  Iterable<AppCategoryItem>? categories,
}) {
  if (id == 'all' || id.isEmpty) return false;
  if (categories != null) {
    return categories.any((category) => category.id == id);
  }
  return appCategories.any((category) => category.id == id);
}

String appCategoryLabel(
  String id, {
  Iterable<AppCategoryItem>? categories,
}) {
  if (id == 'all') return allAppsCategoryItem.label;
  if (categories != null) {
    for (final category in categories) {
      if (category.id == id) return category.label;
    }
    return 'Uncategorized';
  }
  return appCategories.where((category) => category.id == id).firstOrNull?.label ??
      'Uncategorized';
}

const _messagingWords = [
  'whatsapp',
  'telegram',
  'signal',
  'message',
  'chat',
  'sms',
];
const _socialWords = [
  'insta',
  'facebook',
  'twitter',
  'x.com',
  'tiktok',
  'snapchat',
  'reddit',
];
const _foodShoppingWords = [
  'swiggy',
  'zomato',
  'doordash',
  'deliveroo',
  'ubereats',
  'uber eats',
  'amazon',
  'flipkart',
  'myntra',
  'ajio',
  'shopping',
  'shopify',
];
const _travelWords = [
  'uber',
  'ola cabs',
  'lyft',
  'booking.com',
  'airbnb',
  'tripadvisor',
  'makemytrip',
  'maps',
  'navigation',
  'transit',
  'railway',
];
const _financeWords = [
  'bank',
  'paypal',
  'phonepe',
  'paytm',
  'google pay',
  'gpay',
  'finance',
  'wallet',
  'trading',
];
const _entertainmentWords = [
  'youtube',
  'netflix',
  'spotify',
  'prime video',
  'disney',
  'music',
  'podcast',
  'twitch',
];
const _productivityWords = [
  'slack',
  'teams',
  'meet',
  'zoom',
  'jira',
  'notion',
  'trello',
  'gmail',
  'outlook',
  'mail',
];

/// Picks a category automatically. Unknown apps remain visible under All.
String appCategoryFor(DiscoveredAppInfo app) {
  final text = '${app.displayName} ${app.packageName}'.toLowerCase();
  bool has(List<String> words) => words.any(text.contains);

  if (has(_messagingWords)) {
    return 'messaging';
  }
  if (has(_foodShoppingWords)) return 'food_shopping';
  if (has(_travelWords)) return 'travel';
  if (has(_financeWords)) return 'finance';
  if (has(_entertainmentWords)) return 'entertainment';
  if (app.androidCategory == 0) return 'games';
  if (app.androidCategory == 1 || app.androidCategory == 2) {
    return 'entertainment';
  }
  if (app.androidCategory == 6) return 'travel';
  if (app.androidCategory == _androidCategorySocial) {
    return 'social';
  }
  if (app.androidCategory == _androidCategoryProductivity) {
    return 'productivity';
  }
  if (has(_socialWords)) {
    return 'social';
  }
  if (has(_productivityWords)) {
    return 'productivity';
  }
  if (app.isSystemApp) {
    return 'system';
  }
  return 'other';
}
