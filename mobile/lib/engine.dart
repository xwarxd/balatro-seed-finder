// The search engine is the JavaScript simulator (assets/engine). It runs in a hidden WebView so it gets
// V8's JIT and one Web Worker per CPU core; this file is the Dart side of that bridge.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'models.dart';

enum EngineStatus { starting, ready, failed }

enum RunStatus { running, done, stopped, error }

class EngineError implements Exception {
  final String message;
  EngineError(this.message);
  @override
  String toString() => message;
}

class SearchProgress {
  final int checked, skipped, found, total, startIdx;
  final int? frontier;
  final double secs, rate;
  final String mode;
  const SearchProgress({
    this.checked = 0,
    this.skipped = 0,
    this.found = 0,
    this.total = 1,
    this.startIdx = 1,
    this.frontier,
    this.secs = 0,
    this.rate = 0,
    this.mode = 'numeric',
  });

  factory SearchProgress.fromJson(Map<String, dynamic> j) {
    int i(String k, int d) => (j[k] is num) ? (j[k] as num).toInt() : d;
    double f(String k) => (j[k] is num) ? (j[k] as num).toDouble() : 0;
    return SearchProgress(
      checked: i('checked', 0),
      skipped: i('skipped', 0),
      found: i('found', 0),
      total: max(1, i('total', 1)),
      startIdx: i('startIdx', 1),
      frontier: j['frontier'] is num ? (j['frontier'] as num).toInt() : null,
      secs: f('secs'),
      rate: f('rate'),
      mode: j['mode']?.toString() ?? 'numeric',
    );
  }
}

/// One search. Updated live from engine messages; pages listen to it.
class SearchRun extends ChangeNotifier {
  final int id;
  final Query query;
  final Map<String, dynamic> engineQuery;
  RunStatus status = RunStatus.running;
  bool stopping = false;
  int threads = 0;
  List<String> labels = const [];
  int minMatches = 0;
  SearchProgress progress = const SearchProgress();
  final List<MatchResult> results = [];
  List<String> errors = const [];
  List<String> skippedSeeds = const [];
  final DateTime startedAt = DateTime.now();

  SearchRun({required this.id, required this.query, required this.engineQuery});

  bool get active => status == RunStatus.running;
  bool get ordered => query.mode != SeedMode.random;

  /// Results to show: in ordered modes the first [maxResults] by seed order.
  List<MatchResult> get visible => results.length > query.maxResults ? results.sublist(0, query.maxResults) : results;

  double get fraction {
    if (status == RunStatus.done && results.length >= query.maxResults) return 1;
    final p = progress;
    if (p.mode == 'random') return (p.checked / p.total).clamp(0, 1).toDouble();
    if (p.frontier == null) return 0;
    return ((p.frontier! - p.startIdx) / p.total).clamp(0, 1).toDouble();
  }

  void _insert(MatchResult m) {
    if (results.any((r) => r.seed == m.seed && r.index == m.index)) return;
    if (!ordered || m.index == null) {
      results.add(m);
      return;
    }
    var i = results.length;
    while (i > 0 && (results[i - 1].index ?? 0) > m.index!) {
      i--;
    }
    results.insert(i, m);
  }

  void handle(Map<String, dynamic> msg) {
    switch (msg['type']) {
      case 'started':
        threads = (msg['threads'] as num?)?.toInt() ?? 0;
        minMatches = (msg['minMatches'] as num?)?.toInt() ?? 0;
        labels = [for (final l in (msg['labels'] as List? ?? const [])) l.toString()];
        break;
      case 'progress':
        progress = SearchProgress.fromJson(Map<String, dynamic>.from(msg['p'] as Map));
        break;
      case 'match':
        _insert(MatchResult.fromJson(Map<String, dynamic>.from(msg['m'] as Map)));
        break;
      case 'done':
        final stats = msg['stats'] is Map ? Map<String, dynamic>.from(msg['stats'] as Map) : null;
        final last = msg['progress'] is Map ? Map<String, dynamic>.from(msg['progress'] as Map) : null;
        if (last != null) progress = SearchProgress.fromJson(last);
        if (stats != null) {
          progress = SearchProgress.fromJson({
            ...?last,
            ...stats,
            'found': (msg['results'] as List? ?? const []).length,
            'rate': (stats['secs'] is num && (stats['secs'] as num) > 0) ? (stats['checked'] as num) / (stats['secs'] as num) : 0,
          });
          skippedSeeds = [for (final s in (stats['skippedSeeds'] as List? ?? const [])) s.toString()];
        }
        results
          ..clear()
          ..addAll([for (final r in (msg['results'] as List? ?? const [])) MatchResult.fromJson(Map<String, dynamic>.from(r as Map))]);
        errors = [for (final e in (msg['errors'] as List? ?? const [])) e.toString()];
        if (msg['threads'] is num) threads = (msg['threads'] as num).toInt();
        status = errors.isNotEmpty
            ? RunStatus.error
            : stats != null && stats['reason'] == 'stopped'
                ? RunStatus.stopped
                : RunStatus.done;
        stopping = false;
        break;
    }
    notifyListeners();
  }

