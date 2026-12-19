import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/logging/app_log.dart';
import '../../../../core/logging/device_info.dart';
import '../../../../core/utils/uuid.dart';
import '../../domain/entities/help_article.dart';
import '../../domain/entities/support_models.dart';
import 'support_datasource.dart';

class SupabaseSupportDataSource implements SupportDataSource {
  final SupabaseClient client;

  SupabaseSupportDataSource({required this.client});

  static const attachmentsBucket = 'support-attachments';

  static const _ticketColumns =
      'id, user_id, kind, title, status, has_logs, app_build, platform, device, '
      'last_message_at, last_message_preview, last_message_kind, user_last_read_at, created_at, closed_at';

  String get _userId {
    final id = client.auth.currentUser?.id;
    if (id == null) throw const AuthFailure('Faça login para falar com o suporte.');
    return id;
  }

  /// Espera máxima do app pela IA do suporte. A função para antes (cerca de
  /// 55 s no pior caso); isto só evita ficar esperando para sempre.
  static const aiTimeout = Duration(seconds: 75);

  static String _message(Object e) => describeSupportError(e);

  /// Texto do erro para a tela, com a causa real em vez de "Falha 0".
  static String describeSupportError(Object e) {
    if (e is PostgrestException) return e.message;
    if (e is RequestAbortedException) {
      return 'o servidor não respondeu em ${aiTimeout.inSeconds} s. Tente de novo.';
    }
    if (e is FunctionsFetchException) {
      return 'a conexão com o servidor caiu antes da resposta (rede instável ou a IA demorou demais). Tente de novo.';
    }
    if (e is FunctionException) {
      final details = e.details;
      final error = details is Map ? details['error'] as String? : null;
      if (error != null && error.trim().isNotEmpty) return error;
      return switch (e.status) {
        546 => 'a função passou do tempo máximo do servidor (546). Tente de novo.',
        504 => 'o servidor demorou demais para responder (504). Tente de novo.',
        401 => 'sessão expirada. Entre de novo.',
        _ => 'o servidor respondeu com erro ${e.status}${_shortDetails(details)}.',
      };
    }
    return e.toString();
  }

  static String _shortDetails(Object? details) {
    final text = details?.toString().replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    if (text.isEmpty) return '';
    return ': ${text.length > 120 ? '${text.substring(0, 120)}…' : text}';
  }

  Future<T> _call<T>(Future<T> Function() run, String failure) async {
    try {
      return await run();
    } catch (e) {
      if (e is Failure) rethrow;
      throw ServerFailure('$failure: ${_message(e)}');
    }
  }

  // ----------------------------------------------------------- Quem abriu
  @override
  Future<List<SupportTicket>> listMyTickets() => _call(() async {
    final rows = await client
        .from('support_tickets')
        .select(_ticketColumns)
        .eq('user_id', _userId)
        .order('last_message_at', ascending: false)
        .limit(200);
    return [for (final r in rows) SupportTicket.fromRow(r)];
  }, 'Erro ao carregar os seus chamados');

