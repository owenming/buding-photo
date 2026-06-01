import 'package:flutter_test/flutter_test.dart';
import 'package:kid_photo_player/main.dart';

void main() {
  testWidgets('shows card style home screen', (tester) async {
    await tester.pumpWidget(const KidPhotoPlayerApp());
    await tester.pump();

    expect(find.text('宝宝照片'), findsOneWidget);
    expect(find.text('正在整理相册，稍等一下'), findsOneWidget);
  });
}
