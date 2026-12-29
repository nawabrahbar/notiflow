bool isSilencedActivityEvent(Map<String, dynamic> event) =>
    event['isBlocked'] == true;

bool isAllowedActivityEvent(Map<String, dynamic> event) =>
    !isSilencedActivityEvent(event) && event['isHistoryOnly'] != true;

/// Groups Activity log events into conversation cards.
///
/// [events] must be newest first. Consecutive events from the same app, the
/// same person or chat, and the same status (silenced or allowed) join one
/// card while each is within [maxGap] of the next. Any other event in between,
/// a status change, or a longer gap starts a new card.
///
/// Each returned map is the newest event of its card plus `groupCount` and
/// `groupEvents` (all events of the card, newest first).
List<Map<String, dynamic>> groupActivityEvents(
  List<Map<String, dynamic>> events, {
  Duration maxGap = const Duration(minutes: 30),
}) {
  final cards = <Map<String, dynamic>>[];
  final starts = activityGroupStarts(
    events.length,
    (i) => activityGroupKey(events[i]),
    (i) => _timestampMs(events[i]),
    maxGap: maxGap,
  );
  for (var i = 0; i < starts.length; i++) {
    final end = i + 1 < starts.length ? starts[i + 1] : events.length;
    final group = events.getRange(starts[i], end);
    cards.add({
      ...group.first,
      'groupCount': group.length,
      'groupEvents': List<Map<String, dynamic>>.unmodifiable(group),
    });
  }

  return cards;
}

List<int> activityGroupStarts(
  int length,
  String? Function(int) keyAt,
  int Function(int) timeAt, {
  Duration maxGap = const Duration(minutes: 30),
}) {
  final starts = <int>[];
  String? previousKey;
  var previousTime = 0;
  for (var i = 0; i < length; i++) {
    final key = keyAt(i);
    final time = timeAt(i);
    if (key == null ||
        key != previousKey ||
        (previousTime - time).abs() > maxGap.inMilliseconds) {
      starts.add(i);
    }
    previousKey = key;
    previousTime = time;
  }
  return starts;
}

bool isHiddenSensitiveActivityEvent(Map<String, dynamic> event) =>
    event['notifMessage'] == 'Sensitive content hidden' ||
    event['notifMessage'] == 'Sensitive notification content hidden';

/// A hidden event must never join another group, even another hidden event.
String? activityGroupKey(Map<String, dynamic> event) {
  if (isHiddenSensitiveActivityEvent(event)) return null;
  final conversation = (event['conversationKey'] as String? ?? '').trim();
  final title = (event['notifTitle'] as String? ?? '').trim();
  final who = conversation.isNotEmpty ? 'c:$conversation' : 't:$title';
  return '${event['packageName']}|${event['userId'] ?? 0}|${event['isBlocked'] == true}|'
      '${event['isHistoryOnly'] == true}|$who';
}

int _timestampMs(Map<String, dynamic> event) =>
    (event['timestampMs'] as num?)?.toInt() ?? 0;
