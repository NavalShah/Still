import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'media.dart';
import 'session_store.dart';
import 'views.dart';
import 'workbench.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const Stillwork());
}

class Stillwork extends StatefulWidget {
  const Stillwork({super.key});

  @override
  State<Stillwork> createState() => _StillworkState();
}

class _StillworkState extends State<Stillwork> {
  late Future<Workbench> _loading = _open();
  Workbench? _workbench;

  Future<Workbench> _open() async {
    final directory = await getApplicationSupportDirectory();
    const media = NativeMedia();
    final root = Directory('${directory.path}/stillwork');
    await root.create(recursive: true);
    await media.prepareStorage(root.path);
    final workbench = Workbench(SessionStore(root, media), media);
    try {
      await workbench.load();
      if (mounted) {
        _workbench = workbench;
      } else {
        workbench.dispose();
      }
      return workbench;
    } on Object {
      workbench.dispose();
      rethrow;
    }
  }

  @override
  void dispose() {
    _workbench?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Stillwork',
    theme: stillworkTheme(),
    debugShowCheckedModeBanner: false,
    home: FutureBuilder(
      future: _loading,
      builder: (context, snapshot) {
        final workbench = snapshot.data;
        if (workbench != null) return StillworkViews(workbench: workbench);
        return Scaffold(
          body: Center(
            child: snapshot.hasError
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Stillwork could not open its local storage.',
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => setState(() => _loading = _open()),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  )
                : const CircularProgressIndicator(),
          ),
        );
      },
    ),
  );
}
