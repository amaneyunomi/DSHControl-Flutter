import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:dsh_control_flutter/services/dsh_deployer.dart';

void main() {
  group('runtime root', () {
    test('honours DSH_CONTROL_RUNTIME_ROOT', () {
      final String customRoot =
          p.join(Directory.systemTemp.path, 'deploy-runtime');
      final Map<String, String> original = DshDeployer.environment;
      try {
        DshDeployer.environment = Map<String, String>.of(original)
          ..['DSH_CONTROL_RUNTIME_ROOT'] = customRoot;
        expect(
          DshDeployer.getRuntimeRoot().toLowerCase(),
          p.normalize(p.absolute(customRoot)).toLowerCase(),
        );
      } finally {
        DshDeployer.environment = original;
      }
    });

    test('falls back to the managed runtime directory', () {
      final Map<String, String> original = DshDeployer.environment;
      try {
        DshDeployer.environment = Map<String, String>.of(original)
          ..remove('DSH_CONTROL_RUNTIME_ROOT');
        final String root = DshDeployer.getRuntimeRoot();
        expect(root, endsWith(p.join('DshControl', 'runtime')));
      } finally {
        DshDeployer.environment = original;
      }
    });
  });

  group('isNodeVersionCompatible', () {
    const String supportedNodeRange = '^24.22.3 || >=26.13.1';

    test('Node 24.22.3 satisfies DSH engines', () {
      expect(
        DshDeployer.isNodeVersionCompatible('24.22.3', supportedNodeRange),
        isTrue,
      );
    });

    test('Node v24.30.1 satisfies DSH engines', () {
      expect(
        DshDeployer.isNodeVersionCompatible('v24.30.1', supportedNodeRange),
        isTrue,
      );
    });

    test('Node 26.13.1 satisfies DSH engines', () {
      expect(
        DshDeployer.isNodeVersionCompatible('26.13.1', supportedNodeRange),
        isTrue,
      );
    });

    test('Node 27.0.0 satisfies DSH engines', () {
      expect(
        DshDeployer.isNodeVersionCompatible('27.0.0', supportedNodeRange),
        isTrue,
      );
    });

    test('Node 24.22.2 is rejected by DSH engines', () {
      expect(
        DshDeployer.isNodeVersionCompatible('24.22.2', supportedNodeRange),
        isFalse,
      );
    });

    test('Node 25.4.0 is rejected by DSH engines', () {
      expect(
        DshDeployer.isNodeVersionCompatible('25.4.0', supportedNodeRange),
        isFalse,
      );
    });

    test('Node 26.12.9 is rejected by DSH engines', () {
      expect(
        DshDeployer.isNodeVersionCompatible('26.12.9', supportedNodeRange),
        isFalse,
      );
    });

    test('caret range accepts same major', () {
      expect(DshDeployer.isNodeVersionCompatible('24.0.0', '^24.0.0'), isTrue);
    });

    test('caret range rejects next major', () {
      expect(
        DshDeployer.isNodeVersionCompatible('25.0.0', '^24.0.0'),
        isFalse,
      );
    });

    test('empty engines range accepts any Node version', () {
      expect(DshDeployer.isNodeVersionCompatible('1.2.3', null), isTrue);
    });

    test('invalid Node version is rejected', () {
      expect(
        DshDeployer.isNodeVersionCompatible('not-a-version', supportedNodeRange),
        isFalse,
      );
    });
  });

  group('SemVer', () {
    test('parses prefixed and suffixed versions', () {
      expect(SemVer.tryParse('v24.22.3'), const SemVer(24, 22, 3));
      expect(SemVer.tryParse('24.22'), const SemVer(24, 22, 0));
      expect(SemVer.tryParse('26.13.1-beta.1'), const SemVer(26, 13, 1));
      expect(SemVer.tryParse('nope'), isNull);
      expect(SemVer.tryParse('1'), isNull);
    });

    test('compares component-wise', () {
      expect(const SemVer(24, 22, 3) > const SemVer(24, 22, 2), isTrue);
      expect(const SemVer(24, 22, 3) < const SemVer(26, 13, 1), isTrue);
      expect(const SemVer(1, 0, 0) == const SemVer(1, 0, 0), isTrue);
    });
  });
}
