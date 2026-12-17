import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dekorin_apps/data/datasources/local/local_cache_service.dart';
import 'package:dekorin_apps/data/datasources/remote/api_client.dart';
import 'package:dekorin_apps/data/services/connection_status_service.dart';
import 'package:dekorin_apps/ui/core/widgets/connection_status_banner.dart';
import 'package:dekorin_apps/ui/core/widgets/server_error_state_widget.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    LocalCacheService.init(prefs);
    ConnectionStatusService.instance.reportOnline();
  });

  group('LocalCacheService', () {
    test('saves and reads cacheable GET endpoint responses', () async {
      final payload = {
        'data': [
          {'id': 'agd_1', 'client_name': 'Budi & Sari'},
        ],
      };

      await LocalCacheService.save('/agendas', payload);
      final cached = LocalCacheService.read('/agendas');

      expect(cached, isNotNull);
      expect((cached!.data as Map)['data'][0]['client_name'], 'Budi & Sari');
      expect(LocalCacheService.getLastSyncTime(), isNotNull);
    });

    test('skips non-cacheable endpoints', () async {
      await LocalCacheService.save('/app/version', {'version': '1.0.25'});
      await LocalCacheService.save('/client-logs', {'ok': true});
      await LocalCacheService.save('/auth/login', {'token': 'secret'});

      expect(LocalCacheService.read('/app/version'), isNull);
      expect(LocalCacheService.read('/client-logs'), isNull);
      expect(LocalCacheService.read('/auth/login'), isNull);
    });

    test('clears all cached entries on logout', () async {
      await LocalCacheService.save('/agendas', {'data': []});
      await LocalCacheService.save('/packages', {'data': []});
      expect(LocalCacheService.read('/agendas'), isNotNull);

      await LocalCacheService.clearAll();

      expect(LocalCacheService.read('/agendas'), isNull);
      expect(LocalCacheService.read('/packages'), isNull);
      expect(LocalCacheService.getLastSyncTime(), isNull);
    });
  });

  group('ConnectionStatusService', () {
    test('transitions between offline, serverDown, and online with reconnect callback', () {
      int reconnectCount = 0;
      void onReconnected() => reconnectCount++;

      ConnectionStatusService.instance.addReconnectedListener(onReconnected);
      addTearDown(() => ConnectionStatusService.instance.removeReconnectedListener(onReconnected));

      ConnectionStatusService.instance.reportOffline(servedFromCache: true);
      expect(ConnectionStatusService.instance.value.isOffline, isTrue);
      expect(ConnectionStatusService.instance.value.usingCachedData, isTrue);

      ConnectionStatusService.instance.reportServerDown(servedFromCache: true);
      expect(ConnectionStatusService.instance.value.isServerDown, isTrue);

      ConnectionStatusService.instance.reportOnline();
      expect(ConnectionStatusService.instance.value.isOnline, isTrue);
      expect(ConnectionStatusService.instance.value.usingCachedData, isFalse);
      expect(reconnectCount, 1);
    });
  });

  group('Offline & Server Down UI Widgets', () {
    testWidgets('ConnectionStatusBanner hides when online and displays when offline/serverDown', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  ConnectionStatusBanner(),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Coba Lagi'), findsNothing);

      ConnectionStatusService.instance.reportOffline(
        servedFromCache: true,
        cachedAt: DateTime.now(),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mode Offline (Hanya Baca)'), findsOneWidget);
      expect(find.text('Coba Lagi'), findsOneWidget);

      ConnectionStatusService.instance.reportServerDown(servedFromCache: false);
      await tester.pumpAndSettle();

      expect(find.text('Server Gangguan • Mode Baca'), findsOneWidget);
    });

    testWidgets('ServerErrorStateWidget renders friendly copy for serverDown and offline', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ServerErrorStateWidget(
              error: ApiException('Server down', statusCode: 521, errorType: ApiErrorType.serverDown),
              onRetry: () {},
            ),
          ),
        ),
      );

      expect(find.text('Server Sedang Gangguan'), findsOneWidget);
      expect(find.text('Sesi login dan data Anda tetap aman tersimpan'), findsOneWidget);
      expect(find.text('Coba Lagi'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ServerErrorStateWidget(
              error: ApiException('Offline', errorType: ApiErrorType.offline),
              onRetry: () {},
            ),
          ),
        ),
      );

      expect(find.text('Tidak Ada Koneksi Internet'), findsOneWidget);
    });
  });
}
