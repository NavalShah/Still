import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart' hide FocusMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'media.dart';
import 'session.dart';
import 'session_store.dart';

class Workbench extends ChangeNotifier with WidgetsBindingObserver {
  Workbench(this.store, this.media) {
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _cameraVisible = _foreground || state == AppLifecycleState.inactive;
  }

  final SessionStore store;
  final NativeMedia media;
  final sessions = <Session>[];
  FocusMode mode = FocusMode.stopwatch;
  Shot shot = Shot.timer;
  int minutes = 25;
  bool test = false;
  Session? current;
  CameraController? camera;
  bool cameraBusy = false;
  String? cameraMessage;
  String? sessionMessage;
  bool busy = false;
  bool dimmed = false;
  bool _foreground = true;
  bool _cameraVisible = true;
  bool _homeVisible = true;
  bool _closed = false;
  int _cameraVersion = 0;
  int _lastSlot = -1;
  int _lastCheckpoint = 0;
  int _captureErrors = 0;
  int _captureGeneration = 0;
  ActiveClock _clock = ActiveClock();
  Future<void>? _capture;
  Future<void> _cameraWork = Future.value();
  Timer? _ticker;

  bool get running => _clock.running;
  int get elapsedMs => _clock.elapsedMs;
  bool get inBreak => current?.inBreak(elapsedMs) ?? false;

  Iterable<Session> get history =>
      sessions.where((session) => session.status == SessionStatus.complete);

  Iterable<Session> get unfinished =>
      sessions.where((session) => session.status != SessionStatus.complete);

  Future<void> load() async {
    sessions.addAll(await store.load());
    _update();
  }

  void setMode(FocusMode value) {
    mode = value;
    test = false;
    _update();
  }

  void setMinutes(int value) {
    minutes = value;
    _update();
  }

  void setTest() {
    mode = FocusMode.countdown;
    test = !test;
    _update();
  }

  Future<bool> selectShot(Shot value) async {
    if (busy || cameraBusy) return false;
    shot = value;
    cameraMessage = null;
    return _configureCamera(value);
  }

  Future<bool> _configureCamera(Shot value) {
    final version = ++_cameraVersion;
    final previous = camera;
    camera = null;
    cameraBusy = value != Shot.timer;
    _update();

    final task = _cameraWork
        .then((_) async {
          await _capture;
          if (previous != null) await previous.dispose();
          if (_closed ||
              version != _cameraVersion ||
              value == Shot.timer ||
              !_cameraVisible) {
            return false;
          }

          CameraController? candidate;
          try {
            final lens = value == Shot.front
                ? CameraLensDirection.front
                : CameraLensDirection.back;
            final cameras = await availableCameras();
            CameraDescription? description;
            for (final item in cameras) {
              if (item.lensDirection == lens) {
                description = item;
                break;
              }
            }
            if (description == null) {
              throw CameraException(
                'LensUnavailable',
                'This lens is unavailable on this device.',
              );
            }
            final controller = CameraController(
              description,
              ResolutionPreset.medium,
              enableAudio: false,
            );
            candidate = controller;
            await controller.initialize();
            await controller.lockCaptureOrientation(
              DeviceOrientation.portraitUp,
            );
            try {
              await controller.setFlashMode(FlashMode.off);
            } on CameraException {
              // Some front cameras have no flash control.
            }
            if (!_cameraVisible || _closed || version != _cameraVersion) {
              return false;
            }
            camera = controller;
            candidate = null;
            cameraMessage = null;
            return true;
          } on CameraException catch (error) {
            if (version == _cameraVersion) {
              cameraMessage = error.code.startsWith('CameraAccess')
                  ? 'Camera access is off. You can use Timer only, or allow access in Settings.'
                  : error.description ?? 'The camera could not open. Try again or use Timer only.';
            }
            return false;
          } finally {
            await candidate?.dispose();
          }
        })
        .catchError((Object error) {
          if (version == _cameraVersion) {
            cameraMessage = 'The camera could not open.';
          }
          return false;
        })
        .whenComplete(() {
          if (version == _cameraVersion) {
            cameraBusy = false;
            _update();
          }
        });
    _cameraWork = task.then<void>((_) {});
    return task;
  }

