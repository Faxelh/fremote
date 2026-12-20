// Historique des diffusions et favoris (liens).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HistoryEntry {
  HistoryEntry({
    required this.title,
    required this.kind,
    this.url,
    this.path,
    required this.time,
  });
  final String title;
  final String kind; // video, audio, photo, url
  final String? url;
  final String? path;
  final DateTime time;

  String get key => url ?? path ?? title;

  Map<String, dynamic> toJson() => {
        'title': title,
        'kind': kind,
        'url': url,
        'path': path,
        'time': time.millisecondsSinceEpoch,
      };

  static HistoryEntry fromJson(Map<String, dynamic> j) => HistoryEntry(
        title: j['title'] as String? ?? '',
        kind: j['kind'] as String? ?? 'url',
        url: j['url'] as String?,
        path: j['path'] as String?,
        time: DateTime.fromMillisecondsSinceEpoch((j['time'] as num?)?.toInt() ?? 0),
      );
}

class HistoryStore extends ChangeNotifier {
  HistoryStore._();
  static final HistoryStore instance = HistoryStore._();

  List<HistoryEntry> history = [];
  List<HistoryEntry> bookmarks = [];
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    List<HistoryEntry> read(String k) {
      final s = p.getString(k);
      if (s == null) return [];
      return (jsonDecode(s) as List)
          .map((e) => HistoryEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    }

    history = read('history');
    bookmarks = read('bookmarks');
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('history', jsonEncode(history.map((e) => e.toJson()).toList()));
    await p.setString('bookmarks', jsonEncode(bookmarks.map((e) => e.toJson()).toList()));
  }

  Future<void> add(HistoryEntry e) async {
    await load();
    history.removeWhere((h) => h.key == e.key);
    history.insert(0, e);
    if (history.length > 50) history = history.sublist(0, 50);
    notifyListeners();
    await _save();
  }

  bool isBookmarked(HistoryEntry e) => bookmarks.any((b) => b.key == e.key);

  Future<void> toggleBookmark(HistoryEntry e) async {
    await load();
    if (isBookmarked(e)) {
      bookmarks.removeWhere((b) => b.key == e.key);
    } else {
      bookmarks.insert(0, e);
    }
    notifyListeners();
    await _save();
  }

  Future<void> clearHistory() async {
    history = [];
    notifyListeners();
    await _save();
  }
}
