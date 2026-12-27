import 'dart:convert';

import '../models/openclaw_version_policy.dart';

/// Writes node command allow/deny entries in the schema that matches the
/// installed OpenClaw version.
///
/// OpenClaw 2026.8 moved `gateway.nodes.allowCommands/denyCommands` to
/// `gateway.nodes.commands.allow/deny` and validates `gateway.nodes` as a
/// strict object. Writing the legacy keys into 2026.8+ makes startup fail
/// validation; writing the new keys into 2026.3.23/2026.7.1 fails their
/// strict schema as well.
class NodeCommandConfigPolicy {
  const NodeCommandConfigPolicy._();

  /// First OpenClaw version whose config schema accepts
  /// `gateway.nodes.commands.allow/deny` (and rejects the legacy keys).
  static const String commandsSchemaVersion = '2026.8.0';

  static const List<String> defaultAllowCommands = [
    'camera.snap',
    'camera.clip',
    'camera.list',
    'canvas.navigate',
    'canvas.eval',
    'canvas.snapshot',
    'flash.on',
    'flash.off',
    'flash.toggle',
    'flash.status',
    'location.get',
    'screen.record',
    'sensor.read',
    'sensor.list',
    'haptic.vibrate',
    'serial.list',
    'serial.connect',
    'serial.disconnect',
    'serial.write',
    'serial.read',
  ];

  static String? readVersionFromPackageJson(String? packageJson) {
    if (packageJson == null || packageJson.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(packageJson);
      if (decoded is! Map) return null;
      final name = decoded['name'];
      if (name is String &&
          name.trim().isNotEmpty &&
          name.trim() != 'openclaw') {
        return null;
      }
      final version = decoded['version'];
      if (version is String && version.trim().isNotEmpty) {
        return version.trim();
      }
    } catch (_) {}
    return null;
  }

  /// Prefer the installed package version; fall back to `meta.lastTouchedVersion`
  /// which OpenClaw writes on config updates.
  static String? resolveOpenClawVersion({
    String? packageVersion,
    Map<String, dynamic>? config,
  }) {
    final fromPackage = packageVersion?.trim() ?? '';
    if (fromPackage.isNotEmpty) return fromPackage;
    final meta = config?['meta'];
    if (meta is Map) {
      final touched = meta['lastTouchedVersion'];
      if (touched is String && touched.trim().isNotEmpty) {
        return touched.trim();
      }
    }
    return null;
  }

  static bool usesCommandsSchema(
    String? openclawVersion,
    Map<String, dynamic> config,
  ) {
    final normalized = openclawVersion?.trim() ?? '';
    if (normalized.isNotEmpty) {
      return OpenClawReleasePolicy.compareVersions(
            normalized,
            commandsSchemaVersion,
          ) >=
          0;
    }
    // Unknown version: infer from an existing config written by a newer build.
    final nodes = _gatewayNodes(config);
    return nodes['commands'] is Map;
  }

  /// Returns a new config map with node command allow/deny written into the
  /// schema matching [openclawVersion]. Existing unrelated keys are preserved.
  static Map<String, dynamic> apply(
    Map<String, dynamic> config, {
    String? openclawVersion,
    List<String> allowCommands = defaultAllowCommands,
  }) {
    final result = _deepCopyMap(config);
    final gateway = _stringMap(result['gateway']);
    final nodes = _stringMap(gateway['nodes']);
    final allow = List<String>.from(allowCommands);

    if (usesCommandsSchema(openclawVersion, result)) {
      final commands = _stringMap(nodes['commands']);
      commands['allow'] = allow;
      commands['deny'] = <String>[];
      nodes['commands'] = commands;
      nodes.remove('allowCommands');
      nodes.remove('denyCommands');
    } else {
      nodes['allowCommands'] = allow;
      nodes['denyCommands'] = <String>[];
      nodes.remove('commands');
    }

    gateway['nodes'] = nodes;
    result['gateway'] = gateway;
    return result;
  }

  static Map<String, dynamic> _gatewayNodes(Map<String, dynamic> config) {
    final gateway = config['gateway'];
    if (gateway is! Map) return <String, dynamic>{};
    final nodes = gateway['nodes'];
    if (nodes is! Map) return <String, dynamic>{};
    return _stringMap(nodes);
  }

  static Map<String, dynamic> _deepCopyMap(Map<String, dynamic> value) =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map);

  static Map<String, dynamic> _stringMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }
}
