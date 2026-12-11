import 'dart:math';
import 'dart:typed_data';
import 'package:basic_utils/basic_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart' as pc;
import 'package:qqqq/core/security/encryption_helper.dart';

Map<String, String> _generateTestRsaPair() {
  final secureRandom = pc.SecureRandom('Fortuna');
  final random = Random.secure();
  final seed = List<int>.generate(32, (_) => random.nextInt(256));
  secureRandom.seed(pc.KeyParameter(Uint8List.fromList(seed)));

  final rsaParams = pc.RSAKeyGeneratorParameters(BigInt.parse('65537'), 2048, 64);
  final keyGen = pc.RSAKeyGenerator()
    ..init(pc.ParametersWithRandom(rsaParams, secureRandom));
  final pair = keyGen.generateKeyPair();

  return {
    'public': CryptoUtils.encodeRSAPublicKeyToPem(
      pair.publicKey as pc.RSAPublicKey,
    ),
    'private': CryptoUtils.encodeRSAPrivateKeyToPem(
      pair.privateKey as pc.RSAPrivateKey,
    ),
  };
}

void main() {
  late String publicPem;
  late String privatePem;

  setUpAll(() {
    final pair = _generateTestRsaPair();
    publicPem = pair['public']!;
    privatePem = pair['private']!;
  });

  test('encryptMessage and decryptMessage round-trip using RSA-OAEP', () async {
    const plaintext = 'رسالة سرية للاختبار 🔒';
    final bundle = await EncryptionHelper.encryptMessage(plaintext, publicPem);

    expect(bundle['encrypted_key_oaep'], isA<String>());
    expect((bundle['encrypted_key_oaep'] as String).isNotEmpty, isTrue);

    final decrypted = await EncryptionHelper.decryptMessage(bundle, privatePem);
    expect(decrypted, equals(plaintext));
  });

  test(
    'decryptMessage does NOT fall back to PKCS1 when encrypted_key_oaep is present and tampered',
    () async {
      final bundle = await EncryptionHelper.encryptMessage('secret', publicPem);
      // Corrupt the OAEP wrapped key while keeping the legacy PKCS1 wrapped key intact.
      bundle['encrypted_key_oaep'] = 'AAAA';

      await expectLater(
        EncryptionHelper.decryptMessage(bundle, privatePem),
        throwsA(isA<Object>()),
      );
    },
  );

  test(
    'decryptMessage supports legacy PKCS1 bundle when encrypted_key_oaep is absent',
    () async {
      const plaintext = 'legacy client message';
      final bundle = await EncryptionHelper.encryptMessage(plaintext, publicPem);
      bundle.remove('encrypted_key_oaep');

      final decrypted = await EncryptionHelper.decryptMessage(bundle, privatePem);
      expect(decrypted, equals(plaintext));
    },
  );
}
