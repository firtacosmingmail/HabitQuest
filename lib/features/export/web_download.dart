/// `downloadFile(name, mimeType, bytes)`: a browser download on the web,
/// unsupported elsewhere.
library;

export 'web_download_stub.dart'
    if (dart.library.js_interop) 'web_download_web.dart';
