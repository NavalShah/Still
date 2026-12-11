import 'package:flutter_test/flutter_test.dart';
import 'package:stillwork/session.dart';

Session makeSession(
  FocusMode mode, {
  int targetMs = Session.focusMs,
  bool test = false,
}) => Session(
  id: 'fixture',
  started: DateTime(2026, 3, 8),
  mode: mode,
  shot: Shot.rear,
  tag: '',
  targetMs: targetMs,
  test: test,
);

void main() {
  test('pause, repeated resume and recovery use active monotonic time', () {
    var now = 5000;
    final clock = ActiveClock(savedMs: 1000, now: () => now);
    clock.resume();
    now += 3500;
    clock.resume();
    expect(clock.elapsedMs, 4500);
    clock.pause();
    now += 20000;
    expect(clock.elapsedMs, 4500);

    final recovered = ActiveClock(savedMs: clock.elapsedMs, now: () => now);
    expect(recovered.running, isFalse);
    recovered.resume();
    now += 1000;
    expect(recovered.elapsedMs, 5500);
  });

  test('25 minutes produces 250 slots at six-second intervals', () {
    final plan = FramePlan(makeSession(FocusMode.countdown));
    expect(plan.intervalMs, 6000);
    for (var index = 0; index < 250; index++) {
      expect(plan.slotAt(index * 6000, after: index - 1), index);
      expect(plan.slotAt(index * 6000 + 5999, after: index), isNull);
    }
    expect(plan.slotAt(Session.focusMs, after: 249), isNull);
  });

  test('debug preset offers exactly 60 one-second slots', () {
    final plan = FramePlan(
      makeSession(FocusMode.countdown, targetMs: 60000, test: true),
    );
    expect(plan.intervalMs, 1000);
    for (var index = 0; index < 60; index++) {
      expect(plan.slotAt(index * 1000, after: index - 1), index);
    }
    expect(plan.slotAt(60000, after: 59), isNull);
  });

  test('stopwatch retains chronological coverage with bounded storage', () {
    final plan = FramePlan(makeSession(FocusMode.stopwatch));
    var kept = <int>[];
    for (var slot = 0; slot <= 11019; slot++) {
      // Simulate one missed frame every 31 capture slots.
      if (slot % 31 == 7) continue;
      kept = plan.keep([...kept, slot]);
      expect(kept.length, lessThanOrEqualTo(250));
    }
    expect(kept.first, 0);
    expect(kept.last, 11019);
    expect(kept.any((slot) => slot > 5400 && slot < 5600), isTrue);
    expect(kept, orderedEquals([...kept]..sort()));
  });

  test('Pomodoro excludes breaks from capture and total focus time', () {
    final session = makeSession(FocusMode.pomodoro);
    final plan = FramePlan(session);
    expect(plan.slotAt(Session.focusMs - 1, after: 248), 249);
    expect(plan.slotAt(Session.focusMs, after: 249), isNull);
    expect(plan.slotAt(Session.cycleMs - 1, after: 249), isNull);
    expect(plan.slotAt(Session.cycleMs, after: 249), 250);
    expect(session.displayAt(Session.focusMs), Session.breakMs);
    expect(session.focusAt(Session.cycleMs + 2400), Session.focusMs + 2400);
  });

  test('weekly stats and streak use local calendar dates and saved focus', () {
    Session saved(int day, SessionStatus status) => Session(
      id: '$day',
      started: DateTime(2026, 3, day, 23, 59),
      mode: FocusMode.stopwatch,
      shot: Shot.timer,
      tag: '',
      targetMs: 0,
      activeMs: 60000,
      status: status,
    );

    final monday = DateTime(2026, 3, 9, 1);
    final entries = [
      saved(7, SessionStatus.complete),
      saved(8, SessionStatus.complete),
      saved(9, SessionStatus.draft),
    ];
    expect(FocusStats.calculate(entries, monday).weekMinutes, 0);
    expect(FocusStats.calculate(entries, monday).streak, 2);
    entries.removeAt(1);
    expect(FocusStats.calculate(entries, monday).streak, 0);
    entries.add(saved(9, SessionStatus.complete));
    expect(FocusStats.calculate(entries, monday).weekMinutes, 1);
  });
}
