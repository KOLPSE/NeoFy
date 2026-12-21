import 'package:flutter_test/flutter_test.dart';
import 'package:neofy_android/main.dart';

void main() {
  testWidgets('la pantalla vacia arranca sin excepciones', (tester) async {
    await tester.pumpWidget(const NeofyAndroid());
    expect(tester.takeException(), isNull);
  });
}
