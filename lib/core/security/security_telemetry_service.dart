import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'rate_limiter.dart';

/// Fire-and-forget security telemetry logger that reports attack indicators
/// (invalid signatures, rate-limit abuse, decryption tampering, malformed deep links)
/// to Firestore `security_events` for real-time monitoring in the Admin Dashboard.
class SecurityTelemetryService {
  SecurityTelemetryService._();
  static final SecurityTelemetryService instance = SecurityTelemetryService._();

  final RateLimiter _telemetryLimiter = RateLimiter(
    maxEvents: 10,
    window: const Duration(minutes: 1),
  );

  Future<void> logEvent({
    required String type,
    required String severity,
    String outcome = 'blocked',
    String? mitigation,
    String? targetUid,
    String? details,
  }) async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      if (!_telemetryLimiter.allow('$uid:$type')) return;

      final safeDetails = (details ?? '').length > 480
          ? '${details!.substring(0, 480)}...'
          : (details ?? '');

      await FirebaseFirestore.instance.collection('security_events').add({
        'type': type,
        'severity': severity,
        'outcome': outcome,
        if (mitigation != null && mitigation.isNotEmpty) 'mitigation': mitigation,
        'reporterUid': uid,
        if (targetUid != null && targetUid.isNotEmpty) 'targetUid': targetUid,
        if (safeDetails.isNotEmpty) 'details': safeDetails,
        'resolved': false,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (_) {
      // Telemetry must never disrupt normal app execution.
    }
  }
}

