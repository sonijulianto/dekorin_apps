import 'package:flutter_test/flutter_test.dart';

import 'package:dekorin_apps/data/services/error_log_service.dart';

void main() {
  group('ErrorLogService.formatAppVersion', () {
    test('returns version+buildNumber when both are present', () {
      expect(ErrorLogService.formatAppVersion('1.0.23', '23'), '1.0.23+23');
    });

    test('returns unknown when version and buildNumber are empty', () {
      expect(ErrorLogService.formatAppVersion('', ''), 'unknown');
    });

    test('returns unknown when version is empty even if buildNumber is present', () {
      expect(ErrorLogService.formatAppVersion('', '23'), 'unknown');
    });

    test('returns version only when buildNumber is empty', () {
      expect(ErrorLogService.formatAppVersion('1.0.23', ''), '1.0.23');
    });
  });

  group('ErrorLogService.isAllowedWebHost', () {
    test('returns true for official and local hosts case-insensitively', () {
      expect(ErrorLogService.isAllowedWebHost('app.dekorin.my.id'), isTrue);
      expect(ErrorLogService.isAllowedWebHost('dekorin.my.id'), isTrue);
      expect(ErrorLogService.isAllowedWebHost('www.dekorin.my.id'), isTrue);
      expect(ErrorLogService.isAllowedWebHost('localhost'), isTrue);
      expect(ErrorLogService.isAllowedWebHost('127.0.0.1'), isTrue);
      expect(ErrorLogService.isAllowedWebHost('APP.DEKORIN.MY.ID'), isTrue);
    });

    test('returns false for foreign or empty hosts', () {
      expect(ErrorLogService.isAllowedWebHost('alittihaad104.com'), isFalse);
      expect(ErrorLogService.isAllowedWebHost('evil.example.com'), isFalse);
      expect(ErrorLogService.isAllowedWebHost(''), isFalse);
    });
  });
}
