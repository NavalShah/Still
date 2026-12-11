part of 'views.dart';

class _Framing extends StatelessWidget {
  const _Framing({
    this.controller,
    this.busy = false,
    this.timerOnly = false,
    this.compact = false,
    this.message,
    this.open,
  });

  final CameraController? controller;
  final bool busy;
  final bool timerOnly;
  final bool compact;
  final String? message;
  final VoidCallback? open;

  @override
  Widget build(BuildContext context) {
    final camera = controller;
    final size = camera?.value.previewSize;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: compact
              ? 150
              : camera == null
              ? 540
              : 290,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: ColoredBox(
            color: _viewfinder,
            child: camera == null || size == null
                ? ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 145,
                      minWidth: double.infinity,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (busy)
                            const CircularProgressIndicator(color: _sage)
                          else ...[
                            Text(
                              message ??
                                  (timerOnly
                                      ? 'Camera is off'
                                      : 'Preview unavailable'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: _light),
                            ),
                            if (open != null)
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: _sage,
                                ),
                                onPressed: open,
                                child: Text(
                                  timerOnly
                                      ? 'Open camera'
                                      : 'Try camera again',
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  )
                : AspectRatio(
                    aspectRatio: 0.75,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipRect(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: size.shortestSide,
                              height: size.longestSide,
                              child: CameraPreview(camera),
                            ),
                          ),
                        ),
                        const IgnorePointer(
                          child: CustomPaint(painter: _Corners()),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _Corners extends CustomPainter {
  const _Corners();

  @override
  void paint(Canvas canvas, Size size) {
    const offset = 13.0;
    const length = 15.0;
    final paint = Paint()
      ..color = const Color(0xBBF5F2EB)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    for (final x in [offset, size.width - offset]) {
      for (final y in [offset, size.height - offset]) {
        final dx = x == offset ? length : -length;
        final dy = y == offset ? length : -length;
        final path = Path()
          ..moveTo(x, y + dy)
          ..lineTo(x, y)
          ..lineTo(x + dx, y);
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Corners oldDelegate) => false;
}

class _Brand extends StatelessWidget {
  const _Brand({this.dark = false});

  final bool dark;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: dark ? _sage : _green,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          Icons.filter_center_focus_rounded,
          color: dark ? _dark : Colors.white,
          size: 20,
        ),
      ),
      const SizedBox(width: 9),
      Flexible(
        child: Text(
          'Stillwork',
          style: TextStyle(
            color: dark ? _light : _ink,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ],
  );
}

class _Page extends StatelessWidget {
  const _Page({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: _card,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: _line),
    ),
    child: child,
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => _Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: Theme.of(context).textTheme.headlineLarge
                  ?.copyWith(color: _green),
            ),
          ),
          Text(label, style: const TextStyle(color: _muted)),
        ],
      ),
    ),
  );
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tap,
    this.thumbnail,
    this.delete,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final File? thumbnail;
  final VoidCallback tap;
  final VoidCallback? delete;

  @override
  Widget build(BuildContext context) {
    final file = thumbnail;
    final fallback = ColoredBox(
      color: _paper,
      child: Icon(icon, color: _green, size: 21),
    );
    return _Card(
      child: ListTile(
        onTap: tap,
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 44,
            height: 52,
            child: file == null
                ? fallback
                : Image.file(
                    file,
                    fit: BoxFit.cover,
                    cacheWidth: 120,
                    errorBuilder: (_, _, _) => fallback,
                  ),
          ),
        ),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle),
        trailing: delete == null
            ? const Icon(Icons.chevron_right)
            : IconButton(
                tooltip: 'Delete $title',
                onPressed: delete,
                icon: const Icon(Icons.delete_outline),
              ),
      ),
    );
  }
}

String _duration(int ms) {
  final duration = Duration(milliseconds: ms);
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final seconds = duration.inSeconds.remainder(60);
  if (hours > 0) return '$hours h $minutes min';
  if (minutes > 0) return '$minutes min $seconds s';
  return '$seconds s';
}

String _timerText(int ms, {required bool roundUp}) {
  final duration = Duration(seconds: roundUp ? (ms + 999) ~/ 1000 : ms ~/ 1000);
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '${duration.inHours == 0 ? '' : '${duration.inHours}:'}$minutes:$seconds';
}
