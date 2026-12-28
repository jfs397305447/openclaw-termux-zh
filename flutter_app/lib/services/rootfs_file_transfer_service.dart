import 'native_bridge.dart';

class RootfsEntry {
  const RootfsEntry({
    required this.name,
    required this.guestPath,
    required this.isDirectory,
    required this.size,
    this.modifiedMs,
  });

  final String name;
  final String guestPath;
  final bool isDirectory;
  final int size;
  final int? modifiedMs;
}

class RootfsDirectoryListing {
  const RootfsDirectoryListing({
    required this.guestPath,
    required this.entries,
  });

  final String guestPath;
  final List<RootfsEntry> entries;
}

class RootfsExportResult {
  const RootfsExportResult({
    required this.name,
    required this.files,
    this.bytes,
  });

  final String name;
  final int files;
  final int? bytes;
}

class RootfsImportSummary {
  const RootfsImportSummary({
    this.folderName,
    this.archiveName,
    this.importedNames = const [],
    required this.files,
    this.directories = 0,
    this.skipped = 0,
    this.bytes = 0,
  });

  final String? folderName;
  final String? archiveName;
  final List<String> importedNames;
  final int files;
  final int directories;
  final int skipped;
  final int bytes;
}

class RootfsMutationResult {
  const RootfsMutationResult({
    required this.name,
    required this.guestPath,
    this.size = 0,
  });

  final String name;
  final String guestPath;
  final int size;
}

/// Lists, exports and imports files between the guest rootfs tree and the
/// phone storage using Android's Storage Access Framework.
class RootfsFileTransferService {
  const RootfsFileTransferService();

  Future<RootfsDirectoryListing> listDirectory(String guestPath) async {
    final result = await NativeBridge.listRootfsDirectory(guestPath);
    final path =
        _nonEmptyString(result['path']) ?? normalizeGuestPath(guestPath);
    final entries = <RootfsEntry>[];
    final rawEntries = result['entries'];
    if (rawEntries is List) {
      for (final raw in rawEntries) {
        if (raw is! Map) continue;
        final name = raw['name']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        entries.add(
          RootfsEntry(
            name: name,
            guestPath: joinGuestPath(path, name),
            isDirectory: raw['isDir'] == true,
            size: (raw['size'] as num?)?.toInt() ?? 0,
            modifiedMs: (raw['modifiedMs'] as num?)?.toInt(),
          ),
        );
      }
    }
    return RootfsDirectoryListing(guestPath: path, entries: entries);
  }

  Future<RootfsExportResult?> exportFile(RootfsEntry entry) async {
    final result = await NativeBridge.exportRootfsFile(
      guestPath: entry.guestPath,
      suggestedName: entry.name,
    );
    if (result == null) return null;
    return RootfsExportResult(
      name: _nonEmptyString(result['name']) ?? entry.name,
      files: 1,
      bytes: (result['size'] as num?)?.toInt() ?? entry.size,
    );
  }

  Future<RootfsExportResult?> exportFolderZip(RootfsEntry entry) async {
    final suggestedName = entry.name.toLowerCase().endsWith('.zip')
        ? entry.name
        : '${entry.name}.zip';
    final result = await NativeBridge.exportRootfsFolderZip(
      guestPath: entry.guestPath,
      suggestedName: suggestedName,
    );
    if (result == null) return null;
    return RootfsExportResult(
      name: _nonEmptyString(result['name']) ?? suggestedName,
      files: (result['files'] as num?)?.toInt() ?? 0,
      bytes: (result['bytes'] as num?)?.toInt() ?? 0,
    );
  }

  Future<RootfsImportSummary?> importFiles(
    String guestDir, {
    required bool overwrite,
  }) async {
    final result = await NativeBridge.importRootfsFiles(
      guestDir: guestDir,
      overwrite: overwrite,
    );
    if (result == null) return null;
    final names = <String>[];
    final imported = result['imported'];
    if (imported is List) {
      for (final item in imported) {
        if (item is! Map) continue;
        final name = _nonEmptyString(item['name']);
        if (name != null) names.add(name);
      }
    }
    return RootfsImportSummary(
      importedNames: names,
      files: names.isNotEmpty
          ? names.length
          : ((result['count'] as num?)?.toInt() ?? 0),
    );
  }