  Future<bool> start(String input) async {
    if (busy || current != null || (shot != Shot.timer && camera == null)) {
      return false;
    }
    busy = true;
    sessionMessage = null;
    _update();
    final now = DateTime.now();
    final session = Session(
      id: '${now.microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}',
      started: now,
      mode: mode,
      shot: shot,
      tag: input.trim(),
      targetMs: test ? 60000 : minutes * 60000,
      test: test,
    );
    try {
      _captureErrors = 0;
      await store.write(session);
      _activate(session, -1);
      if (_foreground) _run();
      return true;
    } on Object {
      sessionMessage =
          'The session could not be created. Check available storage.';
      return false;
    } finally {
      busy = false;
      _update();
    }
  }

  Future<void> openDraft(Session session) async {
    if (busy || current != null) return;
    busy = true;
    sessionMessage = null;
    _update();
    try {
      final slots = await store.slots(session);
      _activate(session, slots.isEmpty ? -1 : slots.last);
      _captureErrors = 0;
      if (camera != null || cameraBusy) unawaited(_configureCamera(Shot.timer));
    } on Object {
      sessionMessage = 'The draft could not be opened.';
    } finally {
      busy = false;
      _update();
    }
  }

  void _activate(Session session, int lastSlot) {
    current = session;
    _clock = ActiveClock(savedMs: session.activeMs);
    _lastCheckpoint = session.activeMs;
    _lastSlot = lastSlot;
    _remember(session);
  }

  Future<void> resume({bool timerOnly = false}) async {
    final session = current;
    if (session == null || busy || running || !_foreground) return;
    busy = true;
    sessionMessage = null;
    _update();
    try {
      if (timerOnly) {
        final updated = session.copyWith(shot: Shot.timer);
        await store.write(updated);
        current = updated;
        _remember(updated);
        if (camera != null) await _configureCamera(Shot.timer);
      } else if (session.shot != Shot.timer && camera == null) {
        if (!await _configureCamera(session.shot)) {
          sessionMessage =
              cameraMessage ??
              'The camera is unavailable. Resume with the timer.';
          return;
        }
      }
      if (_foreground) {
        _captureErrors = 0;
        _run();
      }
    } on Object {
      sessionMessage = 'Could not resume the session. Try again.';
    } finally {
      busy = false;
      _update();
    }
  }

  void _run() {
    _clock.resume();
    unawaited(_screen(media.awake(true)));
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
    _tick();
  }

  void _tick() {
    final session = current;
    if (session == null || !running) return;
    final time = elapsedMs;
    if (session.mode == FocusMode.countdown && time >= session.targetMs) {
      unawaited(finish());
      return;
    }
    if (time - _lastCheckpoint >= 1000) {
      _lastCheckpoint = time;
      unawaited(_checkpoint(session.copyWith(activeMs: time)));
    }
    final controller = camera;
    if (session.shot != Shot.timer &&
        controller != null &&
        !controller.value.isTakingPicture &&
        _capture == null &&
        _foreground) {
      final slot = FramePlan(session).slotAt(time, after: _lastSlot);
      if (slot != null) {
        _lastSlot = slot;
        final generation = _captureGeneration;
        _capture = _take(session, controller, slot, generation).whenComplete(
          () {
            _capture = null;
            _update();
          },
        );
      }
    }
    _update();
  }

  Future<void> _take(
    Session session,
    CameraController controller,
    int slot,
    int generation,
  ) async {
    File? source;
    File? partial;
    try {
      var expired = false;
      final exposure = controller.takePicture();
      unawaited(
        exposure.then<void>((picture) async {
          if (expired) await _removeTemporary(File(picture.path));
        }, onError: (Object _, StackTrace _) {}),
      );
      final picture = await exposure.timeout(
        const Duration(seconds: 8),
        onTimeout: () {
          expired = true;
          throw TimeoutException('Camera capture did not complete.');
        },
      );
      source = File(picture.path);
      if (generation != _captureGeneration) return;
      await store.frames(session).create(recursive: true);
      final frame = store.frame(session, slot);
      partial = File('${frame.path}.part');
      await media.normalize(
        source.path,
        partial.path,
        front: session.shot == Shot.front,
      );
      if (generation != _captureGeneration) return;
      await partial.rename(frame.path);
      await store.trim(session);
      _captureErrors = 0;
      sessionMessage = null;
    } on Object catch (error) {
      if (generation != _captureGeneration && error is! TimeoutException) {
        return;
      }
      _captureErrors++;
      if ((_captureErrors >= 3 || error is TimeoutException) && running) {
        pause();
        sessionMessage =
            'The camera stopped capturing. Resume or continue with the timer.';
        unawaited(_configureCamera(Shot.timer));
      } else if (current?.status == SessionStatus.draft) {
        sessionMessage = running
            ? 'A frame was missed. The focus timer is still running.'
            : 'A frame was missed before the session paused.';
        if (error is TimeoutException) unawaited(_configureCamera(Shot.timer));
      }
    } finally {
      await _removeTemporary(source);
      await _removeTemporary(partial);
    }
  }

