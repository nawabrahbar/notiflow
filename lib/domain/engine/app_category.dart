import '../../platform/notification_platform_interface.dart';

// Android ApplicationInfo.CATEGORY_* values.
const _androidCategorySocial = 4;
const _androidCategoryProductivity = 7;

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

bool isAssignableAppCategory(String id) =>
    id != 'all' && appCategories.any((category) => category.id == id);

String appCategoryLabel(String id) =>
    appCategories.where((category) => category.id == id).firstOrNull?.label ??
    'Uncategorized';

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
