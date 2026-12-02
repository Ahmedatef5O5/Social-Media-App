import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:social_media_app/core/chat_shared/helpers/message_reaction_preview_helper.dart';

void main() {
  testWidgets('file reaction preview fits narrow chat tiles', (tester) async {
    for (final width in [150.0, 220.0, 320.0]) {
      for (final preview in [
        'Mohamed atev II reacted with ❤️ to 📄long_file_name.pdf',
        'محمد تفاعل بـ ❤️ على 📄اسم_ملف_طويل.pdf',
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: MediaQuery(
                    data: const MediaQueryData(
                      textScaler: TextScaler.linear(1.3),
                    ),
                    child:
                        MessageReactionPreviewHelper.buildReactionPreviewWidget(
                          rawPreview: preview,
                          style: const TextStyle(fontSize: 13),
                        ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: '$width $preview');
      }
    }
  });
}
