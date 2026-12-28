import 'package:flutter_test/flutter_test.dart';
import 'package:openclaw/services/rootfs_file_transfer_service.dart';

void main() {
  test('normalizes and joins guest paths', () {
    expect(
      RootfsFileTransferService.normalizeGuestPath('/root/.openclaw/'),
      '/root/.openclaw',
    );
    expect(RootfsFileTransferService.normalizeGuestPath('//a/./b'), '/a/b');
    expect(
        RootfsFileTransferService.normalizeGuestPath(
          '',
        ),
        '/');
    expect(
      RootfsFileTransferService.joinGuestPath('/root/.openclaw', 'workspace'),
      '/root/.openclaw/workspace',
    );
    expect(RootfsFileTransferService.joinGuestPath('/', 'root'), '/root');
  });

  test('resolves parent guest paths', () {
    expect(
      RootfsFileTransferService.parentGuestPath('/root/.openclaw/workspace'),
      '/root/.openclaw',
    );
    expect(RootfsFileTransferService.parentGuestPath('/root'), '/');
    expect(RootfsFileTransferService.parentGuestPath('/'), '/');
  });

  test('formats byte sizes', () {
    expect(RootfsFileTransferService.formatBytes(0), '0 B');
    expect(RootfsFileTransferService.formatBytes(512), '512 B');
    expect(RootfsFileTransferService.formatBytes(2048), '2.0 KB');
    expect(RootfsFileTransferService.formatBytes(5 * 1024 * 1024), '5.0 MB');
    expect(RootfsFileTransferService.formatBytes(2 * 1024 * 1024 * 1024),
        '2.00 GB');
  });
}