  Future<RootfsImportSummary?> importFolder(
    String guestDir, {
    required bool overwrite,
  }) async {
    final result = await NativeBridge.importRootfsFolder(
      guestDir: guestDir,
      overwrite: overwrite,
    );
    if (result == null) return null;
    return RootfsImportSummary(
      folderName: _nonEmptyString(result['name']),
      files: (result['files'] as num?)?.toInt() ?? 0,
      directories: (result['directories'] as num?)?.toInt() ?? 0,
      skipped: (result['skipped'] as num?)?.toInt() ?? 0,
      bytes: (result['bytes'] as num?)?.toInt() ?? 0,
    );
  }

  Future<RootfsImportSummary?> importZip(
    String guestDir, {
    required bool overwrite,
  }) async {
    final result = await NativeBridge.importRootfsZip(
      guestDir: guestDir,
      overwrite: overwrite,
    );
    if (result == null) return null;
    return RootfsImportSummary(
      archiveName: _nonEmptyString(result['name']),
      files: (result['files'] as num?)?.toInt() ?? 0,
      directories: (result['directories'] as num?)?.toInt() ?? 0,
      skipped: (result['skipped'] as num?)?.toInt() ?? 0,
      bytes: (result['bytes'] as num?)?.toInt() ?? 0,
    );
  }

  Future<RootfsMutationResult> deletePath(String guestPath) async {
    final result = await NativeBridge.deleteRootfsPath(guestPath);
    return RootfsMutationResult(
      name: _nonEmptyString(result['name']) ?? '',
      guestPath:
          _nonEmptyString(result['path']) ?? normalizeGuestPath(guestPath),
    );
  }

  Future<RootfsMutationResult> movePath(
    String guestPath,
    String targetGuestDir, {
    required bool overwrite,
  }) async {
    final result = await NativeBridge.moveRootfsPath(
      guestPath: guestPath,
      targetGuestDir: targetGuestDir,
      overwrite: overwrite,
    );
    return RootfsMutationResult(
      name: _nonEmptyString(result['name']) ?? '',
      guestPath:
          _nonEmptyString(result['path']) ?? normalizeGuestPath(targetGuestDir),
      size: (result['size'] as num?)?.toInt() ?? 0,
    );
  }

  Future<RootfsMutationResult> copyPath(
    String guestPath,
    String targetGuestDir, {
    required bool overwrite,
  }) async {
    final result = await NativeBridge.copyRootfsPath(
      guestPath: guestPath,
      targetGuestDir: targetGuestDir,
      overwrite: overwrite,
    );
    return RootfsMutationResult(
      name: _nonEmptyString(result['name']) ?? '',
      guestPath:
          _nonEmptyString(result['path']) ?? normalizeGuestPath(targetGuestDir),
      size: (result['size'] as num?)?.toInt() ?? 0,
    );
  }

  static String? _nonEmptyString(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  static String normalizeGuestPath(String path) {
    final normalized = path.trim().replaceAll('\\', '/');
    final segments = normalized
        .split('/')
        .where((segment) => segment.isNotEmpty && segment != '.')
        .toList();
    return '/${segments.join('/')}';
  }

  static String joinGuestPath(String parent, String child) {
    final normalizedParent = normalizeGuestPath(parent);
    final normalizedChild = child.trim().replaceAll('/', '');
    if (normalizedChild.isEmpty) return normalizedParent;
    return normalizedParent == '/'
        ? '/$normalizedChild'
        : '$normalizedParent/$normalizedChild';
  }

  static String parentGuestPath(String path) {
    final normalized = normalizeGuestPath(path);
    if (normalized == '/') return '/';
    final index = normalized.lastIndexOf('/');
    return index <= 0 ? '/' : normalized.substring(0, index);
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) {
      return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} KB';
    }
    final mb = kb / 1024;
    if (mb < 1024) {
      return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
    }
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} GB';
  }
}