  /// A new search replaced this one.
  void markReplaced() {
    if (!active) return;
    status = RunStatus.stopped;
    stopping = false;
    notifyListeners();
  }

  void markStopping() {
    stopping = true;
    notifyListeners();
  }

  void fail(String message) {
    if (!active) return;
    errors = [message];
    status = RunStatus.error;
    notifyListeners();
  }
}

/// What the UI needs from the engine. [WebViewEngine] is the real one; tests use a fake.
abstract class EngineApi extends ChangeNotifier {
  EngineStatus get status;
  String? get error;
  EngineInfo? get info;
  SearchRun? get run;

  Future<void> start();
  Future<List<String>> validate(Map<String, dynamic> query);
  SearchRun startSearch(Query query);
  void stopSearch();
  Future<Map<String, dynamic>> describe(String seed, Map<String, dynamic> query, {int antes = 0});

  int get defaultThreads => max(1, (info?.cpu ?? 4) - 1);
}

class WebViewEngine extends EngineApi {
  static const _system = MethodChannel('seedfinder/system');
  static const _files = {
    'host.html': 'text/html; charset=utf-8',
    'host.js': 'text/javascript; charset=utf-8',
    'worker.js': 'text/javascript; charset=utf-8',
    'analyzer.js': 'text/javascript; charset=utf-8',
    'finder.js': 'text/javascript; charset=utf-8',
    'coordinator.js': 'text/javascript; charset=utf-8',
  };

