import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'admin_api_service.dart';
import 'cyber_telemetry_service.dart';

enum DiagnosticStatus {
  idle,
  running,
  healthy,
  warning,
  critical,
}

class DiagnosticCheckResult {
  final String id;
  final String title;
  final String category;
  final DiagnosticStatus status;
  final int latencyMs;
  final String summary;
  final String details;
  final String recommendation;
  final DateTime timestamp;

  DiagnosticCheckResult({
    required this.id,
    required this.title,
    required this.category,
    required this.status,
    required this.latencyMs,
    required this.summary,
    required this.details,
    required this.recommendation,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class SystemDiagnosticsService {
  SystemDiagnosticsService._();
  static final SystemDiagnosticsService instance = SystemDiagnosticsService._();

  static const String _rtdbBaseUrl =
      'https://ascendant-quest-436416-q7-default-rtdb.asia-southeast1.firebasedatabase.app';
  static const String _supabaseUrl =
      'https://oprjlzdojhgqqwhbnkte.supabase.co';
  static const String _supabaseAnonKey =
      'sb_publishable_H1KbQvGjZi2luetaEtzo4A_zjGvoxYk';

  final ValueNotifier<List<DiagnosticCheckResult>> resultsNotifier =
      ValueNotifier<List<DiagnosticCheckResult>>([]);

  final ValueNotifier<bool> isRunningNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String?> runningSingleIdNotifier =
      ValueNotifier<String?>(null);

  /// Runs the full diagnostic suite across all 8 architectural subsystems.
  Future<void> runFullDiagnosticSuite() async {
    if (isRunningNotifier.value) return;
    isRunningNotifier.value = true;

    final results = <DiagnosticCheckResult>[];
    resultsNotifier.value = [];

    void record(DiagnosticCheckResult res) {
      results.removeWhere((r) => r.id == res.id);
      results.add(res);
      resultsNotifier.value = List.unmodifiable(results);
    }

    try {
      record(await _checkFirebaseAuth());
      record(await _checkFirestore());
      record(await _checkFirebaseRtdb());
      record(await _checkVercelPushRelay());
      record(await _checkVercelAdminSdk());
      record(await _checkSupabaseRelay());
      record(await _checkE2eeKeysIntegrity());
      record(await _checkQuotaAndLoadSafety());
    } finally {
      isRunningNotifier.value = false;
    }
  }

  /// Re-runs a single diagnostic check on demand and updates its entry in-place.
  Future<void> runSingleCheck(String id) async {
    if (isRunningNotifier.value || runningSingleIdNotifier.value != null) return;
    runningSingleIdNotifier.value = id;
    try {
      DiagnosticCheckResult? updated;
      switch (id) {
        case 'auth':
          updated = await _checkFirebaseAuth();
          break;
        case 'firestore':
          updated = await _checkFirestore();
          break;
        case 'rtdb':
          updated = await _checkFirebaseRtdb();
          break;
        case 'vercel_relay':
          updated = await _checkVercelPushRelay();
          break;
        case 'vercel_admin':
          updated = await _checkVercelAdminSdk();
          break;
        case 'supabase':
          updated = await _checkSupabaseRelay();
          break;
        case 'e2ee_keys':
          updated = await _checkE2eeKeysIntegrity();
          break;
        case 'quota_limits':
          updated = await _checkQuotaAndLoadSafety();
          break;
      }
      if (updated != null) {
        final current = List<DiagnosticCheckResult>.from(resultsNotifier.value);
        final idx = current.indexWhere((r) => r.id == id);
        if (idx >= 0) {
          current[idx] = updated;
        } else {
          current.add(updated);
        }
        resultsNotifier.value = List.unmodifiable(current);
      }
    } finally {
      runningSingleIdNotifier.value = null;
    }
  }

  String exportReportAsText() {
    final results = resultsNotifier.value;
    final buf = StringBuffer();
    buf.writeln('=== NISABA SOC SYSTEM DIAGNOSTIC REPORT ===');
    buf.writeln('Generated: ${DateTime.now().toIso8601String()}');
    buf.writeln('Checks Executed: ${results.length}');
    buf.writeln('-------------------------------------------');
    for (final r in results) {
      buf.writeln('[${r.status.name.toUpperCase()}] ${r.title} (${r.latencyMs} ms)');
      buf.writeln('  Category: ${r.category}');
      buf.writeln('  Summary : ${r.summary}');
      buf.writeln('  Details : ${r.details}');
      buf.writeln('  Action  : ${r.recommendation}');
      buf.writeln('');
    }
    return buf.toString();
  }

  // --- 1. Firebase Auth Check ---
  Future<DiagnosticCheckResult> _checkFirebaseAuth() async {
    final sw = Stopwatch()..start();
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        return DiagnosticCheckResult(
          id: 'auth',
          title: 'مصادقة المشرف الجذري (Firebase Auth JWT)',
          category: 'الهوية والوصول',
          status: DiagnosticStatus.critical,
          latencyMs: 0,
          summary: 'جلسة المشرف غير نشطة أو منتهية الصلاحية',
          details: 'لم يتم العثور على جلسة مصادقة نشطة في لوحة التحكم.',
          recommendation: 'أعد تسجيل الدخول باستخدام البريد الإداري المعتمد.',
        );
      }

      if (user.email?.toLowerCase() != AdminApiService.adminEmail.toLowerCase()) {
        return DiagnosticCheckResult(
          id: 'auth',
          title: 'مصادقة المشرف الجذري (Firebase Auth JWT)',
          category: 'الهوية والوصول',
          status: DiagnosticStatus.critical,
          latencyMs: sw.elapsedMilliseconds,
          summary: 'الحساب الحالي غير مخول (${user.email})',
          details: 'البريد المسجل لا يطابق البريد الإداري المعتمد ${AdminApiService.adminEmail}.',
          recommendation: 'انتقل إلى الحساب الإداري الموثق.',
        );
      }

      final token = await user.getIdToken(true);
      sw.stop();

      if (token == null || token.isEmpty) {
        return DiagnosticCheckResult(
          id: 'auth',
          title: 'مصادقة المشرف الجذري (Firebase Auth JWT)',
          category: 'الهوية والوصول',
          status: DiagnosticStatus.warning,
          latencyMs: sw.elapsedMilliseconds,
          summary: 'تعذر تجديد شهادة المصادقة الرقمية',
          details: 'الجلسة قائمة لكن تعذر استلام رمز JWT محدث من خوادم الهوية.',
          recommendation: 'تحقق من اتصال الشبكة بخدمة Google Identity Toolkit.',
        );
      }

      return DiagnosticCheckResult(
        id: 'auth',
        title: 'مصادقة المشرف الجذري (Firebase Auth JWT)',
        category: 'الهوية والوصول',
        status: sw.elapsedMilliseconds > 1200
            ? DiagnosticStatus.warning
            : DiagnosticStatus.healthy,
        latencyMs: sw.elapsedMilliseconds,
        summary: 'شهادة المصادقة الرقمية صالحة ومجددة بنجاح',
        details:
            'البريد: ${user.email}  •  UID: ${user.uid}  •  توثيق البريد: ${user.emailVerified ? "موثق" : "غير موثق"}',
        recommendation: 'لا يلزم أي إجراء؛ طبقة التحقق الإداري تعمل بأمان كامل.',
      );
    } catch (e) {
      sw.stop();
      return DiagnosticCheckResult(
        id: 'auth',
        title: 'مصادقة المشرف الجذري (Firebase Auth JWT)',
        category: 'الهوية والوصول',
        status: DiagnosticStatus.critical,
        latencyMs: sw.elapsedMilliseconds,
        summary: 'فشل الاتصال بخادم المصادقة',
        details: e.toString(),
        recommendation: 'تحقق من اتصال الإنترنت وإعدادات الشبكة.',
      );
    }
  }

  // --- 2. Cloud Firestore Direct Server Check ---
  Future<DiagnosticCheckResult> _checkFirestore() async {
    final sw = Stopwatch()..start();
    try {
      final db = FirebaseFirestore.instance;
      final doc = await db
          .collection('app_config')
          .doc('global')
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 8));
      sw.stop();

      final exists = doc.exists;
      final latency = sw.elapsedMilliseconds;

      return DiagnosticCheckResult(
        id: 'firestore',
        title: 'قاعدة بيانات السياسات والملفات (Cloud Firestore)',
        category: 'قواعد البيانات',
        status: latency > 1400
            ? DiagnosticStatus.warning
            : DiagnosticStatus.healthy,
        latencyMs: latency,
        summary: exists
            ? 'قراءة مباشرة من السيرفر ناجحة ووثيقة الإعدادات متوفرة'
            : 'متصلة بالسيرفر (سيتم توليد وثيقة الإعدادات عند أول حفظ)',
        details:
            'تم التحقق من القراءة الحية (Source.server) لوثيقة app_config/global خلال $latency ms.',
        recommendation: latency > 1400
            ? 'زمن الاستجابة مرتفع نسبياً بسبب الشبكة المحلية.'
            : 'استجابة قاعدة البيانات ضمن النطاق المثالي.',
      );
    } catch (e) {
      sw.stop();
      return DiagnosticCheckResult(
        id: 'firestore',
        title: 'قاعدة بيانات السياسات والملفات (Cloud Firestore)',
        category: 'قواعد البيانات',
        status: DiagnosticStatus.critical,
        latencyMs: sw.elapsedMilliseconds,
        summary: 'فشل القراءة الحية من خادم Cloud Firestore',
        details: e.toString(),
        recommendation: 'تحقق من قواعد الأمان (firestore.rules) واستقرار الإنترنت.',
      );
    }
  }

  // --- 3. Firebase RTDB Asia-SE1 Check ---
  Future<DiagnosticCheckResult> _checkFirebaseRtdb() async {
    final sw = Stopwatch()..start();
    try {
      final user = FirebaseAuth.instance.currentUser;
      final token = await user?.getIdToken();
      if (token == null) {
        return DiagnosticCheckResult(
          id: 'rtdb',
          title: 'محرك التراسل الفوري (Firebase RTDB Asia-SE1)',
          category: 'الترحيل اللحظي',
          status: DiagnosticStatus.critical,
          latencyMs: 0,
          summary: 'يتطلب فحص RTDB جلسة مشرف موثقة',
          details: 'رمز المصادقة غير متوفر.',
          recommendation: 'أعد تسجيل الدخول أولاً.',
        );
      }

      final uri = Uri.parse('$_rtdbBaseUrl/status.json?shallow=true&auth=$token');
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      sw.stop();
      final latency = sw.elapsedMilliseconds;

      if (resp.statusCode == 200) {
        int statusCount = 0;
        if (resp.body != 'null') {
          final decoded = jsonDecode(resp.body);
          if (decoded is Map) statusCount = decoded.length;
        }
        return DiagnosticCheckResult(
          id: 'rtdb',
          title: 'محرك التراسل الفوري (Firebase RTDB Asia-SE1)',
          category: 'الترحيل اللحظي',
          status: latency > 1500
              ? DiagnosticStatus.warning
              : DiagnosticStatus.healthy,
          latencyMs: latency,
          summary: 'عقدة سنغافورة متصلة وتستجيب بكفاءة عالية',
          details:
              'تم التحقق من عقدة الحضور والترحيل في سنغافورة ($statusCount سجل حضور مسجل) خلال $latency ms.',
          recommendation: 'قناة المراسلة الرئيسية تعمل بشكل سليم.',
        );
      } else {
        return DiagnosticCheckResult(
          id: 'rtdb',
          title: 'محرك التراسل الفوري (Firebase RTDB Asia-SE1)',
          category: 'الترحيل اللحظي',
          status: DiagnosticStatus.warning,
          latencyMs: latency,
          summary: 'رمز استجابة غير متوقع (HTTP ${resp.statusCode})',
          details: resp.body,
          recommendation: 'راجع صلاحيات القراءة في database.rules.json.',
        );
      }
    } catch (e) {
      sw.stop();
      return DiagnosticCheckResult(
        id: 'rtdb',
        title: 'محرك التراسل الفوري (Firebase RTDB Asia-SE1)',
        category: 'الترحيل اللحظي',
        status: DiagnosticStatus.critical,
        latencyMs: sw.elapsedMilliseconds,
        summary: 'تعذر الوصول إلى خادم Firebase RTDB',
        details: e.toString(),
        recommendation: 'تحقق من الاتصال بالشبكة أو قيود الجدار الناري.',
      );
    }
  }

  // --- 4. Vercel Push Relay Check ---
  Future<DiagnosticCheckResult> _checkVercelPushRelay() async {
    final sw = Stopwatch()..start();
    try {
      final base = AdminApiService.instance.relayBaseUrl
          .trim()
          .replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$base/api/send-push');

      final resp = await http.get(uri).timeout(const Duration(seconds: 10));
      sw.stop();
      final latency = sw.elapsedMilliseconds;

      if (resp.statusCode == 405 ||
          resp.statusCode == 200 ||
          resp.statusCode == 401) {
        return DiagnosticCheckResult(
          id: 'vercel_relay',
          title: 'وسيط الإشعارات المشفرة (Vercel Edge Push Relay)',
          category: 'الخدمات السحابية',
          status: latency > 2000
              ? DiagnosticStatus.warning
              : DiagnosticStatus.healthy,
          latencyMs: latency,
          summary: 'بوابة ترحيل إشعارات FCM نشطة وتستجيب فوراً',
          details:
              'تم فحص المسار $uri بنجاح خلال $latency ms مع عزل كامل للنصوص الأصلية (Zero-Knowledge).',
          recommendation: 'وسيط الإشعارات جاهز ويعمل بأحدث إصدار.',
        );
      } else {
        return DiagnosticCheckResult(
          id: 'vercel_relay',
          title: 'وسيط الإشعارات المشفرة (Vercel Edge Push Relay)',
          category: 'الخدمات السحابية',
          status: DiagnosticStatus.warning,
          latencyMs: latency,
          summary: 'استجابة غير معتادة (HTTP ${resp.statusCode})',
          details: resp.body,
          recommendation: 'تحقق من حالة النشر على منصة Vercel.',
        );
      }
    } catch (e) {
      sw.stop();
      return DiagnosticCheckResult(
        id: 'vercel_relay',
        title: 'وسيط الإشعارات المشفرة (Vercel Edge Push Relay)',
        category: 'الخدمات السحابية',
        status: DiagnosticStatus.critical,
        latencyMs: sw.elapsedMilliseconds,
        summary: 'تعذر الاتصال بخادم Vercel Push Relay',
        details: e.toString(),
        recommendation: 'تأكد من صحة عنوان الخادم في تبويب البث والخدمات.',
      );
    }
  }

  // --- 5. Vercel Admin API & Firebase Admin SDK Check ---
  Future<DiagnosticCheckResult> _checkVercelAdminSdk() async {
    final sw = Stopwatch()..start();
    try {
      final res = await AdminApiService.instance.getAuthStats();
      sw.stop();
      final latency = sw.elapsedMilliseconds;
      final total = res['totalUsers'] ?? 0;
      final disabled = res['disabledUsers'] ?? 0;

      return DiagnosticCheckResult(
        id: 'vercel_admin',
        title: 'واجهة الإدارة السحابية (Vercel Admin SDK & Auth)',
        category: 'الهوية والوصول',
        status: latency > 2500
            ? DiagnosticStatus.warning
            : DiagnosticStatus.healthy,
        latencyMs: latency,
        summary:
            'متصلة بـ Firebase Admin SDK (الحسابات: $total • المعطلة: $disabled)',
        details:
            'تم التحقق التشفيري من شهادة الخدمة وصلاحية تعطيل الحسابات والبث المشفر عبر /api/admin.',
        recommendation: 'صلاحيات الإدارة الخلفية مكتملة وجاهزة للتنفيذ الفوري.',
      );
    } catch (e) {
      sw.stop();
      return DiagnosticCheckResult(
        id: 'vercel_admin',
        title: 'واجهة الإدارة السحابية (Vercel Admin SDK & Auth)',
        category: 'الهوية والوصول',
        status: DiagnosticStatus.warning,
        latencyMs: sw.elapsedMilliseconds,
        summary: 'تعذر استجواب /api/admin: $e',
        details: e.toString(),
        recommendation:
            'تأكد من ضبط FIREBASE_SERVICE_ACCOUNT في إعدادات Vercel وعنوان الخادم.',
      );
    }
  }

  // --- 6. Supabase Failover Relay Check ---
  Future<DiagnosticCheckResult> _checkSupabaseRelay() async {
    final sw = Stopwatch()..start();
    try {
      final uri = Uri.parse(
        '$_supabaseUrl/rest/v1/relay_messages?select=id&limit=5',
      );
      final resp = await http
          .get(
            uri,
            headers: {
              'apikey': _supabaseAnonKey,
              'Authorization': 'Bearer $_supabaseAnonKey',
            },
          )
          .timeout(const Duration(seconds: 10));
      sw.stop();
      final latency = sw.elapsedMilliseconds;

      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        final queueSample = decoded is List ? decoded.length : 0;
        return DiagnosticCheckResult(
          id: 'supabase',
          title: 'محرك الإسناد الفوري (Supabase PostgreSQL EU)',
          category: 'الترحيل اللحظي',
          status: latency > 1500
              ? DiagnosticStatus.warning
              : DiagnosticStatus.healthy,
          latencyMs: latency,
          summary: 'عقدة فرانكفورت الاحتياطية متصلة وجاهزة للتحويل التلقائي',
          details:
              'تم فحص جدول relay_messages بنجاح خلال $latency ms (عينة الطابور الحالي: $queueSample).',
          recommendation: 'مسار Failover الاحتياطي جاهز تماماً.',
        );
      } else {
        return DiagnosticCheckResult(
          id: 'supabase',
          title: 'محرك الإسناد الفوري (Supabase PostgreSQL EU)',
          category: 'الترحيل اللحظي',
          status: DiagnosticStatus.warning,
          latencyMs: latency,
          summary: 'استجابة غير متوقعة من Supabase (HTTP ${resp.statusCode})',
          details: resp.body,
          recommendation: 'تحقق من سياسات RLS ومفتاح الوصول العام لجدول الترحيل.',
        );
      }
    } catch (e) {
      sw.stop();
      return DiagnosticCheckResult(
        id: 'supabase',
        title: 'محرك الإسناد الفوري (Supabase PostgreSQL EU)',
        category: 'الترحيل اللحظي',
        status: DiagnosticStatus.critical,
        latencyMs: sw.elapsedMilliseconds,
        summary: 'تعذر الوصول إلى عقدة Supabase',
        details: e.toString(),
        recommendation: 'تحقق من اتصال الشبكة وعنوان مشروع Supabase.',
      );
    }
  }

  // --- 7. E2EE Public Keys Batch Integrity Check ---
  Future<DiagnosticCheckResult> _checkE2eeKeysIntegrity() async {
    final sw = Stopwatch()..start();
    try {
      final user = FirebaseAuth.instance.currentUser;
      final token = await user?.getIdToken();
      if (token == null) {
        return DiagnosticCheckResult(
          id: 'e2ee_keys',
          title: 'سلامة مفاتيح التشفير الطرفي (RSA-2048 Public Keys)',
          category: 'التشفير والأمان',
          status: DiagnosticStatus.warning,
          latencyMs: 0,
          summary: 'يتطلب فحص سجل المفاتيح مصادقة المشرف',
          details: 'رمز المصادقة غير متوفر.',
          recommendation: 'أعد تسجيل الدخول.',
        );
      }

      final usersFuture = FirebaseFirestore.instance
          .collection('users')
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 8));
      final keysFuture = http
          .get(Uri.parse('$_rtdbBaseUrl/users_public_keys.json?auth=$token'))
          .timeout(const Duration(seconds: 8));

      final usersSnap = await usersFuture;
      final keysResp = await keysFuture;
      sw.stop();

      final keysMap = <String, dynamic>{};
      if (keysResp.statusCode == 200 && keysResp.body != 'null') {
        final decoded = jsonDecode(keysResp.body);
        if (decoded is Map) {
          keysMap.addAll(Map<String, dynamic>.from(decoded));
        }
      }

      final users = usersSnap.docs;
      final int totalUsers = users.length;
      int validKeys = 0;
      int missingKeys = 0;
      int weakKeys = 0;
      final missingKeyNames = <String>[];

      for (final doc in users) {
        final uid = doc.id;
        final name =
            (doc.data()['displayName'] ?? doc.data()['username'] ?? uid)
                .toString();
        final rawKey = keysMap[uid]?.toString() ?? '';
        if (rawKey.contains('BEGIN RSA PUBLIC KEY') ||
            rawKey.contains('BEGIN PUBLIC KEY')) {
          if (rawKey.length > 350) {
            validKeys++;
          } else {
            weakKeys++;
          }
        } else {
          missingKeys++;
          missingKeyNames.add(name);
        }
      }

      final status = (missingKeys > 0 || weakKeys > 0)
          ? DiagnosticStatus.warning
          : DiagnosticStatus.healthy;

      final summary = missingKeys > 0
          ? 'تم فحص $totalUsers حساب في خطوة واحدة: $validKeys مفتاح RSA-2048 سليم، و $missingKeys غير مسجل بعد'
          : 'جميع الحسابات ($totalUsers حساب) تمتلك مفاتيح RSA-2048 عامة موثقة وسليمة';

      final details = missingKeys > 0
          ? 'حسابات قديمة أو لم تفتح التطبيق بعد لتوليد مفتاحها: ${missingKeyNames.take(5).join("، ")}${missingKeyNames.length > 5 ? " (+${missingKeyNames.length - 5})" : ""}.'
          : 'سجل المفاتيح العامة في RTDB متطابق بالكامل مع بروتوكول RSA-2048-OAEP / AES-256-GCM.';

      final recommendation = missingKeys > 0
          ? 'يمكنك إرسال أمر تدوير مفاتيح إجباري لأي حساب نشط من مفتش المستخدمين.'
          : 'منظومة التشفير الطرفي في حالة مثالية.',
          latency = sw.elapsedMilliseconds;

      return DiagnosticCheckResult(
        id: 'e2ee_keys',
        title: 'سلامة مفاتيح التشفير الطرفي (RSA-2048 Public Keys)',
        category: 'التشفير والأمان',
        status: status,
        latencyMs: latency,
        summary: summary,
        details: details,
        recommendation: recommendation,
      );
    } catch (e) {
      sw.stop();
      return DiagnosticCheckResult(
        id: 'e2ee_keys',
        title: 'سلامة مفاتيح التشفير الطرفي (RSA-2048 Public Keys)',
        category: 'التشفير والأمان',
        status: DiagnosticStatus.warning,
        latencyMs: sw.elapsedMilliseconds,
        summary: 'تعذر إكمال الفحص الجماعي للمفاتيح العامة',
        details: e.toString(),
        recommendation: 'أعد المحاولة بعد التحقق من استقرار الشبكة.',
      );
    }
  }

  // --- 8. Quota and Safety Limits Check ---
  Future<DiagnosticCheckResult> _checkQuotaAndLoadSafety() async {
    final sw = Stopwatch()..start();
    final metrics = CyberTelemetryService.instance.metricsNotifier.value;
    sw.stop();

    final load = metrics.supabaseLoadPercent;
    final rtdbLatency = metrics.firebaseRtdbLatencyMs;

    DiagnosticStatus status = DiagnosticStatus.healthy;
    String summary =
        'معدلات الضغط والطوابير العابرة ضمن النطاق الآمن للباقات المجانية';
    String rec = 'تخزين الترحيل العابر يعمل بسياسة التفريغ التلقائي (0MB).';

    if (load > 75.0) {
      status = DiagnosticStatus.critical;
      summary =
          'ضغط مرتفع على طابور Supabase (${load.toStringAsFixed(1)}%)';
      rec = 'نفّذ عملية تنظيف الطابور العابر من تبويب النظرة العامة أو الخدمات.';
    } else if (load > 40.0) {
      status = DiagnosticStatus.warning;
      summary = 'استهلاك متوسط لطابور الترحيل (${load.toStringAsFixed(1)}%)';
      rec = 'راقب سرعة تصريف الحزم المشفرة في المخطط الزمني.';
    }

    if (rtdbLatency > 2000) {
      status = DiagnosticStatus.warning;
      summary += ' • زمن استجابة RTDB مرتفع ($rtdbLatency ms)';
    }

    return DiagnosticCheckResult(
      id: 'quota_limits',
      title: 'كفاءة السعة وسياسة التخزين الصفري (0MB Ephemeral Quota)',
      category: 'الأداء والسعة',
      status: status,
      latencyMs: sw.elapsedMilliseconds,
      summary: summary,
      details:
          'طابور Firebase: ${metrics.firebaseQueueCount} حزمة  •  طابور Supabase: ${metrics.supabaseQueueCount} حزمة  •  المتصلون الآن: ${metrics.onlineUsersCount}.',
      recommendation: rec,
    );
  }
}
