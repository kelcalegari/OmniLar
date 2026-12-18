import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_lar/features/support/domain/entities/support_models.dart';
import 'package:omni_lar/features/support/presentation/widgets/support_widgets.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets('balão mostra as quebras de linha como foram escritas', (tester) async {
    final message = SupportMessage(
      id: '1',
      ticketId: 't',
      author: SupportAuthor.user,
      body: 'linha um\nlinha dois\nlinha três',
      createdAt: DateTime(2026, 12, 18, 15),
    );
    await tester.pumpWidget(_wrap(SupportMessageBubble(message: message)));
    final text = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(text.data, 'linha um\nlinha dois\nlinha três');
    final oneLine = tester.getSize(find.byType(SelectableText)).height;
    expect(oneLine, greaterThan(40)); // três linhas, não uma
    expect(find.text('Você'), findsOneWidget);
  });

  testWidgets('resposta da IA vem identificada', (tester) async {
    final message = SupportMessage(
      id: '1',
      ticketId: 't',
      author: SupportAuthor.ai,
      body: 'Vá em Ajustes.',
      createdAt: DateTime(2026, 12, 18),
    );
    await tester.pumpWidget(_wrap(SupportMessageBubble(message: message)));
    expect(find.text('Resposta automática (IA)'), findsOneWidget);
  });

  Future<(TextEditingController, List<String>)> pumpComposer(WidgetTester tester, TargetPlatform platform) async {
    final controller = TextEditingController();
    final sent = <String>[];
    await tester.pumpWidget(
      _wrap(
        Align(
          alignment: Alignment.bottomCenter,
          child: SupportComposer(
            controller: controller,
            platform: platform,
            onSend: () async => sent.add(controller.text),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    return (controller, sent);
  }

  testWidgets('no computador, Enter envia e Shift+Enter pula linha', (tester) async {
    final (controller, sent) = await pumpComposer(tester, TargetPlatform.windows);
    await tester.enterText(find.byType(TextField), 'primeira');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(sent, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, hasLength(1));
    expect(find.text('Enter envia · Shift+Enter pula linha'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('no celular, Enter não envia (só o botão)', (tester) async {
    final (controller, sent) = await pumpComposer(tester, TargetPlatform.android);
    await tester.enterText(find.byType(TextField), 'texto');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, isEmpty);
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pump();
    expect(sent, ['texto']);
    controller.dispose();
  });

  testWidgets('campo aceita várias linhas e cresce até 6', (tester) async {
    final (controller, _) = await pumpComposer(tester, TargetPlatform.android);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.minLines, 1);
    expect(field.maxLines, 6);
    expect(field.keyboardType, TextInputType.multiline);
    controller.dispose();
  });

  test('Enter envia só em computador', () {
    expect(supportEnterSends(TargetPlatform.windows), isTrue);
    expect(supportEnterSends(TargetPlatform.macOS), isTrue);
    expect(supportEnterSends(TargetPlatform.android), isFalse);
    expect(supportEnterSends(TargetPlatform.iOS), isFalse);
  });
}
