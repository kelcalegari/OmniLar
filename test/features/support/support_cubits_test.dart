import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/logging/app_log.dart';
import 'package:omni_lar/features/support/data/datasources/mock_support_datasource.dart';
import 'package:omni_lar/features/support/domain/entities/support_models.dart';
import 'package:omni_lar/features/support/presentation/cubit/new_support_ticket_cubit.dart';
import 'package:omni_lar/features/support/presentation/cubit/support_chat_cubit.dart';
import 'package:omni_lar/features/support/presentation/cubit/support_list_cubit.dart';

/// Conta as chamadas que importam para os testes.
class _CountingDataSource extends MockSupportDataSource {
  int markReadCalls = 0;
  NewSupportTicket? lastCreated;

  @override
  Future<void> markRead(String ticketId) async {
    markReadCalls++;
    await super.markRead(ticketId);
  }

  @override
  Future<String> createTicket(NewSupportTicket ticket) {
    lastCreated = ticket;
    return super.createTicket(ticket);
  }
}

SupportImage _png() => SupportImage(bytes: Uint8List.fromList([1, 2, 3]), contentType: 'image/png', name: 'a.png');

void main() {
  group('NewSupportTicketCubit', () {
    test('bug leva os registros recentes; desligado, não leva', () async {
      final log = AppLog()
        ..info('tela', '/casa')
        ..warning('bloc:X', 'falhou');
      final ds = _CountingDataSource();
      final cubit = NewSupportTicketCubit(ds, initialKind: SupportKind.bug, log: log);
      await cubit.submit(title: 'Erro', body: 'Travou ao salvar');
      expect(ds.lastCreated!.logs.length, 2);
      expect(cubit.state.createdTicketId, isNotNull);

      final cubit2 = NewSupportTicketCubit(ds, initialKind: SupportKind.bug, log: log)..setAttachLogs(false);
      await cubit2.submit(title: 'Erro', body: 'Travou de novo');
      expect(ds.lastCreated!.logs, isEmpty);
    });

    test('dúvida não leva registros e título vem da primeira linha', () async {
      final log = AppLog()..info('tela', '/casa');
      final ds = _CountingDataSource();
      final cubit = NewSupportTicketCubit(ds, initialKind: SupportKind.duvida, log: log);
      await cubit.submit(title: '', body: 'Como convido alguém?\nNão achei o botão.');
      expect(ds.lastCreated!.logs, isEmpty);
      expect(ds.lastCreated!.title, 'Como convido alguém?');
      expect(ds.lastCreated!.body, 'Como convido alguém?\nNão achei o botão.');
    });

    test('sem tipo não envia', () async {
      final ds = _CountingDataSource();
      final cubit = NewSupportTicketCubit(ds);
      await cubit.submit(title: 't', body: 'b');
      expect(cubit.state.errorMessage, 'Escolha o tipo do chamado.');
      expect(ds.lastCreated, isNull);
    });

    test('prints: até 3, e vão junto com o chamado', () async {
      final ds = _CountingDataSource();
      final cubit = NewSupportTicketCubit(ds, initialKind: SupportKind.bug, log: AppLog());
      for (var i = 0; i < 4; i++) {
        cubit.addImage(_png());
      }
      expect(cubit.state.images.length, 3);
      expect(cubit.state.errorMessage, contains('até 3'));
      cubit.removeImage(0);
      await cubit.submit(title: 'Tela quebrada', body: 'Veja o print');
      expect(ds.lastCreated!.images.length, 2);
      final messages = await ds.listMessages(cubit.state.createdTicketId!);
      expect(messages.where((m) => m.hasImage).length, 2);
    });

    test('sugestão troca o tipo só se a pessoa não escolheu', () async {
      final ds = _CountingDataSource();
      final cubit = NewSupportTicketCubit(ds);
      await cubit.suggest('O app deu erro e não funciona quando fecho o ciclo');
      expect(cubit.state.kind, SupportKind.bug);

      final chosen = NewSupportTicketCubit(ds, initialKind: SupportKind.melhoria);
      await chosen.suggest('O app deu erro e não funciona quando fecho o ciclo');
      expect(chosen.state.kind, SupportKind.melhoria);
      expect(chosen.state.suggestion?.kind, SupportKind.bug);
    });
  });

  group('SupportChatCubit', () {
    test('carrega, manda mensagem de várias linhas e marca lido uma vez por mensagem nova', () async {
      final ds = _CountingDataSource();
      final cubit = SupportChatCubit(ds, ticketId: 'ticket_demo_1');
      await cubit.load();
      expect(cubit.state.status, SupportLoadStatus.success);
      expect(cubit.state.messages.length, 2);
      expect(ds.markReadCalls, 1);

      expect(await cubit.send('Obrigado!\nFuncionou.'), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.messages.last.body, 'Obrigado!\nFuncionou.');
      expect(cubit.state.ticket!.status, SupportStatus.open);
      final callsAfterSend = ds.markReadCalls;

      // Nova atualização sem mensagem nova não marca de novo (sem laço)
      await ds.markRead('ticket_demo_1');
      await Future<void>.delayed(Duration.zero);
      expect(ds.markReadCalls, callsAfterSend + 1);
      await cubit.close();
    });

    test('mensagem vazia não sai', () async {
      final cubit = SupportChatCubit(_CountingDataSource(), ticketId: 'ticket_demo_1');
      await cubit.load();
      expect(await cubit.send('   \n  '), isFalse);
      await cubit.close();
    });

    test('print de tela entra na conversa', () async {
      final cubit = SupportChatCubit(_CountingDataSource(), ticketId: 'ticket_demo_1');
      await cubit.load();
      expect(await cubit.sendImage(_png(), body: 'olha'), isTrue);
      expect(cubit.state.messages.last.hasImage, isTrue);
      expect(cubit.state.messages.last.body, 'olha');
      await cubit.close();
    });

    test('resposta automática chega para dúvida', () async {
      final ds = _CountingDataSource();
      final id = await ds.createTicket(
        const NewSupportTicket(kind: SupportKind.duvida, title: 'Dúvida', body: 'Como?'),
      );
      final cubit = SupportChatCubit(ds, ticketId: id);
      await cubit.load();
      await cubit.requestAutoAnswer();
      expect(cubit.state.messages.last.author, SupportAuthor.ai);
      expect(cubit.state.waitingAutoAnswer, isFalse);
      await cubit.close();
    });

    test('administração vê registros e análise', () async {
      final ds = _CountingDataSource();
      final log = AppLog()..error('flutter', StateError('quebrou'));
      final id = await ds.createTicket(
        NewSupportTicket(kind: SupportKind.bug, title: 'Erro', body: 'x', logs: log.recent()),
      );
      final cubit = SupportChatCubit(ds, ticketId: id, staff: true);
      await cubit.load();
      await cubit.loadLogs();
      expect(cubit.state.logs!.single.level, AppLogLevel.error);
      await cubit.analyze();
      expect(cubit.state.analysis!.draftReply, isNotEmpty);
      await cubit.close();
    });
  });

  group('SupportListCubit', () {
    test('admin filtra por situação', () async {
      final ds = _CountingDataSource();
      await ds.createTicket(const NewSupportTicket(kind: SupportKind.bug, title: 'Erro', body: 'x'));
      final cubit = SupportListCubit(ds, admin: true);
      await cubit.load();
      expect(cubit.state.tickets.length, 2);
      await cubit.setFilters(status: SupportStatus.open);
      expect(cubit.state.tickets.map((t) => t.title), ['Erro']);
      expect(cubit.state.tickets.single.unread, isTrue);
      await cubit.close();
    });
  });
}
