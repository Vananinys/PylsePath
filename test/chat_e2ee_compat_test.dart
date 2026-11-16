import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pulsepath/services/chat_service.dart';
import 'package:pulsepath/services/e2ee_identity_service.dart';

class TestIdentity implements E2eeIdentityService {
  bool missing = false;
  @override
  Future<Map<String, dynamic>> encrypt({
    required String id,
    required String conversation,
    required Iterable<String> recipients,
    required Map<String, dynamic> payload,
  }) async {
    if (missing) throw const E2eeException('Восстановите личный ключ.');
    return {
      'v': 'fixture',
      'recipients': {
        'peer': {'ciphertext': 'opaque'},
      },
    };
  }

  @override
  Future<Map<String, dynamic>> decrypt({
    required String id,
    required String sender,
    required String conversation,
    required Map<String, dynamic> envelope,
  }) async => {'body': 'hello'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const me = '11111111-1111-4111-8111-111111111111';
  const peer = '22222222-2222-4222-8222-222222222222';
  Future<(ChatService, SupabaseClient)> setup({
    required bool locked,
    required List<Map<String, dynamic>> sent,
    TestIdentity? identity,
    bool lookupFails = false,
  }) async {
    String encode(Object value) =>
        base64UrlEncode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final client = SupabaseClient(
      'https://qa.example.invalid',
      'fixture',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        http.Response json(Object? data, [int code = 200]) => http.Response(
          jsonEncode(data),
          code,
          request: r,
          headers: {'content-type': 'application/json'},
        );
        if (r.url.path.endsWith('/token'))
          return json({
            'access_token':
                '${encode({'alg': 'HS256', 'typ': 'JWT'})}.${encode({'sub': me, 'role': 'authenticated', 'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600})}.fixture',
            'refresh_token': 'fixture',
            'expires_in': 3600,
            'token_type': 'bearer',
            'user': {
              'id': me,
              'email': 'test@example.invalid',
              'aud': 'authenticated',
              'created_at': '2026-11-16T00:00:00Z',
            },
          });
        if (r.url.path.endsWith('/chat_e2ee_conversations')) {
          if (lookupFails)
            return json({'message': 'offline', 'code': '503'}, 503);
          return json(
            locked
                ? [
                    {'low_user': me},
                  ]
                : [],
          );
        }
        if (r.method == 'POST' && r.url.path.endsWith('/chat_messages')) {
          final row = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
          sent.add(row);
          return json({
            ...row,
            'id': row['id'] ?? 'fixture-message',
            'created_at': '2026-11-16T00:00:00Z',
          }, 201);
        }
        return json({'message': 'unexpected fixture endpoint'}, 500);
      }),
    );
    await client.auth.signInWithPassword(
      email: 'test@example.invalid',
      password: 'fixture',
    );
    return (
      ChatService.forTesting(
        client: client,
        encryption: identity ?? TestIdentity(),
      ),
      client,
    );
  }

  test(
    'locked dialog sends only envelope and decrypts its returned row',
    () async {
      final sent = <Map<String, dynamic>>[];
      final (chat, client) = await setup(locked: true, sent: sent);
      try {
        final message = await chat.sendMessage(peer, text: 'hello');
        expect(sent.single['encrypted_payload'], isA<Map>());
        expect(sent.single['body'], isNot('hello'));
        expect(message!.body, 'hello');
        expect(message.isEncrypted, true);
      } finally {
        await client.dispose();
      }
    },
  );
  test('ordinary dialog retains legacy text sending', () async {
    final sent = <Map<String, dynamic>>[];
    final (chat, client) = await setup(locked: false, sent: sent);
    try {
      await chat.sendMessage(peer, text: 'hello');
      expect(sent.single['body'], 'hello');
      expect(sent.single.containsKey('encrypted_payload'), false);
    } finally {
      await client.dispose();
    }
  });
  test('missing key never falls back to plaintext', () async {
    final sent = <Map<String, dynamic>>[];
    final (chat, client) = await setup(
      locked: true,
      sent: sent,
      identity: TestIdentity()..missing = true,
    );
    try {
      await expectLater(
        chat.sendMessage(peer, text: 'hello'),
        throwsA(isA<ChatServiceException>()),
      );
      expect(sent, isEmpty);
    } finally {
      await client.dispose();
    }
  });
  test('failed mode lookup does not guess plaintext mode', () async {
    final sent = <Map<String, dynamic>>[];
    final (chat, client) = await setup(
      locked: true,
      sent: sent,
      lookupFails: true,
    );
    try {
      await expectLater(
        chat.sendMessage(peer, text: 'hello'),
        throwsA(isA<ChatServiceException>()),
      );
      expect(sent, isEmpty);
    } finally {
      await client.dispose();
    }
  });
  test('protected attachment is refused before upload or insert', () async {
    final sent = <Map<String, dynamic>>[];
    final (chat, client) = await setup(locked: true, sent: sent);
    try {
      await expectLater(
        chat.sendMessage(peer, photoPath: 'must-not-read.jpg'),
        throwsA(
          isA<ChatServiceException>().having(
            (e) => e.message,
            'hint',
            contains('вложения'),
          ),
        ),
      );
      expect(sent, isEmpty);
    } finally {
      await client.dispose();
    }
  });
}
