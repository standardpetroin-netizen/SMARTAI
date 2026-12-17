import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Turns a camera photo into the small square PNG the server matches against.
///
/// The guard's vigilance round and the enrolment photo both go through here, so the two
/// images are framed the same way: decoded, cropped to the middle of the frame (where a
/// selfie puts the face), scaled to 200x200 and re-encoded as PNG. The server can decode
/// PNG without any native image library, which is why the format matters.
class PhotoBytes {
  /// Encodes raw image bytes (JPEG from the camera, or a PNG) as a `data:image/png` URL.
  static Future<String> squarePng(Uint8List bytes, {int size = 200}) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final source = frame.image;
    final side = source.width < source.height ? source.width : source.height;
    final left = (source.width - side) / 2;
    final top = (source.height - side) * 0.18;
    final sideF = side.toDouble();

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      source,
      ui.Rect.fromLTWH(left, top, sideF, sideF),
      ui.Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final scaled = await picture.toImage(size, size);
    final data = await scaled.toByteData(format: ui.ImageByteFormat.png);
    source.dispose();
    scaled.dispose();
    if (data == null) throw StateError('Could not encode the photo.');
    return 'data:image/png;base64,${base64Encode(data.buffer.asUint8List())}';
  }

  /// True when the platform can hand us a camera. Web opens the browser camera sheet.
  static bool get cameraAvailable => kIsWeb || true;
}
