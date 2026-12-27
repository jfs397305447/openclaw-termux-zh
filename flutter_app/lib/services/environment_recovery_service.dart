import 'dart:convert';

import '../models/environment_recovery.dart';
import 'native_bridge.dart';

abstract class EnvironmentRecoveryActions {
  Future<Map<String, dynamic>> getStatus();
  Future<bool> isGatewayRunning();
  Future<void> setupDirectories();
  Future<void> createOpenClawCommand();
  Future<void> installCompatibilityLayer();
  Future<void> writeResolv();
  Future<String> verifyOpenClaw();
  Future<void> rollbackUpgrade(String id);
  Future<StateLockRecoveryResult> repairStateLock();
}

class NativeEnvironmentRecoveryActions implements EnvironmentRecoveryActions {
  @override
  Future<Map<String, dynamic>> getStatus() => NativeBridge.getBootstrapStatus();

  @override
  Future<bool> isGatewayRunning() => NativeBridge.isGatewayRunning();

  @override
  Future<void> setupDirectories() async {
    await NativeBridge.setupDirs();
  }

  @override
  Future<void> createOpenClawCommand() async {
    await NativeBridge.createBinWrappers('openclaw', force: true);
  }

  @override
  Future<void> installCompatibilityLayer() async {
    await NativeBridge.installBionicBypass();
  }

  @override
  Future<void> writeResolv() async {
    await NativeBridge.writeResolv();
  }

  @override
  Future<String> verifyOpenClaw() =>
      NativeBridge.runInProot('openclaw --version', timeout: 60);

  @override
  Future<void> rollbackUpgrade(String id) async {
    await NativeBridge.rollbackOpenClawUpgrade(id);
  }

  @override
  Future<StateLockRecoveryResult> repairStateLock() async {
    try {
      await NativeBridge.stopGateway();
    } catch (_) {}
    try {
      await NativeBridge.runInProot(
        EnvironmentRecoveryService.buildLockCleanupCommand(),
        timeout: 30,
      );
      final inspectionOutput = await NativeBridge.runInProot(
        EnvironmentRecoveryService.buildRecoverLockInspectCommand(),
        timeout: 60,
      );
      final inspection =
          EnvironmentRecoveryService.parseRecoverLockInspectOutput(
              inspectionOutput);
      if (!inspection.supported) {
        return StateLockRecoveryResult(
          status: StateLockRecoveryStatus.unsupported,
          detail: inspection.error,
        );
      }
      if (inspection.error != null) {
        return StateLockRecoveryResult(
          status: StateLockRecoveryStatus.failed,
          detail: inspection.error,
        );
      }
      final confirmation = inspection.confirmation ?? '';
      if (!inspection.present || confirmation.isEmpty) {
        return const StateLockRecoveryResult(
          status: StateLockRecoveryStatus.nothingToRecover,
        );
      }
      if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(confirmation)) {
        return const StateLockRecoveryResult(
          status: StateLockRecoveryStatus.failed,
          detail: 'Invalid recover-lock confirmation',
        );
      }
      final confirmOutput = await NativeBridge.runInProot(
        EnvironmentRecoveryService.buildRecoverLockConfirmCommand(confirmation),
        timeout: 60,
      );
      return EnvironmentRecoveryService.parseRecoverLockConfirmOutput(
        confirmOutput,
      );
    } catch (error) {
      return StateLockRecoveryResult(
        status: StateLockRecoveryStatus.failed,
        detail: error.toString(),
      );
    }
  }
}

class EnvironmentRecoveryService {
  EnvironmentRecoveryService({EnvironmentRecoveryActions? actions})
      : _actions = actions ?? NativeEnvironmentRecoveryActions();

  final EnvironmentRecoveryActions _actions;

  Future<EnvironmentAssessment> inspect() => _inspect(verifyCommand: true);

  Future<EnvironmentAssessment> _inspect({required bool verifyCommand}) async {
    final status = await _actions.getStatus();
    var gatewayRunning = false;
    try {
      gatewayRunning = await _actions.isGatewayRunning();
    } catch (_) {}
    final assessment = EnvironmentRecoveryClassifier.classify(
      EnvironmentSnapshot.fromStatus(
        status,
        gatewayRunning: gatewayRunning,
      ),
    );
    if (verifyCommand &&
        assessment.state == EnvironmentRecoveryState.complete) {
      try {
        await _actions.verifyOpenClaw();
      } catch (_) {
        return EnvironmentAssessment(
          state: EnvironmentRecoveryState.repairable,
          snapshot: assessment.snapshot,
          reason: 'OpenClaw 命令验证失败，可尝试重建运行文件',
        );
      }
    }
    return assessment;
  }