  late final WebViewController controller;
  HttpServer? _server;
  final String _token = List.generate(16, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
  final Map<String, Uint8List> _cache = {};
  final Map<int, Completer<dynamic>> _pending = {};
  int _reqId = 0, _searchId = 0;
  Timer? _startTimer;

  EngineStatus _status = EngineStatus.starting;
  String? _error;
  EngineInfo? _info;
  SearchRun? _run;

  @override
  EngineStatus get status => _status;
  @override
  String? get error => _error;
  @override
  EngineInfo? get info => _info;
  @override
  SearchRun? get run => _run;

  WebViewEngine() {
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..addJavaScriptChannel('Bridge', onMessageReceived: (m) => _onMessage(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onWebResourceError: (e) {
          if (e.isForMainFrame == true && _status == EngineStatus.starting) {
            _fail('The search engine page did not load (${e.description}).');
          }
        },
      ));
    controller.setOnConsoleMessage((m) {
      if (m.level == JavaScriptLogLevel.error) debugPrint('engine: ${m.message}');
    });
  }

  @override
  Future<void> start() async {
    _status = EngineStatus.starting;
    _error = null;
    notifyListeners();
    try {
      _server ??= await _startServer();
      _startTimer?.cancel();
      _startTimer = Timer(const Duration(seconds: 30), () {
        if (_status == EngineStatus.starting) _fail('The search engine did not start within 30 seconds.');
      });
      await controller.loadRequest(Uri.parse('http://127.0.0.1:${_server!.port}/$_token/host.html'));
    } catch (e) {
      _fail('Could not start the search engine: $e');
    }
  }

  Future<HttpServer> _startServer() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final res = req.response;
      try {
        final segs = req.uri.pathSegments;
        // Only the engine files, and only under this run's random token (other apps can't read them).
        if (segs.length != 2 || segs[0] != _token || !_files.containsKey(segs[1])) {
          res.statusCode = HttpStatus.notFound;
        } else {
          final name = segs[1];
          final bytes = _cache[name] ??= await _load(name);
          res.headers.set(HttpHeaders.contentTypeHeader, _files[name]!);
          res.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
          res.add(bytes);
        }
      } catch (e) {
        res.statusCode = HttpStatus.internalServerError;
      }
      await res.close();
    });
    return server;
  }

  Future<Uint8List> _load(String name) async {
    final data = await rootBundle.load('assets/engine/$name');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  void _fail(String message) {
    _startTimer?.cancel();
    _status = EngineStatus.failed;
    _error = message;
    for (final c in _pending.values) {
      c.completeError(EngineError(message));
    }
    _pending.clear();
    _run?.fail(message);
    _keepScreenOn(false);
    notifyListeners();
  }

  void _onMessage(String raw) {
    Map<String, dynamic> msg;
    try {
      msg = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    switch (msg['type']) {
      case 'ready':
        _startTimer?.cancel();
        try {
          _info = EngineInfo.fromJson(Map<String, dynamic>.from(msg['info'] as Map));
          _status = EngineStatus.ready;
          _error = null;
        } catch (e) {
          _fail('The search engine sent an unexpected catalog: $e');
          return;
        }
        notifyListeners();
        break;
      case 'fatal':
        _fail(msg['message']?.toString() ?? 'The search engine failed to load.');
        break;
      case 'reply':
        final c = _pending.remove((msg['reqId'] as num?)?.toInt());
        if (c == null) return;
        if (msg['error'] != null) {
          c.completeError(EngineError(msg['error'].toString()));
        } else {
          c.complete(msg['data']);
        }
        break;
      case 'started':
      case 'progress':
      case 'match':
      case 'done':
        final r = _run;
        if (r == null || r.id != (msg['searchId'] as num?)?.toInt()) return;
        r.handle(msg);
        if (msg['type'] == 'done') {
          _keepScreenOn(false);
          notifyListeners();
        } else if (msg['type'] != 'progress') {
          notifyListeners();
        }
        break;
      case 'log':
        debugPrint('engine ${msg['level']}: ${msg['message']}');
        break;
    }
  }

  String _js(String fn, List<Object?> args) => 'host.$fn(${args.map(jsonEncode).join(',')});';

  Future<dynamic> _request(String fn, List<Object?> args, {Duration timeout = const Duration(seconds: 30)}) {
    if (_status != EngineStatus.ready) return Future.error(EngineError('The search engine is still starting.'));
    final id = ++_reqId;
    final c = Completer<dynamic>();
    _pending[id] = c;
    controller.runJavaScript(_js(fn, [id, ...args])).catchError((Object e) {
      _pending.remove(id)?.completeError(EngineError('$e'));
    });
    return c.future.timeout(timeout, onTimeout: () {
      _pending.remove(id);
      throw EngineError('The search engine took too long to answer.');
    });
  }

  @override
  Future<List<String>> validate(Map<String, dynamic> query) async {
    final data = await _request('compile', [query]);
    return [for (final e in ((data as Map)['errors'] as List? ?? const [])) e.toString()];
  }

  @override
  SearchRun startSearch(Query query) {
    final old = _run;
    if (old != null && old.active) {
      // The engine replaces a running search by itself; mark the old one stopped here.
      old.markReplaced();
    }
    final q = query.copy();
    final eq = q.toEngineJson();
    final run = SearchRun(id: ++_searchId, query: q, engineQuery: eq);
    final threads = q.threads > 0 ? q.threads : defaultThreads;
    run.threads = threads;
    _run = run;
    if (_status != EngineStatus.ready) {
      run.fail('The search engine is not running.');
    } else {
      controller.runJavaScript(_js('search', [run.id, eq, threads])).catchError((Object e) => run.fail('Could not start the search: $e'));
      _keepScreenOn(true);
    }
    notifyListeners();
    return run;
  }

  @override
  void stopSearch() {
    final r = _run;
    if (r == null || !r.active) return;
    r.markStopping();
    controller.runJavaScript(_js('stop', [r.id])).catchError((Object _) {});
  }

  @override
  Future<Map<String, dynamic>> describe(String seed, Map<String, dynamic> query, {int antes = 0}) async {
    final data = await _request('describe', [seed, query, antes]);
    return Map<String, dynamic>.from(data as Map);
  }

  void _keepScreenOn(bool on) {
    _system.invokeMethod('keepScreenOn', on).catchError((Object _) => null);
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    _server?.close(force: true);
    super.dispose();
  }
}
