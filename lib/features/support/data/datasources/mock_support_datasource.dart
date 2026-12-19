import 'dart:async';

import 'package:clock/clock.dart';

import '../../../../core/logging/app_log.dart';
import '../../domain/entities/help_article.dart';
import '../../domain/entities/support_models.dart';
import 'support_datasource.dart';

/// Chamados de demonstração, em memória (nada é enviado).
class MockSupportDataSource implements SupportDataSource {
  MockSupportDataSource({String Function()? currentUserId})
    : _currentUserId = currentUserId ?? (() => 'member_carlos') {
    final now = clock.now();
    final id = 'ticket_demo_1';
    _tickets[id] = SupportTicket(
      id: id,
      userId: _currentUserId(),
      kind: SupportKind.duvida,
      title: 'Como convidar um morador?',
      status: SupportStatus.answered,
      lastMessageAt: now.subtract(const Duration(hours: 2)),
      lastMessagePreview: 'Em Ajustes › Casa › Moradores, toque em Convidar.',
      lastMessageAuthor: SupportAuthor.staff,
      createdAt: now.subtract(const Duration(hours: 3)),
    );
    _messages[id] = [
      SupportMessage(
        id: 'msg_demo_1',
        ticketId: id,
        author: SupportAuthor.user,
        body: 'Oi! Quero chamar a Marina para a casa.\nOnde gero o convite?',
        createdAt: now.subtract(const Duration(hours: 3)),
      ),
      SupportMessage(
        id: 'msg_demo_2',
        ticketId: id,
        author: SupportAuthor.staff,
        body: 'Oi, Carlos!\nEm Ajustes › Casa › Moradores, toque em Convidar.\nO código vale por 7 dias.',
        createdAt: now.subtract(const Duration(hours: 2)),
      ),
    ];
  }

  final String Function() _currentUserId;
  final Map<String, SupportTicket> _tickets = {};
  final Map<String, List<SupportMessage>> _messages = {};
  final Map<String, List<AppLogEntry>> _logs = {};
  final _changes = StreamController<void>.broadcast();
  int _seq = 0;

  void _changed() => _changes.add(null);

  void _append(String ticketId, SupportAuthor author, String body, {SupportImage? image}) {
    final now = clock.now();
    _messages
        .putIfAbsent(ticketId, () => [])
        .add(
          SupportMessage(
            id: 'msg_mock_${++_seq}',
            ticketId: ticketId,
            author: author,
            body: body,
            createdAt: now,
            localImage: image?.bytes,
          ),
        );
    final t = _tickets[ticketId]!;
    _tickets[ticketId] = SupportTicket(
      id: t.id,
      userId: t.userId,
      kind: t.kind,
      title: t.title,
      status: switch (author) {
        SupportAuthor.user => SupportStatus.open,
        SupportAuthor.staff => SupportStatus.answered,
        SupportAuthor.ai => t.status,
      },
      hasLogs: t.hasLogs,
      lastMessageAt: now,
      lastMessagePreview: body.trim().isEmpty && image != null ? '[imagem]' : body.replaceAll(RegExp(r'\s+'), ' '),
      lastMessageAuthor: author,
      createdAt: t.createdAt,
      unread: author != SupportAuthor.user,
    );
    _changed();
  }

