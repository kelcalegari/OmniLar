import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/widgets/startup_error_app.dart';

void main() {
  testWidgets('avisa que não abriu e deixa tentar de novo', (tester) async {
    var retries = 0;
    await tester.pumpWidget(StartupErrorApp(onRetry: () async => retries++));
    expect(find.textContaining('Não foi possível abrir'), findsOneWidget);
    await tester.tap(find.text('Tentar de novo'));
    await tester.pumpAndSettle();
    expect(retries, 1);
    expect(find.text('Tentar de novo'), findsOneWidget);
  });
}
