import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/native_bridge.dart';
import '../services/rootfs_file_transfer_service.dart';
import '../widgets/rootfs_directory_picker.dart';

class RootfsFileTransferScreen extends StatefulWidget {
  const RootfsFileTransferScreen({super.key});

  @override
  State<RootfsFileTransferScreen> createState() =>
      _RootfsFileTransferScreenState();
}

class _RootfsFileTransferScreenState extends State<RootfsFileTransferScreen> {
  final _service = const RootfsFileTransferService();
  String _currentPath = '/root/.openclaw/workspace';
  RootfsDirectoryListing? _listing;
  bool _loading = true;
  bool _busy = false;
  bool _overwrite = false;
  bool _gatewayRunning = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _checkGateway();
    _loadInitialDirectory();
  }

  Future<void> _checkGateway() async {
    try {
      final running = await NativeBridge.isGatewayRunning();
      if (!mounted) return;
      setState(() => _gatewayRunning = running);
    } catch (_) {}
  }

  Future<void> _loadInitialDirectory() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    for (final candidate in const [
      '/root/.openclaw/workspace',
      '/root/.openclaw',
      '/root',
    ]) {
      try {
        final listing = await _service.listDirectory(candidate);
        if (!mounted) return;
        setState(() {
          _currentPath = listing.guestPath;
          _listing = listing;
          _loading = false;
          _error = null;
        });
        return;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = 'rootfs directory unavailable';
    });
  }

  Future<void> _loadDirectory(String path) async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final listing = await _service.listDirectory(path);
      if (!mounted) return;
      setState(() {
        _currentPath = listing.guestPath;
        _listing = listing;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFiles() => _runBusy(() async {
        try {
          final summary = await _service.importFiles(
            _currentPath,
            overwrite: _overwrite,
          );
          if (summary == null || !mounted) return;
          _showMessage(context.l10n.t('rootfsTransferImportedFiles', {
            'count': '${summary.files}',
          }));
          await _loadDirectory(_currentPath);
        } catch (error) {
          if (mounted) {
            _showError(error);
          }
        }
      });

  Future<void> _importFolder() => _runBusy(() async {
        try {
          final summary = await _service.importFolder(
            _currentPath,
            overwrite: _overwrite,
          );
          if (summary == null || !mounted) return;
          _showMessage(context.l10n.t('rootfsTransferImportedFolder', {
            'name': summary.folderName ?? '',
            'count': '${summary.files}',
          }));
          await _loadDirectory(_currentPath);
        } catch (error) {
          if (mounted) {
            _showError(error);
          }
        }
      });

  Future<void> _importZip() => _runBusy(() async {
        try {
          final summary = await _service.importZip(
            _currentPath,
            overwrite: _overwrite,
          );
          if (summary == null || !mounted) return;
          _showMessage(context.l10n.t('rootfsTransferImportedZip', {
            'files': '${summary.files}',
            'skipped': '${summary.skipped}',
          }));
          await _loadDirectory(_currentPath);
        } catch (error) {
          if (mounted) {
            _showError(error);
          }
        }
      });

  Future<void> _exportEntry(RootfsEntry entry) => _runBusy(() async {
        try {
          if (entry.isDirectory) {
            final result = await _service.exportFolderZip(entry);
            if (result == null || !mounted) return;
            _showMessage(context.l10n.t('rootfsTransferExportedFolder', {
              'name': result.name,
              'count': '${result.files}',
            }));
          } else {
            final result = await _service.exportFile(entry);
            if (result == null || !mounted) return;
            _showMessage(context.l10n.t('rootfsTransferExportedFile', {
              'name': result.name,
            }));
          }
        } catch (error) {
          if (mounted) {
            _showError(error);
          }
        }
      });

  Future<void> _copyOrMove(RootfsEntry entry, {required bool move}) async {
    if (_busy) return;
    final targetDir = await pickRootfsDirectory(
      context,
      initialPath: _currentPath,
    );
    if (targetDir == null || !mounted) return;
    await _runBusy(() async {
      try {
        final result = move
            ? await _service.movePath(
                entry.guestPath,
                targetDir,
                overwrite: _overwrite,
              )
            : await _service.copyPath(
                entry.guestPath,
                targetDir,
                overwrite: _overwrite,
              );
        if (!mounted) return;
        _showMessage(
          context.l10n.t(
            move ? 'rootfsTransferMoved' : 'rootfsTransferCopied',
            {'path': result.guestPath},
          ),
        );
        await _loadDirectory(_currentPath);
      } catch (error) {
        if (mounted) {
          _showError(error);
        }
      }
    });
  }

  Future<void> _deleteEntry(RootfsEntry entry) async {
    if (_busy) return;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(
              l10n.t('rootfsTransferDeleteConfirmTitle', {'name': entry.name}),
            ),
            content: Text(l10n.t('rootfsTransferDeleteConfirmBody')),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.t('commonCancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.t('rootfsTransferDelete')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;
    await _runBusy(() async {
      try {
        final result = await _service.deletePath(entry.guestPath);
        if (!mounted) return;
        _showMessage(
          context.l10n.t('rootfsTransferDeleted', {
            'name': result.name.isNotEmpty ? result.name : entry.name,
          }),
        );
        await _loadDirectory(_currentPath);
      } catch (error) {
        if (mounted) {
          _showError(error);
        }
      }
    });
  }

  void _showError(Object error) {
    _showMessage(
      context.l10n.t('rootfsTransferFailed', {'error': error.toString()}),
      isError: true,
    );
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    final theme = Theme.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? theme.colorScheme.error : null,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final canGoUp =
        RootfsFileTransferService.parentGuestPath(_currentPath) != _currentPath;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('rootfsTransferTitle')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.t('rootfsTransferRefresh'),
            onPressed: _busy || _loading ? null : _loadInitialDirectory,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_upward),
                    tooltip: l10n.t('rootfsTransferUp'),
                    onPressed: _busy || _loading || !canGoUp
                        ? null
                        : () => _loadDirectory(
                              RootfsFileTransferService.parentGuestPath(
                                _currentPath,
                              ),
                            ),
                  ),
                  Expanded(
                    child: Text(
                      _currentPath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'DejaVuSansMono',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_gatewayRunning)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.tertiaryContainer.withAlpha(140),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.t('rootfsTransferGatewayHint'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onTertiaryContainer,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _importFiles,
                    icon: const Icon(Icons.upload_file_outlined, size: 18),
                    label: Text(l10n.t('rootfsTransferImportFiles')),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _importFolder,
                    icon: const Icon(
                      Icons.drive_folder_upload_outlined,
                      size: 18,
                    ),
                    label: Text(l10n.t('rootfsTransferImportFolder')),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _importZip,
                    icon: const Icon(Icons.folder_zip_outlined, size: 18),
                    label: Text(l10n.t('rootfsTransferImportZip')),
                  ),
                ],
              ),
            ),
            SwitchListTile(
              dense: true,
              title: Text(l10n.t('rootfsTransferOverwrite')),
              subtitle: Text(l10n.t('rootfsTransferOverwriteHint')),
              value: _overwrite,
              onChanged:
                  _busy ? null : (value) => setState(() => _overwrite = value),
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(child: _buildBody(l10n, theme)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(AppLocalizations l10n, ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: theme.colorScheme.error),
              const SizedBox(height: 12),
              Text(
                l10n.t('rootfsTransferLoadFailed', {'error': _error!}),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _loadInitialDirectory,
                child: Text(l10n.t('commonRetry')),
              ),
            ],
          ),
        ),
      );
    }
    final entries = _listing?.entries ?? const <RootfsEntry>[];
    if (entries.isEmpty) {
      return Center(child: Text(l10n.t('rootfsTransferEmpty')));
    }
    return ListView.separated(
      itemCount: entries.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final entry = entries[index];
        return ListTile(
          leading: Icon(
            entry.isDirectory
                ? Icons.folder_outlined
                : Icons.insert_drive_file_outlined,
          ),
          title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: entry.isDirectory
              ? null
              : Text(RootfsFileTransferService.formatBytes(entry.size)),
          trailing: PopupMenuButton<String>(
            enabled: !_busy,
            tooltip: l10n.t('commonManage'),
            onSelected: (action) {
              switch (action) {
                case 'export':
                  _exportEntry(entry);
                  break;
                case 'copy':
                  _copyOrMove(entry, move: false);
                  break;
                case 'move':
                  _copyOrMove(entry, move: true);
                  break;
                case 'delete':
                  _deleteEntry(entry);
                  break;
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'export',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    entry.isDirectory
                        ? Icons.archive_outlined
                        : Icons.download_rounded,
                  ),
                  title: Text(
                    entry.isDirectory
                        ? l10n.t('rootfsTransferExportFolder')
                        : l10n.t('rootfsTransferExportFile'),
                  ),
                ),
              ),
              PopupMenuItem(
                value: 'copy',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.copy_all_outlined),
                  title: Text(l10n.t('rootfsTransferCopy')),
                ),
              ),
              PopupMenuItem(
                value: 'move',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.drive_file_move_outlined),
                  title: Text(l10n.t('rootfsTransferMove')),
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.delete_outline,
                    color: theme.colorScheme.error,
                  ),
                  title: Text(
                    l10n.t('rootfsTransferDelete'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ),
            ],
          ),
          onTap: _busy
              ? null
              : () {
                  if (entry.isDirectory) {
                    _loadDirectory(entry.guestPath);
                  } else {
                    _exportEntry(entry);
                  }
                },
        );
      },
    );
  }
}
