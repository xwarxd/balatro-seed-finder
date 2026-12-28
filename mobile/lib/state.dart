import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'engine.dart';
import 'models.dart';

/// The query being edited. Saved automatically so it survives app restarts.
class AppState extends ChangeNotifier {
  Query query;

  /// Bumps when the whole query is replaced (example / reset) so text fields reload their text.
  int revision = 0;
  final Future<void> Function(String json)? persist;
  Timer? _saveTimer;

  AppState(this.query, {this.persist});

  void update(void Function(Query q) change) {
    change(query);
    _save();
    notifyListeners();
  }

  void replace(Query q) {
    query = q;
    revision++;
    _save();
    notifyListeners();
  }

  void _save() {
    final p = persist;
    if (p == null) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () => p(jsonEncode(query.toJson())));
  }

  static const _prefsKey = 'query.v1';

  static Future<AppState> load(Query Function() fallback) async {
    final prefs = SharedPreferencesAsync();
    Query? q;
    try {
      final raw = await prefs.getString(_prefsKey);
      if (raw != null) q = Query.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      q = null;
    }
    return AppState(q ?? fallback(), persist: (json) => prefs.setString(_prefsKey, json));
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }
}

/// Gives every page the query state and the engine.
/// [watch] rebuilds the caller whenever either changes; [of] doesn't (use it in callbacks).
class AppScope extends InheritedNotifier<Listenable> {
  final AppState state;
  final EngineApi engine;
  AppScope({super.key, required this.state, required this.engine, required super.child}) : super(notifier: Listenable.merge([state, engine]));

  static AppScope of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope missing');
    return scope!;
  }

  static AppScope watch(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope missing');
    return scope!;
  }
}
