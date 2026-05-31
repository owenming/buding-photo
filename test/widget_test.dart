import 'package:flutter_test/flutter_test.dart';
import 'package:kid_photo_player/main.dart';

void main() {
  testWidgets('shows startup screen first', (tester) async {
    await tester.pumpWidget(const KidPhotoPlayerApp());
    await tester.pump();

    expect(find.text('宝宝相册'), findsOneWidget);
    expect(find.text('记录每一次长大'), findsOneWidget);
    expect(find.byType(StartupScreen), findsOneWidget);
  });
}
