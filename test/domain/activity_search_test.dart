import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/domain/engine/activity_search.dart';

void main() {
  test(
    'large search groups only matching rows before selecting tabs',
    () async {
      final logs = List<ActivityEvent>.generate(
        1500,
        (i) => {
          'timestampMs': 2000000 - i * 1000,
          'notifTitle': 'Sender $i',
          'conversationKey': 'room',
          'isBlocked': i.isOdd,
          'notifMessage': i.isEven ? 'Meeting' : 'Other',
          'packageName': 'private.example',
        },
      );
      final index = ActivitySearchIndex(logs, [], [], {});
      final result = await index.search('meeting');
      expect(result.allowed, 750);
      expect(result.silenced, 0);
      final card = result.cards(logs, 'allowed').single;
      expect(card['groupCount'], 750);
      expect((card['groupEvents'] as List).last, logs[1498]);
      expect(index.match('').cards(logs, 'allowed'), hasLength(750));
      expect((await index.search('private.example')).hits, isEmpty);
      expect((await index.search('sender 0meeting')).hits, isEmpty);
    },
  );

  test('pinned Digest rows remain visible but outside action scope', () {
    final rows = <ActivityEvent>[
      {'appName': 'Chat', 'digestRead': true},
      {'appName': 'Chat', 'digestRead': false},
      {'appName': 'Mail', 'digestRead': false},
    ];
    final result = ActivitySearchIndex([], rows, [1, 1, 2], {0}).match('chat');
    expect(result.windowIds, [1]);
    expect(result.digestRows(rows, 1, includePinned: true), rows.take(2));
    expect(result.digestRows(rows, 1), [rows[1]]);
    expect(result.unread, {1});
  });
}
