import 'dart:io';
import 'package:flutter/foundation.dart';
import 'security_telemetry_service.dart';

class DeviceIntegrityReport {
  final bool isRootedOrCompromised;
  final List<String> indicators;

  const DeviceIntegrityReport({
    required this.isRootedOrCompromised,
    required this.indicators,
  });
}

/// Checks for common Android root / tamper indicators without native plugins
/// and logs security telemetry if a compromised environment is detected.
class DeviceIntegrityService {
  DeviceIntegrityService._();
  static final DeviceIntegrityService instance = DeviceIntegrityService._();

  static const List<String> defaultRootPaths = [
    '/system/app/Superuser.apk',
    '/sbin/su',
    '/system/bin/su',
    '/system/xbin/su',
    '/data/local/xbin/su',
    '/data/local/bin/su',
    '/data/local/su',
    '/system/bin/.ext/.su',
    '/system/usr/we-need-root/su-backup',
    '/system/xbin/mu',
    '/system/bin/magisk',
    '/sbin/magisk',
    '/data/adb/magisk',
  ];

  bool? _cachedCompromised;

  bool get isLastCheckCompromised => _cachedCompromised == true;

  Future<DeviceIntegrityReport> checkIntegrity({
    List<String>? customPaths,
    bool forceAndroidCheck = false,
  }) async {
    if (!forceAndroidCheck &&
        (kIsWeb || defaultTargetPlatform != TargetPlatform.android)) {
      return const DeviceIntegrityReport(
        isRootedOrCompromised: false,
        indicators: [],
      );
    }

    final found = <String>[];
    final pathsToCheck = customPaths ?? defaultRootPaths;
    for (final p in pathsToCheck) {
      try {
        if (await File(p).exists() || await Directory(p).exists()) {
          found.add(p);
        }
      } catch (_) {
        // Permission denied reading protected paths is expected on non-rooted devices.
      }
    }

    if (customPaths == null) {
      try {
        final buildProp = File('/system/build.prop');
        if (await buildProp.exists()) {
          final contents = await buildProp.readAsString();
          if (contents.contains('ro.build.tags=test-keys')) {
            found.add('ro.build.tags=test-keys');
          }
        }
      } catch (_) {}
    }

    final compromised = found.isNotEmpty;
    _cachedCompromised = compromised;
    return DeviceIntegrityReport(
      isRootedOrCompromised: compromised,
      indicators: found,
    );
  }

  Future<void> auditAndReport() async {
    try {
      final report = await checkIntegrity();
      if (report.isRootedOrCompromised) {
        await SecurityTelemetryService.instance.logEvent(
          type: 'device_integrity_risk',
          severity: 'high',
          outcome: 'detected',
          mitigation:
              'تم اكتشاف مؤشرات كسر حماية/روت على الجهاز وتقييد الثقة مع إبلاغ مركز الأمان.',
          details:
              'Detected integrity indicators (${report.indicators.length}): ${report.indicators.join(", ")}',
        );
      }
    } catch (_) {}
  }
}

