import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_lar/core/di/service_locator.dart';
import 'package:omni_lar/features/admin/presentation/cubit/account_access_cubit.dart';
import 'package:omni_lar/features/support/data/datasources/mock_support_datasource.dart';
import 'package:omni_lar/features/support/data/datasources/support_datasource.dart';
import 'package:omni_lar/features/support/domain/entities/support_models.dart';
import 'package:omni_lar/features/support/presentation/pages/new_support_ticket_page.dart';
import 'package:omni_lar/features/support/presentation/pages/support_chat_page.dart';
import 'package:omni_lar/features/support/presentation/widgets/admin_support_tab.dart';

void main() {
  late MockSupportDataSource ds;

  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    if (!sl.isRegistered<AccountAccessCubit>()) await initServiceLocator();
  });

  setUp(() {
    ds = MockSupportDataSource();
    sl.unregister<SupportDataSource>();
    sl.registerSingleton<SupportDataSource>(ds);
  });

  Future<void> pumpPage(WidgetTester tester, Widget page, {Size size = const Size(390, 844)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
  }

  testWidgets('conversa mostra as mensagens em várias linhas e envia nova', (tester) async {
    await pumpPage(tester, const SupportChatPage(ticketId: 'ticket_demo_1'));
    expect(find.text('Como convidar um morador?'), findsOneWidget);
    expect(
      find.textContaining('Em Ajustes › Casa › Moradores, toque em Convidar.\nO código vale por 7 dias.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'Deu certo!\nObrigado.');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(find.text('Deu certo!\nObrigado.'), findsOneWidget);
    expect(find.textContaining('Aguardando resposta'), findsOneWidget);
  });

  testWidgets('administração vê o painel com registros e análise por IA', (tester) async {
    await pumpPage(tester, const SupportChatPage(ticketId: 'ticket_demo_1', staff: true), size: const Size(1366, 900));
    expect(find.text('Analisar com IA'), findsOneWidget);
    expect(find.text('Sem registros'), findsOneWidget);
    await tester.tap(find.text('Analisar com IA'));
    await tester.pumpAndSettle();
    expect(find.text('Análise da IA'), findsOneWidget);
    await tester.tap(find.text('Usar rascunho'));
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, contains('Pode me contar'));
  });

  testWidgets('novo chamado de problema oferece os registros e o print', (tester) async {
    await pumpPage(tester, const NewSupportTicketPage(initialKind: SupportKind.bug));
    expect(find.text('Enviar registros técnicos'), findsOneWidget);
    expect(find.text('Anexar print de tela'), findsOneWidget);
    await tester.tap(find.text('Tirar dúvida'));
    await tester.pumpAndSettle();
    expect(find.text('Enviar registros técnicos'), findsNothing);
    expect(find.textContaining('resposta automática da IA'), findsOneWidget);
  });

  testWidgets('aba do painel lista os chamados abertos', (tester) async {
    await ds.createTicket(const NewSupportTicket(kind: SupportKind.bug, title: 'Tela branca', body: 'x'));
    await pumpPage(tester, const Scaffold(body: AdminSupportTab()), size: const Size(1366, 900));
    expect(find.text('Tela branca'), findsOneWidget);
    expect(find.text('Como convidar um morador?'), findsNothing); // respondido, fora do filtro inicial
    await tester.tap(find.text('Todos'));
    await tester.pumpAndSettle();
    expect(find.text('Como convidar um morador?'), findsOneWidget);
  });
}
