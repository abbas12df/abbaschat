import 'core/utils/app_logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';
import 'core/theme/nisaba_theme.dart';
import 'features/auth/screens/auth_wrapper.dart';
import 'core/services/notification_service.dart';
import 'core/services/deep_link_service.dart';
import 'core/services/supabase_helper_service.dart';


import 'core/local/local_storage_service.dart';
import 'core/security/crypto_service.dart';
import 'core/security/device_integrity_service.dart';
import 'core/security/secure_storage_service.dart';
import 'features/settings/services/settings_service.dart';
import 'core/security/app_lock_manager.dart';

import 'core/security/screen_security_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Firebase.apps.isEmpty) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    } catch (e) {
      debugPrint(
        'Firebase initialization failed (probably already exists): $e',
      );
    }
  }

  // Initialize Local Storage (Hive)
  final secureStorage = SecureStorageService();
  final localStorage = LocalStorageService(secureStorage);
  await localStorage.init();
  await localStorage.openSecureBox('global_app_settings');

  // Render the initial UI immediately to prevent any startup ANR
  runApp(
    ProviderScope(
      overrides: [
        localStorageServiceProvider.overrideWithValue(localStorage),
        secureStorageServiceProvider.overrideWithValue(secureStorage),
      ],
      child: const MyApp(),
    ),
  );

  // Initialize heavy non-UI services asynchronously after startup
  _initDeferredServices();
}

void _initDeferredServices() {
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    try {
      // 1. Screenshot protection
      await ScreenSecurityService.applyGlobalProtection();

      // 2. Identity Keys (RSA)
      await CryptoService().initializeKeys();

      // 3. Device root/tamper integrity audit
      DeviceIntegrityService.instance.auditAndReport();

      // 4. Firestore offline persistence
      try {
        FirebaseFirestore.instance.settings = const Settings(
          persistenceEnabled: true,
          cacheSizeBytes: 104857600, // 100 MB cache limit
        );
      } catch (_) {}

      // 5. Notifications & Supabase Relay
      await NotificationService().initialize();
      await SupabaseHelperService().initialize();
    } catch (e) {
      debugPrint('Deferred services init error: $e');
    }
  });
}

final themeModeProvider = StateProvider<ThemeMode>((ref) {
  final settings = ref.read(settingsServiceProvider);
  final mode = settings.themeMode;
  // 'system' | 'light' | 'dark'
  if (mode == 'light') return ThemeMode.light;
  if (mode == 'dark') return ThemeMode.dark;
  return ThemeMode.system;
});

// Global navigator key for deep linking
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  @override
  void initState() {
    super.initState();
    // Initialize deep link service after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        ref.read(deepLinkServiceProvider).initialize();
        appLog('DEBUG: DeepLinkService initialized in main.dart');
      } catch (e) {
        appLog('ERROR: Failed to initialize DeepLinkService: $e');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Watch the theme provider for changes
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      navigatorKey: navigatorKey, // Add navigator key for deep linking
      title: 'Nisaba',
      debugShowCheckedModeBanner: false,
      theme: NisabaTheme.lightTheme(),
      darkTheme: NisabaTheme.darkTheme(),
      themeMode: themeMode,
      themeAnimationDuration: const Duration(milliseconds: 260),
      themeAnimationCurve: Curves.easeOutCubic,
      home: const AppLockManager(child: AuthWrapper()),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
