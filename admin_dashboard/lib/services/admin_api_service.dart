import 'dart:convert';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart' as pc;
import 'cyber_telemetry_service.dart';

class AdminApiService {
  AdminApiService._();
  static final AdminApiService instance = AdminApiService._();

  static const String adminEmail = 'abbbaswr1@gmail.com';

  String relayBaseUrl = const String.fromEnvironment(
    'ADMIN_RELAY_URL',
    defaultValue: 'https://vercel-relay-steel-xi.vercel.app',
  );

  static const String _rtdbBaseUrl =
      'https://ascendant-quest-436416-q7-default-rtdb.asia-southeast1.firebasedatabase.app';
  static const String _supabaseUrl = 'https://oprjlzdojhgqqwhbnkte.supabase.co';
  static const String _supabaseAnonKey =
      'sb_publishable_H1KbQvGjZi2luetaEtzo4A_zjGvoxYk';

  bool isAuthorizedAdmin(User? user) {
    return user != null &&
        user.email?.toLowerCase() == adminEmail.toLowerCase() &&
        user.emailVerified;
  }

  Future<Map<String, dynamic>> _callAdminApi(
    Map<String, dynamic> payload,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (!isAuthorizedAdmin(user)) {
      throw Exception('غير مصرح: هذا الحساب ليس حساب المشرف المعتمد.');
    }
    if (relayBaseUrl.trim().isEmpty) {
      throw Exception(
        'لم يتم ضبط رابط خادم Vercel Admin API في تبويب البث والخدمات.',
      );
    }

    final token = await user!.getIdToken();
    final cleanBase = relayBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase/api/admin');

    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 20));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw Exception(decoded['error'] ?? 'HTTP ${response.statusCode}');
    }
    return decoded;
  }

  Future<void> logAdminAction({
    required String action,
    required String details,
    String? targetUid,
    Map<String, dynamic>? metadata,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    try {
      await FirebaseFirestore.instance.collection('admin_audit_logs').add({
        'adminEmail': user?.email ?? adminEmail,
        'adminUid': user?.uid ?? '',
        'action': action,
        'details': details,
        'targetUid': targetUid ?? '',
        'metadata': metadata ?? {},
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  Future<void> setUserBanned({
    required String uid,
    required bool banned,
    String reason = 'تم تعليق الحساب من لوحة التحكم الأمنية',
  }) async {
    await FirebaseFirestore.instance.collection('users').doc(uid).set({
      'isBanned': banned,
      'banReason': banned ? reason : '',
      'bannedAt': banned ? DateTime.now().millisecondsSinceEpoch : 0,
    }, SetOptions(merge: true));

    if (relayBaseUrl.trim().isNotEmpty) {
      try {
        await _callAdminApi({
          'action': 'set_user_disabled',
          'uid': uid,
          'disabled': banned,
          'reason': reason,
        });
      } catch (_) {}
    }

    await logAdminAction(
      action: banned ? 'ban_user' : 'unban_user',
      details: banned ? 'حظر الحساب — السبب: $reason' : 'رفع الحظر وتفعيل الحساب',
      targetUid: uid,
      metadata: {'reason': reason},
    );
  }

  String _encryptForUser(String plaintext, String publicKeyPem) {
    final sessionKey = enc.Key.fromSecureRandom(32);
    final iv = enc.IV.fromSecureRandom(12);
    final aes = enc.Encrypter(enc.AES(sessionKey, mode: enc.AESMode.gcm));
    final encryptedData = aes.encrypt(plaintext, iv: iv);

    final parser = enc.RSAKeyParser();
    final rsaPublicKey = parser.parse(publicKeyPem) as pc.RSAPublicKey;
    final oaep = enc.Encrypter(
      enc.RSA(
        publicKey: rsaPublicKey,
        encoding: enc.RSAEncoding.OAEP,
        digest: enc.RSADigest.SHA256,
      ),
    );
    final encryptedKeyOaep = oaep.encryptBytes(sessionKey.bytes).base64;

    return jsonEncode({
      'iv': iv.base64,
      'ciphertext': encryptedData.base64,
      'encrypted_key_oaep': encryptedKeyOaep,
    });
  }

  /// Fetches all registered RSA public keys from RTDB in a single call.
  Future<Map<String, String>> fetchAllPublicKeysMap() async {
    final user = FirebaseAuth.instance.currentUser;
    final idToken = await user?.getIdToken();
    if (idToken == null || idToken.isEmpty) return {};

    try {
      final resp = await http
          .get(Uri.parse('$_rtdbBaseUrl/users_public_keys.json?auth=$idToken'))
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200 && resp.body != 'null') {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map) {
          final out = <String, String>{};
          decoded.forEach((k, v) {
            if (v is String && v.contains('BEGIN')) {
              out[k.toString()] = v;
            }
          });
          return out;
        }
      }
    } catch (_) {}
    return {};
  }

  /// Sends a Zero-Knowledge E2EE broadcast to all eligible active users.
  Future<Map<String, dynamic>> sendBroadcastPush({
    required String title,
    required String body,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (!isAuthorizedAdmin(user)) {
      throw Exception('غير مصرح: هذا الحساب ليس حساب المشرف المعتمد.');
    }

    final publicKeys = await fetchAllPublicKeysMap();
    final usersSnap = await FirebaseFirestore.instance
        .collection('users')
        .get(const GetOptions(source: Source.server));

    final payloadJson = jsonEncode({
      'title': title,
      'body': body,
      'type': 'admin_broadcast',
    });

    final encryptedItems = <Map<String, String>>[];
    for (final doc in usersSnap.docs) {
      final data = doc.data();
      final token = data['fcmToken'];
      final isBanned = data['isBanned'] == true;
      final pubKey = publicKeys[doc.id];
      if (!isBanned &&
          token is String &&
          token.isNotEmpty &&
          pubKey != null &&
          pubKey.contains('BEGIN')) {
        try {
          encryptedItems.add({
            'token': token,
            'encrypted_push': _encryptForUser(payloadJson, pubKey),
          });
        } catch (_) {}
      }
    }

    if (encryptedItems.isEmpty) {
      return {'ok': true, 'sent': 0, 'failed': 0};
    }

    final result = await _callAdminApi({
      'action': 'broadcast_encrypted_push',
      'items': encryptedItems,
    });

    await logAdminAction(
      action: 'broadcast_push',
      details:
          'إرسال بث مشفر E2EE بعنوان "$title" — نجح: ${result['sent'] ?? 0}، فشل: ${result['failed'] ?? 0}',
      metadata: {
        'title': title,
        'sent': result['sent'] ?? 0,
        'failed': result['failed'] ?? 0,
      },
    );

    return result;
  }

  /// Sends a Zero-Knowledge E2EE push notification to a single specific user.
  Future<Map<String, dynamic>> sendDirectUserEncryptedPush({
    required String uid,
    required String displayName,
    required String title,
    required String body,
  }) async {
    final userDoc = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .get(const GetOptions(source: Source.server));
    final data = userDoc.data();
    final token = data?['fcmToken']?.toString() ?? '';
    if (token.isEmpty) {
      throw Exception('هذا المستخدم لا يمتلك رمز إشعارات FCM مسجل حالياً.');
    }

    final keyStatus = await checkUserPublicKeyStatus(uid);
    if (keyStatus['hasKey'] != true || keyStatus['rawKey'] == null) {
      throw Exception('المفتاح العام RSA-2048 لهذا المستخدم غير متوفر في RTDB.');
    }

    final payloadJson = jsonEncode({
      'title': title,
      'body': body,
      'type': 'admin_broadcast',
    });

    final encrypted = _encryptForUser(
      payloadJson,
      keyStatus['rawKey'] as String,
    );

    final result = await _callAdminApi({
      'action': 'broadcast_encrypted_push',
      'items': [
        {
          'token': token,
          'encrypted_push': encrypted,
        },
      ],
    });

    await logAdminAction(
      action: 'direct_push',
      details: 'إرسال إشعار مشفر خاص إلى $displayName بعنوان "$title"',
      targetUid: uid,
      metadata: {'title': title, 'sent': result['sent'] ?? 0},
    );

    return result;
  }

  Future<Map<String, dynamic>> getAuthStats() async {
    return _callAdminApi({'action': 'get_auth_stats'});
  }

  Future<void> togglePanicLockdown({
    required bool enable,
    String reason = 'تفعيل وضع الطوارئ القصوى للدفاع السيبراني والتحصين الشامل',
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    await FirebaseFirestore.instance.collection('app_config').doc('global').set({
      'panicMode': enable,
      'maintenanceMode': enable,
      'registrationEnabled': !enable,
      'messagingEnabled': !enable,
      'maintenanceMessage': enable
          ? 'التطبيق في وضع الحماية القصوى والتحصين الأمني مؤقتاً لحين مراجعة التهديدات السيبرانية.'
          : 'التطبيق يعمل بصورة طبيعية وآمنة.',
      'panicReason': enable ? reason : '',
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': user?.email ?? adminEmail,
    }, SetOptions(merge: true));

    await logAdminAction(
      action: enable ? 'panic_mode_enabled' : 'panic_mode_disabled',
      details: reason,
    );
  }

  /// Purges ephemeral relay buffers in both Supabase (with required PostgREST filter)
  /// and Firebase RTDB. Set [onlyExpired] = true to keep messages newer than 15m.
  Future<Map<String, int>> purgeStaleRelayMessages({
    bool onlyExpired = false,
  }) async {
    int supabasePurged = 0;
    int rtdbPurged = 0;

    // 1. Purge Supabase relay_messages table (PostgREST requires an explicit filter!)
    try {
      final filterQuery = onlyExpired
          ? 'created_at=lt.${DateTime.now().toUtc().subtract(const Duration(minutes: 15)).toIso8601String()}'
          : 'id=not.is.null';
      final supaUri = Uri.parse(
        '$_supabaseUrl/rest/v1/relay_messages?$filterQuery',
      );
      final resp = await http
          .delete(
            supaUri,
            headers: {
              'apikey': _supabaseAnonKey,
              'Authorization': 'Bearer $_supabaseAnonKey',
              'Prefer': 'return=representation',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is List) {
          supabasePurged = decoded.length;
        }
      } else if (resp.statusCode == 204) {
        supabasePurged = 0;
      }
    } catch (_) {}

    // 2. Scan and purge RTDB relay_messages
    final user = FirebaseAuth.instance.currentUser;
    final token = await user?.getIdToken();
    if (token != null) {
      try {
        if (!onlyExpired) {
          // FAST BULK DELETE:
          // Deletes the entire /relay_messages tree in a single instantaneous HTTP DELETE call
          // instead of looping through 100+ items sequentially over 1000ms latency.
          int existingCount =
              CyberTelemetryService.instance.currentMetrics.firebaseQueueCount;
          if (existingCount <= 0) {
            try {
              final readResp = await http
                  .get(
                    Uri.parse('$_rtdbBaseUrl/relay_messages.json?auth=$token'),
                  )
                  .timeout(const Duration(seconds: 4));
              if (readResp.statusCode == 200 && readResp.body != 'null') {
                final d = jsonDecode(readResp.body);
                if (d is Map) {
                  for (final v in d.values) {
                    if (v is Map) existingCount += v.length;
                  }
                }
              }
            } catch (_) {}
          }

          final delResp = await http
              .delete(
                Uri.parse('$_rtdbBaseUrl/relay_messages.json?auth=$token'),
              )
              .timeout(const Duration(seconds: 8));

          if (delResp.statusCode == 200) {
            rtdbPurged = existingCount > 0 ? existingCount : 1;
          }
        } else {
          // SELECTIVE EXPIRED PURGE (+15m):
          final rtdbUri =
              Uri.parse('$_rtdbBaseUrl/relay_messages.json?auth=$token');
          final rtdbResp =
              await http.get(rtdbUri).timeout(const Duration(seconds: 8));
          if (rtdbResp.statusCode == 200 && rtdbResp.body != 'null') {
            final data = jsonDecode(rtdbResp.body);
            if (data is Map) {
              final now = DateTime.now().millisecondsSinceEpoch;
              final deleteTasks = <Future<void>>[];

              for (final receiverEntry in data.entries) {
                final receiverId = receiverEntry.key;
                final messages = receiverEntry.value;
                if (messages is Map) {
                  bool allExpired = true;
                  final expiredMsgIds = <String>[];

                  for (final msgEntry in messages.entries) {
                    final msgVal = msgEntry.value;
                    final ts =
                        (msgVal is Map) ? (msgVal['timestamp'] ?? 0) : 0;
                    final isStale = (ts is num && (now - ts > 15 * 60 * 1000)) ||
                        (msgVal is Map && msgVal['status'] == 'delivered');
                    if (isStale) {
                      expiredMsgIds.add(msgEntry.key.toString());
                    } else {
                      allExpired = false;
                    }
                  }

                  if (allExpired && expiredMsgIds.isNotEmpty) {
                    // Fast path: delete the whole receiver node in a single request
                    deleteTasks.add(() async {
                      try {
                        final del = await http
                            .delete(
                              Uri.parse(
                                '$_rtdbBaseUrl/relay_messages/$receiverId.json?auth=$token',
                              ),
                            )
                            .timeout(const Duration(seconds: 4));
                        if (del.statusCode == 200) {
                          rtdbPurged += expiredMsgIds.length;
                        }
                      } catch (_) {}
                    }());
                  } else {
                    // Delete specific expired messages concurrently
                    for (final msgId in expiredMsgIds) {
                      deleteTasks.add(() async {
                        try {
                          final del = await http
                              .delete(
                                Uri.parse(
                                  '$_rtdbBaseUrl/relay_messages/$receiverId/$msgId.json?auth=$token',
                                ),
                              )
                              .timeout(const Duration(seconds: 4));
                          if (del.statusCode == 200) {
                            rtdbPurged++;
                          }
                        } catch (_) {}
                      }());
                    }
                  }
                }
              }

              // Run delete tasks concurrently in batches of 15 to prevent blocking
              const batchSize = 15;
              for (int i = 0; i < deleteTasks.length; i += batchSize) {
                final batch = deleteTasks.sublist(
                  i,
                  math.min(i + batchSize, deleteTasks.length),
                );
                await Future.wait(batch);
              }
            }
          }
        }
      } catch (_) {}
    }

    // Immediately notify CyberTelemetryService to reset or decrement counts
    CyberTelemetryService.instance.onQueuePurged(
      deletedFirebase: rtdbPurged,
      deletedSupabase: supabasePurged,
      isFullPurge: !onlyExpired,
    );

    await logAdminAction(
      action: 'purge_relay_storage',
      details:
          'تفريغ الطابور العابر (${onlyExpired ? "الحزم المنتهية فقط" : "شامل 0MB"}) — حُذف $supabasePurged من Supabase و $rtdbPurged من Firebase RTDB',
      metadata: {
        'supabasePurged': supabasePurged,
        'rtdbPurged': rtdbPurged,
        'onlyExpired': onlyExpired,
      },
    );

    return {'supabase': supabasePurged, 'firebase': rtdbPurged};
  }

  Future<Map<String, dynamic>> checkUserPublicKeyStatus(String uid) async {
    final user = FirebaseAuth.instance.currentUser;
    final token = await user?.getIdToken();
    if (token == null) return {'hasKey': false, 'keyDetails': 'غير مصرح'};

    try {
      final uri =
          Uri.parse('$_rtdbBaseUrl/users_public_keys/$uid.json?auth=$token');
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200 && resp.body != 'null') {
        final rawKey = jsonDecode(resp.body);
        final keyStr = rawKey.toString();
        if (keyStr.contains('BEGIN RSA PUBLIC KEY') ||
            keyStr.contains('BEGIN PUBLIC KEY')) {
          final is2048 = keyStr.length > 350;
          return {
            'hasKey': true,
            'is2048': is2048,
            'keySnippet':
                '${keyStr.substring(0, keyStr.length.clamp(0, 64))}...',
            'rawKey': keyStr,
          };
        }
      }
    } catch (_) {}
    return {'hasKey': false, 'keyDetails': 'مفتاح مفقود أو غير مسجل في RTDB'};
  }

  Future<void> forceUserKeyRotation(String uid) async {
    await FirebaseFirestore.instance.collection('users').doc(uid).set({
      'mustRotateKeys': true,
      'keyRotationRequestedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await logAdminAction(
      action: 'force_key_rotation',
      details: 'إصدار أمر إجباري لتدوير زوج مفاتيح RSA-2048 للحساب',
      targetUid: uid,
    );
  }

  // --- Device & Session Management ---

  Stream<QuerySnapshot<Map<String, dynamic>>> getUserDevicesStream(String uid) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('devices')
        .snapshots();
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      fetchUserDevicesFromServer(String uid) async {
    final snap = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('devices')
        .get(const GetOptions(source: Source.server));
    return snap.docs;
  }

  Future<void> revokeDeviceSession({
    required String uid,
    required String deviceId,
    required String deviceName,
  }) async {
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('devices')
        .doc(deviceId)
        .update({
      'isRevoked': true,
      'revokedAt': FieldValue.serverTimestamp(),
    });

    await logAdminAction(
      action: 'revoke_device_session',
      details: 'إنهاء جلسة الجهاز عن بُعد: $deviceName ($deviceId)',
      targetUid: uid,
      metadata: {'deviceId': deviceId, 'deviceName': deviceName},
    );
  }

  Future<void> requestRemoteWipe({
    required String uid,
    required String deviceId,
    required String deviceName,
  }) async {
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('devices')
        .doc(deviceId)
        .update({
      'wipeRequested': true,
      'isRevoked': true,
      'wipeRequestedAt': FieldValue.serverTimestamp(),
    });

    await logAdminAction(
      action: 'remote_wipe_device',
      details: 'إصدار أمر المسح الشامل للبيانات المحلية للجهاز: $deviceName ($deviceId)',
      targetUid: uid,
      metadata: {'deviceId': deviceId, 'deviceName': deviceName},
    );
  }

  Future<void> deleteDeviceRecord({
    required String uid,
    required String deviceId,
    required String deviceName,
  }) async {
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('devices')
        .doc(deviceId)
        .delete();

    await logAdminAction(
      action: 'delete_device_record',
      details: 'حذف سجل الجهاز من قاعدة البيانات: $deviceName ($deviceId)',
      targetUid: uid,
      metadata: {'deviceId': deviceId, 'deviceName': deviceName},
    );
  }

  // --- Encrypted Groups Administration ---

  Future<void> deleteGroup({
    required String groupId,
    required String groupName,
  }) async {
    final db = FirebaseFirestore.instance;
    await db.collection('group_chats').doc(groupId).delete();
    await db.collection('public_groups').doc(groupId).delete().catchError((_) {});

    await logAdminAction(
      action: 'delete_group',
      details: 'حذف المجموعة "$groupName" ($groupId) وإزالتها من الدليل العام',
      targetUid: groupId,
    );
  }

  Future<void> toggleGroupVisibility({
    required String groupId,
    required String groupName,
    required bool makePublic,
    required Map<String, dynamic> groupData,
  }) async {
    final db = FirebaseFirestore.instance;
    await db.collection('group_chats').doc(groupId).set({
      'isPublic': makePublic,
    }, SetOptions(merge: true));

    if (makePublic) {
      final participants = (groupData['participants'] as List?) ?? const [];
      await db.collection('public_groups').doc(groupId).set({
        'name': groupName,
        'description': groupData['description'] ?? '',
        'photoUrl': groupData['photoUrl'] ?? '',
        'memberCount': participants.length,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } else {
      await db.collection('public_groups').doc(groupId).delete().catchError((_) {});
    }

    await logAdminAction(
      action: 'update_group',
      details:
          'تغيير خصوصية المجموعة "$groupName" إلى ${makePublic ? "عامة" : "خاصة"}',
      targetUid: groupId,
    );
  }

  Future<void> updateGroupMetadata({
    required String groupId,
    required String newName,
    required String newDescription,
    required bool isPublic,
  }) async {
    final db = FirebaseFirestore.instance;
    await db.collection('group_chats').doc(groupId).set({
      'name': newName,
      'description': newDescription,
    }, SetOptions(merge: true));

    if (isPublic) {
      await db.collection('public_groups').doc(groupId).set({
        'name': newName,
        'description': newDescription,
      }, SetOptions(merge: true));
    }

    await logAdminAction(
      action: 'update_group',
      details: 'تحديث بيانات المجموعة إلى "$newName"',
      targetUid: groupId,
    );
  }

  Future<void> removeGroupMember({
    required String groupId,
    required String groupName,
    required String memberUid,
    required String memberLabel,
  }) async {
    final db = FirebaseFirestore.instance;
    await db.collection('group_chats').doc(groupId).update({
      'participants': FieldValue.arrayRemove([memberUid]),
      'admins': FieldValue.arrayRemove([memberUid]),
    });

    await logAdminAction(
      action: 'remove_group_member',
      details: 'إخراج العضو $memberLabel من المجموعة "$groupName"',
      targetUid: memberUid,
      metadata: {'groupId': groupId, 'groupName': groupName},
    );
  }
}
