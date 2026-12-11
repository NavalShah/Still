import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart' show CameraController, CameraPreview;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'session.dart';
import 'workbench.dart';

part 'view_elements.dart';
part 'session_views.dart';

const _paper = Color(0xFFF5F2EB);
const _card = Color(0xFFFFFDF8);
const _ink = Color(0xFF252925);
const _muted = Color(0xFF555A50);
const _line = Color(0xFFD9D8CE);
const _dark = Color(0xFF1B201E);
const _viewfinder = Color(0xFF292F2B);
const _light = Color(0xFFF5F2EB);
const _sage = Color(0xFFC7D8A1);
const _green = Color(0xFF3F5736);

ThemeData stillworkTheme() => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(seedColor: _green).copyWith(
    primary: _green,
    onPrimary: Colors.white,
    surface: _paper,
    onSurface: _ink,
  ),
  scaffoldBackgroundColor: _paper,
  dividerColor: _line,
  textTheme: const TextTheme(
    headlineLarge: TextStyle(
      fontSize: 36,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.7,
    ),
    titleMedium: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
    bodyMedium: TextStyle(fontSize: 15, height: 1.35),
  ),
  inputDecorationTheme: InputDecorationThemeData(
    filled: true,
    fillColor: _card,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
  ),
);

class StillworkViews extends StatefulWidget {
  const StillworkViews({super.key, required this.workbench});

  final Workbench workbench;

  @override
  State<StillworkViews> createState() => _StillworkViewsState();
}

class _StillworkViewsState extends State<StillworkViews> {
  final _tag = TextEditingController();
  int _tab = 0;
  Workbench get workbench => widget.workbench;

