import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/domain/models/global_vip.dart';

void main() {
  test('global VIP exact normalized names and aliases only', () {
    const vip = GlobalVip(id: 'one', name: ' Alice ', aliases: [' Mom ', '']);
    expect(vip.matchesSender('ALICE', '', ''), isTrue);
    expect(vip.matchesSender('', ' mom ', ''), isTrue);
    expect(vip.matchesSender('', '', 'Alice'), isTrue);
    expect(vip.matchesSender('Alice Smith', '', ''), isFalse);
    expect(vip.matchesSender('', '', ''), isFalse);
    expect(
      vip.copyWith(enabled: false).matchesSender('Alice', '', ''),
      isFalse,
    );
    final restored = GlobalVip.fromJson(vip.toJson());
    expect(restored.toJson(), vip.toJson());
    expect(restored.copyWith(name: 'Bob', aliases: ['Dad']).name, 'Bob');
  });
}
