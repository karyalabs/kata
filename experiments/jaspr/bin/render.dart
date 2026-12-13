import 'dart:io';

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:kata_jaspr_trial/trial.dart';

Future<void> main() async {
  Jaspr.initializeApp();
  final result = await renderComponent(
    const Document(
      title: 'Kata · Jaspr trial',
      lang: 'en',
      head: [
        link(rel: 'stylesheet', href: 'trial.css'),
        script(src: 'main.client.dart.js', defer: true),
      ],
      body: main_(id: 'app', [Trial()]),
    ),
  );
  if (result.statusCode != 200) {
    throw StateError('Server render failed with HTTP ${result.statusCode}');
  }

  await File('build/index.html').writeAsBytes(result.body);
  await File('web/trial.css').copy('build/trial.css');
  final bundle = await File('build/main.client.dart.js').readAsBytes();
  stdout.writeln('HTML ${result.body.length} bytes');
  stdout.writeln(
    'JS ${bundle.length} bytes, ${gzip.encode(bundle).length} gzip',
  );
}