  Future<EnvironmentAssessment> repair() async {
    var before = await inspect();
    if (!before.canAutoRepair) return before;

    try {
      final recoveredTransactionIds = <String>{};
      var transactionId = before.snapshot.pendingUpgradeTransactionId;
      while (before.state == EnvironmentRecoveryState.upgradeInterrupted &&
          transactionId != null &&
          recoveredTransactionIds.add(transactionId)) {
        // 升级进程被终止时优先恢复事务快照，不能在半安装包上重建 wrapper。
        await _actions.rollbackUpgrade(transactionId);
        before = await inspect();
        if (before.state == EnvironmentRecoveryState.complete) return before;
        transactionId = before.snapshot.pendingUpgradeTransactionId;
      }
      if (!before.canAutoRepair) return before;
      if (before.state == EnvironmentRecoveryState.upgradeInterrupted) {
        return EnvironmentAssessment(
          state: EnvironmentRecoveryState.manualRecoveryRequired,
          snapshot: before.snapshot,
          reason: '待处理升级事务回滚后环境仍不完整',
        );
      }

      // 顺序固定且幂等：只重建运行文件，绝不删除或覆盖用户数据目录。
      await _actions.setupDirectories();
      await _actions.createOpenClawCommand();
      await _actions.installCompatibilityLayer();
      await _actions.writeResolv();
      await _actions.repairStateLock();
      await _actions.verifyOpenClaw();

      final after = await _inspect(verifyCommand: false);
      if (after.state == EnvironmentRecoveryState.complete) return after;
      return EnvironmentAssessment(
        state: EnvironmentRecoveryState.manualRecoveryRequired,
        snapshot: after.snapshot,
        reason: '自动修复完成后验证仍未通过',
      );
    } catch (error) {
      // 恢复失败必须停留在人工恢复页，不能让启动路由退回首次安装。
      return EnvironmentAssessment(
        state: EnvironmentRecoveryState.manualRecoveryRequired,
        snapshot: before.snapshot,
        reason: '自动恢复失败：$error',
      );
    }
  }

  Future<StateLockRecoveryResult> repairStateLock() =>
      _actions.repairStateLock();

  static const String recoverLockStatusPrefix = 'OPENCLAW_RECOVER_LOCK_STATUS=';

  /// Stops leftover maintenance/gateway processes before lock recovery.
  /// Bracketed patterns prevent pkill from matching this shell command.
  static String buildLockCleanupCommand() => r'''
set +e
pkill -f '[s]qlite-maintenance' 2>/dev/null
pkill -f '[o]penclaw gateway' 2>/dev/null
sleep 1
echo OPENCLAW_LOCK_CLEANUP=done
exit 0
''';

  static String buildRecoverLockInspectCommand() => r'''
set +e
output=$(NODE_OPTIONS='--require /root/.openclaw/bionic-bypass.js' openclaw gateway recover-lock --json 2>&1)
status=$?
echo "OPENCLAW_RECOVER_LOCK_STATUS=$status"
printf '%s\n' "$output"
exit 0
''';

  static String buildRecoverLockConfirmCommand(String confirmation) =>
      "set +e; output=\$(NODE_OPTIONS='--require /root/.openclaw/bionic-bypass.js' "
      "openclaw gateway recover-lock --confirm '$confirmation' --json 2>&1); "
      'status=\$?; echo "OPENCLAW_RECOVER_LOCK_STATUS=\$status"; '
      'printf \'%s\\n\' "\$output"; exit 0';

  static ({bool supported, bool present, String? confirmation, String? error})
      parseRecoverLockInspectOutput(String output) {
    final envelope = _parseRecoverLockEnvelope(output);
    if (envelope.status != 0) {
      final unsupported = _looksLikeUnsupportedRecoverLock(envelope.body);
      return (
        supported: !unsupported,
        present: false,
        confirmation: null,
        error: unsupported ? null : _shortDiagnostic(envelope.body),
      );
    }
    final decoded = _decodeJsonObject(envelope.body);
    if (decoded == null) {
      return (
        supported: true,
        present: false,
        confirmation: null,
        error: 'Invalid recover-lock JSON output',
      );
    }
    final confirmation = decoded['confirmation'];
    return (
      supported: true,
      present: decoded['present'] == true,
      confirmation: confirmation is String ? confirmation : null,
      error: null,
    );
  }

  static StateLockRecoveryResult parseRecoverLockConfirmOutput(String output) {
    final envelope = _parseRecoverLockEnvelope(output);
    if (envelope.status != 0) {
      return StateLockRecoveryResult(
        status: StateLockRecoveryStatus.failed,
        detail: _shortDiagnostic(envelope.body),
      );
    }
    final decoded = _decodeJsonObject(envelope.body);
    if (decoded != null && decoded['recovered'] == true) {
      return const StateLockRecoveryResult(
        status: StateLockRecoveryStatus.recovered,
      );
    }
    return const StateLockRecoveryResult(
      status: StateLockRecoveryStatus.nothingToRecover,
    );
  }

  static ({int status, String body}) _parseRecoverLockEnvelope(String output) {
    final normalized = output.replaceAll('\r\n', '\n');
    final lines = normalized.split('\n');
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index].trim();
      if (!line.startsWith(recoverLockStatusPrefix)) continue;
      final status = int.tryParse(
            line.substring(recoverLockStatusPrefix.length).trim(),
          ) ??
          1;
      return (
        status: status,
        body: lines.sublist(index + 1).join('\n').trim(),
      );
    }
    return (status: 1, body: normalized.trim());
  }

  static bool _looksLikeUnsupportedRecoverLock(String body) {
    final lower = body.toLowerCase();
    return lower.contains('unknown command') ||
        lower.contains('too many arguments') ||
        (lower.contains('unknown option') && lower.contains('recover-lock')) ||
        (lower.contains('recover-lock') && lower.contains('not found'));
  }

  static Map<String, dynamic>? _decodeJsonObject(String body) {
    if (body.isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      // Fall through to scan for embedded JSON in mixed output.
    }
    final start = body.indexOf('{');
    final end = body.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final decoded = jsonDecode(body.substring(start, end + 1));
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      return null;
    }
    return null;
  }

  static String _shortDiagnostic(String body) {
    final collapsed = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (collapsed.isEmpty) return 'No output from recover-lock';
    return collapsed.length > 300
        ? '${collapsed.substring(0, 300)}...'
        : collapsed;
  }
}
