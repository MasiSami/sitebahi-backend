/// Filing a photo: what happens between the picker closing and the strip showing
/// a thumbnail.
///
/// This is the half of the photo feature the widget tests cannot reach. The three
/// routes — camera, gallery, this device — all end in the same copy-and-record
/// step, so it is worth holding directly: the file has to be copied into the
/// app's own folder (a photo left in a temp directory or a camera cache is gone
/// the next time the OS tidies up), the row has to point at the copy, and the
/// day has to be able to find it.
///
/// The camera route gets its own test because it is the only one that deletes its
/// source: the phone's camera app and the PC's webcam both hand over a temp file
/// that nobody else will ever clean up.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sitebahi/core/models.dart';
import 'package:sitebahi/data/master_repo.dart';
import 'package:sitebahi/data/site_repo.dart';
import 'package:sitebahi/services/attachments.dart';

import 'helpers.dart';

const _sites = SiteRepo();
const _days = DayRepo();
const _docs = DocumentRepo();

/// A small file standing in for a camera shot. The bytes are not a real JPEG —
/// nothing in this path decodes the image, it copies it — but the extension is,
/// because that is what decides the stored file's name and what
/// [Attachments.looksLikeImage] reads.
File fakeShot(Directory dir, {String name = 'IMG_0042.jpg', int bytes = 2048}) {
  final f = File(p.join(dir.path, name));
  f.writeAsBytesSync(List<int>.filled(bytes, 7));
  return f;
}

void main() {
  useInMemoryDb();
  final filesRoot = useTempFilesDir();

  late Directory temp;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('sitebahi_shots_');
  });
  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Future<Site> makeSite() =>
      _sites.create(Site(id: '', name: 'Sharma Residency', createdAt: 0, updatedAt: 0));

  group('a captured photo', () {
    test('is copied into the app folder and the temp shot is cleaned up', () async {
      final site = await makeSite();
      final shot = fakeShot(temp);

      final saved = await Attachments.saveCapture(shot.path, siteId: site.id);

      expect(saved, isNotNull);
      expect(File(saved!.filePath).existsSync(), isTrue, reason: 'the copy is what the app shows');
      expect(shot.existsSync(), isFalse, reason: 'the camera temp file is ours to remove');
      expect(p.isWithin(filesRoot.path, saved.filePath), isTrue,
          reason: 'a photo outside the app folder is not in the backup');
      expect(saved.sizeBytes, 2048);
      expect(p.extension(saved.filePath), '.jpg');
      expect(Attachments.looksLikeImage(saved.filePath), isTrue);
    });

    test('is filed under its own site, so two sites never share a folder', () async {
      final a = await makeSite();
      final b = await _sites.create(Site(id: '', name: 'Riverfront', createdAt: 0, updatedAt: 0));

      final one = await Attachments.saveCapture(fakeShot(temp, name: 'a.jpg').path, siteId: a.id);
      final two = await Attachments.saveCapture(fakeShot(temp, name: 'b.jpg').path, siteId: b.id);

      expect(p.basename(File(one!.filePath).parent.path), a.id);
      expect(p.basename(File(two!.filePath).parent.path), b.id);
    });

    test('belongs to the day it was taken on and shows in that day only', () async {
      final site = await makeSite();
      final d1 = await _days.addDay(site.id, dateKey: DateTime(2026, 8, 20).millisecondsSinceEpoch);
      final d2 = await _days.addDay(site.id, dateKey: DateTime(2026, 8, 21).millisecondsSinceEpoch);

      await Attachments.saveCapture(
        fakeShot(temp, name: 'slab.jpg').path,
        siteId: site.id,
        siteDayId: d1.id,
        tag: 'day-1',
      );

      final onD1 = await _docs.list(siteDayId: d1.id);
      final onD2 = await _docs.list(siteDayId: d2.id);
      expect(onD1.length, 1);
      expect(onD1.single.tag, 'day-1');
      expect(onD2, isEmpty);

      // The site-wide vault sees it too — a day photo is not hidden from the site.
      expect((await _docs.list(siteId: site.id)).length, 1);
    });

    test('keeps the original name when none was given, and takes one when it was', () async {
      final site = await makeSite();
      final auto = await Attachments.saveCapture(fakeShot(temp, name: 'IMG_9001.jpg').path, siteId: site.id);
      final named = await Attachments.saveCapture(
        fakeShot(temp, name: 'IMG_9002.jpg').path,
        siteId: site.id,
        title: 'Slab pour, east side',
      );

      expect(auto!.title, 'IMG_9001');
      expect(named!.title, 'Slab pour, east side');
    });

    test('a shot that vanished before it could be filed is not recorded', () async {
      // The webcam wrote to a temp folder the OS then emptied. Nothing to file,
      // and no half-written row: the strip must not show a broken tile.
      final site = await makeSite();
      final gone = p.join(temp.path, 'never-existed.jpg');

      expect(await Attachments.saveCapture(gone, siteId: site.id), isNull);
      expect(await _docs.list(siteId: site.id), isEmpty);
    });

    test('two shots taken in the same second do not overwrite each other', () async {
      // Stored names come from a fresh id, not from the source name, which is why
      // two files called IMG_0042.jpg can both be kept.
      final site = await makeSite();
      final first = await Attachments.saveCapture(fakeShot(temp).path, siteId: site.id);
      final second = await Attachments.saveCapture(fakeShot(temp).path, siteId: site.id);

      expect(first!.filePath, isNot(second!.filePath));
      expect(File(first.filePath).existsSync(), isTrue);
      expect(File(second.filePath).existsSync(), isTrue);
      expect((await _docs.list(siteId: site.id)).length, 2);
    });
  });

  group('removing one', () {
    test('takes the row and the bytes together', () async {
      final site = await makeSite();
      final saved = (await Attachments.saveCapture(fakeShot(temp).path, siteId: site.id))!;
      final onDisk = File(saved.filePath);
      expect(onDisk.existsSync(), isTrue);

      await Attachments.remove(saved);

      expect(onDisk.existsSync(), isFalse, reason: 'leaving orphan bytes on a phone is unkind');
      expect(await _docs.list(siteId: site.id), isEmpty);
    });
  });

  group('how much space it is using', () {
    test('adds up only the site asked about', () async {
      final a = await makeSite();
      final b = await _sites.create(Site(id: '', name: 'Riverfront', createdAt: 0, updatedAt: 0));
      await Attachments.saveCapture(fakeShot(temp, name: 'a.jpg', bytes: 1000).path, siteId: a.id);
      await Attachments.saveCapture(fakeShot(temp, name: 'b.jpg', bytes: 500).path, siteId: a.id);
      await Attachments.saveCapture(fakeShot(temp, name: 'c.jpg', bytes: 4000).path, siteId: b.id);

      expect(await Attachments.usedBytes(a.id), 1500);
      expect(await Attachments.usedBytes(b.id), 4000);
    });
  });

  group('which platform drives the camera', () {
    test('a PC is not sent to a phone camera app', () {
      // The desktop route exists because `systemCamera` is false here; if this
      // ever flipped on Windows the sheet would open a picker that cannot work.
      expect(Attachments.systemCamera, isFalse);
    });
  });
}
