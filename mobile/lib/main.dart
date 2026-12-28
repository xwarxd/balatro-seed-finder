import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'engine.dart';
import 'pages/home_page.dart';
import 'presets.dart';
import 'state.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: AppColors.panel,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  final state = await AppState.load(starterQuery);
  final engine = WebViewEngine();
  runApp(SeedFinderApp(state: state, engine: engine));
  engine.start();
}

class SeedFinderApp extends StatelessWidget {
  final AppState state;
  final EngineApi engine;
  const SeedFinderApp({super.key, required this.state, required this.engine});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      engine: engine,
      child: MaterialApp(
        title: 'Balatro Seed Finder',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        darkTheme: buildTheme(),
        themeMode: ThemeMode.dark,
        // The engine's WebView sits under every page: it must stay attached for searches to run.
        builder: (context, child) => _EngineHost(engine: engine, child: child ?? const SizedBox.shrink()),
        home: const HomePage(),
      ),
    );
  }
}

class _EngineHost extends StatelessWidget {
  final EngineApi engine;
  final Widget child;
  const _EngineHost({required this.engine, required this.child});

  @override
  Widget build(BuildContext context) {
    final e = engine;
    return Stack(textDirection: TextDirection.ltr, children: [
      if (e is WebViewEngine)
        Positioned(
          left: 0,
          top: 0,
          width: 1,
          height: 1,
          child: IgnorePointer(child: ExcludeSemantics(child: WebViewWidget(controller: e.controller))),
        ),
      Positioned.fill(child: child),
    ]);
  }
}
