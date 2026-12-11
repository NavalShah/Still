import 'dart:math';

enum FocusMode {
  stopwatch('Stopwatch', 'Work at your own pace'),
  countdown('Countdown', 'Set a finish time'),
  pomodoro('Pomodoro', '25 min focus · 5 min break');

  const FocusMode(this.label, this.description);

  final String label;
  final String description;
}

enum Shot {
  rear('Rear lens'),
  front('Front lens'),
  timer('Timer only');

  const Shot(this.label);

  final String label;
}

enum SessionStatus { draft, pending, complete }

class Session {
  const Session({
    required this.id,
    required this.started,
    required this.mode,
    required this.shot,
    required this.tag,
    required this.targetMs,
    this.activeMs = 0,
    this.status = SessionStatus.draft,
    this.video = false,
    this.test = false,
  });

  factory Session.fromJson(Map<String, dynamic> json) => Session(
    id: json['id'] as String,
    started: DateTime.parse(json['started'] as String),
    mode: FocusMode.values.byName(json['mode'] as String),
    shot: Shot.values.byName(json['shot'] as String),
    tag: json['tag'] as String,
    targetMs: json['targetMs'] as int,
    activeMs: json['activeMs'] as int,
    status: SessionStatus.values.byName(json['status'] as String),
    video: json['video'] as bool,
    test: json['test'] as bool? ?? false,
  );

  static const focusMs = 25 * 60 * 1000;
  static const breakMs = 5 * 60 * 1000;
  static const cycleMs = focusMs + breakMs;

  final String id;
  final DateTime started;
  final FocusMode mode;
  final Shot shot;
  final String tag;
  final int targetMs;
  final int activeMs;
  final SessionStatus status;
  final bool video;
  final bool test;

  String get title => tag.isEmpty ? mode.label : tag;

  int focusAt(int time) => switch (mode) {
    FocusMode.stopwatch => time,
    FocusMode.countdown => min(time, targetMs),
    FocusMode.pomodoro =>
      time ~/ cycleMs * focusMs + min(time % cycleMs, focusMs),
  };

  bool inBreak(int time) =>
      mode == FocusMode.pomodoro && time % cycleMs >= focusMs;

  int displayAt(int time) => switch (mode) {
    FocusMode.stopwatch => time,
    FocusMode.countdown => max(0, targetMs - time),
    FocusMode.pomodoro =>
      inBreak(time) ? cycleMs - time % cycleMs : focusMs - time % cycleMs,
  };

  Session copyWith({
    int? activeMs,
    SessionStatus? status,
    bool? video,
    Shot? shot,
  }) => Session(
    id: id,
    started: started,
    mode: mode,
    shot: shot ?? this.shot,
    tag: tag,
    targetMs: targetMs,
    activeMs: activeMs ?? this.activeMs,
    status: status ?? this.status,
    video: video ?? this.video,
    test: test,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'started': started.toIso8601String(),
    'mode': mode.name,
    'shot': shot.name,
    'tag': tag,
    'targetMs': targetMs,
    'activeMs': activeMs,
    'status': status.name,
    'video': video,
    'test': test,
  };
}

class ActiveClock {
  ActiveClock({this.savedMs = 0, int Function()? now})
    : _now = now ?? _monotonic();

  static int Function() _monotonic() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsedMilliseconds;
  }

  final int Function() _now;
  int savedMs;
  int? _startedAt;

  bool get running => _startedAt != null;
  int get elapsedMs {
    final startedAt = _startedAt;
    return savedMs + (startedAt == null ? 0 : _now() - startedAt);
  }

  void resume() => _startedAt ??= _now();

  void pause() {
    savedMs = elapsedMs;
    _startedAt = null;
  }
}

class FramePlan {
  FramePlan(this.session);

  static const limit = 250;
  final Session session;

  bool get planned => session.mode == FocusMode.countdown;
  int get intervalMs => session.test
      ? 1000
      : planned
      ? max(1000, (session.targetMs + limit - 1) ~/ limit)
      : 6000;

  int? slotAt(int activeMs, {required int after}) {
    if (session.inBreak(activeMs) ||
        (planned && activeMs >= session.targetMs)) {
      return null;
    }
    final slot = session.focusAt(activeMs) ~/ intervalMs;
    return slot > after ? slot : null;
  }

  // Long sessions keep the first frame, a progressively coarser time grid,
  // and the most recent frame. The grid changes by powers of two, so
  // discarded slots will never be needed by a future grid.
  List<int> keep(Iterable<int> slots) {
    final ordered = slots.toList()..sort();
    if (planned || ordered.length < 2) return ordered;
    final last = ordered.last;
    var stride = 1;
    while (last ~/ stride >= limit - 1) {
      stride *= 2;
    }
    return [
      for (final slot in ordered)
        if (slot == ordered.first || slot == last || slot % stride == 0) slot,
    ];
  }
}

class FocusStats {
  const FocusStats(this.weekMinutes, this.streak);
  final int weekMinutes;
  final int streak;

  factory FocusStats.calculate(Iterable<Session> sessions, DateTime now) {
    // UTC midnights represent date labels here, so DST cannot shift date math.
    DateTime day(DateTime value) =>
        DateTime.utc(value.year, value.month, value.day);
    final today = day(now);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final days = <DateTime>{};
    var weekMs = 0;
    for (final session in sessions) {
      if (session.status != SessionStatus.complete) continue;
      final duration = session.focusAt(session.activeMs);
      final date = day(session.started);
      if (duration <= 0 || date.isAfter(today)) continue;
      days.add(date);
      if (!date.isBefore(monday)) weekMs += duration;
    }
    const previousDay = Duration(days: 1);
    var date = days.contains(today) ? today : today.subtract(previousDay);
    var streak = 0;
    while (days.contains(date)) {
      streak++;
      date = date.subtract(previousDay);
    }
    return FocusStats(weekMs ~/ 60000, streak);
  }
}
