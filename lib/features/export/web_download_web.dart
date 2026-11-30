import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Saves [bytes] as [name] through a temporary object URL and a hidden
/// `<a download>` click.
void downloadFile(String name, String mimeType, Uint8List bytes) {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..style.display = 'none';
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  // Some browsers read the URL after click() returns: free it a bit later.
  Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}
