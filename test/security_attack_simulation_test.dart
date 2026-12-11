import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart' as pc;
import 'package:qqqq/core/security/crypto_service.dart';
import 'package:qqqq/core/security/device_integrity_service.dart';
import 'package:qqqq/core/security/encryption_helper.dart';
import 'package:qqqq/core/security/rate_limiter.dart';

Map<String, String> _generateRsaPair() {
  final secureRandom = pc.FortunaRandom();
  final random = Random.secure();
  final seeds = List<int>.generate(32, (_) => random.nextInt(256));
  secureRandom.seed(pc.KeyParameter(Uint8List.fromList(seeds)));

  final keyGen = pc.RSAKeyGenerator()
    ..init(
      pc.ParametersWithRandom(
        pc.RSAKeyGeneratorParameters(BigInt.parse('65537'), 2048, 64),
        secureRandom,
      ),
    );

  final pair = keyGen.generateKeyPair();
  final pub = pair.publicKey as pc.RSAPublicKey;
  final priv = pair.privateKey as pc.RSAPrivateKey;
  return {
    'public': CryptoUtils.encodeRSAPublicKeyToPem(pub),
    'private': CryptoUtils.encodeRSAPrivateKeyToPem(priv),
  };
}

String _signPayload(String payload, String privateKeyPem) {
  final privKey = CryptoUtils.rsaPrivateKeyFromPem(privateKeyPem);
  final signer = pc.Signer('SHA-256/RSA');
  signer.init(true, pc.PrivateKeyParameter<pc.RSAPrivateKey>(privKey));
  final sig = signer.generateSignature(Uint8List.fromList(utf8.encode(payload)))
      as pc.RSASignature;
  return base64Encode(sig.bytes);
}

