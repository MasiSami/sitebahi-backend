/// In-app camera for a PC.
///
/// On a phone the stock camera app takes the photo — it focuses better, handles
/// the flash, and needs no permission plumbing of ours. A Windows PC has no such
/// app to hand off to, so a webcam has to be driven directly. This page is that:
/// a live preview, a shutter, and a look-before-you-keep step, because a webcam
/// shot at a site office is blurry as often as not.
///
/// Only the Windows implementation of the camera plugin is in the build, so on a
/// Mac or a Linux box this page says so plainly instead of hanging on a preview
/// that will never arrive.
library;

import 'dart:io';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:camera_windows/camera_windows.dart';
import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'widgets.dart';

/// Opens the camera page and returns the path of the photo the user kept, or
/// null if they backed out.
///
/// The file sits in a temp folder; the caller is expected to copy it into the
/// app's own store (that is what `Attachments` does with it).
Future<String?> capturePhotoOnDesktop(BuildContext context, {String title = 'Take a photo'}) =>
    Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (c) => _CameraPage(title: title), fullscreenDialog: true),
    );

/// True where an in-app camera exists at all. A `false` here is not "no camera
/// plugged in" — it is "this platform has no camera support in this build".
bool get desktopCameraSupported => Platform.isWindows;

/// Whether this computer has a camera the app can actually open.
///
/// Cached after the first look: enumerating capture devices takes a moment, and
/// the answer is asked for every time a photo sheet opens.
Future<bool> desktopCameraPresent() async {
  if (!desktopCameraSupported) return false;
  if (_present != null) return _present!;
  try {
    _ensureRegistered();
    _present = (await CameraPlatform.instance.availableCameras()).isNotEmpty;
  } on Object {
    _present = false;
  }
  return _present!;
}

bool? _present;
bool _registered = false;

/// The Windows camera registers itself through the generated plugin registrant.
/// This is a belt-and-braces fallback for the case where it has not: without it
/// `CameraPlatform.instance` is the default method-channel stub, which throws.
void _ensureRegistered() {
  if (_registered || !Platform.isWindows) return;
  _registered = true;
  if (CameraPlatform.instance is! CameraWindows) CameraWindows.registerWith();
}

class _CameraPage extends StatefulWidget {
  final String title;
  const _CameraPage({required this.title});

  @override
  State<_CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<_CameraPage> with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  int _which = 0;
  int? _id;
  Size _preview = const Size(4, 3);

  String? _error;
  bool _busy = true;
  bool _shooting = false;

