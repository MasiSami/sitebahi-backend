/// Where a photo comes from: the camera, the gallery, or a folder on the device.
///
/// Three routes, the same three everywhere. A phone has a camera app and a photo
/// gallery, and files besides — a drawing sent on WhatsApp sits in Downloads, not
/// in the gallery. A PC has none of those as separate things, so there the camera
/// is the in-app one from [capturePhotoOnDesktop] and the two file routes differ
/// only in where the dialog opens: Pictures, or wherever you were last.
///
/// Both the day photo strip and the documents vault ask through here, so the two
/// screens cannot drift apart on what a user is offered.
library;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../services/attachments.dart';
import 'camera_sheet.dart';
import 'widgets.dart';

enum PhotoSource {
  /// The camera app on a phone, the in-app preview on a PC.
  camera,

  /// The OS photo gallery on a phone; an image dialog opening in Pictures on a PC.
  gallery,

  /// Image files from anywhere — a folder, a pen drive, a download.
  device,

  /// Any file at all, not only an image. Offered where documents are filed.
  files,
}

/// Asks where the photo should come from. Returns null if the user backed out.
///
/// The camera line is left out when there is nothing to open — no webcam on the
/// PC — rather than shown and then failing. Finding that out means asking the
/// plugin, so the question is given two seconds: a wedged camera driver must not
/// be able to hold the whole sheet shut, and the two upload routes below work
/// whether or not a camera exists.
Future<PhotoSource?> askPhotoSource(
  BuildContext context, {
  required String title,
  bool includeFiles = false,
}) async {
  final camera = Attachments.systemCamera ||
      await desktopCameraPresent().timeout(const Duration(seconds: 2), onTimeout: () => false);
  if (!context.mounted) return null;

  final onPhone = Attachments.systemCamera;
  return showActionSheet<PhotoSource>(
    context,
    title: title,
    actions: [
      if (camera)
        SheetAction(
          icon: Icons.photo_camera_outlined,
          label: 'Take a photo',
          note: onPhone ? 'Uses the camera' : 'Uses the camera on this PC',
          value: PhotoSource.camera,
        ),
      SheetAction(
        icon: Icons.photo_library_outlined,
        label: 'Upload from gallery',
        note: onPhone ? 'Several at once' : 'Opens your Pictures folder',
        value: PhotoSource.gallery,
      ),
      SheetAction(
        icon: Icons.folder_open_outlined,
        label: 'Upload from this device',
        note: onPhone ? 'Downloads, WhatsApp, anywhere' : 'Any folder or pen drive',
        value: PhotoSource.device,
      ),
      if (includeFiles)
        const SheetAction(
          icon: Icons.attach_file_rounded,
          label: 'Upload a file',
          note: 'A bill, a drawing, a PDF',
          value: PhotoSource.files,
        ),
    ],
  );
}

/// Runs the chosen route and files whatever came back.
///
/// Returns an empty list when the user cancelled the picker, which is the common
/// case and not an error. Throws only if the file could not be stored, and the
/// caller turns that into a sentence.
Future<List<DocumentFile>> runPhotoSource(
  BuildContext context,
  PhotoSource source, {
  required String siteId,
  String? siteDayId,
  String type = DocType.photo,
  String? tag,
}) async {
  switch (source) {
    case PhotoSource.camera:
      if (Attachments.systemCamera) {
        final one = await Attachments.takePhoto(
          siteId: siteId,
          siteDayId: siteDayId,
          fromCamera: true,
          type: type,
          tag: tag,
        );
        return one == null ? const [] : [one];
      }
      final path = await capturePhotoOnDesktop(context);
      if (path == null) return const [];
      final saved = await Attachments.saveCapture(
        path,
        siteId: siteId,
        siteDayId: siteDayId,
        type: type,
        tag: tag,
      );
      return saved == null ? const [] : [saved];

    case PhotoSource.gallery:
      return Attachments.pickPhotos(siteId: siteId, siteDayId: siteDayId, type: type, tag: tag);

    case PhotoSource.device:
      return Attachments.pickImageFiles(siteId: siteId, siteDayId: siteDayId, type: type, tag: tag);

    case PhotoSource.files:
      return Attachments.pickFiles(siteId: siteId, siteDayId: siteDayId, type: type, tag: tag);
  }
}