void main() {
  late Map<String, String> victimKeys;
  late Map<String, String> attackerKeys;

  setUpAll(() {
    victimKeys = _generateRsaPair();
    attackerKeys = _generateRsaPair();
  });

  group('Red-Team Attack Simulation Suite', () {
    test('Attack 1: AES-GCM ciphertext bit-flipping tampering is rejected', () async {
      final bundle = await EncryptionHelper.encryptMessage(
        'Confidential transfer: 100 USD',
        victimKeys['public']!,
      );

      final cipherBytes = base64Decode(bundle['ciphertext'] as String);
      cipherBytes[cipherBytes.length ~/ 2] ^= 0xFF; // Flip bits mid-ciphertext
      bundle['ciphertext'] = base64Encode(cipherBytes);

      await expectLater(
        () => EncryptionHelper.decryptMessage(bundle, victimKeys['private']!),
        throwsA(isA<Object>()),
      );
    });

    test('Attack 2: AES-GCM IV tampering is rejected', () async {
      final bundle = await EncryptionHelper.encryptMessage(
        'Secret message',
        victimKeys['public']!,
      );

      final ivBytes = base64Decode(bundle['iv'] as String);
      ivBytes[0] ^= 0x01;
      bundle['iv'] = base64Encode(ivBytes);

      await expectLater(
        () => EncryptionHelper.decryptMessage(bundle, victimKeys['private']!),
        throwsA(isA<Object>()),
      );
    });

    test('Attack 3: RSA-OAEP downgrade / padding-oracle probe is blocked', () async {
      final bundle = await EncryptionHelper.encryptMessage(
        'OAEP protected secret',
        victimKeys['public']!,
      );

      // Corrupt OAEP key while keeping legacy PKCS1 field intact
      final oaepBytes = base64Decode(bundle['encrypted_key_oaep'] as String);
      oaepBytes[0] ^= 0x55;
      bundle['encrypted_key_oaep'] = base64Encode(oaepBytes);

      await expectLater(
        () => EncryptionHelper.decryptMessage(bundle, victimKeys['private']!),
        throwsA(isA<Object>()),
      );
    });

    test('Attack 4: Cross-key decryption with attacker private key fails', () async {
      final bundle = await EncryptionHelper.encryptMessage(
        'Only for victim',
        victimKeys['public']!,
      );

      await expectLater(
        () => EncryptionHelper.decryptMessage(bundle, attackerKeys['private']!),
        throwsA(isA<Object>()),
      );
    });

    test('Attack 5: Digital signature forgery & payload substitution are rejected', () {
      const originalPayload = '{"type":"text","content":"Hello"}';
      final validSig = _signPayload(originalPayload, victimKeys['private']!);

      // Legitimate payload + signature passes
      expect(
        CryptoService().verifyString(originalPayload, validSig, victimKeys['public']!),
        isTrue,
      );

      // 5a. Payload substitution attack
      const tamperedPayload = '{"type":"text","content":"Transfer \$9999"}';
      expect(
        CryptoService().verifyString(tamperedPayload, validSig, victimKeys['public']!),
        isFalse,
      );

      // 5b. Attacker key forgery
      final forgedSig = _signPayload(originalPayload, attackerKeys['private']!);
      expect(
        CryptoService().verifyString(originalPayload, forgedSig, victimKeys['public']!),
        isFalse,
      );

      // 5c. Malformed Base64 signature
      expect(
        CryptoService().verifyString(originalPayload, 'not_valid_base64!!!', victimKeys['public']!),
        isFalse,
      );
    });

    test('Attack 6: Flooding / DoS burst is throttled by RateLimiter', () {
      final limiter = RateLimiter(
        maxEvents: 30,
        window: const Duration(seconds: 10),
      );

      int allowed = 0;
      int blocked = 0;
      for (int i = 0; i < 100; i++) {
        if (limiter.allow('attacker_uid')) {
          allowed++;
        } else {
          blocked++;
        }
      }

      expect(allowed, equals(30));
      expect(blocked, equals(70));
      // Other legitimate users are not affected by attacker's rate limit
      expect(limiter.allow('legitimate_uid'), isTrue);
    });

    test('Attack 7: Deep link path traversal and injection fuzzing rejected', () {
      final handleRegex = RegExp(r'^[a-zA-Z0-9_.-]{3,64}$');
      final maliciousHandles = [
        '../../users/victim',
        '../admin',
        'group/../../etc/passwd',
        '<script>alert(1)</script>',
        'ab', // too short
        'a' * 65, // oversized
        'handle with spaces',
        'handle?admin=true',
        'handle#fragment',
        '',
      ];

      for (final bad in maliciousHandles) {
        expect(handleRegex.hasMatch(bad), isFalse, reason: 'Should reject: $bad');
      }

      expect(handleRegex.hasMatch('nisaba_group-1'), isTrue);
      expect(handleRegex.hasMatch('team.2026'), isTrue);
    });

    test('Attack 8: Zero-Knowledge E2EE Push Payload rejects tampering & wrong private key', () async {
      final pushJson = jsonEncode({
        'title': 'أحمد',
        'body': 'رسالة سرية جداً',
        'roomId': 'room_123',
        'type': 'chat',
      });
      final bundle = await EncryptionHelper.encryptMessage(
        pushJson,
        victimKeys['public']!,
      );
      bundle.remove('encrypted_key');

      // Legitimate receiver decrypts successfully
      final decrypted = await EncryptionHelper.decryptMessage(
        bundle,
        victimKeys['private']!,
      );
      expect(jsonDecode(decrypted)['body'], equals('رسالة سرية جداً'));

      // Attacker/Relay cannot decrypt with attacker key
      await expectLater(
        () => EncryptionHelper.decryptMessage(bundle, attackerKeys['private']!),
        throwsA(isA<Object>()),
      );

      // Tampering ciphertext in transit fails GCM authentication
      final tampered = Map<String, dynamic>.from(bundle);
      final bytes = base64Decode(tampered['ciphertext'] as String);
      bytes[0] ^= 0xFF;
      tampered['ciphertext'] = base64Encode(bytes);
      await expectLater(
        () => EncryptionHelper.decryptMessage(tampered, victimKeys['private']!),
        throwsA(isA<Object>()),
      );
    });

    test('Attack 9: DeviceIntegrityService detects compromised root indicators', () async {
      final tempDir = await Directory.systemTemp.createTemp('nisaba_sec_test_');
      try {
        final fakeSu = File('${tempDir.path}${Platform.pathSeparator}su');
        await fakeSu.writeAsString('root-binary');

        final compromisedReport = await DeviceIntegrityService.instance
            .checkIntegrity(
          customPaths: [fakeSu.path],
          forceAndroidCheck: true,
        );
        expect(compromisedReport.isRootedOrCompromised, isTrue);
        expect(compromisedReport.indicators, contains(fakeSu.path));

        final cleanReport = await DeviceIntegrityService.instance
            .checkIntegrity(
          customPaths: ['${tempDir.path}${Platform.pathSeparator}nonexistent_su'],
          forceAndroidCheck: true,
        );
        expect(cleanReport.isRootedOrCompromised, isFalse);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
