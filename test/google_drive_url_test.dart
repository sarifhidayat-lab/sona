import 'package:flutter_test/flutter_test.dart';
import 'package:sona/providers/google_drive_provider.dart';

void main() {
  test('extracts Google Drive file IDs from supported URL formats', () {
    expect(
      GoogleDriveProvider.extractFileId(
        'https://drive.google.com/file/d/1AbCDefGhIjKlMnOpQr/view?usp=sharing',
      ),
      '1AbCDefGhIjKlMnOpQr',
    );
    expect(
      GoogleDriveProvider.extractFileId(
        'https://drive.google.com/open?id=1XyZ_9876543210abc',
      ),
      '1XyZ_9876543210abc',
    );
  });

  test('extracts Google Drive folder IDs', () {
    expect(
      GoogleDriveProvider.extractFolderId(
        'https://drive.google.com/drive/folders/1FolderIdExample12345?usp=sharing',
      ),
      '1FolderIdExample12345',
    );
  });
}
