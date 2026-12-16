import 'dart:convert';
import 'dart:io';

import 'package:kata/inspection.dart';
import 'package:kata/inspection_service.dart';
import 'package:kata/kata.dart';

/// Local debug host for testing the DevTools panel without a device.
Future<void> main() async {
  const projects = [
    Choice('atlas', 'Atlas'),
    Choice('archive', 'Archive', enabled: false),
    Choice('orbit', 'Orbit'),
    Choice('mesa', 'Mesa'),
  ];
  final list = SelectionController(projects);
  final picker = PickerController(projects, mode: PickerMode.multiple);
  final inspector = InteractionInspector(historyLimit: 8);
  final disconnect = exposeInspection(inspector);
  if (disconnect == null) {
    throw StateError('Run this example on the debug Dart VM.');
  }

  var editing = false;
  inspector.watchSelection(list, readFocus: () => !editing);
  final tags = inspector.watchPicker(picker, readFocus: () => editing);
  list.apply(const Select('atlas'));
  list.apply(const MoveActive(by: 1));
  list.apply(const Select('archive'));
  stdout.writeln('Enter tags, next, toggle, close, detach or quit.');

  try {
    await for (final command
        in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
      switch (command) {
        case 'tags':
          editing = true;
          picker.apply(const OpenPicker());
        case 'next':
          if (editing) {
            picker.apply(const MoveActive(by: 1));
          } else {
            list.apply(const MoveActive(by: 1));
          }
        case 'toggle':
          if (editing) {
            picker.apply(const Commit());
          } else {
            list.apply(Toggle(list.state.active!));
          }
        case 'close':
          editing = false;
          picker.apply(const DismissPicker());
        case 'detach':
          editing = false;
          inspector.detach(tags);
        case 'quit':
          return;
      }
    }
  } finally {
    disconnect();
    inspector.dispose();
    picker.dispose();
    list.dispose();
  }
}
