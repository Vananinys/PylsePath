import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pulsepath/data/account_progress_cache.dart';
import 'package:pulsepath/data/garage_reminder_preferences.dart';
import 'package:pulsepath/services/garage_service.dart';

const owner = '00000000-0000-4000-8000-000000000001';
const first = '00000000-0000-4000-8000-000000000002';
const second = '00000000-0000-4000-8000-000000000003';
Map<String, dynamic> row(String id) => {
  'id': id,
  'user_id': owner,
  'title': 'Велосипед $id',
  'type': 'roadCycling',
  'weight_kg': 9,
  'wheel_size': 28,
  'total_distance': 1000,
  'recorded_hours': 40,
  'is_active': false,
  'is_ebike': false,
  'is_public': false,
  'maintenance': [
    {'id': 'chain', 'name': 'Цепь', 'last_km': 800, 'history': []},
  ],
  'drivetrain': {},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var state = <String, Map<String, dynamic>>{};
  var reject = false;
  final requests = <Map<String, dynamic>>[];
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://garage-test.example.invalid',
      publishableKey: 'synthetic-only',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
      httpClient: MockClient((request) async {
        Object body;
        var status = 200;
        if (request.url.path.endsWith('/token')) {
          String part(Object value) => base64Url
              .encode(utf8.encode(jsonEncode(value)))
              .replaceAll('=', '');
          body = {
            'access_token':
                '${part({'alg': 'HS256'})}.${part({'sub': owner, 'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600})}.synthetic',
            'token_type': 'bearer',
            'expires_in': 3600,
            'refresh_token': 'synthetic',
            'user': {
              'id': owner,
              'aud': 'authenticated',
              'role': 'authenticated',
              'email': 'test@example.invalid',
              'app_metadata': {},
              'user_metadata': {},
              'created_at': '2026-11-15T00:00:00Z',
            },
          };
        } else if (request.url.path.endsWith('/garage') &&
            request.method == 'GET') {
          final id = request.url.queryParameters['id']?.replaceFirst('eq.', '');
          body = state[id] ?? {};
        } else if (request.url.path.endsWith('/save_bike_workshop_v2')) {
          final data = Map<String, dynamic>.from(
            jsonDecode(request.body) as Map,
          );
          requests.add(data);
          if (reject) {
            status = 409;
            body = {'code': '40001', 'message': 'Bicycle changed'};
          } else {
            final id = data['p_vehicle_id'] as String;
            state[id] = {
              ...state[id]!,
              ...Map<String, dynamic>.from(data['p_changes'] as Map),
            };
            body = state[id]!;
          }
        } else {
          status = 404;
          body = {'message': 'No fixture for this request'};
        }
        return http.Response(
          jsonEncode(body),
          status,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    await Supabase.instance.client.auth.signInWithPassword(
      email: 'test@example.invalid',
      password: 'synthetic',
    );
  });
  tearDownAll(() async => Supabase.instance.dispose());
  setUp(() async {
    GarageReminderPreferences.resetQueuesForTesting();
    state = {first: row(first), second: row(second)};
    requests.clear();
    reject = false;
    await AccountProgressCache(
      'garage_rows',
      owner,
    ).write(state.values.toList());
  });
  test('Saving from a fresh detail service keeps both cached vehicles and the new expense', () async {
    final service = GarageService();
    final vehicle = await service.fetchVehicle(first);
    final part = vehicle.parts.single;
    await service.saveEquipment(
      vehicle.copyWith(
        parts: [
          part.copyWith(
            history: [
              {
                'id': 'expense',
                'action': 'Расход',
                'cost': 123.45,
                'currency': 'RUB',
              },
            ],
          ),
        ],
      ),
    );
    final cached =
        await AccountProgressCache('garage_rows', owner).read() as List;
    expect(cached.map((r) => r['id']), containsAll([first, second]));
    final saved = cached.singleWhere((r) => r['id'] == first) as Map;
    expect(
      ((saved['maintenance'] as List).single['history'] as List).single['cost'],
      123.45,
    );
    expect(saved['total_distance'], 1000);
    expect(saved['recorded_hours'], 40);
    expect(
      (requests.single['p_changes'] as Map).containsKey('total_distance'),
      isFalse,
    );
  });
  test('Concurrent detail services merge their cache updates', () async {
    final a = GarageService(), b = GarageService();
    final va = await a.fetchVehicle(first), vb = await b.fetchVehicle(second);
    await Future.wait([
      a.saveEquipment(
        va.copyWith(
          parts: [
            va.parts.single.copyWith(
              history: [
                {'id': 'a', 'cost': 10, 'currency': 'RUB'},
              ],
            ),
          ],
        ),
      ),
      b.saveEquipment(
        vb.copyWith(
          parts: [
            vb.parts.single.copyWith(
              history: [
                {'id': 'b', 'cost': 20, 'currency': 'RUB'},
              ],
            ),
          ],
        ),
      ),
    ]);
    final cached =
        await AccountProgressCache('garage_rows', owner).read() as List;
    expect(cached.length, 2);
    for (final id in [first, second]) {
      final r = cached.singleWhere((r) => r['id'] == id) as Map;
      expect(
        ((r['maintenance'] as List).single['history'] as List),
        hasLength(1),
      );
    }
  });
  test(
    'Rejected compare-and-save leaves the previous offline garage intact',
    () async {
      final service = GarageService();
      final vehicle = await service.fetchVehicle(first);
      reject = true;
      await expectLater(
        service.saveEquipment(
          vehicle.copyWith(
            parts: [
              vehicle.parts.single.copyWith(
                history: [
                  {'id': 'not-saved', 'cost': 123, 'currency': 'RUB'},
                ],
              ),
            ],
          ),
        ),
        throwsA(isA<GarageServiceException>()),
      );
      final cached =
          await AccountProgressCache('garage_rows', owner).read() as List;
      expect(cached.length, 2);
      final r = cached.singleWhere((r) => r['id'] == first) as Map;
      expect(((r['maintenance'] as List).single['history'] as List), isEmpty);
    },
  );
}
