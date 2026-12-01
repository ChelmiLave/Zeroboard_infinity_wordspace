import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';
import 'package:zeroboard/features/sync/domain/sync_ports.dart';
import 'package:zeroboard/features/sync/domain/sync_service.dart';

LocalSyncItem _local({
  bool deleted = false,
  SyncStatus status = SyncStatus.synced,
  String? version,
}) =>
    LocalSyncItem(
      projectId: 'p',
      deleted: deleted,
      status: status,
      revision: 1,
      remoteFileId: version == null ? null : 'f',
      remoteVersion: version,
    );

RemoteEntry _remote(String version) => RemoteEntry(fileId: 'f', name: 'p_p.json', version: version);

/// In-memory remote folder; versions grow with every write.
class FakeRemote implements RemoteStore {
  final Map<String, ({String name, List<int> bytes, int version})> files = {};
  int _next = 1;
  Failure? failList;
  int listCalls = 0;

  void put(String name, List<int> bytes) {
    final existing = files.entries.where((e) => e.value.name == name).firstOrNull;
    final id = existing?.key ?? 'f${_next++}';
    files[id] = (name: name, bytes: bytes, version: (existing?.value.version ?? 0) + 1);
  }

  @override
  Future<Result<List<RemoteEntry>>> list() async {
    listCalls++;
    final fail = failList;
    if (fail != null) return Err(fail);
    return Ok([
      for (final e in files.entries)
        RemoteEntry(fileId: e.key, name: e.value.name, version: '${e.value.version}'),
    ]);
  }

  @override
  Future<Result<List<int>>> download(String fileId) async => Ok(files[fileId]!.bytes);

  @override
  Future<Result<RemoteEntry>> upload({
    required String name,
    required List<int> bytes,
    required String mimeType,
    String? fileId,
  }) async {
    put(name, bytes);
    final e = files.entries.firstWhere((e) => e.value.name == name);
    return Ok(RemoteEntry(fileId: e.key, name: name, version: '${e.value.version}'));
  }

  @override
  Future<Result<void>> delete(String fileId) async {
    files.remove(fileId);
    return const Ok(null);
  }
}

class _Proj {
  _Proj(this.title, {this.deleted = false, this.status = SyncStatus.local, this.revision = 1});
  String title;
  bool deleted;
  SyncStatus status;
  int revision;
  String? fileId;
  String? version;
}

/// In-memory local side.
class FakeLocal implements SyncLocalStore {
  final Map<String, _Proj> projects = {};
  final Map<String, List<int>> assets = {};
  final List<String> copies = [];

  void add(String id, String title, {SyncStatus status = SyncStatus.local}) =>
      projects[id] = _Proj(title, status: status);

  @override
  Future<List<LocalSyncItem>> items() async => [
        for (final e in projects.entries)
          LocalSyncItem(
            projectId: e.key,
            deleted: e.value.deleted,
            status: e.value.status,
            revision: e.value.revision,
            remoteFileId: e.value.fileId,
            remoteVersion: e.value.version,
          ),
      ];

  @override
  Future<LocalSnapshot?> snapshot(String projectId) async {
    final p = projects[projectId];
    if (p == null) return null;
    return LocalSnapshot(
      revision: p.revision,
      envelope: SyncEnvelope(
        id: projectId,
        title: p.title,
        type: 'document',
        createdAt: 1,
        updatedAt: 2,
        content: '{}',
        contentSchemaVersion: 1,
        assets: [
          for (final e in assets.entries)
            EnvelopeAsset(
              id: e.key,
              mimeType: 'image/png',
              checksum: sha256.convert(e.value).toString(),
              sizeBytes: e.value.length,
              extension: 'png',
            ),
        ],
      ),
    );
  }

  @override
  Future<bool> hasAsset(String assetId) async => assets.containsKey(assetId);

  @override
  Future<List<int>?> assetBytes(String assetId) async => assets[assetId];

