import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../local/local_storage_service.dart';
import '../security/crypto_service.dart';
import '../security/secure_storage_service.dart';
import '../utils/app_logger.dart';

class DeviceSessionService {
  static final DeviceSessionService instance = DeviceSessionService._internal();
  DeviceSessionService._internal();

  static const _storage = FlutterSecureStorage();
  static const _deviceIdKey = 'device_session_install_id';

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _commandSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userSecuritySub;
  String? _activeListeningUid;
  bool _rotatingKeys = false;
  String? _currentDeviceId;

  /// Returns the persistent unique device ID for this installation.
  Future<String> getDeviceId() async {
    if (_currentDeviceId != null && _currentDeviceId!.isNotEmpty) {
      return _currentDeviceId!;
    }
    String? storedId = await _storage.read(key: _deviceIdKey);
    if (storedId == null || storedId.isEmpty) {
      final rand = Random().nextInt(900000) + 100000;
      storedId = 'dev_${DateTime.now().millisecondsSinceEpoch}_$rand';
      await _storage.write(key: _deviceIdKey, value: storedId);
    }
    _currentDeviceId = storedId;
    return storedId;
  }

  /// Gathers human-readable device model and OS version.
  Future<Map<String, String>> getDeviceInfo() async {
    final deviceInfo = DeviceInfoPlugin();
    String deviceName = 'هاتف ذكي';
    String osVersion = 'غير معروف';
    String platform = 'unknown';

    try {
      if (kIsWeb) {
        final web = await deviceInfo.webBrowserInfo;
        deviceName = web.browserName.name;
        osVersion = web.userAgent ?? 'Web';
        platform = 'web';
      } else if (Platform.isAndroid) {
        final android = await deviceInfo.androidInfo;
        deviceName = '${android.brand} ${android.model}'.trim();
        osVersion = 'Android ${android.version.release}';
        platform = 'android';
      } else if (Platform.isIOS) {
        final ios = await deviceInfo.iosInfo;
        deviceName = ios.name;
        osVersion = '${ios.systemName} ${ios.systemVersion}'.trim();
        platform = 'ios';
      } else if (Platform.isWindows) {
        final win = await deviceInfo.windowsInfo;
        deviceName = win.computerName;
        osVersion = 'Windows ${win.displayVersion}';
        platform = 'windows';
      } else if (Platform.isMacOS) {
        final mac = await deviceInfo.macOsInfo;
        deviceName = mac.computerName;
        osVersion = 'macOS ${mac.osRelease}';
        platform = 'macos';
      } else if (Platform.isLinux) {
        final linux = await deviceInfo.linuxInfo;
        deviceName = linux.name;
        osVersion = linux.version ?? 'Linux';
        platform = 'linux';
      }
    } catch (e) {
      appLog('DeviceSessionService: Error retrieving device info: $e');
    }

    return {
      'deviceName': deviceName,
      'osVersion': osVersion,
      'platform': platform,
    };
  }

