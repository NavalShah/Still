import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stillwork/media.dart';
import 'package:stillwork/session.dart';
import 'package:stillwork/session_store.dart';

class FixtureExporter implements VideoExporter {
  bool fail = false;
  final calls = <List<String>>[];

  @override
  Future<void> export(List<String> frames, String output) async {
    calls.add(frames);
    await File(output).writeAsBytes([1, 2, 3]);
    if (fail) throw const FileSystemException('interrupted export');
  }
}

void main() {
  late Directory root;
  late SessionStore store;
  late FixtureExporter exporter;
  final session = Session(
    id: 'test-session',
    started: DateTime(2026, 12, 11, 9),
    mode: FocusMode.stopwatch,
    shot: Shot.front,
    tag: 'Algorithms',
    targetMs: 0,
    activeMs: 62500,
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('stillwork-test-');
    exporter = FixtureExporter();
    store = SessionStore(root, exporter);
    await store.write(session);
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  test('reopens a paused draft and discards an unfinished frame', () async {
    final directory = await store.frames(session).create();
    final partial = await File('${directory.path}/3.jpg.part')
        .writeAsBytes([1]);
    await store.frame(session, 2).writeAsBytes([2]);

    final draft = (await SessionStore(root, exporter).load()).single;
    expect(draft.status, SessionStatus.draft);
    expect(draft.activeMs, 62500);
    expect(draft.tag, 'Algorithms');
    expect(await store.slots(draft), [2]);
    expect(await partial.exists(), isFalse);
  });

  test('failed export preserves frames and retry commits only once', () async {
    await store.frames(session).create();
    await store.frame(session, 10).writeAsBytes([10]);
    await store.frame(session, 2).writeAsBytes([2]);
    exporter.fail = true;

    await expectLater(
      store.finish(session),
      throwsA(isA<FileSystemException>()),
    );
    final reopened = SessionStore(root, exporter);
    final pending = (await reopened.load()).single;
    expect(pending.status, SessionStatus.pending);
    expect(await reopened.slots(pending), [2, 10]);

    exporter.fail = false;
    final retries = await Future.wait([
      reopened.finish(pending),
      reopened.finish(pending),
    ]);
    expect(retries.every((item) => item.video), isTrue);
    expect(exporter.calls.length, 2);
    expect(exporter.calls.last, [
      store.frame(session, 2).path,
      store.frame(session, 10).path,
    ]);
    expect(await reopened.thumbnail(session).readAsBytes(), [2]);
    expect(await reopened.slots(pending), isEmpty);
    expect((await reopened.load()).single.status, SessionStatus.complete);
    await reopened.delete(pending);
    expect(await reopened.load(), isEmpty);
  });

  test('restart completes a committed clip without another encode', () async {
    final pending = session.copyWith(status: SessionStatus.pending);
    await store.write(pending);
    await store.clip(session).writeAsBytes([1, 2, 3]);
    await store.frames(session).create();
    await store.frame(session, 0).writeAsBytes([1]);

    final recovered = (await SessionStore(root, exporter).load()).single;
    expect(recovered.video, isTrue);
    expect(recovered.status, SessionStatus.complete);
    expect(exporter.calls, isEmpty);
    expect(await store.slots(recovered), isEmpty);
  });

  test('zero frames saves focus without creating a clip', () async {
    final completed = await store.finish(session.copyWith(shot: Shot.timer));
    expect(completed.status, SessionStatus.complete);
    expect(completed.video, isFalse);
    expect(completed.activeMs, session.activeMs);
    expect(exporter.calls, isEmpty);
    expect(await store.clip(completed).exists(), isFalse);
  });
}
