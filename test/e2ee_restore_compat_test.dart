import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sodium/sodium.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pulsepath/data/e2ee_recovery_vault.dart';
import 'package:pulsepath/services/e2ee_identity_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('separate installation recovers the existing identity and exchanges v1 ciphertext', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const me = '11111111-1111-4111-8111-111111111111';
    const peer = '22222222-2222-4222-8222-222222222222';
    final sodium = await SodiumInit.init();
    final seed = sodium.randombytes.buf(sodium.crypto.box.seedBytes);
    final securedSeed = sodium.secureCopy(seed);
    final own = sodium.crypto.box.seedKeyPair(securedSeed);
    securedSeed.dispose();
    final other = sodium.crypto.box.keyPair();
    final vault = E2eeRecoveryVault();
    final key = await vault.createRecoveryKey();
    final backup = await vault.seal(
      owner: me,
      recoveryKey: key,
      secrets: {'seed': base64UrlEncode(seed)},
    );
    String encode(Object value) =>
        base64UrlEncode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    var writes = 0;
    final client = SupabaseClient(
      'https://qa.example.invalid',
      'fixture',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        http.Response json(Object value) => http.Response(
          jsonEncode(value),
          200,
          request: r,
          headers: {'content-type': 'application/json'},
        );
        if (r.url.path.endsWith('/token'))
          return json({
            'access_token':
                '${encode({'alg': 'HS256'})}.${encode({'sub': me, 'role': 'authenticated', 'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600})}.fixture',
            'refresh_token': 'fixture',
            'expires_in': 3600,
            'token_type': 'bearer',
            'user': {
              'id': me,
              'aud': 'authenticated',
              'email': 'test@example.invalid',
              'created_at': '2026-11-16T00:00:00Z',
            },
          });
        if (r.method != 'GET') {
          writes++;
          throw StateError('Unexpected identity replacement');
        }
        if (r.url.path.endsWith('/e2ee_recovery_backups'))
          return json({'envelope': backup});
        if (r.url.path.endsWith('/e2ee_identities'))
          return json([
            {
              'public_key': base64UrlEncode(
                r.url.queryParameters['user_id'] == 'eq.$me'
                    ? own.publicKey
                    : other.publicKey,
              ),
            },
          ]);
        throw StateError('Unexpected fixture endpoint');
      }),
    );
    try {
      await client.auth.signInWithPassword(
        email: 'test@example.invalid',
        password: 'fixture',
      );
      final identity = E2eeIdentityService(client, me);
      await expectLater(identity.ensure(), throwsA(isA<E2eeException>()));
      await identity.restore(key);
      await identity.ensure();
      final envelope = await identity.encrypt(
        id: 'fixture-message',
        conversation: 'dm:$me:$peer',
        recipients: [peer],
        payload: {'body': 'private fixture'},
      );
      final opened = await identity.decrypt(
        id: 'fixture-message',
        sender: me,
        conversation: 'dm:$me:$peer',
        envelope: envelope,
      );
      expect(opened['body'], 'private fixture');
      expect(await identity.exportRecoveryKey(), key);
      expect(writes, 0);
    } finally {
      own.secretKey.dispose();
      other.secretKey.dispose();
      await client.dispose();
      FlutterSecureStorage.setMockInitialValues({});
    }
  });
}
