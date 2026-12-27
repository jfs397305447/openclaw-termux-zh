import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openclaw/services/node_command_config_policy.dart';

void main() {
  group('NodeCommandConfigPolicy version resolution', () {
    test('reads version from openclaw package.json only', () {
      expect(
        NodeCommandConfigPolicy.readVersionFromPackageJson(
          jsonEncode({'name': 'openclaw', 'version': '2026.12.21'}),
        ),
        '2026.12.21',
      );
      expect(
        NodeCommandConfigPolicy.readVersionFromPackageJson(
          jsonEncode({'version': '2026.7.1'}),
        ),
        '2026.7.1',
      );
      expect(
        NodeCommandConfigPolicy.readVersionFromPackageJson(
          jsonEncode({'name': 'other-package', 'version': '1.0.0'}),
        ),
        isNull,
      );
      expect(
        NodeCommandConfigPolicy.readVersionFromPackageJson('not json'),
        isNull,
      );
      expect(NodeCommandConfigPolicy.readVersionFromPackageJson(null), isNull);
    });

    test('prefers package version and falls back to meta.lastTouchedVersion',
        () {
      final config = {
        'meta': {'lastTouchedVersion': '2026.7.1'},
      };
      expect(
        NodeCommandConfigPolicy.resolveOpenClawVersion(
          packageVersion: '2026.12.21',
          config: config,
        ),
        '2026.12.21',
      );
      expect(
        NodeCommandConfigPolicy.resolveOpenClawVersion(
          packageVersion: '  ',
          config: config,
        ),
        '2026.7.1',
      );
      expect(
        NodeCommandConfigPolicy.resolveOpenClawVersion(config: const {}),
        isNull,
      );
    });
  });

  group('NodeCommandConfigPolicy schema selection', () {
    test('uses legacy keys before 2026.8 and new keys from 2026.8', () {
      expect(
        NodeCommandConfigPolicy.usesCommandsSchema('2026.7.1', const {}),
        isFalse,
      );
      expect(
        NodeCommandConfigPolicy.usesCommandsSchema('2026.8.0', const {}),
        isTrue,
      );
      expect(
        NodeCommandConfigPolicy.usesCommandsSchema('2026.12.21', const {}),
        isTrue,
      );
      expect(
        NodeCommandConfigPolicy.usesCommandsSchema('2026.7.1-2', const {}),
        isFalse,
      );
    });

    test('infers schema from existing config when version is unknown', () {
      expect(
        NodeCommandConfigPolicy.usesCommandsSchema(null, const {
          'gateway': {
            'nodes': {
              'commands': {'allow': <String>[]},
            },
          },
        }),
        isTrue,
      );
      expect(
        NodeCommandConfigPolicy.usesCommandsSchema(null, const {
          'gateway': {
            'nodes': {
              'allowCommands': <String>[],
            },
          },
        }),
        isFalse,
      );
    });
  });

  group('NodeCommandConfigPolicy.apply', () {
    test('writes legacy schema for 2026.7.1 and removes new keys', () {
      final original = <String, dynamic>{
        'meta': {'lastTouchedVersion': '2026.7.1'},
        'gateway': {
          'port': 18789,
          'nodes': {
            'commands': {
              'allow': ['stale.command']
            },
            'extra': true,
          },
        },
      };

      final updated = NodeCommandConfigPolicy.apply(
        original,
        openclawVersion: '2026.7.1',
      );

      final nodes = (updated['gateway'] as Map)['nodes'] as Map;
      expect(
          nodes['allowCommands'], NodeCommandConfigPolicy.defaultAllowCommands);
      expect(nodes['denyCommands'], isEmpty);
      expect(nodes.containsKey('commands'), isFalse);
      expect(nodes['extra'], isTrue);
      expect((updated['gateway'] as Map)['port'], 18789);
      expect((updated['meta'] as Map)['lastTouchedVersion'], '2026.7.1');
    });

    test('writes commands schema for 2026.12.21 and removes legacy keys', () {
      final original = <String, dynamic>{
        'gateway': {
          'nodes': {
            'allowCommands': ['stale.command'],
            'denyCommands': ['deny.me'],
            'extra': true,
          },
        },
      };

      final updated = NodeCommandConfigPolicy.apply(
        original,
        openclawVersion: '2026.12.21',
      );

      final nodes = (updated['gateway'] as Map)['nodes'] as Map;
      final commands = nodes['commands'] as Map;
      expect(commands['allow'], NodeCommandConfigPolicy.defaultAllowCommands);
      expect(commands['deny'], isEmpty);
      expect(nodes.containsKey('allowCommands'), isFalse);
      expect(nodes.containsKey('denyCommands'), isFalse);
      expect(nodes['extra'], isTrue);
    });

    test('does not mutate the input config', () {
      final original = <String, dynamic>{
        'gateway': {
          'nodes': <String, dynamic>{},
        },
      };

      NodeCommandConfigPolicy.apply(original, openclawVersion: '2026.12.21');

      final nodes = (original['gateway'] as Map)['nodes'] as Map;
      expect(nodes, isEmpty);
    });

    test('creates gateway and nodes sections when missing', () {
      final updated = NodeCommandConfigPolicy.apply(
        const <String, dynamic>{},
        openclawVersion: '2026.3.23',
        allowCommands: const ['camera.snap'],
      );

      final nodes = (updated['gateway'] as Map)['nodes'] as Map;
      expect(nodes['allowCommands'], ['camera.snap']);
      expect(nodes['denyCommands'], isEmpty);
    });
  });
}
