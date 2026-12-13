import 'package:flutter/widgets.dart';
import 'package:kata/inspection.dart';
import 'package:kata/inspection_service.dart';
import 'package:kata_flutter/kata_flutter.dart';

/// One service connection for the lifetime of the opted-in debug lab.
class LabInspection extends StatefulWidget {
  const LabInspection({super.key, required this.child});

  final Widget child;

  @override
  State<LabInspection> createState() => _LabInspectionState();
}

class _LabInspectionState extends State<LabInspection> {
  final _inspector = InteractionInspector();
  VoidCallback? _disconnect;

  @override
  void initState() {
    super.initState();
    _disconnect = exposeInspection(_inspector);
  }

  @override
  void dispose() {
    _disconnect?.call();
    _inspector.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KataInspectionScope(inspector: _inspector, child: widget.child);
}
