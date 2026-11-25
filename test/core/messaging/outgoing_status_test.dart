import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:social_media_app/core/messaging/outgoing_message_coordinator.dart';
import 'package:social_media_app/core/messaging/outgoing_status.dart';
import 'package:social_media_app/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('pending state is visible and failure can retry', (tester) async {
    var retries = 0;
    Future<void> show(OutgoingPhase phase) => tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: OutgoingStatus(phase: phase, onRetry: () => retries++),
        ),
      ),
    );

    await show(OutgoingPhase.uploading);
    expect(find.text('Sending…'), findsOneWidget);
    await show(OutgoingPhase.failed);
    expect(find.textContaining('Failed to send'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    expect(retries, 1);
  });
}
