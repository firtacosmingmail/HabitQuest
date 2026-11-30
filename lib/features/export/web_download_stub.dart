import 'dart:typed_data';

/// Not on the web: there is no browser to download into.
void downloadFile(String name, String mimeType, Uint8List bytes) =>
    throw UnsupportedError('File downloads are only available on the web');
