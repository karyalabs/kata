import 'package:kata/kata.dart';

/// Local actions offered by both labs.
const labCommands = [
  Choice('theme', 'Toggle theme'),
  Choice('export', 'Export events', enabled: false),
  Choice('clear', 'Clear recent events'),
];
