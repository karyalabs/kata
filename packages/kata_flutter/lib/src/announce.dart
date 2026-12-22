part of '../kata_flutter.dart';

/// Sends [message] to the platform's screen reader, unless it is empty.
void _announce(BuildContext context, String message) {
  if (message.isEmpty) {
    return;
  }
  unawaited(
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    ),
  );
}
