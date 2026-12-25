import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stickers/src/data/crop_shape.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("shapes fill their area", () {
    const rect = Rect.fromLTWH(10, 20, 200, 100);
    for (final shape in CropShape.values) {
      final path = shape.path(rect);
      final bounds = path.getBounds();
      for (final (actual, expected) in [
        (bounds.left, rect.left),
        (bounds.top, rect.top),
        (bounds.right, rect.right),
        (bounds.bottom, rect.bottom),
      ]) {
        expect(actual, closeTo(expected, 4), reason: "$shape");
      }
      expect(path.contains(rect.center), isTrue, reason: "$shape");
    }
  });

  testWidgets("a mask is only visible inside of the crop", (tester) async {
    await tester.runAsync(() async {
      expect(await shapeMask(CropShape.rectangle, aspectRatio: 1, stretch: false), isNull);
      final mask = (await shapeMask(CropShape.circle, aspectRatio: 2, stretch: false))!;
      int at(int x, int y) => mask[y * 512 + x];
      expect(at(256, 256), 255);
      expect(at(5, 256), 255);
      // The crop is half as high as the sticker.
      expect(at(256, 100), 0);
      expect(at(10, 135), 0);
      final stretched = (await shapeMask(CropShape.circle, aspectRatio: 2, stretch: true))!;
      expect(stretched[100 * 512 + 256], 255);
    });
  });
}
