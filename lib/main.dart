import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:quran_connect/core/theme/app_theme.dart';
import 'package:quran_connect/router.dart';

import 'package:quran_connect/core/supa_config.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'dart:async';
import 'dart:io';
import 'package:quran_connect/features/memorization/voice/services/recitation_audio_retention_service.dart';
import 'package:quran_connect/features/memorization/assistant/data/group_recitation_audio_service.dart';
import 'package:quran_connect/core/services/notification_service.dart';
import 'package:quran_connect/core/providers/widget_provider.dart';
import 'package:quran_connect/core/providers/streak_provider.dart';
import 'package:quran_connect/core/services/settings_service.dart';
import 'package:quran_connect/core/services/sync_service.dart';
import 'package:quran_connect/core/services/fcm_service.dart';
import 'package:quran_connect/core/services/notification_scheduler_service.dart';
import 'package:quran_connect/core/services/realtime_notification_service.dart';
import 'package:quran_connect/core/services/background_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:quran_connect/core/services/preferences_cache_service.dart';
import 'package:quran_connect/core/services/auth_bootstrap_service.dart';
import 'package:quran_connect/core/services/qcf_font_service.dart';

// Global navigator key for notifications
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

// Arabic-first localization. Ensures Material/Cupertino chrome (date & time
// pickers, dialogs) renders in Arabic instead of leaking English labels.
const List<Locale> kSupportedLocales = [Locale('ar'), Locale('en')];
const List<LocalizationsDelegate<dynamic>> kLocalizationsDelegates = [
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

// Theme Mode Provider
final themeModeProvider = FutureProvider<ThemeMode>((ref) async {
  final settingsService = ref.watch(settingsServiceProvider);
  final themeString = await settingsService.getThemeMode();

  switch (themeString) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    default:
      return ThemeMode.system;
  }
});

void main() async {
  debugPrint('DEBUG: App Started');
  WidgetsFlutterBinding.ensureInitialized();

  // ═══════════════════════════════════════════════════════════════════
  // الحد الأدنى من التهيئة المطلوبة قبل runApp
  // فقط SharedPreferences + dotenv + Supabase (مطلوبين للـ auth check)
  // ═══════════════════════════════════════════════════════════════════
  
  GoogleFonts.config.allowRuntimeFetching = true;

  await Future.wait([
    PreferencesCacheService.instance.initialize(),
    dotenv.load(fileName: ".env").catchError((e) {
      debugPrint('DEBUG: dotenv load FAILED: $e');
    }),
  ]);

  await SupaConfig.initialize();

  // Restore (and refresh) any persisted Supabase session before the
  // router/splash run. This avoids the race where the splash would
  // navigate to /login while Supabase was still rehydrating the
  // session from secure storage.
  if (kIsWeb) {
    await AuthBootstrapService.instance
        .awaitReady()
        .timeout(
          const Duration(seconds: 2),
          onTimeout: () => const AuthBootstrapResult(
            status: AuthBootstrapStatus.unauthenticated,
          ),
        );
  } else {
    await AuthBootstrapService.instance.awaitReady();
  }

  // Setup global error handlers
  _setupErrorHandlers();

  // ═══════════════════════════════════════════════════════════════════
  // تشغيل التطبيق فوراً — Flutter splash تظهر مباشرة
  // ═══════════════════════════════════════════════════════════════════
  final container = ProviderContainer();

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const QuranConnectApp(),
    ),
  );

  // ═══════════════════════════════════════════════════════════════════
  // تهيئة الخدمات الثقيلة في الخلفية بعد ظهور الـ UI
  // ═══════════════════════════════════════════════════════════════════
  _initializeServicesInBackground(container);
}

/// تهيئة جميع الخدمات الثقيلة في الخلفية بدون حجب الـ UI
Future<void> _initializeServicesInBackground(ProviderContainer container) async {
  try {
    // Date formatting (safe on Web & Mobile)
    if (kIsWeb) {
      try {
        await initializeDateFormatting('ar', null);
      } catch (_) {}
    } else {
      try {
        await initializeDateFormatting(Platform.localeName, null);
      } catch (e) {
        try {
          await initializeDateFormatting('ar', null);
        } catch (_) {}
      }
    }

    // Sync service (works on Web & Mobile)
    SyncService();

    // Realtime notifications (Supabase Realtime works on Web & Mobile)
    final realtimeNotificationService = RealtimeNotificationService();
    realtimeNotificationService.initialize();

    // Mobile-only native services (Firebase FCM, local notifications,
    // home widgets, WorkManager background tasks, and dart:io temp cleanup).
    if (kIsWeb) {
      debugPrint('Web PWA background services initialized successfully');
      return;
    }

    // Silent smart background download of Mushaf QCF2 fonts to permanent disk
    // cache (last-read page -> Sunan surahs -> Juz Amma -> full Mushaf).
    final lastReadPage =
        PreferencesCacheService.instance.prefsSync?.getInt('last_read_page') ??
        1;
    unawaited(QCFFontService().startBackgroundSync(priorityPage: lastReadPage));

    // Firebase + FCM
    try {
      await Firebase.initializeApp();
      debugPrint('Firebase initialized successfully');
      final fcmService = FCMService();
      await fcmService.initialize();
      debugPrint('FCM Service initialized successfully');
    } catch (e) {
      debugPrint('Firebase initialization failed: $e');
    }

    // Notifications
    final sharedNotificationService = container.read(notificationServiceProvider);
    await sharedNotificationService.initialize();

    final settingsService = container.read(settingsServiceProvider);
    final notificationsEnabled = await settingsService.getNotificationsEnabled();
    if (notificationsEnabled) {
      final timeStr = await settingsService.getNotificationTime();
      final parts = timeStr.split(':');
      await sharedNotificationService.scheduleDailyReminder(
        int.parse(parts[0]),
        int.parse(parts[1]),
      );
    }

    // Widget service
    final widgetService = container.read(widgetServiceProvider);
    await widgetService.initialize();
    final streakService = container.read(streakServiceProvider);
    await widgetService.updateStreakWidget(streakService);
    await widgetService.updateDailyAyahWidget();

    // Notification scheduler
    final notificationSchedulerService = container.read(
      notificationSchedulerServiceProvider,
    );
    notificationSchedulerService.initialize();

    // Background service
    try {
      await BackgroundService.initialize();
      debugPrint('Background Service initialized successfully');
    } catch (e) {
      debugPrint('Background Service initialization failed: $e');
    }

    // Prune stale recitation recordings (>72h) from the temp directory.
    unawaited(const RecitationAudioRetentionService().cleanupExpired());

    // Prune expired group recitation audio from Storage (best-effort).
    unawaited(GroupRecitationAudioService().cleanupExpired());

    // Prune expired reviewer voice notes from Storage (best-effort).
    unawaited(GroupRecitationAudioService().cleanupExpiredReviewerNotes());

    debugPrint('All background services initialized successfully');
  } catch (e, stack) {
    debugPrint('Error initializing background services: $e');
    debugPrint('Stack: $stack');
  }
}