  @override
  Future<void> markSynced({
    required String projectId,
    required int revision,
    required String remoteFileId,
    required String remoteVersion,
  }) async {
    final p = projects[projectId]!;
    p.status = p.revision == revision ? SyncStatus.synced : SyncStatus.pending;
    p.fileId = remoteFileId;
    p.version = remoteVersion;
  }

  @override
  Future<void> markError(String projectId) async => projects[projectId]?.status = SyncStatus.error;

  @override
  Future<void> clearLink(String projectId) async {
    projects[projectId]!
      ..fileId = null
      ..version = null
      ..status = SyncStatus.synced;
  }

  @override
  Future<void> applyRemote({
    required SyncEnvelope envelope,
    required Map<String, List<int>> assets,
    required String remoteFileId,
    required String remoteVersion,
  }) async {
    projects[envelope.id] = _Proj(envelope.title, status: SyncStatus.synced)
      ..fileId = remoteFileId
      ..version = remoteVersion;
    this.assets.addAll(assets);
  }

  @override
  Future<void> removeLocally(String projectId) async {
    projects[projectId]!
      ..deleted = true
      ..status = SyncStatus.synced
      ..fileId = null
      ..version = null;
  }

  @override
  Future<void> importCopy({
    required SyncEnvelope envelope,
    required Map<String, List<int>> assets,
    required String copySuffix,
  }) async {
    copies.add('${envelope.title} $copySuffix');
    projects['copy-${copies.length}'] = _Proj('${envelope.title} $copySuffix');
  }
}

