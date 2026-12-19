import '../../../../core/logging/app_log.dart';
import '../../domain/entities/help_article.dart';
import '../../domain/entities/support_models.dart';
import 'support_datasource.dart';

/// Troca entre o Supabase e a demonstração (dados de exemplo em memória).
class DynamicSupportDataSource implements SupportDataSource {
  final SupportDataSource remote;
  final SupportDataSource mock;
  final bool Function() isDemoMode;

  DynamicSupportDataSource({required this.remote, required this.mock, required this.isDemoMode});

  SupportDataSource get _active => isDemoMode() ? mock : remote;

  @override
  Future<List<SupportTicket>> listMyTickets() => _active.listMyTickets();

  @override
  Stream<void> watchMyTickets() => _active.watchMyTickets();

  @override
  Future<String> createTicket(NewSupportTicket ticket) => _active.createTicket(ticket);

  @override
  Future<void> attachLogs(String ticketId, List<AppLogEntry> logs) => _active.attachLogs(ticketId, logs);

  @override
  Future<SupportTicket?> getTicket(String ticketId) => _active.getTicket(ticketId);

  @override
  Future<List<SupportMessage>> listMessages(String ticketId) => _active.listMessages(ticketId);

  @override
  Stream<void> watchTicket(String ticketId) => _active.watchTicket(ticketId);

  @override
  Future<void> sendMessage(String ticketId, String body, {SupportImage? image}) =>
      _active.sendMessage(ticketId, body, image: image);

  @override
  Future<String> attachmentUrl(String path) => _active.attachmentUrl(path);

  @override
  Future<void> setStatus(String ticketId, SupportStatus status) => _active.setStatus(ticketId, status);

  @override
  Future<void> markRead(String ticketId) => _active.markRead(ticketId);

  @override
  Future<List<AppLogEntry>> getLogs(String ticketId) => _active.getLogs(ticketId);

  @override
  Future<List<SupportTicket>> adminListTickets({SupportStatus? status, SupportKind? kind}) =>
      _active.adminListTickets(status: status, kind: kind);

  @override
  Stream<void> watchAllTickets() => _active.watchAllTickets();

  @override
  Future<SupportSuggestion?> suggest(String text) => _active.suggest(text);

  @override
  Future<void> requestAutoAnswer(String ticketId) => _active.requestAutoAnswer(ticketId);

  @override
  Future<SupportAnalysis> analyze(String ticketId) => _active.analyze(ticketId);

  @override
  Future<HelpAnswer> ask(String question) => _active.ask(question);
}
