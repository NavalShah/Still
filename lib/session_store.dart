import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'media.dart';
import 'session.dart';

class SessionStore {
  SessionStore(this.root, this.exporter);

  final Directory root;
  final VideoExporter exporter;
  final _exports = <String, Future<Session>>{};
  Future<void> _writes = Future.value();

  Directory folder(Session session) => Directory('${root.path}/${session.id}');
  Directory frames(Session session) =>
      Directory('${folder(session).path}/frames');
  File frame(Session session, int slot) =>
      File('${frames(session).path}/$slot.jpg');
  File clip(Session session) => File('${folder(session).path}/clip.mp4');
  File thumbnail(Session session) => File('${folder(session).path}/cover.jpg');
  File _partial(Session session) =>
      File('${folder(session).path}/clip.partial.mp4');

  Future<void> write(Session session) {
    final operation = _writes.then((_) async {
      final directory = await folder(session).create(recursive: true);
      final pending = File('${directory.path}/session.new');
      await pending.writeAsString(jsonEncode(session.toJson()), flush: true);
      await pending.rename('${directory.path}/session.json');
    });
    _writes = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<List<Session>> load() async {
    await root.create(recursive: true);
    final sessions = <Session>[];
    await for (final entry in root.list(followLinks: false)) {
      if (entry is! Directory) continue;
      final id = entry.uri.pathSegments.where((part) => part.isNotEmpty).last;
      if (id.startsWith('.trash-')) {
        await _clean(entry, recursive: true);
        continue;
      }
      final journal = File('${entry.path}/session.json');
      if (!await journal.exists()) continue;
      late Session session;
      try {
        final json =
            jsonDecode(await journal.readAsString()) as Map<String, dynamic>;
        session = Session.fromJson(json);
        if (session.id != id) continue;
      } on Object {
        // A damaged record must not prevent opening the remaining history.
        continue;
      }
      if (session.status == SessionStatus.pending &&
          await clip(session).exists()) {
        try {
          session = await _complete(session, video: true);
        } on FileSystemException {
          // Keep the export retryable if storage cannot update its journal.
        }
      } else if (session.status == SessionStatus.complete) {
        await _clean(frames(session), recursive: true);
      } else {
        await _clean(_partial(session));
        final source = frames(session);
        if (await source.exists()) {
          await for (final entity in source.list()) {
            if (entity is File && entity.path.endsWith('.part')) {
              await _clean(entity);
            }
          }
          await trim(session);
        }
      }
      sessions.add(session);
    }
    return sessions..sort((a, b) => b.started.compareTo(a.started));
  }

  Future<List<int>> slots(Session session) async {
    final source = frames(session);
    if (!await source.exists()) return [];
    final pattern = RegExp(r'^(\d+)\.jpg$');
    final result = <int>[];
    await for (final entry in source.list(followLinks: false)) {
      if (entry is! File) continue;
      final match = pattern.firstMatch(entry.uri.pathSegments.last);
      if (match != null) result.add(int.parse(match[1]!));
    }
    return result..sort();
  }

  Future<void> trim(Session session) async {
    final existing = await slots(session);
    final retained = FramePlan(session).keep(existing).toSet();
    for (final slot in existing) {
      if (!retained.contains(slot)) await frame(session, slot).delete();
    }
  }

  Future<Session> finish(Session session) => _exports.putIfAbsent(
    session.id,
    () => _finish(session).whenComplete(() {
      _exports.remove(session.id);
    }),
  );

  Future<Session> _finish(Session session) async {
    final pending = session.copyWith(status: SessionStatus.pending);
    await write(pending);

    // The final path is the commit marker. An interrupted journal update can
    // finish without asking the native encoder to write the same clip again.
    if (await clip(pending).exists()) return _complete(pending, video: true);

    final retained = FramePlan(pending).keep(await slots(pending));
    if (retained.isEmpty) return _complete(pending, video: false);

    final inputs = [for (final slot in retained) frame(pending, slot).path];
    final partial = _partial(pending);
    if (await partial.exists()) await partial.delete();
    try {
      await exporter.export(inputs, partial.path);
      if (await partial.length() == 0) {
        throw StateError('The exported video is empty.');
      }
      await File(inputs.first).copy(thumbnail(pending).path);
      await partial.rename(clip(pending).path);
    } on Object {
      await _clean(partial);
      rethrow;
    }
    return _complete(pending, video: true);
  }

  Future<Session> _complete(Session session, {required bool video}) async {
    final completed = session.copyWith(
      status: SessionStatus.complete,
      video: video,
    );
    await write(completed);
    await _clean(frames(completed), recursive: true);
    return completed;
  }

  Future<void> delete(Session session) async {
    await _writes;
    if (_exports.containsKey(session.id)) {
      throw StateError('Export in progress.');
    }
    final source = folder(session);
    if (await source.exists()) {
      final tombstone = await source.rename(
        '${root.path}/.trash-${session.id}',
      );
      await _clean(tombstone, recursive: true);
    }
  }

  Future<void> _clean(FileSystemEntity entity, {bool recursive = false}) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: recursive);
    } on FileSystemException {
      // Remaining temporary files can be cleaned on the next launch.
    }
  }
}
