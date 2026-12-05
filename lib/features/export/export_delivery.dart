import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:share_plus/share_plus.dart';

import 'web_download.dart';

/// One file to hand to the user.
class ExportFile {
  final String name;
  final String mimeType;
  final Uint8List bytes;

  const ExportFile(this.name, this.mimeType, this.bytes);

  factory ExportFile.text(String name, String mimeType, String text) =>
      ExportFile(name, mimeType, Uint8List.fromList(utf8.encode(text)));
}

/// How the export files reach the user. Tests use a fake.
abstract interface class ExportDelivery {
  /// Hands [files] over. [origin] is the button's rect in global
  /// coordinates (the iPad share popover anchors to it).
  Future<void> deliver(List<ExportFile> files, {Rect? origin});
}

/// Mobile (and desktop): the system share sheet, both files in one share.
/// share_plus writes the bytes to a temporary file first.
class ShareSheetDelivery implements ExportDelivery {
  const ShareSheetDelivery();

  @override
  Future<void> deliver(List<ExportFile> files, {Rect? origin}) async {
    await SharePlus.instance.share(
      ShareParams(
        subject: 'My Perseveo plan',
        files: [
          for (final f in files)
            XFile.fromData(f.bytes, mimeType: f.mimeType, name: f.name),
        ],
        fileNameOverrides: [for (final f in files) f.name],
        sharePositionOrigin: origin,
      ),
    );
  }
}

/// Web: one browser download per file.
class BrowserDownloadDelivery implements ExportDelivery {
  const BrowserDownloadDelivery();

  @override
  Future<void> deliver(List<ExportFile> files, {Rect? origin}) async {
    for (final f in files) {
      downloadFile(f.name, f.mimeType, f.bytes);
    }
  }
}
