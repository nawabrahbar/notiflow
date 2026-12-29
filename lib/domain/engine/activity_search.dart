import 'dart:collection';
import 'dart:isolate';
import 'dart:typed_data';

import 'activity_grouping.dart';

typedef ActivityEvent = Map<String, dynamic>;

/// Only normalized strings and numeric metadata cross the isolate boundary.
/// In particular, do not capture the screen, display maps or app icons.
class ActivitySearchIndex {
  static const _fields = [
    'appName',
    'notifTitle',
    'senderName',
    'notifMessage',
    'subText',
  ];
  final List<String> _text = [];
  final List<String?> _keys = [];
  final Int64List _times;
  final Uint8List _flags;
  final List<int> _windowIds;
  final Set<int> _pinned;
  final Uint8List _unread;
  static const _history = 1, _silenced = 2, _allowed = 4;

  ActivitySearchIndex(
    List<ActivityEvent> logs,
    List<ActivityEvent> digest,
    this._windowIds,
    this._pinned,
  ) : _unread = Uint8List(digest.length),
      _times = Int64List(logs.length),
      _flags = Uint8List(logs.length) {
    for (var i = 0; i < digest.length; i++) {
      if (digest[i]['digestRead'] != true) _unread[i] = 1;
    }
    for (var i = 0; i < logs.length; i++) {
      final event = logs[i];
      _keys.add(activityGroupKey(event));
      _times[i] = event['timestampMs'] as int;
      if (event['isHistoryOnly'] == true) _flags[i] |= _history;
      if (isSilencedActivityEvent(event)) _flags[i] |= _silenced;
      if (isAllowedActivityEvent(event)) _flags[i] |= _allowed;
    }
    for (final event in logs.followedBy(digest)) {
      for (final field in _fields) {
        _text.add((event[field] as String? ?? '').toLowerCase());
      }
    }
  }

  Future<ActivityMatches> search(String query) async {
    if (_text.length <= 500 * _fields.length) return match(query);
    return Isolate.run(() => match(query), debugName: 'Activity search');
  }

  ActivityMatches match(String query) {
    final hits = <int>[];
    final digest = <int, List<int>>{};
    final matching = <int, List<int>>{};
    final unread = <int>{};
    var history = 0, silenced = 0, allowed = 0;
    for (var offset = 0; offset < _text.length; offset += _fields.length) {
      if (query.isNotEmpty) {
        var field = 0;
        while (field < _fields.length &&
            !_text[offset + field].contains(query)) {
          field++;
        }
        if (field == _fields.length) continue;
      }
      final index = offset ~/ _fields.length;
      if (index >= _keys.length) {
        final row = index - _keys.length;
        final id = _windowIds[row];
        (digest[id] ??= []).add(row);
        if (_pinned.isNotEmpty && !_pinned.contains(row)) {
          (matching[id] ??= []).add(row);
        }
        if (_unread[row] != 0) unread.add(id);
        continue;
      }
      hits.add(index);
      final flags = _flags[index];
      if (flags & _history != 0) history++;
      if (flags & _silenced != 0) silenced++;
      if (flags & _allowed != 0) allowed++;
    }
    final starts = activityGroupStarts(
      hits.length,
      (i) => _keys[hits[i]],
      (i) => _times[hits[i]],
    );
    final tabs = <String, List<int>>{
      'history': [],
      'silenced': [],
      'allowed': [],
    };
    for (var i = 0; i < starts.length; i++) {
      final flags = _flags[hits[starts[i]]];
      if (flags & _history != 0) tabs['history']!.add(i);
      if (flags & _silenced != 0) tabs['silenced']!.add(i);
      if (flags & _allowed != 0) tabs['allowed']!.add(i);
    }
    return ActivityMatches(
      hits,
      starts,
      tabs,
      digest,
      _pinned.isEmpty ? digest : matching,
      unread,
      history,
      silenced,
      allowed,
    );
  }
}

class ActivityMatches {
  ActivityMatches(
    this.hits,
    this._starts,
    this._tabs,
    this.digest,
    this.matching,
    this.unread,
    this.history,
    this.silenced,
    this.allowed,
  ) : windowIds = digest.keys.toList(growable: false);

  static final empty = ActivitySearchIndex([], [], [], {}).match('');
  final List<int> hits, _starts;
  final Map<int, List<int>> digest, matching;
  final List<int> windowIds;
  final Set<int> unread;
  final Map<String, List<int>> _tabs;
  final int history, silenced, allowed;

  List<ActivityEvent> digestRows(
    List<ActivityEvent> rows,
    int id, {
    bool includePinned = false,
  }) {
    final indices = (includePinned ? digest : matching)[id];
    if (indices == null) return const [];
    return _LazyEvents(indices.length, (i) => rows[indices[i]]);
  }

  /// Keep the result snapshot stable for outgoing list animations.
  List<ActivityEvent> cards(List<ActivityEvent> logs, String tab) {
    final groups = _tabs[tab];
    return _LazyEvents(groups?.length ?? _starts.length, (i) {
      final group = groups?[i] ?? i;
      final start = _starts[group];
      final end = group + 1 < _starts.length ? _starts[group + 1] : hits.length;
      final first = logs[hits[start]];
      if (end == start + 1) return first;
      return {
        ...first,
        'groupCount': end - start,
        'groupEvents': _LazyEvents(end - start, (j) => logs[hits[start + j]]),
      };
    });
  }
}

class _LazyEvents extends ListBase<ActivityEvent> {
  _LazyEvents(this.length, this._at);
  @override
  final int length;
  final ActivityEvent Function(int) _at;

  @override
  ActivityEvent operator [](int index) {
    RangeError.checkValidIndex(index, this);
    return _at(index);
  }

  @override
  set length(int value) => throw UnsupportedError('Read-only Activity results');
  @override
  void operator []=(int index, ActivityEvent value) =>
      throw UnsupportedError('Read-only Activity results');
}
