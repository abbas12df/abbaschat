import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'admin_api_service.dart';

enum MeteorType {
  firebaseMessage,
  supabaseMessage,
  securityAttack,
}

class MetricTrendPoint {
  final DateTime time;
  final int firebaseRpm;
  final int supabaseRpm;
  final int firebaseLatencyMs;
  final int supabaseLatencyMs;

  const MetricTrendPoint({
    required this.time,
    required this.firebaseRpm,
    required this.supabaseRpm,
    required this.firebaseLatencyMs,
    required this.supabaseLatencyMs,
  });
}

class UserGeoEndpoint {
  final String uid;
  final String displayName;
  final String ip;
  final String city;
  final String country;
  final double latDeg;
  final double lonDeg;
  final bool isOnline;
  final bool isExactIpGeo;

  const UserGeoEndpoint({
    required this.uid,
    required this.displayName,
    required this.ip,
    required this.city,
    required this.country,
    required this.latDeg,
    required this.lonDeg,
    required this.isOnline,
    this.isExactIpGeo = true,
  });
}

class CyberMeteorEvent {
  final String id;
  final MeteorType type;
  final String sourceLabel;
  final String? senderId;
  final String? receiverId;
  final String? severity;
  final String? outcome;
  final DateTime timestamp;

  CyberMeteorEvent({
    required this.id,
    required this.type,
    required this.sourceLabel,
    this.senderId,
    this.receiverId,
    this.severity,
    this.outcome,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class EngineMetricsSnapshot {
  // Firebase metrics
  final bool firebaseRtdbOnline;
  final bool firestoreOnline;
  final int firebaseRtdbLatencyMs;
  final int firestoreLatencyMs;
  final int onlineUsersCount;
  final int totalStatusUsersCount;
  final int activeTypingRoomsCount;
  final int firebaseQueueCount;
  final int firebaseMessagesSessionCount;
  final int firebaseMessagesPerMin;
  final double firebaseLoadPercent;

  // Supabase metrics
  final bool supabaseRestOnline;
  final bool supabaseWsConnected;
  final int supabaseLatencyMs;
  final int supabaseQueueCount;
  final int supabaseMessagesSessionCount;
  final int supabaseMessagesPerMin;
  final double supabaseLoadPercent;

  // Security / Threat metrics
  final bool isUnderAttack;
  final int unresolvedThreatsCount;
  final int breachedThreatsCount;
  final int totalAttacksSessionCount;
  final String? lastAttackTitle;
  final DateTime? lastAttackTime;

  // Active Defense & Quota
  final bool isPanicMode;
  final bool isAutoBanActive;
  final int autoBannedCount;
  final List<MetricTrendPoint> trendHistory;

  // Live User IP Geolocation Map (uid -> UserGeoEndpoint)
  final Map<String, UserGeoEndpoint> userEndpoints;

  // General
  final int totalMessagesObserved;
  final DateTime updatedAt;

  const EngineMetricsSnapshot({
    this.firebaseRtdbOnline = false,
    this.firestoreOnline = false,
    this.firebaseRtdbLatencyMs = 0,
    this.firestoreLatencyMs = 0,
    this.onlineUsersCount = 0,
    this.totalStatusUsersCount = 0,
    this.activeTypingRoomsCount = 0,
    this.firebaseQueueCount = 0,
    this.firebaseMessagesSessionCount = 0,
    this.firebaseMessagesPerMin = 0,
    this.firebaseLoadPercent = 0.0,
    this.supabaseRestOnline = false,
    this.supabaseWsConnected = false,
    this.supabaseLatencyMs = 0,
    this.supabaseQueueCount = 0,
    this.supabaseMessagesSessionCount = 0,
    this.supabaseMessagesPerMin = 0,
    this.supabaseLoadPercent = 0.0,
    this.isUnderAttack = false,
    this.unresolvedThreatsCount = 0,
    this.breachedThreatsCount = 0,
    this.totalAttacksSessionCount = 0,
    this.lastAttackTitle,
    this.lastAttackTime,
    this.isPanicMode = false,
    this.isAutoBanActive = true,
    this.autoBannedCount = 0,
    this.trendHistory = const [],
    this.userEndpoints = const {},
    this.totalMessagesObserved = 0,
    required this.updatedAt,
  });

  String get activeEngineMode {
    final fbUp = firebaseRtdbOnline || firestoreOnline;
    final sbUp = supabaseRestOnline || supabaseWsConnected;
    if (fbUp && sbUp) {
      return 'النظام المزدوج النشط (Firebase + Supabase Dual-Active)';
    } else if (fbUp) {
      return 'محرك Firebase الأساسي يعمل منفرداً';
    } else if (sbUp) {
      return 'محرك Supabase المساند يعمل (Failover)';
    } else {
      return 'جاري فحص الاتصال بالمحركات...';
    }
  }
}

class CyberTelemetryService {
  CyberTelemetryService._();
  static final CyberTelemetryService instance = CyberTelemetryService._();

  static const String _rtdbBaseUrl =
      'https://ascendant-quest-436416-q7-default-rtdb.asia-southeast1.firebasedatabase.app';
  static const String _supabaseUrl = 'https://oprjlzdojhgqqwhbnkte.supabase.co';
  static const String _supabaseAnonKey =
      'sb_publishable_H1KbQvGjZi2luetaEtzo4A_zjGvoxYk';

  final StreamController<CyberMeteorEvent> _meteorController =
      StreamController<CyberMeteorEvent>.broadcast();
  Stream<CyberMeteorEvent> get meteorStream => _meteorController.stream;

  final ValueNotifier<EngineMetricsSnapshot> metricsNotifier =
      ValueNotifier<EngineMetricsSnapshot>(
    EngineMetricsSnapshot(updatedAt: DateTime.now()),
  );

  /// Current metrics snapshot
  EngineMetricsSnapshot get currentMetrics => metricsNotifier.value;

  /// Live server-synced Firestore user documents (bypasses Windows Desktop stale snapshot cache).
  final ValueNotifier<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      liveUsersNotifier = ValueNotifier(const []);

  /// Live server-synced Firestore group_chats documents.
  final ValueNotifier<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      liveGroupsNotifier = ValueNotifier(const []);

  /// Live server-synced Firestore security_events documents.
  final ValueNotifier<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      liveSecurityEventsNotifier = ValueNotifier(const []);

  /// Live server-synced Firestore admin_audit_logs documents.
  final ValueNotifier<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      liveAuditLogsNotifier = ValueNotifier(const []);

  final List<CyberMeteorEvent> recentEvents = [];

  bool _running = false;
  bool _isSupabasePolling = false;
  bool _isFirebaseProbing = false;
  Timer? _supabasePollTimer;
  Timer? _firebaseProbeTimer;
  Timer? _wsHeartbeatTimer;
  Timer? _wsReconnectTimer;
  Timer? _attackDecayTimer;
  Timer? _rtdbSseReconnectTimer;

  WebSocket? _supabaseWs;
  HttpClient? _rtdbSseClient;
  StreamSubscription? _rtdbSseSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _securitySub;

  final Set<String> _seenFirebaseMessageIds = {};
  final Set<String> _seenSupabaseMessageIds = {};
  final Set<String> _seenSecurityEventIds = {};
  bool _initialSecuritySnapshotProcessed = false;
  bool _initialSupabaseSnapshotProcessed = false;
  bool _initialFirebaseQueueProcessed = false;

  final List<DateTime> _firebaseMessageTimestamps = [];
  final List<DateTime> _supabaseMessageTimestamps = [];

  // Internal state counters
  bool _firebaseRtdbOnline = false;
  bool _firestoreOnline = false;
  int _firebaseRtdbLatencyMs = 0;
  int _firestoreLatencyMs = 0;
  int _onlineUsersCount = 0;
  int _totalStatusUsersCount = 0;
  int _activeTypingRoomsCount = 0;
  int _firebaseQueueCount = 0;
  int _firebaseMessagesSessionCount = 0;

  bool _supabaseRestOnline = false;
  bool _supabaseWsConnected = false;
  int _supabaseLatencyMs = 0;
  int _supabaseQueueCount = 0;
  int _supabaseMessagesSessionCount = 0;

  int _unresolvedThreatsCount = 0;
  int _breachedThreatsCount = 0;
  int _totalAttacksSessionCount = 0;
  String? _lastAttackTitle;
  DateTime? _lastAttackTime;
  DateTime? _transientAttackUntil;

  // Active Defense & Quota Tracking
  bool _isPanicMode = false;
  bool _isAutoBanActive = true;
  int _autoBannedCount = 0;
  int _autoBanThreshold = 3;
  final Set<String> _autoBannedUids = <String>{};
  final List<MetricTrendPoint> _trendHistory = [];
  StreamSubscription? _appConfigSub;
  StreamSubscription? _usersSub;

  // User Names & Live IP Geolocation Tracking
  final Map<String, String> _userNames = {};
  final Map<String, UserGeoEndpoint> _userEndpoints = {};
  final Map<String, Map<String, dynamic>> _ipGeoCache = {};
  final Set<String> _pendingIpLookups = {};

  void start() {
    if (_running) return;
    _running = true;

    _startAppConfigStream();
    _startUsersDirectoryStream();
    _resolveSelfWorkstationIpGeo();
    _startFirestoreSecurityStream();
    _startSupabaseRealtimeWebSocket();
    _startSupabaseRestMonitor();
    _startFirebaseRtdbMonitor();
    _startFirebaseRtdbSseStream();
  }

  void stop() {
    _running = false;
    _isSupabasePolling = false;
    _isFirebaseProbing = false;
    _supabasePollTimer?.cancel();
    _firebaseProbeTimer?.cancel();
    _wsHeartbeatTimer?.cancel();
    _wsReconnectTimer?.cancel();
    _rtdbSseReconnectTimer?.cancel();
    _attackDecayTimer?.cancel();
    _securitySub?.cancel();
    _appConfigSub?.cancel();
    _usersSub?.cancel();
    _rtdbSseSub?.cancel();
    _rtdbSseClient?.close(force: true);
    _supabaseWs?.close();
  }

  /// Resolves a peer UID for visual 2-hop simulation when sender == receiver (e.g. diagnostic ping).
  String? _resolveVisualReceiverId(String? senderId, String? receiverId, String msgId) {
    if (receiverId != null &&
        receiverId.isNotEmpty &&
        receiverId != senderId) {
      return receiverId;
    }
    if (msgId.contains('diag_') && _userEndpoints.length >= 2) {
      for (final uid in _userEndpoints.keys) {
        if (uid != senderId) return uid;
      }
    }
    return receiverId;
  }

  void _emitMeteor(CyberMeteorEvent event) {
    recentEvents.insert(0, event);
    if (recentEvents.length > 60) {
      recentEvents.removeLast();
    }
    if (!_meteorController.isClosed) {
      _meteorController.add(event);
    }
  }

  void _publishMetrics() {
    final now = DateTime.now();
    final oneMinAgo = now.subtract(const Duration(minutes: 1));
    _firebaseMessageTimestamps.removeWhere((t) => t.isBefore(oneMinAgo));
    _supabaseMessageTimestamps.removeWhere((t) => t.isBefore(oneMinAgo));

    final fbPerMin = _firebaseMessageTimestamps.length;
    final sbPerMin = _supabaseMessageTimestamps.length;

    // Calculate real Firebase load % (Spark free tier = 100 concurrent connections)
    final fbConnFactor = (_onlineUsersCount / 100.0).clamp(0.0, 1.0) * 55.0;
    final fbRateFactor = (fbPerMin / 120.0).clamp(0.0, 1.0) * 30.0;
    final fbQueueFactor = (_firebaseQueueCount / 50.0).clamp(0.0, 1.0) * 10.0;
    final fbLatencyFactor = _firebaseRtdbOnline
        ? ((_firebaseRtdbLatencyMs - 60).clamp(0, 600) / 600.0) * 5.0
        : 0.0;
    final fbLoad = (fbConnFactor + fbRateFactor + fbQueueFactor + fbLatencyFactor)
        .clamp(0.0, 100.0);

    // Calculate real Supabase Free Tier load % (500 concurrent WS connections, 1200 msgs/min)
    final sbConnFactor =
        ((_supabaseQueueCount + (_supabaseWsConnected ? 1 : 0)) / 500.0)
                .clamp(0.0, 1.0) *
            40.0;
    final sbRateFactor = (sbPerMin / 300.0).clamp(0.0, 1.0) * 45.0;
    final sbLatencyFactor = _supabaseRestOnline
        ? ((_supabaseLatencyMs - 60).clamp(0, 600) / 600.0) * 15.0
        : 0.0;
    final sbLoad =
        (sbConnFactor + sbRateFactor + sbLatencyFactor).clamp(0.0, 100.0);

    final hasTransientAttack = _transientAttackUntil != null &&
        now.isBefore(_transientAttackUntil!);
    // Under attack only if there is an unhandled active breach, a live incoming
    // attack within the transient window, or panic lockdown is active.
    // Past blocked attempts in the audit trail do not keep the UI in permanent panic.
    final isUnderAttack =
        _breachedThreatsCount > 0 || hasTransientAttack || _isPanicMode;

    if (_trendHistory.isEmpty ||
        now.difference(_trendHistory.last.time).inSeconds >= 2) {
      _trendHistory.add(MetricTrendPoint(
        time: now,
        firebaseRpm: fbPerMin,
        supabaseRpm: sbPerMin,
        firebaseLatencyMs: _firebaseRtdbLatencyMs,
        supabaseLatencyMs: _supabaseLatencyMs,
      ));
      if (_trendHistory.length > 30) {
        _trendHistory.removeAt(0);
      }
    }

    metricsNotifier.value = EngineMetricsSnapshot(
      firebaseRtdbOnline: _firebaseRtdbOnline,
      firestoreOnline: _firestoreOnline,
      firebaseRtdbLatencyMs: _firebaseRtdbLatencyMs,
      firestoreLatencyMs: _firestoreLatencyMs,
      onlineUsersCount: _onlineUsersCount,
      totalStatusUsersCount: _totalStatusUsersCount,
      activeTypingRoomsCount: _activeTypingRoomsCount,
      firebaseQueueCount: _firebaseQueueCount,
      firebaseMessagesSessionCount: _firebaseMessagesSessionCount,
      firebaseMessagesPerMin: fbPerMin,
      firebaseLoadPercent: fbLoad,
      supabaseRestOnline: _supabaseRestOnline,
      supabaseWsConnected: _supabaseWsConnected,
      supabaseLatencyMs: _supabaseLatencyMs,
      supabaseQueueCount: _supabaseQueueCount,
      supabaseMessagesSessionCount: _supabaseMessagesSessionCount,
      supabaseMessagesPerMin: sbPerMin,
      supabaseLoadPercent: sbLoad,
      isUnderAttack: isUnderAttack,
      unresolvedThreatsCount: _unresolvedThreatsCount,
      breachedThreatsCount: _breachedThreatsCount,
      totalAttacksSessionCount: _totalAttacksSessionCount,
      lastAttackTitle: _lastAttackTitle,
      lastAttackTime: _lastAttackTime,
      isPanicMode: _isPanicMode,
      isAutoBanActive: _isAutoBanActive,
      autoBannedCount: _autoBannedCount,
      trendHistory: List.unmodifiable(_trendHistory),
      userEndpoints: Map.unmodifiable(_userEndpoints),
      totalMessagesObserved:
          _firebaseMessagesSessionCount + _supabaseMessagesSessionCount,
      updatedAt: now,
    );
  }

  // ---------------------------------------------------------------------------
  // 0. App Config, Users Directory & Self Workstation IP-Geo Stream
  // ---------------------------------------------------------------------------
  void _startAppConfigStream() {
    _appConfigSub?.cancel();
    _appConfigSub = FirebaseFirestore.instance
        .collection('app_config')
        .doc('global')
        .snapshots()
        .listen(
      (snap) {
        final data = snap.data();
        if (data != null) {
          _isPanicMode = data['panicMode'] == true;
          _isAutoBanActive = data['autoBanEnabled'] != false;
          _autoBanThreshold = (data['autoBanThreshold'] as num?)?.toInt() ?? 3;
          _publishMetrics();
        }
      },
      onError: (_) {},
    );
  }

  static String _formatShortIsp(String rawIsp) {
    final lower = rawIsp.toLowerCase();
    if (lower.contains('earthlink')) return 'Earthlink';
    if (lower.contains('asiacell')) return 'Asiacell';
    if (lower.contains('zain') || lower.contains('atheer')) return 'Zain Iraq';
    if (lower.contains('korek')) return 'Korek';
    if (lower.contains('itpc') || lower.contains('iraqi telecommunication')) {
      return 'ITPC';
    }
    if (lower.contains('datacamp') ||
        lower.contains('proton') ||
        lower.contains('m247') ||
        lower.contains('cloudflare')) {
      return 'VPN / Proxy';
    }
    final trimmed = rawIsp.trim();
    if (trimmed.isEmpty) return 'مزود إنترنت';
    return trimmed.length > 16 ? trimmed.substring(0, 16).trim() : trimmed;
  }

  static String _arabicCountryName(String code, String rawCountry) {
    switch (code.toUpperCase()) {
      case 'IQ':
        return 'العراق';
      case 'TR':
        return 'تركيا';
      case 'SA':
        return 'السعودية';
      case 'AE':
        return 'الإمارات';
      case 'JO':
        return 'الأردن';
      case 'KW':
        return 'الكويت';
      case 'DE':
        return 'ألمانيا';
      case 'GB':
        return 'بريطانيا';
      case 'US':
        return 'أمريكا';
      case 'CA':
        return 'كندا';
      case 'NL':
        return 'هولندا';
      default:
        return rawCountry.isNotEmpty ? rawCountry : code;
    }
  }

  void _applyUserSnapshots(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    liveUsersNotifier.value = docs;
    for (final doc in docs) {
      final d = doc.data();
      final rawName =
          (d['displayName'] ?? d['username'] ?? d['email'] ?? doc.id)
              .toString()
              .trim();
      final cleanName = rawName.isEmpty
          ? (doc.id.length > 6 ? doc.id.substring(0, 6) : doc.id)
          : rawName;
      _userNames[doc.id] = cleanName;

      // Immediately refresh displayName on any active endpoint so name edits appear live!
      final existing = _userEndpoints[doc.id];
      if (existing != null && existing.displayName != cleanName) {
        _userEndpoints[doc.id] = UserGeoEndpoint(
          uid: existing.uid,
          displayName: cleanName,
          ip: existing.ip,
          city: existing.city,
          country: existing.country,
          latDeg: existing.latDeg,
          lonDeg: existing.lonDeg,
          isOnline: existing.isOnline,
          isExactIpGeo: existing.isExactIpGeo,
        );
      }
    }
    _publishMetrics();
  }

  /// Resolves a UID to its latest known human-readable displayName, or short UID fallback.
  String resolveUserName(String? uid) {
    if (uid == null || uid.trim().isEmpty) return 'غير محدد';
    final known = _userNames[uid];
    if (known != null && known.isNotEmpty) return known;
    return uid.length > 8 ? '${uid.substring(0, 8)}…' : uid;
  }

  /// Forces a fresh read directly from Firestore Server (bypassing Windows C++ stale snapshot cache).
  Future<void> refreshUsersFromServerNow() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
      _applyUserSnapshots(snap.docs);
    } catch (_) {}
  }

  Future<void> refreshGroupsFromServerNow() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('group_chats')
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
      liveGroupsNotifier.value = snap.docs;
    } catch (_) {}
  }

  Future<void> refreshSecurityFromServerNow() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('security_events')
          .orderBy('timestamp', descending: true)
          .limit(100)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
      liveSecurityEventsNotifier.value = snap.docs;
    } catch (_) {}
  }

  Future<void> refreshAuditLogsFromServerNow() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('admin_audit_logs')
          .orderBy('timestamp', descending: true)
          .limit(120)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
      liveAuditLogsNotifier.value = snap.docs;
    } catch (_) {}
  }

  void _startUsersDirectoryStream() {
    _usersSub?.cancel();
    refreshUsersFromServerNow();
    _usersSub = FirebaseFirestore.instance
        .collection('users')
        .snapshots(includeMetadataChanges: true)
        .listen(
      (snap) {
        _applyUserSnapshots(snap.docs);
      },
      onError: (_) {},
    );
  }

  Future<Map<String, dynamic>?> _fetchAccurateIpInfo(String ipOrEmpty) async {
    // Primary: ip-api.com (accurate ISP & country detection, avoids wrong CGNAT towns)
    try {
      final target = ipOrEmpty.isEmpty ? '' : ipOrEmpty;
      final resp = await http
          .get(
            Uri.parse(
              'http://ip-api.com/json/$target?fields=status,country,countryCode,city,isp,lat,lon,query',
            ),
          )
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map && decoded['status'] == 'success') {
          final ip = decoded['query']?.toString() ?? ipOrEmpty;
          final countryCode = decoded['countryCode']?.toString() ?? 'IQ';
          final rawCountry = decoded['country']?.toString() ?? '';
          final rawCity = decoded['city']?.toString() ?? '';
          final isp = _formatShortIsp(decoded['isp']?.toString() ?? '');
          final lat = (decoded['lat'] as num?)?.toDouble() ?? 33.3152;
          final lon = (decoded['lon'] as num?)?.toDouble() ?? 44.3661;

          final countryAr = _arabicCountryName(countryCode, rawCountry);
          // For Iraqi nationwide CGNAT ISPs, report Country + ISP honestly instead of a guessed town!
          final locationLabel = countryCode == 'IQ'
              ? '$countryAr • شبكة $isp'
              : '$countryAr (${rawCity.isNotEmpty ? rawCity : countryCode}) • $isp';

          return {
            'ip': ip,
            'lat': countryCode == 'IQ' ? 33.3152 : lat,
            'lon': countryCode == 'IQ' ? 44.3661 : lon,
            'city': locationLabel,
            'country': countryCode,
          };
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _resolveSelfWorkstationIpGeo() async {
    try {
      final adminUser = FirebaseAuth.instance.currentUser;
      if (adminUser == null) return;
      final info = await _fetchAccurateIpInfo('');
      if (info != null) {
        final ip = info['ip'] as String;
        _ipGeoCache[ip] = info;
        final name =
            _userNames[adminUser.uid] ?? adminUser.displayName ?? 'المشرف';
        _userEndpoints[adminUser.uid] = UserGeoEndpoint(
          uid: adminUser.uid,
          displayName: name,
          ip: ip,
          city: info['city'] as String,
          country: info['country'] as String,
          latDeg: info['lat'] as double,
          lonDeg: info['lon'] as double,
          isOnline: true,
          isExactIpGeo: true,
        );
        _publishMetrics();
      }
    } catch (_) {}
  }

  Future<void> _lookupIpGeoAsync(String uid, String ip, bool isOnline) async {
    final lookupKey = '$uid|$ip';
    if (ip.isEmpty || _pendingIpLookups.contains(lookupKey)) return;
    _pendingIpLookups.add(lookupKey);
    try {
      final info = _ipGeoCache[ip] ?? await _fetchAccurateIpInfo(ip);
      if (info != null) {
        _ipGeoCache[ip] = info;
        _userEndpoints[uid] = UserGeoEndpoint(
          uid: uid,
          displayName:
              _userNames[uid] ?? (uid.length > 6 ? uid.substring(0, 6) : uid),
          ip: ip,
          city: info['city'] as String,
          country: info['country'] as String,
          latDeg: info['lat'] as double,
          lonDeg: info['lon'] as double,
          isOnline: isOnline,
          isExactIpGeo: true,
        );
        _publishMetrics();
      }
    } catch (_) {
    } finally {
      _pendingIpLookups.remove(lookupKey);
    }
  }

  // ---------------------------------------------------------------------------
  // 1. Firestore Security Events Monitor (Real-Time Attack Detection)
  // ---------------------------------------------------------------------------
  void _startFirestoreSecurityStream() {
    _securitySub?.cancel();
    final db = FirebaseFirestore.instance;
    _securitySub = db
        .collection('security_events')
        .orderBy('timestamp', descending: true)
        .limit(60)
        .snapshots()
        .listen(
      (snapshot) {
        _firestoreOnline = true;
        final docs = snapshot.docs;

        int unresolved = 0;
        int breached = 0;
        String? newestUnresolvedTitle;
        DateTime? newestUnresolvedTime;
        final violationCounts = <String, int>{};

        for (final doc in docs) {
          final data = doc.data();
          final isResolved = data['resolved'] == true;
          final outcome = (data['outcome'] ?? 'blocked').toString();
          final targetUid =
              (data['targetUid'] ?? data['uid'] ?? '').toString();

          if (!isResolved) {
            unresolved++;
            if (outcome == 'breached') breached++;
            if (targetUid.isNotEmpty) {
              violationCounts[targetUid] =
                  (violationCounts[targetUid] ?? 0) + 1;
            }
            if (newestUnresolvedTitle == null) {
              newestUnresolvedTitle = _arabicAttackType(
                (data['type'] ?? 'security_alert').toString(),
              );
              final ts = data['timestamp'];
              if (ts is int) {
                newestUnresolvedTime =
                    DateTime.fromMillisecondsSinceEpoch(ts);
              }
            }
          }
        }

        // Active Defense (IPS Auto-Ban Engine)
        if (_isAutoBanActive) {
          for (final entry in violationCounts.entries) {
            final uid = entry.key;
            final count = entry.value;
            if (count >= _autoBanThreshold && !_autoBannedUids.contains(uid)) {
              _autoBannedUids.add(uid);
              _autoBannedCount++;
              AdminApiService.instance.setUserBanned(
                uid: uid,
                banned: true,
                reason:
                    'حظر تلقائي بواسطة نظام الدفاع الذاتي (IPS) بعد تكرار التهديدات ($count مخالفات)',
              );
            }
          }
        }

        _unresolvedThreatsCount = unresolved;
        _breachedThreatsCount = breached;
        if (newestUnresolvedTitle != null) {
          _lastAttackTitle = newestUnresolvedTitle;
          _lastAttackTime = newestUnresolvedTime;
        }

        if (!_initialSecuritySnapshotProcessed) {
          _initialSecuritySnapshotProcessed = true;
          for (final doc in docs) {
            _seenSecurityEventIds.add(doc.id);
          }
          // Only launch red meteors for RECENT unresolved attacks (last 30 min).
          // Old historical events are still counted in unresolved/breached stats
          // but don't trigger dramatic visual alerts on every restart.
          final recentThreshold = DateTime.now()
              .subtract(const Duration(minutes: 30))
              .millisecondsSinceEpoch;
          int launched = 0;
          for (final doc in docs) {
            final data = doc.data();
            if (data['resolved'] != true && launched < 5) {
              final ts = data['timestamp'];
              final eventTime = (ts is int) ? ts : 0;
              if (eventTime >= recentThreshold) {
                launched++;
                final typeStr = (data['type'] ?? 'attack').toString();
                _emitMeteor(
                  CyberMeteorEvent(
                    id: doc.id,
                    type: MeteorType.securityAttack,
                    sourceLabel: 'هجوم مرصود: ${_arabicAttackType(typeStr)}',
                    senderId: data['reporterUid']?.toString(),
                    receiverId: data['targetUid']?.toString(),
                    severity: (data['severity'] ?? 'high').toString(),
                    outcome: (data['outcome'] ?? 'blocked').toString(),
                  ),
                );
              }
            }
          }
          // Auto-resolve events older than 24 hours on startup to keep
          // the dashboard clean from stale historical alerts.
          _autoResolveOldEvents();
        } else {
          for (final change in snapshot.docChanges) {
            if (change.type == DocumentChangeType.added) {
              final doc = change.doc;
              if (_seenSecurityEventIds.add(doc.id)) {
                final data = doc.data() ?? {};
                final typeStr = (data['type'] ?? 'attack').toString();
                final severity = (data['severity'] ?? 'high').toString();
                final outcome = (data['outcome'] ?? 'blocked').toString();

                _totalAttacksSessionCount++;
                _lastAttackTitle = _arabicAttackType(typeStr);
                _lastAttackTime = DateTime.now();
                _transientAttackUntil =
                    DateTime.now().add(const Duration(seconds: 12));

                _emitMeteor(
                  CyberMeteorEvent(
                    id: doc.id,
                    type: MeteorType.securityAttack,
                    sourceLabel: 'هجوم: ${_arabicAttackType(typeStr)}',
                    senderId: data['reporterUid']?.toString(),
                    receiverId: data['targetUid']?.toString(),
                    severity: severity,
                    outcome: outcome,
                  ),
                );

                _attackDecayTimer?.cancel();
                _attackDecayTimer = Timer(
                  const Duration(seconds: 13),
                  _publishMetrics,
                );
              }
            }
          }
        }

        _publishMetrics();
      },
      onError: (_) {
        _firestoreOnline = false;
        _publishMetrics();
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 2. Supabase Realtime WebSocket (Instant Postgres Changes on relay_messages)
  // ---------------------------------------------------------------------------
  Future<void> _startSupabaseRealtimeWebSocket() async {
    if (!_running) return;
    _wsHeartbeatTimer?.cancel();
    _wsReconnectTimer?.cancel();

    final wsUrl =
        'wss://oprjlzdojhgqqwhbnkte.supabase.co/realtime/v1/websocket?apikey=$_supabaseAnonKey&vsn=1.0.0';

    try {
      final ws = await WebSocket.connect(wsUrl)
          .timeout(const Duration(seconds: 10));
      _supabaseWs = ws;
      _supabaseWsConnected = true;
      _publishMetrics();

      // Subscribe to public:relay_messages postgres_changes
      final joinPayload = jsonEncode({
        'topic': 'realtime:public:relay_messages',
        'event': 'phx_join',
        'payload': {
          'config': {
            'broadcast': {'ack': false, 'self': true},
            'presence': {'key': ''},
            'postgres_changes': [
              {
                'event': 'INSERT',
                'schema': 'public',
                'table': 'relay_messages',
              },
            ],
          },
        },
        'ref': '1',
      });
      ws.add(joinPayload);

      _wsHeartbeatTimer =
          Timer.periodic(const Duration(seconds: 25), (timer) {
        if (_supabaseWs != null &&
            _supabaseWs!.readyState == WebSocket.open) {
          _supabaseWs!.add(
            jsonEncode({
              'topic': 'phoenix',
              'event': 'heartbeat',
              'payload': {},
              'ref': DateTime.now().millisecondsSinceEpoch.toString(),
            }),
          );
        }
      });

      ws.listen(
        (rawMessage) {
          if (rawMessage is! String) return;
          try {
            final decoded = jsonDecode(rawMessage);
            if (decoded is! Map<String, dynamic>) return;
            final event = decoded['event']?.toString() ?? '';
            final payload = decoded['payload'];

            if (event == 'postgres_changes' && payload is Map) {
              final data = payload['data'];
              if (data is Map) {
                final type = data['type']?.toString() ?? '';
                final record = data['record'];
                if ((type == 'INSERT' || type == 'UPDATE') && record is Map) {
                  final id = record['id']?.toString() ?? '';
                  if (id.isNotEmpty && _seenSupabaseMessageIds.add(id)) {
                    _supabaseMessagesSessionCount++;
                    _supabaseMessageTimestamps.add(DateTime.now());
                    final sId = record['sender_id']?.toString();
                    final rId = _resolveVisualReceiverId(
                      sId,
                      record['receiver_id']?.toString(),
                      id,
                    );
                    _emitMeteor(
                      CyberMeteorEvent(
                        id: id,
                        type: MeteorType.supabaseMessage,
                        sourceLabel: 'رسالة مشفرة عبر Supabase Relay',
                        senderId: sId,
                        receiverId: rId,
                      ),
                    );
                    _publishMetrics();
                  }
                }
              }
            }
          } catch (_) {}
        },
        onDone: () {
          _supabaseWsConnected = false;
          _publishMetrics();
          _scheduleWsReconnect();
        },
        onError: (_) {
          _supabaseWsConnected = false;
          _publishMetrics();
          _scheduleWsReconnect();
        },
      );
    } catch (_) {
      _supabaseWsConnected = false;
      _publishMetrics();
      _scheduleWsReconnect();
    }
  }

  void _scheduleWsReconnect() {
    if (!_running) return;
    _wsReconnectTimer?.cancel();
    _wsReconnectTimer = Timer(
      const Duration(seconds: 5),
      _startSupabaseRealtimeWebSocket,
    );
  }

  // ---------------------------------------------------------------------------
  // 3. Supabase REST Monitor (Latency, Queue Size, & Delta Message Catcher)
  // ---------------------------------------------------------------------------
  void _startSupabaseRestMonitor() {
    _supabasePollTimer?.cancel();
    _pollSupabaseRest();
    // Use polite 12-second polling to preserve bandwidth and network stability
    _supabasePollTimer = Timer.periodic(
      const Duration(seconds: 12),
      (_) => _pollSupabaseRest(),
    );
  }

  Future<void> _pollSupabaseRest() async {
    if (!_running || _isSupabasePolling) return;
    _isSupabasePolling = true;
    final sw = Stopwatch()..start();
    try {
      final uri = Uri.parse(
        '$_supabaseUrl/rest/v1/relay_messages?select=id,sender_id,receiver_id,created_at&order=created_at.desc&limit=50',
      );
      final response = await http.get(
        uri,
        headers: {
          'apikey': _supabaseAnonKey,
          'Authorization': 'Bearer $_supabaseAnonKey',
        },
      ).timeout(const Duration(seconds: 5));
      sw.stop();

      if (response.statusCode == 200) {
        _supabaseRestOnline = true;
        _supabaseLatencyMs = sw.elapsedMilliseconds;

        final list = jsonDecode(response.body);
        if (list is List) {
          _supabaseQueueCount = list.length;

          if (!_initialSupabaseSnapshotProcessed) {
            _initialSupabaseSnapshotProcessed = true;
            for (final item in list) {
              if (item is Map && item['id'] != null) {
                _seenSupabaseMessageIds.add(item['id'].toString());
              }
            }
          } else {
            for (final item in list) {
              if (item is Map) {
                final id = item['id']?.toString() ?? '';
                if (id.isNotEmpty && _seenSupabaseMessageIds.add(id)) {
                  _supabaseMessagesSessionCount++;
                  _supabaseMessageTimestamps.add(DateTime.now());
                  final sId = item['sender_id']?.toString();
                  final rId = _resolveVisualReceiverId(
                    sId,
                    item['receiver_id']?.toString(),
                    id,
                  );
                  _emitMeteor(
                    CyberMeteorEvent(
                      id: id,
                      type: MeteorType.supabaseMessage,
                      sourceLabel: 'رسالة مشفرة عبر Supabase Relay',
                      senderId: sId,
                      receiverId: rId,
                    ),
                  );
                }
              }
            }
          }
        }
      } else {
        _supabaseRestOnline = false;
      }
    } catch (_) {
      _supabaseRestOnline = false;
    } finally {
      _isSupabasePolling = false;
    }
    _publishMetrics();
  }

  // ---------------------------------------------------------------------------
  // 4. Firebase RTDB Real-Time SSE Stream on /relay_messages
  // ---------------------------------------------------------------------------
  Future<void> _startFirebaseRtdbSseStream() async {
    if (!_running) return;
    _rtdbSseSub?.cancel();
    _rtdbSseClient?.close(force: true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final token = await user.getIdToken();
      if (token == null || token.isEmpty) return;

      final client = HttpClient();
      _rtdbSseClient = client;
      final request = await client.getUrl(
        Uri.parse('$_rtdbBaseUrl/relay_messages.json?auth=$token'),
      );
      request.headers.set('Accept', 'text/event-stream');
      request.headers.set('Cache-Control', 'no-cache');

      final response = await request.close();
      if (response.statusCode == 200) {
        _firebaseRtdbOnline = true;
        _publishMetrics();

        String currentEvent = '';
        _rtdbSseSub = response
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen(
          (line) {
            if (line.startsWith('event:')) {
              currentEvent = line.substring(6).trim();
            } else if (line.startsWith('data:')) {
              final dataStr = line.substring(5).trim();
              if ((currentEvent == 'put' || currentEvent == 'patch') &&
                  dataStr.isNotEmpty &&
                  dataStr != 'null') {
                _handleRtdbSseData(dataStr);
              }
            }
          },
          onDone: () => _scheduleRtdbSseReconnect(),
          onError: (_) => _scheduleRtdbSseReconnect(),
        );
      } else {
        _scheduleRtdbSseReconnect();
      }
    } catch (_) {
      _scheduleRtdbSseReconnect();
    }
  }

  void _handleRtdbSseData(String jsonStr) {
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map) return;
      final path = decoded['path']?.toString() ?? '/';
      final data = decoded['data'];
      if (data == null) {
        // Real-time deletion event in Firebase RTDB SSE stream
        if (path == '/') {
          _firebaseQueueCount = 0;
          _seenFirebaseMessageIds.clear();
          _publishMetrics();
        } else {
          final segments =
              path.split('/').where((s) => s.trim().isNotEmpty).toList();
          if (segments.length >= 2) {
            final composite = '${segments[0]}_${segments[1]}';
            _seenFirebaseMessageIds.remove(composite);
            if (_firebaseQueueCount > 0) _firebaseQueueCount--;
            _publishMetrics();
          } else if (segments.length == 1) {
            unawaited(refreshQueueCountNow());
          }
        }
        return;
      }

      if (path == '/') {
        // Initial full snapshot of /relay_messages
        if (data is Map) {
          int count = 0;
          data.forEach((receiverId, messagesMap) {
            if (messagesMap is Map) {
              messagesMap.forEach((msgId, msgPayload) {
                count++;
                final composite = '${receiverId}_$msgId';
                if (_initialFirebaseQueueProcessed) {
                  if (_seenFirebaseMessageIds.add(composite)) {
                    _triggerFirebaseMeteor(
                      composite,
                      receiverId.toString(),
                      msgPayload,
                    );
                  }
                } else {
                  _seenFirebaseMessageIds.add(composite);
                }
              });
            }
          });
          _firebaseQueueCount = count;
          _initialFirebaseQueueProcessed = true;
          _publishMetrics();
        }
      } else {
        // Sub-path put: e.g. /receiverId/messageId or /receiverId
        final segments =
            path.split('/').where((s) => s.trim().isNotEmpty).toList();
        if (segments.length >= 2) {
          final receiverId = segments[0];
          final msgId = segments[1];
          final composite = '${receiverId}_$msgId';
          if (_seenFirebaseMessageIds.add(composite)) {
            _triggerFirebaseMeteor(composite, receiverId, data);
          }
        } else if (segments.length == 1 && data is Map) {
          final receiverId = segments[0];
          data.forEach((msgId, msgPayload) {
            final composite = '${receiverId}_$msgId';
            if (_seenFirebaseMessageIds.add(composite)) {
              _triggerFirebaseMeteor(composite, receiverId, msgPayload);
            }
          });
        }
      }
    } catch (_) {}
  }

  void _triggerFirebaseMeteor(
    String compositeId,
    String receiverId,
    dynamic msgPayload,
  ) {
    String? senderId;
    if (msgPayload is Map) {
      senderId = msgPayload['sender_id']?.toString();
    }
    final resolvedReceiver = _resolveVisualReceiverId(
      senderId,
      receiverId,
      compositeId,
    );
    _firebaseMessagesSessionCount++;
    _firebaseMessageTimestamps.add(DateTime.now());
    _emitMeteor(
      CyberMeteorEvent(
        id: compositeId,
        type: MeteorType.firebaseMessage,
        sourceLabel: 'رسالة مشفرة عبر Firebase RTDB',
        senderId: senderId,
        receiverId: resolvedReceiver,
      ),
    );
    _publishMetrics();
  }

  void _scheduleRtdbSseReconnect() {
    if (!_running) return;
    _rtdbSseReconnectTimer?.cancel();
    _rtdbSseReconnectTimer = Timer(const Duration(seconds: 10), () {
      if (_running) _startFirebaseRtdbSseStream();
    });
  }

  // ---------------------------------------------------------------------------
  // 5. Firebase RTDB & Firestore Periodic Health / Status / Load Monitor
  // ---------------------------------------------------------------------------
  void _startFirebaseRtdbMonitor() {
    _firebaseProbeTimer?.cancel();
    _probeFirebaseHealth();
    // Use polite 12-second probe interval to prevent socket exhaustion and packet drops
    _firebaseProbeTimer = Timer.periodic(
      const Duration(seconds: 12),
      (_) => _probeFirebaseHealth(),
    );
  }

  Future<void> _probeFirebaseHealth() async {
    if (!_running || _isFirebaseProbing) return;
    _isFirebaseProbing = true;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final token = await user.getIdToken();
      if (token == null || token.isEmpty) return;

      // 1. Probe Firebase RTDB /status.json
      final swRtdb = Stopwatch()..start();
      final statusResp = await http
          .get(Uri.parse('$_rtdbBaseUrl/status.json?auth=$token'))
          .timeout(const Duration(seconds: 5));
      swRtdb.stop();

      if (statusResp.statusCode == 200) {
        _firebaseRtdbOnline = true;
        _firebaseRtdbLatencyMs = swRtdb.elapsedMilliseconds;

        final decoded = jsonDecode(statusResp.body);
        if (decoded is Map) {
          int online = 0;
          int total = 0;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          // Stale presence threshold: 3.5 minutes (210,000 ms).
          // If a user's presence heartbeat has not updated within 3.5 minutes, they are offline.
          const maxStaleMs = 210000;

          // Recent session threshold (25 minutes) for showing active users without an IP yet
          const recentSessionMs = 1500000;

          decoded.forEach((uidRaw, val) {
            final uid = uidRaw.toString();
            total++;
            bool isUserOnline = false;
            bool isRecentlyActive = false;
            if (val is Map) {
              final lastChanged = val['last_changed'];
              if (lastChanged is num) {
                final elapsed = nowMs - lastChanged;
                if (elapsed >= 0 && elapsed <= maxStaleMs && val['state'] == 'online') {
                  online++;
                  isUserOnline = true;
                }
                if (elapsed >= 0 && elapsed <= recentSessionMs) {
                  isRecentlyActive = true;
                }
              }

              // Extract live IP and resolve accurate Country + ISP via ip-api (never trusting stale CGNAT town strings)
              final ip = val['ip']?.toString() ?? '';
              final dispName =
                  _userNames[uid] ?? (uid.length > 6 ? uid.substring(0, 6) : uid);

              if (ip.isNotEmpty) {
                final cached = _ipGeoCache[ip];
                if (cached != null) {
                  _userEndpoints[uid] = UserGeoEndpoint(
                    uid: uid,
                    displayName: dispName,
                    ip: ip,
                    city: cached['city'] as String,
                    country: cached['country'] as String,
                    latDeg: cached['lat'] as double,
                    lonDeg: cached['lon'] as double,
                    isOnline: isUserOnline,
                    isExactIpGeo: true,
                  );
                } else {
                  _lookupIpGeoAsync(uid, ip, isUserOnline);
                }
              } else if (isUserOnline || isRecentlyActive) {
                final cur = _userEndpoints[uid];
                if (cur != null && cur.isExactIpGeo) {
                  _userEndpoints[uid] = UserGeoEndpoint(
                    uid: cur.uid,
                    displayName: dispName,
                    ip: cur.ip,
                    city: cur.city,
                    country: cur.country,
                    latDeg: cur.latDeg,
                    lonDeg: cur.lonDeg,
                    isOnline: isUserOnline,
                    isExactIpGeo: true,
                  );
                } else {
                  _userEndpoints[uid] = UserGeoEndpoint(
                    uid: uid,
                    displayName: dispName,
                    ip: 'بانتظار رصد IP',
                    city: 'متصل حديثاً (بدون GPS)',
                    country: 'IQ',
                    latDeg: 33.3152,
                    lonDeg: 44.3661,
                    isOnline: isUserOnline,
                    isExactIpGeo: false,
                  );
                }
              }
            }
          });
          _onlineUsersCount = online;
          _totalStatusUsersCount = total;
        } else {
          _onlineUsersCount = 0;
          _totalStatusUsersCount = 0;
        }
      } else {
        _firebaseRtdbOnline = false;
      }

      // 2. Probe Firebase RTDB /typing.json
      try {
        final typingResp = await http
            .get(Uri.parse('$_rtdbBaseUrl/typing.json?auth=$token'))
            .timeout(const Duration(seconds: 4));
        if (typingResp.statusCode == 200) {
          final typingDecoded = jsonDecode(typingResp.body);
          if (typingDecoded is Map) {
            int activeRooms = 0;
            typingDecoded.forEach((roomId, roomMap) {
              if (roomMap is Map && roomMap.values.any((v) => v == true)) {
                activeRooms++;
              }
            });
            _activeTypingRoomsCount = activeRooms;
          } else {
            _activeTypingRoomsCount = 0;
          }
        }
      } catch (_) {}

      // 3. Probe Firebase RTDB /relay_messages.json
      try {
        final relayResp = await http
            .get(
              Uri.parse('$_rtdbBaseUrl/relay_messages.json?auth=$token'),
            )
            .timeout(const Duration(seconds: 4));
        if (relayResp.statusCode == 200) {
          if (relayResp.body == 'null') {
            _firebaseQueueCount = 0;
            _initialFirebaseQueueProcessed = true;
          } else {
            final relayDecoded = jsonDecode(relayResp.body);
            if (relayDecoded is Map) {
              int total = 0;
              for (final v in relayDecoded.values) {
                if (v is Map) total += v.length;
              }
              _firebaseQueueCount = total;
              _initialFirebaseQueueProcessed = true;
            }
          }
        }
      } catch (_) {}

      // 4. Refresh live Firestore collections directly from Server (keeps names, groups, security & audit 100% live!)
      final swFs = Stopwatch()..start();
      await refreshUsersFromServerNow();
      swFs.stop();
      _firestoreOnline = true;
      _firestoreLatencyMs = swFs.elapsedMilliseconds;
      unawaited(refreshGroupsFromServerNow());
      unawaited(refreshSecurityFromServerNow());
    } catch (_) {
      // Degrade gracefully without throwing unhandled exceptions
    } finally {
      _isFirebaseProbing = false;
    }
    _publishMetrics();
  }

  // ---------------------------------------------------------------------------
  // Real Actions (Send Real Diagnostic Packet / Resolve Active Alerts)
  // ---------------------------------------------------------------------------
  Future<void> sendRealDiagnosticPulse() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final token = await user.getIdToken();
    final msgId = 'diag_${DateTime.now().millisecondsSinceEpoch}';
    final receiverId = user.uid;

    final encryptedDiagnosticPayload = {
      'iv': base64Encode(utf8.encode('123456789012')),
      'ciphertext': base64Encode(utf8.encode('NISABA_REAL_DIAGNOSTIC_PACKET')),
      'type': 'diagnostic_ping',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    };

    // 1. Real write to Firebase RTDB
    if (token != null) {
      try {
        await http.put(
          Uri.parse('$_rtdbBaseUrl/relay_messages/$receiverId/$msgId.json?auth=$token'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'sender_id': user.uid,
            'timestamp': DateTime.now().millisecondsSinceEpoch,
            'payload': encryptedDiagnosticPayload,
          }),
        );
      } catch (_) {}
    }

    // 2. Real write to Supabase relay_messages
    try {
      await http.post(
        Uri.parse('$_supabaseUrl/rest/v1/relay_messages'),
        headers: {
          'apikey': _supabaseAnonKey,
          'Authorization': 'Bearer $_supabaseAnonKey',
          'Content-Type': 'application/json',
          'Prefer': 'return=minimal',
        },
        body: jsonEncode({
          'id': '${receiverId}_$msgId',
          'receiver_id': receiverId,
          'sender_id': user.uid,
          'payload': encryptedDiagnosticPayload,
        }),
      );
    } catch (_) {}

    // 3. Clean up diagnostic packet from both databases after 3 seconds
    Future.delayed(const Duration(seconds: 3), () async {
      if (token != null) {
        try {
          await http.delete(
            Uri.parse(
              '$_rtdbBaseUrl/relay_messages/$receiverId/$msgId.json?auth=$token',
            ),
          );
        } catch (_) {}
      }
      try {
        await http.delete(
          Uri.parse(
            '$_supabaseUrl/rest/v1/relay_messages?id=eq.${receiverId}_$msgId',
          ),
          headers: {
            'apikey': _supabaseAnonKey,
            'Authorization': 'Bearer $_supabaseAnonKey',
          },
        );
      } catch (_) {}
    });
  }

  /// Auto-resolve security events older than 24 hours on startup.
  /// This prevents stale historical alerts from cluttering the dashboard
  /// every time it restarts.
  Future<void> _autoResolveOldEvents() async {
    try {
      final db = FirebaseFirestore.instance;
      final cutoff = DateTime.now()
          .subtract(const Duration(hours: 24))
          .millisecondsSinceEpoch;
      final oldSnap = await db
          .collection('security_events')
          .where('resolved', isEqualTo: false)
          .where('timestamp', isLessThan: cutoff)
          .get();
      if (oldSnap.docs.isEmpty) return;
      final batch = db.batch();
      for (final doc in oldSnap.docs) {
        batch.update(doc.reference, {'resolved': true});
      }
      await batch.commit();
      debugPrint(
        '🛡️ Auto-resolved ${oldSnap.docs.length} old security events (>24h)',
      );
    } catch (e) {
      debugPrint('⚠️ Auto-resolve old events failed: $e');
    }
  }

  Future<void> resolveAllActiveThreats() async {
    final db = FirebaseFirestore.instance;
    final unresolvedSnap = await db
        .collection('security_events')
        .where('resolved', isEqualTo: false)
        .get();
    final batch = db.batch();
    for (final doc in unresolvedSnap.docs) {
      batch.update(doc.reference, {'resolved': true});
    }
    await batch.commit();
    _transientAttackUntil = null;
    _unresolvedThreatsCount = 0;
    _breachedThreatsCount = 0;
    _publishMetrics();
  }

  /// Notifies the telemetry engine immediately when a purge completes.
  void onQueuePurged({
    required int deletedFirebase,
    required int deletedSupabase,
    required bool isFullPurge,
  }) {
    if (isFullPurge) {
      _firebaseQueueCount = 0;
      _supabaseQueueCount = 0;
      _seenFirebaseMessageIds.clear();
      _seenSupabaseMessageIds.clear();
    } else {
      _firebaseQueueCount = math.max(0, _firebaseQueueCount - deletedFirebase);
      _supabaseQueueCount = math.max(0, _supabaseQueueCount - deletedSupabase);
    }
    _publishMetrics();
    unawaited(refreshQueueCountNow());
  }

  /// Forces an immediate shallow count check of RTDB & Supabase queues and notifies listeners.
  Future<void> refreshQueueCountNow() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final token = await user?.getIdToken();
      if (token != null) {
        final rtdbResp = await http
            .get(Uri.parse('$_rtdbBaseUrl/relay_messages.json?auth=$token'))
            .timeout(const Duration(seconds: 4));
        if (rtdbResp.statusCode == 200) {
          if (rtdbResp.body == 'null') {
            _firebaseQueueCount = 0;
          } else {
            final d = jsonDecode(rtdbResp.body);
            if (d is Map) {
              int total = 0;
              for (final v in d.values) {
                if (v is Map) total += v.length;
              }
              _firebaseQueueCount = total;
            } else {
              _firebaseQueueCount = 0;
            }
          }
        }
      }
    } catch (_) {}

    try {
      final supaResp = await http
          .get(
            Uri.parse('$_supabaseUrl/rest/v1/relay_messages?select=id'),
            headers: {
              'apikey': _supabaseAnonKey,
              'Authorization': 'Bearer $_supabaseAnonKey',
            },
          )
          .timeout(const Duration(seconds: 4));
      if (supaResp.statusCode == 200) {
        final list = jsonDecode(supaResp.body);
        if (list is List) {
          _supabaseQueueCount = list.length;
        }
      }
    } catch (_) {}

    _publishMetrics();
  }

  static String _arabicAttackType(String type) {
    switch (type) {
      case 'admin_unauth_probe':
        return 'محاولة دخول غير مصرحة للإدارة';
      case 'admin_invalid_token':
        return 'رمز JWT مزور على الإدارة';
      case 'admin_privilege_escalation':
        return 'محاولة تصعيد صلاحيات';
      case 'relay_invalid_secret':
        return 'اختراق وسيط بمفتاح خاطئ';
      case 'relay_rate_limit':
      case 'rate_limit_exceeded':
        return 'هجوم إغراق (Rate Limit)';
      case 'invalid_signature':
        return 'تزوير توقيع رقمي RSA';
      case 'missing_signature':
        return 'رسالة بدون توقيع رقمي';
      case 'decryption_tamper':
        return 'تلاعب بالتشفير AES-GCM';
      case 'invalid_deep_link':
        return 'حقن رابط خبيث';
      case 'device_integrity_risk':
        return 'جهاز مكسور الحماية (Root)';
      default:
        return type;
    }
  }
}

