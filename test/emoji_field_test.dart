import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/widgets/emoji_field.dart';

void main() {
  setUp(() => packs = []);

  testWidgets("accepts up to 3 emojis and nothing else", (tester) async {
    final controller = TextEditingController(text: "❤");
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: EmojiSheet(controller: controller)),
      ),
    );
    Future<String> enter(String text) async {
      await tester.enterText(find.byType(TextField), text);
      return controller.text;
    }

    expect(await enter("a❤ 1"), "❤");
    expect(await enter("❤😀👍🏽"), "❤😀👍🏽");
    expect(await enter("❤😀👍🏽👨‍👩‍👧"), "😀👍🏽👨‍👩‍👧");
    expect(await enter(""), "");
  });

  testWidgets("emojis are chosen from a list", (tester) async {
    final controller = TextEditingController(text: "❤");
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: EmojiField(controller: controller)),
      ),
    );
    await tester.tap(find.byType(EmojiField));
    await tester.pumpAndSettle();
    final grid = find.byType(GridView);
    await tester.tap(find.descendant(of: grid, matching: find.text("😀")));
    await tester.tap(find.descendant(of: grid, matching: find.text("😃")));
    await tester.tap(find.descendant(of: grid, matching: find.text("😄")));
    expect(controller.text, "😀😃😄");
    await tester.pump();
    await tester.tap(find.descendant(of: grid, matching: find.text("😃")));
    expect(controller.text, "😀😄");
    await tester.tap(find.text("Done"));
    await tester.pumpAndSettle();
    expect(find.byType(EmojiSheet), findsNothing);
  });
}