  /// The shot waiting to be kept or thrown away. Null while the preview is live.
  String? _shot;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    // Fire and forget: the page is going away, and a camera left open holds the
    // webcam light on until the app quits.
    final id = _id;
    _id = null;
    if (id != null) CameraPlatform.instance.dispose(id).ignore();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _ensureRegistered();
      _cameras = await CameraPlatform.instance.availableCameras();
      if (_cameras.isEmpty) {
        setState(() {
          _busy = false;
          _error = 'No camera found on this computer.';
        });
        return;
      }
      await _open(_which.clamp(0, _cameras.length - 1));
    } on CameraException catch (e) {
      setState(() {
        _busy = false;
        _error = _friendly(e);
      });
    } on Object {
      setState(() {
        _busy = false;
        _error = 'The camera could not be opened.';
      });
    }
  }

  /// Camera errors read like driver logs, so they are translated into the two
  /// things that are actually wrong nine times out of ten.
  String _friendly(CameraException e) {
    final m = (e.description ?? '').toLowerCase();
    if (m.contains('in use') || m.contains('busy') || e.code.toLowerCase().contains('inuse')) {
      return 'The camera is being used by another app. Close it and try again.';
    }
    if (m.contains('access') || m.contains('denied') || m.contains('permission')) {
      return 'Windows is blocking camera access. Turn it on in Settings › Privacy › Camera.';
    }
    return 'The camera could not be opened.';
  }

  Future<void> _open(int index) async {
    final old = _id;
    _id = null;
    if (old != null) await CameraPlatform.instance.dispose(old);

    final id = await CameraPlatform.instance.createCameraWithSettings(
      _cameras[index],
      // 720p is plenty for a site record and keeps the JPEG small; audio is off
      // because a still photo has no use for a microphone.
      const MediaSettings(resolutionPreset: ResolutionPreset.high, enableAudio: false),
    );
    // Subscribed before initialize, because the plugin emits the size event
    // during that call and a broadcast stream does not keep it.
    final ready = CameraPlatform.instance.onCameraInitialized(id).first;
    await CameraPlatform.instance.initializeCamera(id);
    final info = await ready;
    if (!mounted) {
      await CameraPlatform.instance.dispose(id);
      return;
    }
    setState(() {
      _id = id;
      _which = index;
      _preview = Size(info.previewWidth, info.previewHeight);
      _busy = false;
      _error = null;
    });
  }

  Future<void> _shoot() async {
    final id = _id;
    if (id == null || _shooting) return;
    setState(() => _shooting = true);
    try {
      final file = await CameraPlatform.instance.takePicture(id);
      if (!mounted) return;
      setState(() {
        _shot = file.path;
        _shooting = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _shooting = false);
      showSnack(context, 'The photo could not be taken. Try again.', error: true);
    }
  }

  Future<void> _retake() async {
    final old = _shot;
    setState(() => _shot = null);
    // The rejected shot is in a temp folder, but tidying up after ourselves keeps
    // a long session from filling the disk with discarded frames.
    if (old != null) {
      try {
        await File(old).delete();
      } on Object {
        // Not worth reporting: it is a temp file either way.
      }
    }
  }

  Future<void> _switch() async {
    if (_cameras.length < 2) return;
    setState(() => _busy = true);
    try {
      await _open((_which + 1) % _cameras.length);
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'That camera could not be opened.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final shot = _shot;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        // The app-wide bar style carries a dark title colour, and a theme title
        // style beats `foregroundColor`, so on this black bar the title would be
        // black on black. Recolour it and keep the font.
        titleTextStyle: Theme.of(context).appBarTheme.titleTextStyle?.copyWith(color: Colors.white),
        title: Text(shot == null ? widget.title : 'Keep this photo?'),
        actions: [
          if (shot == null && _cameras.length > 1)
            IconButton(
              tooltip: 'Another camera',
              style: Tint.iconAction(context),
              onPressed: _busy ? null : _switch,
              icon: const Icon(Icons.cameraswitch_outlined),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: Center(child: _stage(shot))),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: shot == null ? _liveControls() : _keepControls(shot),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stage(String? shot) {
    if (shot != null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Image.file(File(shot), fit: BoxFit.contain),
      );
    }
    if (_error != null) return _Trouble(message: _error!, onRetry: _start);
    if (_busy || _id == null) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: Colors.white),
          SizedBox(height: 14),
          Text('Starting the camera…', style: TextStyle(color: Colors.white70, fontSize: 13)),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.all(12),
      child: AspectRatio(
        aspectRatio: _preview.height == 0 ? 4 / 3 : _preview.width / _preview.height,
        child: CameraPlatform.instance.buildPreview(_id!),
      ),
    );
  }

  Widget _liveControls() => Row(
        children: [
          Expanded(
            child: TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
            ),
          ),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              onPressed: _id == null || _shooting ? null : _shoot,
              icon: const Icon(Icons.camera_alt_rounded, size: 20),
              label: Text(_shooting ? 'Taking…' : 'Take photo'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColor.primaryDeep,
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ),
          const Expanded(child: SizedBox()),
        ],
      );

  Widget _keepControls(String shot) => Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _retake,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retake'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white38),
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ),
          Gap.m,
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              onPressed: () => Navigator.pop(context, shot),
              icon: const Icon(Icons.check_rounded, size: 20),
              label: const Text('Use this photo'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColor.primaryDeep,
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ),
        ],
      );
}

class _Trouble extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _Trouble({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off_outlined, size: 40, color: Colors.white38),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Look again'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white38),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'You can still add a photo from a folder on this PC.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ],
        ),
      );
}
