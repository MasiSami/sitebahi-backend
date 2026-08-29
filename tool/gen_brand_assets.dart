/// Paints every platform's icon file from `lib/core/brand.dart`.
///
/// Run it by hand after changing the logo:
///
///     flutter test tool/gen_brand_assets.dart
///
/// It lives outside `test/` on purpose, so `flutter test` — which the release
/// scripts run — does not rewrite checked-in binaries on every build. It is a
/// test file only because that is the cheapest way to get a real Flutter engine
/// on the host: `Picture.toImage` needs one, and this way the launcher icons are
/// rasterised by the same code, with the same antialiasing, that draws the logo
/// inside the running app.
///
/// What it writes:
///
///   android/app/src/main/res/mipmap-*/          legacy + adaptive + monochrome
///   android/app/src/main/res/mipmap-anydpi-v26/ the adaptive-icon manifest
///   android/app/src/main/res/drawable-*/        the launch splash logo
///   windows/runner/resources/app_icon.ico       exe + installer icon
///   ios/…/AppIcon.appiconset/*.png              every size in its Contents.json
///   macos/…/AppIcon.appiconset/*.png            ditto
///   assets/brand/*.png                          for the README and the docs
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitebahi/core/brand.dart';

// ---------------------------------------------------------------------------
// rasterising
// ---------------------------------------------------------------------------

Future<ui.Image> _render(int w, int h, void Function(Canvas, Size) draw) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  draw(canvas, Size(w.toDouble(), h.toDouble()));
  return rec.endRecording().toImage(w, h);
}

Future<Uint8List> _png(int w, int h, void Function(Canvas, Size) draw) async {
  final img = await _render(w, h, draw);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return data!.buffer.asUint8List();
}

void _write(String path, List<int> bytes) {
  final f = File(path);
  f.parent.createSync(recursive: true);
  f.writeAsBytesSync(bytes);
  // ignore: avoid_print
  print('  ${bytes.length.toString().padLeft(8)}  $path');
}

Future<void> _writePng(String path, int w, int h, void Function(Canvas, Size) draw) async =>
    _write(path, await _png(w, h, draw));

// ---------------------------------------------------------------------------
// the three faces of the logo
// ---------------------------------------------------------------------------

/// A launcher icon: orange plate, white monogram.
void Function(Canvas, Size) _icon({double radius = .22, double inset = .15}) =>
    (c, s) => paintSbAppIcon(c, s, radiusFactor: radius, inset: inset);

/// Android's adaptive foreground: the monogram alone, on transparency, sized
/// into the 66-of-108dp safe zone the system promises not to crop.
void Function(Canvas, Size) _foreground({Color mark = Colors.white}) =>
    (c, s) => paintSbAppIcon(c, s, plate: false, inset: .195, mark: mark);

/// Android's adaptive background: the orange plate, full bleed and square,
/// because the launcher masks its own outline. Drawing the mark in a fully
/// transparent colour is what leaves the plate on its own.
void Function(Canvas, Size) _plate() =>
    (c, s) => paintSbAppIcon(c, s, radiusFactor: 0, mark: const Color(0x00000000));

/// The bare mark in brand orange, for the splash and the docs.
void Function(Canvas, Size) _mark() => (c, s) => paintSbMark(c, s);

// ---------------------------------------------------------------------------
// Windows .ico
// ---------------------------------------------------------------------------

