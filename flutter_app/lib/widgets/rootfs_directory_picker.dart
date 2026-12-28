import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/rootfs_file_transfer_service.dart';

Future<String?> pickRootfsDirectory(
  BuildContext context, {
  required String initialPath,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SizedBox(
      height: MediaQuery.of(sheetContext).size.height * 0.72,
      child: RootfsDirectoryPickerSheet(initialPath: initialPath),
    ),
  );
}

class RootfsDirectoryPickerSheet extends StatefulWidget {
  const RootfsDirectoryPickerSheet({super.key, required this.initialPath});

  final String initialPath;

  @override
  State<RootfsDirectoryPickerSheet> createState() =>
      _RootfsDirectoryPickerSheetState();
}

class _RootfsDirectoryPickerSheetState
    extends State<RootfsDirectoryPickerSheet> {
  final _service = const RootfsFileTransferService();
  late String _path = RootfsFileTransferService.normalizeGuestPath(
    widget.initialPath,
  );
  RootfsDirectoryListing? _listing;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(_path);
  }

  Future<void> _load(String path) async {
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
        _path = listing.guestPath;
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final canGoUp = RootfsFileTransferService.parentGuestPath(_path) != _path;

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.t('rootfsTransferPickTargetDir'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  onPressed: _loading || _error != null
                      ? null
                      : () => Navigator.of(context).pop(_path),
                  child: Text(l10n.t('rootfsTransferSelectHere')),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 12, 4),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: l10n.t('rootfsTransferUp'),
                  onPressed: _loading || !canGoUp
                      ? null
                      : () => _load(
                            RootfsFileTransferService.parentGuestPath(_path),
                          ),
                ),
                Expanded(
                  child: Text(
                    _path,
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
          const Divider(height: 1),
          Expanded(child: _buildBody(l10n)),
        ],
      ),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.t('rootfsTransferLoadFailed', {'error': _error!}),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final directories = (_listing?.entries ?? const <RootfsEntry>[])
        .where((entry) => entry.isDirectory)
        .toList(growable: false);
    if (directories.isEmpty) {
      return Center(child: Text(l10n.t('rootfsTransferEmpty')));
    }
    return ListView.separated(
      itemCount: directories.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final directory = directories[index];
        return ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: Text(
            directory.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _load(directory.guestPath),
        );
      },
    );
  }
}
