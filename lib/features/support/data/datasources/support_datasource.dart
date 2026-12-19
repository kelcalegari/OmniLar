import '../../../../core/logging/app_log.dart';
import '../../domain/entities/help_article.dart';
import '../../domain/entities/support_models.dart';

/// Acesso aos chamados de suporte (migration 0129) e à IA do suporte
/// (função support-ai).
abstract class SupportDataSource {
  // Quem abriu
  Future<List<SupportTicket>> listMyTickets();
  Stream<void> watchMyTickets();
  Future<String> createTicket(NewSupportTicket ticket);
  Future<void> attachLogs(String ticketId, List<AppLogEntry> logs);

  // Os dois lados
  Future<SupportTicket?> getTicket(String ticketId);
  Future<List<SupportMessage>> listMessages(String ticketId);
  Stream<void> watchTicket(String ticketId);
  Future<void> sendMessage(String ticketId, String body, {SupportImage? image});

  /// Endereço temporário para mostrar um print de tela.
  Future<String> attachmentUrl(String path);
  Future<void> setStatus(String ticketId, SupportStatus status);
  Future<void> markRead(String ticketId);
  Future<List<AppLogEntry>> getLogs(String ticketId);

  // Administração
  Future<List<SupportTicket>> adminListTickets({SupportStatus? status, SupportKind? kind});
  Stream<void> watchAllTickets();

  // IA
  Future<SupportSuggestion?> suggest(String text);
  Future<void> requestAutoAnswer(String ticketId);
  Future<SupportAnalysis> analyze(String ticketId);

  /// Pergunta da Central de ajuda: a IA responde com base nos temas, sem
  /// abrir chamado e sem guardar a pergunta.
  Future<HelpAnswer> ask(String question);
}
