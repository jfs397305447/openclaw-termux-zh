import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/environment_recovery.dart';
import '../services/environment_recovery_service.dart';

/// Confirms and runs the state-lock repair flow, then reports the result.
Future<StateLockRecoveryResult?> confirmAndRepairStateLock(
  BuildContext context, {
  EnvironmentRecoveryService? service,
}) async {
  final l10n = context.l10n;
  final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.t('stateLockRepairConfirmTitle')),
          content: Text(l10n.t('stateLockRepairConfirmBody')),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.t('commonCancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.t('stateLockRepairConfirmAction')),
            ),
          ],
        ),
      ) ??
      false;
  if (!confirmed || !context.mounted) return null;

  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(l10n.t('stateLockRepairRunning')),
      duration: const Duration(minutes: 2),
    ),
  );

  final result =
      await (service ?? EnvironmentRecoveryService()).repairStateLock();
  if (!context.mounted) return result;

  final message = switch (result.status) {
    StateLockRecoveryStatus.recovered => l10n.t('stateLockRepairSucceeded'),
    StateLockRecoveryStatus.nothingToRecover =>
      l10n.t('stateLockRepairNothing'),
    StateLockRecoveryStatus.unsupported => l10n.t('stateLockRepairUnsupported'),
    StateLockRecoveryStatus.failed => l10n.t(
        'stateLockRepairFailed',
        {'error': result.detail ?? l10n.t('commonUnknown')},
      ),
  };
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(content: Text(message)));
  return result;
}
