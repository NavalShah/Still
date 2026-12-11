part of 'views.dart';

class _Recording extends StatelessWidget {
  const _Recording({required this.workbench, required this.session});

  final Workbench workbench;
  final Session session;

  @override
  Widget build(BuildContext context) {
    final running = workbench.running;
    final breakTime = workbench.inBreak;
    final dim = workbench.dimmed;
    final timer = _timerText(
      session.displayAt(workbench.elapsedMs),
      roundUp: session.mode != FocusMode.stopwatch,
    );
    final prep = workbench.busy || workbench.cameraBusy;
    final status = !running
        ? 'Paused'
        : breakTime
        ? 'Break'
        : session.shot == Shot.timer
        ? 'Timer running'
        : 'Capturing focus';
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: dim ? const Color(0xFF101310) : _dark,
        body: SafeArea(
          child: _Page(
            children: [
              Row(
                children: [
                  const Expanded(child: _Brand(dark: true)),
                  if (running)
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: _sage),
                      onPressed: workbench.toggleDim,
                      icon: Icon(
                        dim
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                      ),
                      label: Text(dim ? 'Restore brightness' : 'Dim screen'),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                session.title,
                style: const TextStyle(color: _light, fontSize: 22),
              ),
              const SizedBox(height: 12),
              if (!dim && workbench.camera != null) ...[
                _Framing(controller: workbench.camera, compact: true),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  const Icon(Icons.circle, color: _sage, size: 9),
                  const SizedBox(width: 8),
                  Text(
                    status,
                    style: const TextStyle(
                      color: _sage,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              Semantics(
                label: session.mode == FocusMode.stopwatch
                    ? 'Elapsed time'
                    : 'Time remaining',
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      timer,
                      style: TextStyle(
                        color: dim ? const Color(0xFFAAB1A6) : _light,
                        fontSize: 92,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -4,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
              if (breakTime)
                const Text(
                  'Focus resumes when the break ends.',
                  style: TextStyle(color: _light),
                ),
              if (workbench.sessionMessage case final message?) ...[
                const SizedBox(height: 8),
                Text(message, style: const TextStyle(color: _light)),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _sage,
                      foregroundColor: _dark,
                      disabledBackgroundColor: _viewfinder,
                      disabledForegroundColor: _light,
                    ),
                    onPressed: prep
                        ? null
                        : running
                        ? workbench.pause
                        : () => workbench.resume(),
                    icon: Icon(
                      running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    ),
                    label: Text(
                      running
                          ? 'Pause'
                          : prep
                          ? 'Opening…'
                          : 'Resume',
                    ),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _light,
                      side: const BorderSide(color: _light),
                    ),
                    onPressed: prep ? null : workbench.finish,
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Finish'),
                  ),
                ],
              ),
              if (!running && session.shot != Shot.timer)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(foregroundColor: _sage),
                    onPressed: prep
                        ? null
                        : () => workbench.resume(timerOnly: true),
                    child: const Text('Continue with timer only'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Summary extends StatefulWidget {
  const _Summary({
    super.key,
    required this.workbench,
    required this.session,
    required this.delete,
  });

  final Workbench workbench;
  final Session session;
  final VoidCallback delete;

  @override
  State<_Summary> createState() => _SummaryState();
}

class _SummaryState extends State<_Summary> {
  bool _sending = false;

  Future<void> _send({required bool save}) async {
    setState(() => _sending = true);
    final workbench = widget.workbench;
    final path = workbench.store.clip(widget.session).path;
    try {
      if (save) {
        await workbench.media.save(path);
        if (mounted) {
          _message('Saved to ${Platform.isIOS ? 'Photos' : 'Gallery'}.');
        }
      } else {
        await workbench.media.share(path);
      }
    } on PlatformException catch (error) {
      if (mounted) {
        _message(
          error.message ??
              'The video could not be ${save ? 'saved' : 'shared'}.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final workbench = widget.workbench;
    final session = widget.session;
    final busy = workbench.busy || _sending;
    final pending = session.status == SessionStatus.pending;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) workbench.closeSummary();
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: _paper,
          leading: IconButton(
            tooltip: 'Back',
            onPressed: busy ? null : workbench.closeSummary,
            icon: const Icon(Icons.arrow_back),
          ),
          title: const Text('Session summary'),
        ),
        body: SafeArea(
          top: false,
          child: _Page(
            children: [
              Text(
                session.title,
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 4),
              Text(
                '${_duration(session.focusAt(session.activeMs))} of focus · ${session.mode.label}',
              ),
              const SizedBox(height: 18),
              if (workbench.busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
                Text(
                  pending
                      ? 'Finishing your session…'
                      : 'Updating your history…',
                ),
              ] else if (pending) ...[
                _Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      workbench.sessionMessage ??
                          'Your frames are available to export.',
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => workbench.retry(session),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry export'),
                ),
              ] else if (session.video) ...[
                _Playback(file: workbench.store.clip(session)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: busy ? null : () => _send(save: true),
                      icon: const Icon(Icons.save_alt),
                      label: Text(
                        Platform.isIOS ? 'Save to Photos' : 'Save to Gallery',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => _send(save: false),
                      icon: const Icon(Icons.ios_share),
                      label: const Text('Share'),
                    ),
                  ],
                ),
              ] else
                _Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      session.shot == Shot.timer
                          ? 'Your focus time is saved in History.'
                          : 'No frames were captured. Your focus time is saved in History.',
                    ),
                  ),
                ),
              if (!busy) ...[
                if (!pending)
                  if (workbench.sessionMessage case final message?)
                    Text(message),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: widget.delete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete session'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Playback extends StatefulWidget {
  const _Playback({required this.file});

  final File file;

  @override
  State<_Playback> createState() => _PlaybackState();
}

class _PlaybackState extends State<_Playback> {
  late final VideoPlayerController _player = VideoPlayerController.file(
    widget.file,
  );
  late final Future<void> _loading = _player.initialize();
  bool _failed = false;

  @override
  void dispose() {
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _toggle() async {
    try {
      final value = _player.value;
      if (value.isPlaying) {
        await _player.pause();
      } else {
        if (value.position >= value.duration) {
          await _player.seekTo(Duration.zero);
        }
        await _player.play();
      }
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _loading,
    builder: (context, snapshot) {
      if (snapshot.hasError || _failed) {
        return const Text('This clip could not be played.');
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      return ValueListenableBuilder(
        valueListenable: _player,
        builder: (context, value, _) {
          if (value.hasError) {
            return const Text('This clip could not be played.');
          }
          return Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: AspectRatio(
                  aspectRatio: value.aspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      VideoPlayer(_player),
                      Align(
                        alignment: Alignment.bottomLeft,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: FilledButton.tonalIcon(
                            onPressed: _toggle,
                            icon: Icon(
                              value.isPlaying ? Icons.pause : Icons.play_arrow,
                            ),
                            label: Text(
                              value.isPlaying ? 'Pause clip' : 'Play clip',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