  /// Registers the current session in Firestore and listens for security commands.
  Future<void> syncSessionAndListen({
    required String uid,
    String? fcmToken,
    void Function(String message)? onSecurityActionTriggered,
  }) async {
    try {
      final deviceId = await getDeviceId();
      final info = await getDeviceInfo();

      final docRef = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('devices')
          .doc(deviceId);

      // 1. Check if admin issued a revoke or wipe while this device was offline
      try {
        final existing = await docRef.get();
        if (existing.exists) {
          final existingData = existing.data();
          if (existingData?['wipeRequested'] == true) {
            await docRef.update({
              'wipeCompletedAt': FieldValue.serverTimestamp(),
              'wipeRequested': false,
            }).catchError((_) {});
            onSecurityActionTriggered?.call(
              'تم مسح بيانات المحادثات والجلسة عن بُعد بناءً على أمر المشرف الأمني.',
            );
            await performRemoteWipe(uid);
            return;
          } else if (existingData?['isRevoked'] == true) {
            onSecurityActionTriggered?.call(
              'تم إنهاء جلستك على هذا الجهاز من قِبل المشرف الأمني.',
            );
            await performRemoteLogout();
            return;
          }
        }
      } catch (_) {}

      await docRef.set({
        'deviceId': deviceId,
        'deviceName': info['deviceName'],
        'osVersion': info['osVersion'],
        'platform': info['platform'],
        'appVersion': '1.0.0',
        'lastActive': FieldValue.serverTimestamp(),
        'isRevoked': false,
        'wipeRequested': false,
        if (fcmToken != null && fcmToken.isNotEmpty) 'fcmToken': fcmToken,
      }, SetOptions(merge: true));

      appLog('DeviceSessionService: Device session registered ($deviceId)');

      // Avoid restarting identical listeners on widget rebuilds
      if (_activeListeningUid == uid && _commandSub != null) {
        return;
      }
      _activeListeningUid = uid;

      // 2. Listen for remote device commands (Revoke / Wipe) from Admin
      _commandSub?.cancel();
      _commandSub = docRef.snapshots().listen((snapshot) async {
        if (!snapshot.exists) return;
        final data = snapshot.data();
        if (data == null) return;

        final isWipeRequested = data['wipeRequested'] == true;
        final isRevoked = data['isRevoked'] == true;

        if (isWipeRequested) {
          appLog('DeviceSessionService: Remote Wipe command received from admin!');
          await docRef.update({
            'wipeCompletedAt': FieldValue.serverTimestamp(),
            'wipeRequested': false,
          }).catchError((_) {});
          onSecurityActionTriggered?.call(
            'تم مسح بيانات المحادثات والجلسة عن بُعد بناءً على أمر المشرف الأمني.',
          );
          await performRemoteWipe(uid);
        } else if (isRevoked) {
          appLog('DeviceSessionService: Session Revocation command received from admin!');
          onSecurityActionTriggered?.call(
            'تم إنهاء جلستك على هذا الجهاز من قِبل المشرف الأمني.',
          );
          await performRemoteLogout();
        }
      });

      // 3. Listen for Force Key Rotation command (mustRotateKeys == true) from Admin
      _userSecuritySub?.cancel();
      final userRef = FirebaseFirestore.instance.collection('users').doc(uid);
      _userSecuritySub = userRef.snapshots().listen((userSnap) async {
        final uData = userSnap.data();
        if (uData == null || _rotatingKeys) return;
        if (uData['mustRotateKeys'] == true) {
          _rotatingKeys = true;
          try {
            appLog('DeviceSessionService: Admin requested mandatory RSA-2048 key rotation...');
            final newPem = await CryptoService().rotateKeys(force: true);
            await FirebaseDatabase.instance
                .ref('users_public_keys/$uid')
                .set(newPem);
            await userRef.set({
              'mustRotateKeys': false,
              'publicKey': newPem,
              'lastKeyRotatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
            appLog('DeviceSessionService: Mandatory key rotation completed and uploaded.');
          } catch (e) {
            appLog('DeviceSessionService: Error rotating keys: $e');
          } finally {
            _rotatingKeys = false;
          }
        }
      });
    } catch (e) {
      appLog('DeviceSessionService: Error in syncSessionAndListen: $e');
    }
  }

  /// Wipes all local encrypted messages, crypto keys, and cache.
  Future<void> performRemoteWipe(String uid) async {
    try {
      _commandSub?.cancel();
      _userSecuritySub?.cancel();
      _activeListeningUid = null;

      // 1. Clear all local messages
      try {
        final secureStorage = SecureStorageService();
        await LocalStorageService(secureStorage).clearAllMessages(uid);
      } catch (e) {
        appLog('DeviceSessionService: Error clearing messages during wipe: $e');
      }

      // 2. Wipe secure storage keys
      try {
        await _storage.deleteAll();
      } catch (e) {
        appLog('DeviceSessionService: Error wiping secure storage: $e');
      }

      // 3. Clear open Hive boxes
      try {
        await Hive.deleteFromDisk();
      } catch (e) {
        appLog('DeviceSessionService: Error deleting Hive data: $e');
      }

      // 4. Sign out
      await FirebaseAuth.instance.signOut();
      appLog('DeviceSessionService: Remote wipe completed cleanly.');
    } catch (e) {
      appLog('DeviceSessionService: Critical error during wipe: $e');
    }
  }

  /// Performs a remote logout without wiping historical local cache.
  Future<void> performRemoteLogout() async {
    try {
      _commandSub?.cancel();
      _userSecuritySub?.cancel();
      _activeListeningUid = null;
      await FirebaseAuth.instance.signOut();
      appLog('DeviceSessionService: Remote logout completed.');
    } catch (e) {
      appLog('DeviceSessionService: Error during remote logout: $e');
    }
  }

  void dispose() {
    _commandSub?.cancel();
    _userSecuritySub?.cancel();
    _commandSub = null;
    _userSecuritySub = null;
    _activeListeningUid = null;
  }
}

