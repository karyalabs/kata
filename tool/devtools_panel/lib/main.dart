import 'package:devtools_extensions/devtools_extensions.dart';
import 'package:material_ui/material_ui.dart';

import 'panel.dart';

void main() {
  runApp(const DevToolsExtension(child: _Connection()));
}

class _Connection extends StatelessWidget {
  const _Connection();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: serviceManager.isolateManager.mainIsolate,
      builder: (context, isolate, _) {
        final service = serviceManager.service;
        final id = isolate?.id;
        if (service == null || id == null) {
          return const Center(child: Text('Connect DevTools to a debug app.'));
        }

        return InspectionPanel(
          key: ValueKey((service, id)),
          request: (parameters) async {
            if (serviceManager.isMainIsolatePaused) {
              throw const PanelMessage(
                'Resume the app to inspect interactions.',
              );
            }
            final response = await service.callServiceExtension(
              'ext.kata.inspect',
              isolateId: id,
              args: parameters,
            );
            return response.json!;
          },
        );
      },
    );
  }
}