  @override
  Stream<void> watchMyTickets() {
    final userId = client.auth.currentUser?.id;
    if (userId == null) return const Stream.empty();
    return _watch('support-mine-$userId', [
      ('support_tickets', PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: userId)),
    ]);
  }

  @override
  Future<String> createTicket(NewSupportTicket ticket) => _call(() async {
    final id = await client.rpc(
      'support_create_ticket',
      params: {
        'p_kind': ticket.kind.value,
        'p_title': ticket.title.trim(),
        'p_body': ticket.body.trim(),
        'p_house_id': ticket.houseId,
        'p_app_build': DeviceInfo.appBuild,
        'p_platform': DeviceInfo.platform,
        'p_device': DeviceInfo.device,
        'p_logs': ticket.logs.isEmpty ? null : [for (final e in ticket.logs) e.toJson()],
      },
    );
    final ticketId = id as String;
    // O chamado já existe: print que falhar não desfaz a abertura (dá para
    // mandar de novo na conversa)
    for (final image in ticket.images) {
      try {
        await _sendImage(ticketId, '', image);
      } catch (e) {
        AppLog.instance.warning('suporte', 'Print não enviado ao abrir o chamado: ${_message(e)}');
      }
    }
    return ticketId;
  }, 'Não foi possível abrir o chamado');

  @override
  Future<void> attachLogs(String ticketId, List<AppLogEntry> logs) => _call(() async {
    await client.rpc(
      'support_attach_logs',
      params: {
        'p_ticket_id': ticketId,
        'p_logs': [for (final e in logs) e.toJson()],
      },
    );
  }, 'Não foi possível enviar os registros');

  // ------------------------------------------------------------ Os dois lados
  @override
  Future<SupportTicket?> getTicket(String ticketId) => _call(() async {
    final row = await client.from('support_tickets').select(_ticketColumns).eq('id', ticketId).maybeSingle();
    return row == null ? null : SupportTicket.fromRow(row);
  }, 'Erro ao abrir o chamado');

  @override
  Future<List<SupportMessage>> listMessages(String ticketId) => _call(() async {
    final rows = await client
        .from('support_messages')
        .select('id, ticket_id, author_kind, body, created_at, attachment_path, attachment_removed_at')
        .eq('ticket_id', ticketId)
        .order('created_at', ascending: true);
    return [for (final r in rows) SupportMessage.fromRow(r)];
  }, 'Erro ao carregar a conversa');

  @override
  Stream<void> watchTicket(String ticketId) => _watch('support-ticket-$ticketId', [
    ('support_messages', PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'ticket_id', value: ticketId)),
    ('support_tickets', PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: ticketId)),
  ]);

  @override
  Future<void> sendMessage(String ticketId, String body, {SupportImage? image}) => _call(() async {
    if (image != null) {
      await _sendImage(ticketId, body.trim(), image);
    } else {
      await client.rpc('support_send_message', params: {'p_ticket_id': ticketId, 'p_body': body.trim()});
    }
  }, 'Não foi possível enviar a mensagem');

  /// Sobe o print para a pasta do chamado e grava a mensagem com ele.
  Future<void> _sendImage(String ticketId, String body, SupportImage image) async {
    if (image.bytes.length > SupportImage.maxBytes) {
      throw const ValidationFailure('A imagem passa de 5 MB. Escolha outra ou recorte o print.');
    }
    final path = '$ticketId/${generateUuidV4()}.${image.extension}';
    await client.storage
        .from(attachmentsBucket)
        .uploadBinary(path, image.bytes, fileOptions: FileOptions(contentType: image.contentType, upsert: false));
    await client.rpc(
      'support_send_message',
      params: {'p_ticket_id': ticketId, 'p_body': body, 'p_attachment_path': path},
    );
  }

  @override
  Future<String> attachmentUrl(String path) => _call(
    () => client.storage.from(attachmentsBucket).createSignedUrl(path, 3600),
    'Não foi possível abrir a imagem',
  );

  @override
  Future<void> setStatus(String ticketId, SupportStatus status) => _call(() async {
    await client.rpc('support_set_status', params: {'p_ticket_id': ticketId, 'p_status': status.value});
  }, 'Não foi possível mudar a situação do chamado');

  @override
  Future<void> markRead(String ticketId) async {
    try {
      await client.rpc('support_mark_read', params: {'p_ticket_id': ticketId});
    } catch (_) {
      // Marcar como lido é detalhe: não atrapalha a conversa
    }
  }

  @override
  Future<List<AppLogEntry>> getLogs(String ticketId) => _call(() async {
    final row = await client.from('support_ticket_logs').select('entries').eq('ticket_id', ticketId).maybeSingle();
    final entries = row?['entries'];
    if (entries is! List) return const <AppLogEntry>[];
    return [for (final e in entries) AppLogEntry.fromJson(Map<String, dynamic>.from(e as Map))];
  }, 'Erro ao carregar os registros');

  // ----------------------------------------------------------- Administração
  @override
  Future<List<SupportTicket>> adminListTickets({SupportStatus? status, SupportKind? kind}) => _call(() async {
    final rows = await client.rpc('admin_support_tickets', params: {'p_status': status?.value, 'p_kind': kind?.value});
    return [for (final r in (rows as List)) SupportTicket.fromAdminRow(Map<String, dynamic>.from(r as Map))];
  }, 'Erro ao carregar os chamados');

  @override
  Stream<void> watchAllTickets() => _watch('support-admin', [('support_tickets', null)]);

  // --------------------------------------------------------------------- IA
  Future<Map<String, dynamic>?> _invokeAi(Map<String, dynamic> body) async {
    final response = await client.functions.invoke(
      'support-ai',
      body: body,
      abortSignal: Future<void>.delayed(aiTimeout),
    );
    final data = response.data;
    if (data is Map && data['success'] == true) {
      final result = data['result'];
      return result is Map ? Map<String, dynamic>.from(result) : null;
    }
    throw ServerFailure((data is Map ? data['error'] as String? : null) ?? 'A IA do suporte não respondeu.');
  }

  @override
  Future<SupportSuggestion?> suggest(String text) async {
    try {
      final result = await _invokeAi({'action': 'suggest', 'text': text});
      return result == null ? null : SupportSuggestion.fromJson(result);
    } catch (_) {
      // Sugestão é opcional: sem ela, a pessoa escolhe o tipo sozinha
      return null;
    }
  }

  @override
  Future<void> requestAutoAnswer(String ticketId) async {
    try {
      await _invokeAi({'action': 'answer', 'ticketId': ticketId});
    } catch (_) {
      // Sem resposta automática, a dúvida espera a equipe como qualquer chamado
    }
  }

  @override
  Future<SupportAnalysis> analyze(String ticketId) => _call(() async {
    final result = await _invokeAi({'action': 'analyze', 'ticketId': ticketId});
    if (result == null) throw const ServerFailure('A IA não devolveu a análise.');
    return SupportAnalysis.fromJson(result);
  }, 'Não foi possível analisar o chamado');

  @override
  Future<HelpAnswer> ask(String question) => _call(() async {
    final result = await _invokeAi({'action': 'ask', 'question': question});
    if (result == null) throw const ServerFailure('A IA não respondeu.');
    return HelpAnswer.fromJson(result);
  }, 'Não foi possível perguntar à IA agora');

  // --------------------------------------------------------------- Realtime
  Stream<void> _watch(String name, List<(String, PostgresChangeFilter?)> tables) {
    RealtimeChannel? channel;
    late final StreamController<void> controller;
    controller = StreamController<void>.broadcast(
      onListen: () {
        var ch = client.channel('$name-${identityHashCode(controller)}');
        for (final (table, filter) in tables) {
          ch = ch.onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: table,
            filter: filter,
            callback: (_) {
              if (!controller.isClosed) controller.add(null);
            },
          );
        }
        channel = ch.subscribe();
      },
      onCancel: () {
        final current = channel;
        channel = null;
        if (current != null) client.removeChannel(current);
      },
    );
    return controller.stream;
  }
}
