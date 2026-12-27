import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:universal_io/io.dart';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
import 'package:flutter_localizations/flutter_localizations.dart' hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/error/boundaries.dart';
import 'core/error/crash_marker.dart';
import 'core/error/crash_report_dialog.dart';
import 'core/error/error_dialog.dart';
import 'core/error/error_reporter.dart';

import 'dart:async';
import 'dart:typed_data';

import 'core/log/activity_log.dart';
import 'core/log/log_file_store.dart';
import 'core/log/lifecycle_observer.dart';
import 'core/log/log_providers.dart';
import 'core/log/nav_observer.dart';
import 'core/log/native_log_bridge.dart';
import 'core/theme/app_theme.dart';
import 'engine/engine.dart';
import 'features/editor/editor_screen.dart';
import 'gallery/gallery_controller.dart';
import 'gallery/gallery_screen.dart';
import 'gallery/gallery_source_factory.dart';
import 'l10n/app_strings.dart';
import 'platform/intent_handler.dart';
import 'settings/app_settings.dart';
import 'settings/shared_preferences_provider.dart';
import 'ui/desktop/desktop_menu_bar.dart';
import 'ui/desktop/desktop_workspace_home.dart';
import 'ui/precision_gear.dart';
import 'viewport/shader_warmup.dart';

/// The whole app runs inside the error boundary (ADR 0012): the framework
/// hooks are installed first, then bootstrap + UI are guarded by a zone so
/// no error — not even one during init — can kill the process. Fatal hits are
/// logged, marked for the next-launch report, and the app keeps living.
void main() {
  final reporter = ErrorReporter(presenter: showErrorDialog);
  installBoundaryHooks(reporter: reporter);

  runGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    lifecycleObserver.attach();
    try {
      await AxEngine.init();
      await _initActivityLog(reporter);
    } catch (error, stack) {
      // Degrade, don't die: every later engine call re-hits the boundary.
      reporter.report(error, stack, fatal: true);
    }
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (e, st) {
      axLog(LogDomain.app, 'Main SharedPreferences startup fallback: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
    }
    runApp(
      bootstrapApp(
        overrides: [
          gallerySourceProvider.overrideWithValue(defaultGallerySource()),
          if (prefs != null) sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: const PrecisionListener(child: ApertureXApp()),
      ),
    );
  }, (error, stack) => reporter.report(error, stack, fatal: true));
}

/// Restores the durable, on-device activity log and starts appending to it.
/// Also attaches the crash marker once the app-support directory is known.
Future<void> _initActivityLog(ErrorReporter reporter) async {
  try {
    final dir = await getApplicationSupportDirectory();
    reporter.marker = CrashMarker(File('${dir.path}/crash_marker.json'));
    // Rust keeps its own panic evidence beside the log (ADR 0012 §7).
    await AxEngine.initPanicHook(dir: dir.path);
    // activity.log + native.log + rust_panic.log → one feed the UI shows.
    await hydrateActivityLog(dir);
    final store = LogFileStore(File('${dir.path}/activity.log'));
    activityLog.attachSink(store.append, onClear: store.clear);
    // One-time next-launch offer when the last session left a marker from
    // either layer (ADR 0012 §3); the dialog lands on the log page.
    await showCrashReport(marker: reporter.marker, bridge: NativeLogBridge());
  } catch (e, st) {
    axLog(LogDomain.app, 'Startup activity log init error: $e', level: LogLevel.warning, error: e.toString(), stack: st.toString());
    // Logging must never block startup.
  }
  axLog(LogDomain.app, 'ApertureX started');
}

class ApertureXApp extends ConsumerStatefulWidget {
  const ApertureXApp({super.key});

  @override
  ConsumerState<ApertureXApp> createState() => _ApertureXAppState();
}

class _ApertureXAppState extends ConsumerState<ApertureXApp> {
  final IntentHandler _intentHandler = IntentHandler();
  StreamSubscription<Uint8List>? _intentSub;

  @override
  void initState() {
    super.initState();
    _initIntentHandler();
  }

  Future<void> _initIntentHandler() async {
    _intentSub = _intentHandler.onImageReceived.listen(_openIncomingImage);
    final initial = await _intentHandler.init();
    if (initial != null && initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openIncomingImage(initial);
      });
    }
  }

  void _openIncomingImage(Uint8List bytes) {
    final nav = rootNavigatorKey.currentState;
    if (nav == null || !mounted) return;
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => EditorScreen(imageBytes: bytes),
      ),
    );
  }

  @override
  void dispose() {
    _intentSub?.cancel();
    _intentHandler.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    // Material You on Android S+; seed fallback elsewhere (ADR 0006).
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        return MaterialApp(
          title: 'ApertureX',
          navigatorKey: rootNavigatorKey,
          navigatorObservers: [navObserver],
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(lightDynamic),
          darkTheme: AppTheme.dark(darkDynamic),
          themeMode: themeMode,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppStrings.supportedLocales,
          builder: (context, child) => DesktopMenuBar(child: child ?? const SizedBox.shrink()),
          home: shouldUseDesktopWorkspaceHome()
              ? const DesktopWorkspaceHome()
              : const GalleryScreen(),
        );
      },
    );
  }
}