/// Check if an error is related to audio playback
bool _isAudioError(dynamic error) {
  if (error == null) return false;

  final errorString = error.toString().toLowerCase();

  // Check for common audio-related error patterns
  return errorString.contains('platformexception') ||
      errorString.contains('androidaudio') ||
      errorString.contains('media_error') ||
      errorString.contains('audio') && errorString.contains('error') ||
      (error is PlatformException &&
          (error.code.contains('Audio') ||
              error.code.contains('MEDIA') ||
              error.message?.toLowerCase().contains('audio') == true ||
              error.message?.toLowerCase().contains('media') == true));
}

/// Setup global error handlers
void _setupErrorHandlers() {
  // Set ErrorWidget builder to suppress audio errors
  ErrorWidget.builder = (FlutterErrorDetails details) {
    if (_isAudioError(details.exception)) {
      debugPrint('Audio error widget (suppressed): ${details.exception}');
      return const SizedBox.shrink();
    }
    return ErrorWidget(details.exception);
  };

  // Handle Flutter framework errors
  FlutterError.onError = (FlutterErrorDetails details) {
    if (_isAudioError(details.exception)) {
      debugPrint('Audio error (suppressed): ${details.exception}');
      if (details.stack != null) {
        debugPrint('Stack trace: ${details.stack}');
      }
      return;
    }

    if (kDebugMode) {
      FlutterError.presentError(details);
    } else {
      debugPrint('Flutter error: ${details.exception}');
      debugPrint('Stack trace: ${details.stack}');
    }
  };

  // Handle platform errors
  PlatformDispatcher.instance.onError = (error, stack) {
    if (_isAudioError(error)) {
      debugPrint('Platform audio error (suppressed): $error');
      debugPrint('Stack trace: $stack');
      return true;
    }

    if (!kDebugMode) {
      debugPrint('Platform error: $error');
      debugPrint('Stack trace: $stack');
    }

    return false;
  };
}

class QuranConnectApp extends ConsumerWidget {
  const QuranConnectApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeModeAsync = ref.watch(themeModeProvider);

    return themeModeAsync.when(
      data:
          (themeMode) => MaterialApp.router(
            title: 'عون',
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar'),
            supportedLocales: kSupportedLocales,
            localizationsDelegates: kLocalizationsDelegates,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeMode,
            routerConfig: router,
            builder: (context, child) {
              ErrorWidget.builder = (FlutterErrorDetails details) {
                if (_isAudioError(details.exception)) {
                  debugPrint(
                    'Audio error widget suppressed: ${details.exception}',
                  );
                  return const SizedBox.shrink();
                }
                return ErrorWidget(details.exception);
              };
              return child ?? const SizedBox.shrink();
            },
          ),
      loading:
          () => MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: kSupportedLocales,
            localizationsDelegates: kLocalizationsDelegates,
            home: Scaffold(body: Center(child: CircularProgressIndicator())),
            builder: (context, child) {
              ErrorWidget.builder = (FlutterErrorDetails details) {
                if (_isAudioError(details.exception)) {
                  debugPrint(
                    'Audio error widget suppressed: ${details.exception}',
                  );
                  return const SizedBox.shrink();
                }
                return ErrorWidget(details.exception);
              };
              return child ?? const SizedBox.shrink();
            },
          ),
      error:
          (_, __) => MaterialApp.router(
            title: 'عون',
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar'),
            supportedLocales: kSupportedLocales,
            localizationsDelegates: kLocalizationsDelegates,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.system,
            routerConfig: router,
            builder: (context, child) {
              ErrorWidget.builder = (FlutterErrorDetails details) {
                if (_isAudioError(details.exception)) {
                  debugPrint(
                    'Audio error widget suppressed: ${details.exception}',
                  );
                  return const SizedBox.shrink();
                }
                return ErrorWidget(details.exception);
              };
              return child ?? const SizedBox.shrink();
            },
          ),
    );
  }
}