void main() {
  group('planSync', () {
    test('new local project goes up, new remote project comes down', () {
      expect(planSync(local: _local(status: SyncStatus.local)), SyncAction.upload);
      expect(planSync(remote: _remote('1')), SyncAction.download);
      expect(planSync(), SyncAction.none);
    });

    test('only one side changed', () {
      expect(planSync(local: _local(version: '1'), remote: _remote('1')), SyncAction.none);
      expect(planSync(local: _local(version: '1', status: SyncStatus.pending), remote: _remote('1')),
          SyncAction.upload);
      expect(planSync(local: _local(version: '1'), remote: _remote('2')), SyncAction.download);
    });

    test('both sides changed keeps both', () {
      expect(planSync(local: _local(version: '1', status: SyncStatus.pending), remote: _remote('2')),
          SyncAction.conflict);
    });

    test('a first link with local data and remote data is a conflict, never an overwrite', () {
      expect(planSync(local: _local(status: SyncStatus.local), remote: _remote('1')), SyncAction.conflict);
    });

    test('deleting here deletes there only if the cloud copy did not change', () {
      final gone = _local(version: '1', deleted: true, status: SyncStatus.pending);
      expect(planSync(local: gone, remote: _remote('1')), SyncAction.deleteRemote);
      expect(planSync(local: gone, remote: _remote('2')), SyncAction.download);
    });

    test('deleted elsewhere: removed here only without local edits', () {
      expect(planSync(local: _local(version: '1')), SyncAction.deleteLocal);
      expect(planSync(local: _local(version: '1', status: SyncStatus.pending)), SyncAction.upload);
    });
  });

  group('SyncService', () {
    late FakeRemote remote;
    late FakeLocal local;
    late SyncService service;

    setUp(() {
      remote = FakeRemote();
      local = FakeLocal();
      service = SyncService(remote: remote, local: local);
    });

    Future<SyncReport> run() async {
      final r = await service.run(copySuffix: '(copia)');
      return (r as Ok<SyncReport>).value;
    }

    test('uploads a new project with its images, then is idle', () async {
      local.add('a', 'Tarea');
      local.assets['img1'] = [1, 2, 3];
      final report = await run();
      expect(report.uploaded, 1);
      expect(remote.files.values.map((f) => f.name), containsAll(['p_a.json', 'a_img1']));
      expect(local.projects['a']!.status, SyncStatus.synced);
      expect((await run()).isEmpty, isTrue);
    });

    test('downloads a project created on another device', () async {
      remote.put(
        'p_b.json',
        SyncEnvelope(
          id: 'b',
          title: 'Remoto',
          type: 'slides',
          createdAt: 1,
          updatedAt: 2,
          content: '{}',
          contentSchemaVersion: 1,
        ).toBytes(),
      );
      final report = await run();
      expect(report.downloaded, 1);
      expect(local.projects['b']!.title, 'Remoto');
      expect(local.projects['b']!.status, SyncStatus.synced);
    });

    test('a change on both sides is kept as a copy and ours is uploaded', () async {
      local.add('a', 'Tarea');
      await run();
      // Another device edits the cloud file; this device edits locally too.
      final other = SyncEnvelope(
        id: 'a',
        title: 'Tarea editada fuera',
        type: 'document',
        createdAt: 1,
        updatedAt: 9,
        content: '{"x":1}',
        contentSchemaVersion: 1,
      );
      remote.put('p_a.json', other.toBytes());
      local.projects['a']!
        ..title = 'Tarea editada aquí'
        ..revision = 2
        ..status = SyncStatus.pending;
      final report = await run();
      expect(report.conflicts, 1);
      expect(local.copies, ['Tarea editada fuera (copia)']);
      final sent = SyncEnvelope.parse(remote.files.values.firstWhere((f) => f.name == 'p_a.json').bytes);
      expect((sent as Ok<SyncEnvelope>).value.title, 'Tarea editada aquí');
    });

    test('a project edited during upload stays pending', () async {
      local.add('a', 'Tarea');
      final snap = await local.snapshot('a');
      local.projects['a']!.revision = 5;
      await local.markSynced(projectId: 'a', revision: snap!.revision, remoteFileId: 'f', remoteVersion: '1');
      expect(local.projects['a']!.status, SyncStatus.pending);
    });

    test('deleting here removes the cloud file', () async {
      local.add('a', 'Tarea');
      await run();
      local.projects['a']!
        ..deleted = true
        ..revision = 2
        ..status = SyncStatus.pending;
      final report = await run();
      expect(report.deleted, 1);
      expect(remote.files.values.where((f) => f.name == 'p_a.json'), isEmpty);
      expect((await run()).isEmpty, isTrue);
    });

    test('a network failure aborts the run with a typed failure and changes nothing', () async {
      local.add('a', 'Tarea');
      remote.failList = const SyncFailure('sync_network');
      final r = await service.run(copySuffix: '(copia)');
      expect((r as Err<SyncReport>).failure.code, 'sync_network');
      expect(local.projects['a']!.status, SyncStatus.local);
    });

    test('a corrupt or newer cloud file is reported for that project only', () async {
      remote.put('p_x.json', utf8.encode('no es json'));
      local.add('a', 'Tarea');
      final report = await run();
      expect(report.failed, 1);
      expect(report.uploaded, 1);
    });
  });

  group('SyncEnvelope', () {
    test('round-trips and refuses a newer format', () {
      const e = SyncEnvelope(
        id: 'a',
        title: 't',
        type: 'canvas',
        description: 'd',
        createdAt: 1,
        updatedAt: 2,
        content: '{"a":1}',
        contentSchemaVersion: 3,
        assets: [EnvelopeAsset(id: 'i', mimeType: 'image/png', checksum: 'c', sizeBytes: 4, extension: 'png')],
      );
      final back = (SyncEnvelope.parse(e.toBytes()) as Ok<SyncEnvelope>).value;
      expect(back.title, 't');
      expect(back.content, '{"a":1}');
      expect(back.assets.single.id, 'i');
      final newer = utf8.encode(jsonEncode({'format': 99}));
      expect((SyncEnvelope.parse(newer) as Err<SyncEnvelope>).failure.code, 'sync_newer_format');
    });
  });
}
