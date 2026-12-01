import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/sharing/domain/zboard_package.dart';
import 'package:zeroboard/features/sharing/domain/zboard_service.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';

import 'sync_test.dart' show FakeLocal;

class _Imports implements ProjectImportStore {
  final List<ZboardPackage> received = [];

  @override
  Future<String> importProject(ZboardPackage package) async {
    received.add(package);
    return package.envelope.title;
  }
}

SyncEnvelope _envelope(List<int> image) => SyncEnvelope(
      id: 'a',
      title: 'Mi tarea',
      type: 'document',
      createdAt: 1,
      updatedAt: 2,
      content: '{"x":1}',
      contentSchemaVersion: 1,
      assets: [
        EnvelopeAsset(
          id: 'img',
          mimeType: 'image/png',
          checksum: sha256.convert(image).toString(),
          sizeBytes: image.length,
          extension: 'png',
        ),
      ],
    );

void main() {
  const image = [1, 2, 3, 4, 5];

  test('a package round-trips with its images', () {
    final bytes = ZboardPackage(envelope: _envelope(image), assets: {'img': image}).encode();
    final back = (ZboardPackage.decode(bytes) as Ok<ZboardPackage>).value;
    expect(back.envelope.title, 'Mi tarea');
    expect(back.envelope.content, '{"x":1}');
    expect(back.assets['img'], image);
  });

  test('a corrupt image, random bytes and a newer layout are refused', () {
    final tampered = ZboardPackage(envelope: _envelope(image), assets: {'img': [9, 9, 9]}).encode();
    expect((ZboardPackage.decode(tampered) as Err<ZboardPackage>).failure.code, 'package_invalid');
    expect((ZboardPackage.decode([1, 2, 3, 4]) as Err<ZboardPackage>).failure.code, 'package_invalid');
    final newer = gzip.encode(utf8.encode(jsonEncode({'zboard': 99})));
    expect((ZboardPackage.decode(newer) as Err<ZboardPackage>).failure.code, 'package_newer');
  });

  test('file names are safe and never empty', () {
    expect(zboardFileName('Tarea: 1/2?'), 'Tarea_ 1_2_.zboard');
    expect(zboardFileName('   '), 'proyecto.zboard');
  });

  test('export packs a project and import opens it as a new one', () async {
    final local = FakeLocal()
      ..add('a', 'Mi tarea')
      ..assets['img'] = image;
    final imports = _Imports();
    final service = ZboardService(local: local, imports: imports);
    final file = (await service.export('a') as Ok<ZboardFile>).value;
    expect(file.fileName, 'Mi tarea.zboard');
    final title = (await service.import(file.bytes) as Ok<String>).value;
    expect(title, 'Mi tarea');
    expect(imports.received.single.assets['img'], image);
    expect((await service.export('missing') as Err<ZboardFile>).failure, isA<NotFoundFailure>());
  });
}
