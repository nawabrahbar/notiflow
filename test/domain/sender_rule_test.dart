import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';
import 'package:notification_handler/domain/models/sender_rule.dart';
import 'package:notification_handler/platform/android_notification_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.notificationhandler/bridge');

  group('SenderRule', () {
    test('JSON round-trip preserves all fields', () {
      final created = DateTime.utc(2026, 12, 20, 8, 30);
      final updated = DateTime.utc(2026, 12, 21, 9, 45);
      final rule = SenderRule(
        id: 'sr_1',
        appKey: 'com.whatsapp:0',
        packageName: 'com.whatsapp',
        userId: 10,
        senderPattern: 'Mom',
        isGroup: false,
        isVip: true,
        mode: ScheduleMode.allowDuring,
        startTime: const TimeOfDayValue(hour: 22, minute: 0),
        endTime: const TimeOfDayValue(hour: 7, minute: 0),
        daysOfWeek: const {1, 3, 5},
        strongAlert: true,
        enabled: true,
        createdAt: created,
        updatedAt: updated,
      );

      final roundTripped = SenderRule.fromJson(rule.toJson());
      expect(roundTripped.id, 'sr_1');
      expect(roundTripped.appKey, 'com.whatsapp:0');
      expect(roundTripped.packageName, 'com.whatsapp');
      expect(roundTripped.userId, 10);
      expect(roundTripped.senderPattern, 'Mom');
      expect(roundTripped.isGroup, isFalse);
      expect(roundTripped.isVip, isTrue);
      expect(roundTripped.mode, ScheduleMode.allowDuring);
      expect(roundTripped.startTime, const TimeOfDayValue(hour: 22, minute: 0));
      expect(roundTripped.endTime, const TimeOfDayValue(hour: 7, minute: 0));
      expect(roundTripped.isOvernight, isTrue);
      expect(roundTripped.daysOfWeek, {1, 3, 5});
      expect(roundTripped.strongAlert, isTrue);
      expect(roundTripped.enabled, isTrue);
      expect(roundTripped.createdAt, created);
      expect(roundTripped.updatedAt, updated);
    });

    test('fromJson uses safe defaults for optional fields', () {
      final rule = SenderRule.fromJson({
        'id': 'sr_min',
        'appKey': 'com.slack:0',
        'packageName': 'com.slack',
        'senderPattern': 'ops-alerts',
      });
      expect(rule.userId, 0);
      expect(rule.isGroup, isFalse);
      expect(rule.isVip, isFalse);
      expect(rule.mode, ScheduleMode.allDayAllow);
      expect(rule.startTime, isNull);
      expect(rule.endTime, isNull);
      expect(rule.daysOfWeek, {1, 2, 3, 4, 5, 6, 7});
      expect(rule.strongAlert, isFalse);
      expect(rule.enabled, isTrue);
    });

    test('matchesSender handles direct, group, case-insensitive, and empty guards', () {
      final now = DateTime.utc(2026, 12, 20);
      final directRule = SenderRule(
        id: 'sr_direct',
        appKey: 'com.whatsapp:0',
        packageName: 'com.whatsapp',
        senderPattern: 'Alice Smith',
        isGroup: false,
        createdAt: now,
        updatedAt: now,
      );

      expect(directRule.matchesSender('alice smith', '', ''), isTrue);
      expect(directRule.matchesSender('Message from Alice Smith', '', ''), isTrue);
      expect(directRule.matchesSender('Bob', 'alice smith', ''), isTrue);
      expect(directRule.matchesSender('Bob', '', ''), isFalse);
      expect(directRule.matchesSender('', '', ''), isFalse);

      final groupRule = directRule.copyWith(
        id: 'sr_group',
        senderPattern: 'Family Chat',
        isGroup: true,
      );
      expect(groupRule.matchesSender('Alice', 'family chat', ''), isTrue);
      expect(groupRule.matchesSender('Alice', 'Work', 'Family Chat'), isTrue);
      expect(groupRule.matchesSender('Alice', 'Work', ''), isFalse);

      final emptyRule = directRule.copyWith(senderPattern: '   ');
      expect(emptyRule.matchesSender('Alice', 'Family Chat', 'sub'), isFalse);
    });
  });

  group('SignalImportanceConfig', () {
    test('JSON round-trip preserves keywords, senders, and flags', () {
      const config = SignalImportanceConfig(
        importantKeywords: ['deadline', 'flight'],
        ignoredKeywords: ['promo', 'newsletter'],
        importantSenders: {
          'com.whatsapp:0': ['Mom', 'Partner'],
        },
        ignoredSenders: {
          'com.whatsapp:0': ['Store Deals'],
        },
        gentleAlertForImportant: true,
      );

      final roundTripped = SignalImportanceConfig.fromJson(config.toJson());
      expect(roundTripped.importantKeywords, ['deadline', 'flight']);
      expect(roundTripped.ignoredKeywords, ['promo', 'newsletter']);
      expect(roundTripped.importantSenders, {
        'com.whatsapp:0': ['Mom', 'Partner'],
      });
      expect(roundTripped.ignoredSenders, {
        'com.whatsapp:0': ['Store Deals'],
      });
      expect(roundTripped.gentleAlertForImportant, isTrue);
    });
  });

  group('SignalImportanceEvaluator', () {
    test('classifies VIP, OTP, security, payment, delivery, and urgent signals', () {
      final vip = SignalImportanceEvaluator.evaluate(
        title: 'Mom',
        message: 'Call me when free',
        appKey: 'com.whatsapp:0',
        isVip: true,
      );
      expect(vip.isImportant, isTrue);
      expect(vip.reason, 'VIP sender');

      final otp = SignalImportanceEvaluator.evaluate(
        title: 'Bank',
        message: 'Your OTP is 482910 for login',
        appKey: 'com.bank:0',
      );
      expect(otp.isImportant, isTrue);
      expect(otp.reason, 'OTP detected');

      final urgent = SignalImportanceEvaluator.evaluate(
        title: 'Manager',
        message: 'Please review ASAP',
        appKey: 'com.slack:0',
      );
      expect(urgent.isImportant, isTrue);
      expect(urgent.reason, 'Urgent keyword');

      final security = SignalImportanceEvaluator.evaluate(
        title: 'Account',
        message: 'New sign-in detected on your account',
        appKey: 'com.mail:0',
      );
      expect(security.isImportant, isTrue);
      expect(security.reason, 'Security');

      final payment = SignalImportanceEvaluator.evaluate(
        title: 'Wallet',
        message: 'UPI payment of 500 debited',
        appKey: 'com.pay:0',
      );
      expect(payment.isImportant, isTrue);
      expect(payment.reason, 'Payment');

      final delivery = SignalImportanceEvaluator.evaluate(
        title: 'Courier',
        message: 'Your parcel is out for delivery today',
        appKey: 'com.shop:0',
      );
      expect(delivery.isImportant, isTrue);
      expect(delivery.reason, 'Delivery');
    });

    test('applies custom important/ignored senders, keywords, and burst threshold', () {
      const config = SignalImportanceConfig(
        importantKeywords: ['boarding pass'],
        ignoredKeywords: ['sale'],
        importantSenders: {
          'com.whatsapp:0': ['Alex'],
        },
        ignoredSenders: {
          'com.whatsapp:0': ['PromoBot'],
        },
      );

      final impSender = SignalImportanceEvaluator.evaluate(
        title: 'Alex',
        message: 'Hey',
        appKey: 'com.whatsapp:0',
        senderName: 'Alex',
        config: config,
      );
      expect(impSender.isImportant, isTrue);
      expect(impSender.reason, 'Important sender');

      final ignSender = SignalImportanceEvaluator.evaluate(
        title: 'PromoBot',
        message: 'URGENT 50% off!',
        appKey: 'com.whatsapp:0',
        senderName: 'PromoBot',
        config: config,
      );
      expect(ignSender.isImportant, isFalse);

      final ignKeyword = SignalImportanceEvaluator.evaluate(
        title: 'Shop',
        message: 'Urgent flash sale ends soon',
        appKey: 'com.shop:0',
        config: config,
      );
      expect(ignKeyword.isImportant, isFalse);

      final impKeyword = SignalImportanceEvaluator.evaluate(
        title: 'Airline',
        message: 'Your boarding pass is ready',
        appKey: 'com.air:0',
        config: config,
      );
      expect(impKeyword.isImportant, isTrue);
      expect(impKeyword.reason, 'Important keyword');

      final burstLow = SignalImportanceEvaluator.evaluate(
        title: 'Friend',
        message: 'hello',
        appKey: 'com.whatsapp:0',
        burstCount: 2,
      );
      expect(burstLow.isImportant, isFalse);

      final burstHigh = SignalImportanceEvaluator.evaluate(
        title: 'Friend',
        message: 'hello',
        appKey: 'com.whatsapp:0',
        burstCount: 3,
      );
      expect(burstHigh.isImportant, isTrue);
      expect(burstHigh.reason, 'Repeated messages');
    });
  });

  group('ScheduleRepository sender rules & signal importance', () {
    late List<Map<String, dynamic>> syncedPayloads;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      syncedPayloads = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'getGlobalOverrides':
              case 'changeGlobalOverride':
                return jsonEncode({'initialized': true, 'overrides': []});
              case 'syncSchedules':
                final args = Map<String, dynamic>.from(call.arguments as Map);
                syncedPayloads.add(
                  Map<String, dynamic>.from(
                    jsonDecode(args['payload'] as String) as Map,
                  ),
                );
                return null;
              case 'clearNativeActivityLog':
                return null;
              default:
                return null;
            }
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('CRUD, syncSchedules payload, and Reset All', () async {
      final repo = ScheduleRepository(
        platformService: AndroidNotificationPlatform(),
      );
      await repo.initialize();

      final now = DateTime.utc(2026, 12, 20);
      final vipRule = SenderRule(
        id: 'sr_vip',
        appKey: 'com.whatsapp:0',
        packageName: 'com.whatsapp',
        senderPattern: 'Mom',
        isVip: true,
        createdAt: now,
        updatedAt: now,
      );
      final groupRule = SenderRule(
        id: 'sr_grp',
        appKey: 'com.whatsapp:0',
        packageName: 'com.whatsapp',
        senderPattern: 'Project Alpha',
        isGroup: true,
        isVip: false,
        mode: ScheduleMode.blockDuring,
        startTime: const TimeOfDayValue(hour: 18, minute: 0),
        endTime: const TimeOfDayValue(hour: 9, minute: 0),
        createdAt: now,
        updatedAt: now,
      );

      await repo.saveSenderRule(vipRule);
      await repo.saveSenderRule(groupRule);

      expect(repo.senderRules.length, 2);
      expect(repo.getSenderRulesForApp('com.whatsapp:0').length, 2);
      expect(repo.getVipRulesForApp('com.whatsapp:0').map((r) => r.id), [
        'sr_vip',
      ]);

      await repo.markSenderImportant('com.whatsapp:0', 'Mom', true);
      await repo.markKeywordImportant('invoice', true);
      await repo.markKeywordImportant('promo', false);

      expect(repo.signalImportanceConfig.importantSenders['com.whatsapp:0'], [
        'Mom',
      ]);
      expect(repo.signalImportanceConfig.importantKeywords, ['invoice']);
      expect(repo.signalImportanceConfig.ignoredKeywords, ['promo']);

      // Verify syncSchedules payload contains senderRules and signalImportance
      final lastPayload = syncedPayloads.last;
      expect(lastPayload['senderRules'], isA<List>());
      expect((lastPayload['senderRules'] as List).length, 2);
      expect(lastPayload['signalImportance'], isA<Map>());
      final syncedImportance =
          lastPayload['signalImportance'] as Map<String, dynamic>;
      expect(syncedImportance['importantKeywords'], ['invoice']);
      expect(syncedImportance['ignoredKeywords'], ['promo']);

      // Delete one sender rule
      await repo.deleteSenderRule('sr_grp');
      expect(repo.senderRules.map((r) => r.id), ['sr_vip']);

      // Verify persistence across reload
      final reloaded = ScheduleRepository(
        platformService: AndroidNotificationPlatform(),
      );
      await reloaded.initialize();
      expect(reloaded.senderRules.map((r) => r.id), ['sr_vip']);
      expect(reloaded.signalImportanceConfig.importantKeywords, ['invoice']);

      // Reset All clears pref_sender_rules and pref_signal_importance
      await reloaded.resetAllData();
      expect(reloaded.senderRules, isEmpty);
      expect(reloaded.signalImportanceConfig.importantKeywords, isEmpty);
      expect(reloaded.signalImportanceConfig.ignoredKeywords, isEmpty);
      expect(reloaded.signalImportanceConfig.importantSenders, isEmpty);
      expect(reloaded.signalImportanceConfig.ignoredSenders, isEmpty);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pref_sender_rules'), isNull);
      expect(prefs.getString('pref_signal_importance'), isNull);
    });
  });
}