/// Builds a multi-resolution .ico.
///
/// Sizes up to 48 px go in as uncompressed 32-bit DIBs and the larger ones as
/// PNG, which is what Windows itself ships and what every shell since Vista
/// reads. Doing it by hand avoids adding an image library to the app's
/// dependencies for a file that changes about once a year.
Future<Uint8List> _ico(List<int> sizes, void Function(Canvas, Size) draw) async {
  final entries = <({int size, Uint8List bytes, bool png})>[];
  for (final s in sizes) {
    if (s >= 64) {
      entries.add((size: s, bytes: await _png(s, s, draw), png: true));
    } else {
      entries.add((size: s, bytes: await _dib(s, draw), png: false));
    }
  }

  const headerLen = 6;
  const entryLen = 16;
  var offset = headerLen + entryLen * entries.length;

  final out = BytesBuilder();
  final dir = ByteData(headerLen);
  dir.setUint16(0, 0, Endian.little); // reserved
  dir.setUint16(2, 1, Endian.little); // 1 = icon
  dir.setUint16(4, entries.length, Endian.little);
  out.add(dir.buffer.asUint8List());

  for (final e in entries) {
    final d = ByteData(entryLen);
    d.setUint8(0, e.size >= 256 ? 0 : e.size); // 0 means 256
    d.setUint8(1, e.size >= 256 ? 0 : e.size);
    d.setUint8(2, 0); // palette size
    d.setUint8(3, 0); // reserved
    d.setUint16(4, 1, Endian.little); // planes
    d.setUint16(6, 32, Endian.little); // bpp
    d.setUint32(8, e.bytes.length, Endian.little);
    d.setUint32(12, offset, Endian.little);
    out.add(d.buffer.asUint8List());
    offset += e.bytes.length;
  }
  for (final e in entries) {
    out.add(e.bytes);
  }
  return out.toBytes();
}

/// One 32-bit bottom-up DIB, as an .ico entry wants it: a BITMAPINFOHEADER
/// claiming double the height, the BGRA rows, then an all-zero AND mask (the
/// alpha channel is what actually masks a 32-bit icon).
Future<Uint8List> _dib(int size, void Function(Canvas, Size) draw) async {
  final img = await _render(size, size, draw);
  final raw = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  img.dispose();

  const headerLen = 40;
  final maskStride = ((size + 31) ~/ 32) * 4; // 1bpp, rows padded to 4 bytes
  final out = Uint8List(headerLen + size * size * 4 + maskStride * size);
  final bd = ByteData.view(out.buffer);

  bd.setUint32(0, headerLen, Endian.little);
  bd.setInt32(4, size, Endian.little);
  bd.setInt32(8, size * 2, Endian.little); // image + mask
  bd.setUint16(12, 1, Endian.little); // planes
  bd.setUint16(14, 32, Endian.little); // bpp
  bd.setUint32(16, 0, Endian.little); // BI_RGB
  bd.setUint32(20, size * size * 4, Endian.little);

  var w = headerLen;
  for (var y = size - 1; y >= 0; y--) {
    for (var x = 0; x < size; x++) {
      final i = (y * size + x) * 4;
      final a = raw[i + 3];
      // Flutter hands back premultiplied alpha; .ico wants it straight.
      int un(int c) => a == 0 || a == 255 ? c : (c * 255 / a).round().clamp(0, 255);
      out[w++] = un(raw[i + 2]); // B
      out[w++] = un(raw[i + 1]); // G
      out[w++] = un(raw[i]); // R
      out[w++] = a;
    }
  }
  return out;
}

