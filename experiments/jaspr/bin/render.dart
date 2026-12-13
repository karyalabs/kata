import 'dart:io';

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:kata_jaspr_trial/controlled.dart';
import 'package:kata_jaspr_trial/trial.dart';

Future<void> main() async {
  const controlled = bool.fromEnvironment('controlled');
  Jaspr.initializeApp();
  final result = await renderComponent(
    const Document(
      title: 'Kata · Jaspr trial',
      lang: 'en',
      head: [
        link(rel: 'stylesheet', href: 'trial.css'),
        script(src: 'main.client.dart.js', defer: true),
      ],
      body: main_(id: 'app', [if (controlled) ControlledTrial() else Trial()]),
    ),
  );
  if (result.statusCode != 200) {
    throw StateError('Server render failed with HTTP ${result.statusCode}');
  }

  final output = controlled ? 'build/controlled' : 'build';
  await File('$output/index.html').writeAsBytes(result.body);
  await File('web/trial.css').copy('$output/trial.css');
  final bundle = await File('$output/main.client.dart.js').readAsBytes();
  stdout.writeln('HTML ${result.body.length} bytes');
  stdout.writeln(
    'JS ${bundle.length} bytes, ${gzip.encode(bundle).length} gzip',
  );
}