  Future<void> _removeTemporary(File? file) async {
    try {
      if (file != null && await file.exists()) await file.delete();
    } on FileSystemException {
      // Cache files may be reclaimed by the OS.
    }
  }

  Future<void> _checkpoint(Session snapshot) async {
    try {
      await store.write(snapshot);
    } on Object {
      if (current?.id == snapshot.id && !busy) {
        sessionMessage =
            'Progress could not be saved. Check available storage.';
        _update();
      }
    }
  }

  void _stop() {
    _clock.pause();
    _ticker?.cancel();
    _ticker = null;
    dimmed = false;
    unawaited(_screen(media.dim(false)));
    unawaited(_screen(media.awake(false)));
  }

  void pause() {
    final session = current;
    if (session == null || !running) return;
    _captureGeneration++;
    _stop();
    final snapshot = session.copyWith(activeMs: elapsedMs);
    current = snapshot;
    _remember(snapshot);
    unawaited(_checkpoint(snapshot));
    _update();
  }

  Future<void> finish() async {
    final session = current;
    if (session == null || busy) return;
    _stop();
    final snapshot = session.copyWith(
      activeMs: session.mode == FocusMode.countdown
          ? min(elapsedMs, session.targetMs)
          : elapsedMs,
      status: SessionStatus.pending,
    );
    busy = true;
    current = snapshot;
    sessionMessage = null;
    _remember(snapshot);
    _update();
    try {
      // Journal Finish before waiting on the last already-started exposure.
      try {
        await store.write(snapshot);
      } finally {
        await _capture;
        unawaited(_configureCamera(Shot.timer));
      }
      current = await store.finish(snapshot);
      _remember(current!);
    } on Object {
      sessionMessage = 'The session could not be finalized. Your source frames are ready for retry.';
    } finally {
      busy = false;
      _update();
    }
  }

  Future<void> retry(Session session) async {
    if (busy) return;
    current = session;
    sessionMessage = null;
    busy = true;
    _update();
    try {
      current = await store.finish(session);
      _remember(current!);
    } on Object {
      sessionMessage =
          'Export did not finish. Check available storage and try again.';
    } finally {
      busy = false;
      _update();
    }
  }

  Future<void> delete(Session session) async {
    if (busy) return;
    busy = true;
    sessionMessage = null;
    _update();
    try {
      await store.delete(session);
      sessions.removeWhere((item) => item.id == session.id);
      if (current?.id == session.id) current = null;
    } on Object {
      sessionMessage = 'The session could not be deleted. Try again.';
    } finally {
      busy = false;
      _update();
    }
  }

  void openSummary(Session session) {
    sessionMessage = null;
    current = session;
    if (camera != null || cameraBusy) unawaited(_configureCamera(Shot.timer));
    _update();
  }

  void closeSummary() {
    if (busy) return;
    current = null;
    sessionMessage = null;
    _restoreHomeCamera();
    _update();
  }

  void showHome(bool value) {
    _homeVisible = value;
    if (value) {
      _restoreHomeCamera();
    } else if (camera != null || cameraBusy) {
      unawaited(_configureCamera(Shot.timer));
    }
  }

  void _restoreHomeCamera() {
    if (_foreground &&
        _homeVisible &&
        current == null &&
        shot != Shot.timer &&
        camera == null &&
        !cameraBusy) {
      unawaited(_configureCamera(shot));
    }
  }

  void toggleDim() {
    if (!running) return;
    dimmed = !dimmed;
    unawaited(_screen(media.dim(dimmed)));
    _update();
  }

  Future<void> _screen(Future<void> change) async {
    try {
      await change;
    } on PlatformException {
      // The dark Flutter overlay still provides a way out of dim view.
    }
  }

  void _remember(Session session) {
    sessions.removeWhere((item) => item.id == session.id);
    sessions.add(session);
    sessions.sort((a, b) => b.started.compareTo(a.started));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _cameraVisible = _foreground || state == AppLifecycleState.inactive;
    if (!_foreground) {
      pause();
      if (!_cameraVisible) {
        if (camera != null || cameraBusy) {
          unawaited(_configureCamera(Shot.timer));
        }
      }
    } else {
      _restoreHomeCamera();
    }
  }

  void _update() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    unawaited(_configureCamera(Shot.timer));
    super.dispose();
  }
}