// ---------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('generate brand assets', () async {
    final root = Directory.current.path.replaceAll('\\', '/');
    // ignore: avoid_print
    print('SITEBAHI brand assets → $root');

    // ---- Android ---------------------------------------------------------
    // mdpi is the 1x baseline; a launcher icon is 48dp, an adaptive layer 108.
    const dpi = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};
    for (final e in dpi.entries) {
      final res = '$root/android/app/src/main/res';
      final legacy = (48 * e.value).round();
      final layer = (108 * e.value).round();
      await _writePng('$res/mipmap-${e.key}/ic_launcher.png', legacy, legacy, _icon());
      await _writePng('$res/mipmap-${e.key}/ic_launcher_round.png', legacy, legacy, _icon(radius: .5));
      await _writePng('$res/mipmap-${e.key}/ic_launcher_background.png', layer, layer, _plate());
      await _writePng('$res/mipmap-${e.key}/ic_launcher_foreground.png', layer, layer, _foreground());
      // Themed icons (Android 13+) are tinted by the system, so the shape is
      // all that matters — but it must survive being drawn in one flat colour,
      // which the cut-out mullions do.
      await _writePng('$res/mipmap-${e.key}/ic_launcher_monochrome.png', layer, layer, _foreground());
      // The launch window, before the engine has a frame to show.
      final splash = (160 * e.value).round();
      await _writePng('$res/drawable-${e.key}/splash_logo.png', splash, (splash * 100 / 128).round(), _mark());
    }

    // ---- Windows ---------------------------------------------------------
    // 256 is what Explorer's large-icon view uses; 16 is the title bar and the
    // taskbar's small mode. Everything between is a real size Windows asks for.
    _write(
      '$root/windows/runner/resources/app_icon.ico',
      await _ico(const [16, 20, 24, 32, 40, 48, 64, 96, 128, 256], _icon(radius: .18)),
    );

    // ---- iOS + macOS -----------------------------------------------------
    // Both are driven by the Contents.json already in the repo, so the asset
    // catalogue and the files on disk cannot disagree.
    await _fromAssetCatalogue(
      '$root/ios/Runner/Assets.xcassets/AppIcon.appiconset',
      // iOS masks its own corners and refuses transparency, so: square, opaque,
      // full bleed.
      (c, s) => paintSbAppIcon(c, s, radiusFactor: 0, inset: .13),
    );
    await _fromAssetCatalogue(
      '$root/macos/Runner/Assets.xcassets/AppIcon.appiconset',
      // macOS icons sit in a rounded square with air around it, unlike iOS.
      (c, s) {
        final pad = s.width * .095;
        c.save();
        c.translate(pad, pad);
        paintSbAppIcon(c, Size(s.width - pad * 2, s.height - pad * 2), radiusFactor: .225, inset: .14);
        c.restore();
      },
    );

    // ---- docs ------------------------------------------------------------
    await _writePng('$root/assets/brand/icon-1024.png', 1024, 1024, _icon(radius: .22));
    await _writePng('$root/assets/brand/icon-512.png', 512, 512, _icon(radius: .22));
    await _writePng('$root/assets/brand/mark-orange.png', 1024, 800, _mark());
    await _writePng('$root/assets/brand/mark-white.png', 1024, 800,
        (c, s) => paintSbMark(c, s, color: Colors.white));

    // ---- proof sheet -----------------------------------------------------
    // One image showing the mark on both themes at the sizes that actually
    // matter, so a change can be judged without installing anything.
    _write('$root/build/brand_proof.png', await _png(880, 460, _proofSheet));
  });
}

/// Reads an Xcode asset catalogue's Contents.json and writes every image it
/// declares, at size × scale pixels.
Future<void> _fromAssetCatalogue(String dir, void Function(Canvas, Size) draw) async {
  final manifest = File('$dir/Contents.json');
  if (!manifest.existsSync()) {
    // ignore: avoid_print
    print('  (skipped $dir — no Contents.json)');
    return;
  }
  final json = jsonDecode(manifest.readAsStringSync()) as Map<String, dynamic>;
  final images = (json['images'] as List).cast<Map<String, dynamic>>();
  final done = <String>{};
  for (final img in images) {
    final name = img['filename'] as String?;
    if (name == null || !done.add(name)) continue;
    final pt = double.parse((img['size'] as String).split('x').first);
    final scale = double.parse((img['scale'] as String).replaceAll('x', ''));
    final px = (pt * scale).round();
    await _writePng('$dir/$name', px, px, draw);
  }
}

/// The contact sheet: light row, dark row, icon and bare mark at 1x sizes.
void _proofSheet(Canvas c, Size s) {
  const light = Color(0xFFFFFFFF);
  const dark = Color(0xFF111111);
  final half = s.height / 2;

  c.drawRect(Rect.fromLTWH(0, 0, s.width, half), Paint()..color = light);
  c.drawRect(Rect.fromLTWH(0, half, s.width, half), Paint()..color = dark);

  void row(double top, Color markColor) {
    // the icon, at the sizes a launcher and a taskbar really use
    var x = 40.0;
    for (final size in [128.0, 64.0, 48.0, 32.0, 16.0]) {
      c.save();
      c.translate(x, top + (128 - size) / 2);
      paintSbAppIcon(c, Size.square(size), radiusFactor: .22);
      c.restore();
      x += size + 26;
    }
    // and the bare mark, which is what the app itself draws
    c.save();
    c.translate(x + 20, top + 30);
    paintSbMark(c, const Size(210, 170), color: markColor);
    c.restore();
  }

  row(half / 2 - 64, const Color(0xFFF97316));
  row(half + half / 2 - 64, const Color(0xFFF97316));
}