  @override
  Future<List<SupportTicket>> listMyTickets() async =>
      _tickets.values.toList()..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));

  @override
  Stream<void> watchMyTickets() => _changes.stream;

  @override
  Future<String> createTicket(NewSupportTicket ticket) async {
    final id = 'ticket_mock_${++_seq}';
    final now = clock.now();
    _tickets[id] = SupportTicket(
      id: id,
      userId: _currentUserId(),
      kind: ticket.kind,
      title: ticket.title,
      status: SupportStatus.open,
      hasLogs: ticket.logs.isNotEmpty,
      lastMessageAt: now,
      createdAt: now,
    );
    if (ticket.logs.isNotEmpty) _logs[id] = ticket.logs;
    _append(id, SupportAuthor.user, ticket.body);
    for (final image in ticket.images) {
      _append(id, SupportAuthor.user, '', image: image);
    }
    return id;
  }

  @override
  Future<void> attachLogs(String ticketId, List<AppLogEntry> logs) async {
    _logs[ticketId] = logs;
    final t = _tickets[ticketId];
    if (t != null) _tickets[ticketId] = t.copyWith(hasLogs: true);
    _changed();
  }

  @override
  Future<SupportTicket?> getTicket(String ticketId) async => _tickets[ticketId];

  @override
  Future<List<SupportMessage>> listMessages(String ticketId) async => List.of(_messages[ticketId] ?? const []);

  @override
  Stream<void> watchTicket(String ticketId) => _changes.stream;

  @override
  Future<void> sendMessage(String ticketId, String body, {SupportImage? image}) async {
    final t = _tickets[ticketId];
    if (t == null) return;
    _append(
      ticketId,
      t.userId == _currentUserId() ? SupportAuthor.user : SupportAuthor.staff,
      body.trim(),
      image: image,
    );
  }

  @override
  Future<String> attachmentUrl(String path) async =>
      throw UnsupportedError('Na demonstração a imagem fica em memória.');

  @override
  Future<void> setStatus(String ticketId, SupportStatus status) async {
    final t = _tickets[ticketId];
    if (t == null) return;
    _tickets[ticketId] = t.copyWith(status: status);
    _changed();
  }

  @override
  Future<void> markRead(String ticketId) async {
    final t = _tickets[ticketId];
    if (t != null && t.unread) _tickets[ticketId] = t.copyWith(unread: false);
  }

  @override
  Future<List<AppLogEntry>> getLogs(String ticketId) async => _logs[ticketId] ?? const [];

  @override
  Future<List<SupportTicket>> adminListTickets({SupportStatus? status, SupportKind? kind}) async => [
    for (final t in await listMyTickets())
      if ((status == null || t.status == status) && (kind == null || t.kind == kind))
        SupportTicket(
          id: t.id,
          userId: t.userId,
          kind: t.kind,
          title: t.title,
          status: t.status,
          hasLogs: t.hasLogs,
          lastMessageAt: t.lastMessageAt,
          lastMessagePreview: t.lastMessagePreview,
          lastMessageAuthor: t.lastMessageAuthor,
          createdAt: t.createdAt,
          unread: t.lastMessageAuthor == SupportAuthor.user,
          userName: 'Carlos (demonstração)',
        ),
  ];

  @override
  Stream<void> watchAllTickets() => _changes.stream;

  @override
  Future<SupportSuggestion?> suggest(String text) async {
    final lower = text.toLowerCase();
    final kind = lower.contains('erro') || lower.contains('não funciona') || lower.contains('trav')
        ? SupportKind.bug
        : lower.contains('como ') || lower.contains('onde ')
        ? SupportKind.duvida
        : SupportKind.melhoria;
    final firstLine = text.trim().split('\n').first;
    return SupportSuggestion(kind: kind, title: firstLine.length > 60 ? '${firstLine.substring(0, 60)}…' : firstLine);
  }

  @override
  Future<void> requestAutoAnswer(String ticketId) async {
    final t = _tickets[ticketId];
    if (t == null || t.kind != SupportKind.duvida) return;
    _append(
      ticketId,
      SupportAuthor.ai,
      'Na demonstração a resposta automática é só um exemplo.\n\n'
      'A equipe do Omni Lar vai olhar o seu chamado e responder aqui.',
    );
  }

  @override
  Future<HelpAnswer> ask(String question) async => const HelpAnswer(
    answer:
        'Na demonstração a pergunta não é enviada à IA. Veja abaixo os temas que falam disso, ou abra um chamado '
        'para ver como a conversa com a equipe funciona.',
    confident: false,
  );

  @override
  Future<SupportAnalysis> analyze(String ticketId) async => const SupportAnalysis(
    summary: 'Exemplo de análise: na demonstração nada é enviado à IA.',
    probableCause: 'Sem registros reais para analisar.',
    nextSteps: ['Peça à pessoa para descrever o que fez antes do erro.'],
    draftReply: 'Oi! Obrigado pelo aviso.\nPode me contar o que você fez logo antes do erro?',
  );
}