  @override
  void dispose() {
    _tag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workbench,
    builder: (context, _) {
      final session = workbench.current;
      if (session != null && session.status == SessionStatus.draft) {
        return PopScope(
          canPop: false,
          child: _Recording(workbench: workbench, session: session),
        );
      }
      if (session != null) {
        return _Summary(
          key: ValueKey(session.id),
          workbench: workbench,
          session: session,
          delete: () => _confirmDelete(session),
        );
      }
      return Scaffold(
        body: SafeArea(child: _tab == 0 ? _home(context) : _history(context)),
        bottomNavigationBar: NavigationBar(
          height: 66,
          selectedIndex: _tab,
          backgroundColor: _paper,
          indicatorColor: _sage,
          onDestinationSelected: (index) {
            if (workbench.busy || index == _tab) return;
            setState(() => _tab = index);
            workbench.showHome(index == 0);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.center_focus_weak),
              label: 'Focus',
            ),
            NavigationDestination(
              icon: Icon(Icons.history_rounded),
              label: 'History',
            ),
          ],
        ),
      );
    },
  );

  Widget _home(BuildContext context) {
    final drafts = workbench.unfinished.toList();
    final ready =
        !workbench.busy &&
        !workbench.cameraBusy &&
        (workbench.shot == Shot.timer || workbench.camera != null);
    return _Page(
      children: [
        const _Brand(),
        const SizedBox(height: 22),
        Text(
          'Make time for it.',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 6),
        const Text(
          'A focus timer with a private timelapse.',
          style: TextStyle(color: _muted),
        ),
        const SizedBox(height: 18),
        if (drafts.isNotEmpty) ...[
          _SessionRow(
            title: drafts.first.status == SessionStatus.pending
                ? 'Unfinished export'
                : 'Paused session',
            subtitle: drafts.first.title,
            icon: Icons.restore,
            tap: () => _open(drafts.first),
          ),
          const SizedBox(height: 14),
        ],
        _Framing(
          controller: workbench.camera,
          busy: workbench.cameraBusy,
          message: workbench.cameraMessage,
          timerOnly: workbench.shot == Shot.timer,
          open: () => workbench.selectShot(
            workbench.shot == Shot.timer ? Shot.rear : workbench.shot,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final shot in Shot.values)
              ChoiceChip(
                label: Text(shot.label),
                selected: workbench.shot == shot,
                onSelected: workbench.busy || workbench.cameraBusy
                    ? null
                    : (selected) {
                        if (selected || workbench.camera == null) {
                          workbench.selectShot(shot);
                        }
                      },
              ),
          ],
        ),
        const SizedBox(height: 18),
        Text('Session mode', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final mode in FocusMode.values)
              ChoiceChip(
                label: Text(mode.label),
                selected: workbench.mode == mode,
                onSelected: workbench.busy
                    ? null
                    : (_) => workbench.setMode(mode),
              ),
          ],
        ),
        if (workbench.mode == FocusMode.countdown && !workbench.test)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: workbench.busy ? null : _chooseDuration,
              icon: const Icon(Icons.schedule),
              label: Text('${workbench.minutes} minutes · Change'),
            ),
          )
        else
          Text(
            workbench.test
                ? '60 seconds · one frame per second'
                : workbench.mode.description,
            style: const TextStyle(color: _muted),
          ),
        if (kDebugMode)
          Align(
            alignment: Alignment.centerLeft,
            child: FilterChip(
              label: const Text('60-second camera test'),
              selected: workbench.test,
              onSelected: workbench.busy ? null : (_) => workbench.setTest(),
            ),
          ),
        const SizedBox(height: 16),
        TextField(
          controller: _tag,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 60,
          decoration: const InputDecoration(
            labelText: 'Session tag (optional)',
            hintText: 'Algorithms',
            prefixIcon: Icon(Icons.label_outline),
            counterText: '',
          ),
        ),
        const SizedBox(height: 14),
        if (workbench.sessionMessage case final message?) Text(message),
        FilledButton.icon(
          onPressed: ready
              ? () async {
                  FocusScope.of(context).unfocus();
                  if (await workbench.start(_tag.text) && mounted) _tag.clear();
                }
              : null,
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Start focus'),
        ),
      ],
    );
  }

  Widget _history(BuildContext context) {
    final stats = FocusStats.calculate(workbench.history, DateTime.now());
    return _Page(
      children: [
        const _Brand(),
        const SizedBox(height: 22),
        Text('Your history', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _Stat(
                value: '${stats.weekMinutes}',
                label: 'Focus minutes this week',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Stat(value: '${stats.streak}', label: 'Day streak'),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Text('Sessions', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        if (workbench.sessionMessage case final message?) Text(message),
        if (workbench.sessions.isEmpty)
          const _Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Your first finished focus session will appear here.',
              ),
            ),
          ),
        for (final session in workbench.sessions) ...[
          _SessionRow(
            title: session.title,
            subtitle:
                '${MaterialLocalizations.of(context).formatShortDate(session.started)}'
                ' · ${_duration(session.focusAt(session.activeMs))}'
                '${switch (session.status) {
                  SessionStatus.draft => ' · Paused',
                  SessionStatus.pending => ' · Export pending',
                  SessionStatus.complete => '',
                }}',
            icon: session.status == SessionStatus.complete
                ? Icons.timelapse
                : Icons.restore,
            thumbnail: session.video
                ? workbench.store.thumbnail(session)
                : null,
            tap: () => _open(session),
            delete: workbench.busy ? null : () => _confirmDelete(session),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  void _open(Session session) {
    if (workbench.busy) return;
    if (session.status == SessionStatus.draft) {
      unawaited(workbench.openDraft(session));
    } else {
      workbench.openSummary(session);
    }
  }

  Future<void> _chooseDuration() async {
    var selected = workbench.minutes.toDouble();
    final result = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Countdown duration'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${selected.round()} minutes'),
              Row(
                children: [
                  IconButton(
                    tooltip: 'One minute less',
                    onPressed: selected > 1
                        ? () => update(() => selected--)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Expanded(
                    child: Slider(
                      value: selected,
                      min: 1,
                      max: 180,
                      divisions: 179,
                      semanticFormatterCallback: (value) =>
                          '${value.round()} minutes',
                      onChanged: (value) => update(() => selected = value),
                    ),
                  ),
                  IconButton(
                    tooltip: 'One minute more',
                    onPressed: selected < 180
                        ? () => update(() => selected++)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selected.round()),
              child: const Text('Set duration'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) workbench.setMinutes(result);
  }

  Future<void> _confirmDelete(Session session) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this session?'),
        content: const Text(
          'Its focus time and any private timelapse will be removed from Stillwork.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await workbench.delete(session);
  }
}
