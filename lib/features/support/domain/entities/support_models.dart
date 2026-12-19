import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';

import '../../../../core/logging/app_log.dart';

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v as String)?.toLocal();

/// Tipo do chamado (support_tickets.kind).
enum SupportKind {
  bug('bug', 'Relatar um problema', 'Algo deu erro ou não funcionou', Icons.bug_report_outlined),
  melhoria('melhoria', 'Sugerir melhoria', 'Deixar algo que já existe melhor', Icons.auto_fix_high_rounded),
  funcionalidade(
    'funcionalidade',
    'Pedir funcionalidade',
    'Algo novo que o app ainda não faz',
    Icons.lightbulb_outline_rounded,
  ),
  duvida('duvida', 'Tirar dúvida', 'Como usar alguma parte do app', Icons.help_outline_rounded);

  const SupportKind(this.value, this.label, this.description, this.icon);

  final String value;
  final String label;
  final String description;
  final IconData icon;

  /// Nome curto para listas.
  String get shortLabel => switch (this) {
    SupportKind.bug => 'Problema',
    SupportKind.melhoria => 'Melhoria',
    SupportKind.funcionalidade => 'Funcionalidade',
    SupportKind.duvida => 'Dúvida',
  };

  static SupportKind fromValue(String? v) => values.firstWhere((k) => k.value == v, orElse: () => SupportKind.duvida);
}

/// Situação do chamado (support_tickets.status).
enum SupportStatus {
  open('open', 'Aguardando resposta'),
  answered('answered', 'Respondido'),
  closed('closed', 'Fechado');

  const SupportStatus(this.value, this.label);

  final String value;
  final String label;

  static SupportStatus fromValue(String? v) => values.firstWhere((s) => s.value == v, orElse: () => SupportStatus.open);
}

/// Quem escreveu a mensagem.
enum SupportAuthor {
  user('user'),
  staff('staff'),
  ai('ai');

  const SupportAuthor(this.value);

  final String value;

  static SupportAuthor fromValue(String? v) => values.firstWhere((a) => a.value == v, orElse: () => SupportAuthor.user);
}

class SupportTicket extends Equatable {
  final String id;
  final String userId;
  final SupportKind kind;
  final String title;
  final SupportStatus status;
  final bool hasLogs;
  final String? appBuild;
  final String? platform;
  final String? device;
  final DateTime lastMessageAt;
  final String? lastMessagePreview;
  final SupportAuthor? lastMessageAuthor;
  final DateTime createdAt;
  final DateTime? closedAt;

  /// Tem mensagem do outro lado que esta pessoa ainda não viu.
  final bool unread;

  /// Só na lista da administração.
  final String? userName;
  final String? userEmail;

  const SupportTicket({
    required this.id,
    required this.userId,
    required this.kind,
    required this.title,
    required this.status,
    this.hasLogs = false,
    this.appBuild,
    this.platform,
    this.device,
    required this.lastMessageAt,
    this.lastMessagePreview,
    this.lastMessageAuthor,
    required this.createdAt,
    this.closedAt,
    this.unread = false,
    this.userName,
    this.userEmail,
  });

  /// Linha de support_tickets, lida por quem abriu.
  factory SupportTicket.fromRow(Map<String, dynamic> r) {
    final last = _date(r['last_message_at']) ?? DateTime.now();
    final lastAuthor = r['last_message_kind'] == null
        ? null
        : SupportAuthor.fromValue(r['last_message_kind'] as String?);
    final userRead = _date(r['user_last_read_at']);
    return SupportTicket(
      id: r['id'] as String,
      userId: r['user_id'] as String? ?? '',
      kind: SupportKind.fromValue(r['kind'] as String?),
      title: r['title'] as String? ?? '',
      status: SupportStatus.fromValue(r['status'] as String?),
      hasLogs: r['has_logs'] as bool? ?? false,
      appBuild: r['app_build'] as String?,
      platform: r['platform'] as String?,
      device: r['device'] as String?,
      lastMessageAt: last,
      lastMessagePreview: r['last_message_preview'] as String?,
      lastMessageAuthor: lastAuthor,
      createdAt: _date(r['created_at']) ?? last,
      closedAt: _date(r['closed_at']),
      unread: lastAuthor != null && lastAuthor != SupportAuthor.user && (userRead == null || userRead.isBefore(last)),
    );
  }

  /// Linha de admin_support_tickets().
  factory SupportTicket.fromAdminRow(Map<String, dynamic> r) {
    final last = _date(r['last_message_at']) ?? DateTime.now();
    return SupportTicket(
      id: r['id'] as String,
      userId: r['user_id'] as String? ?? '',
      kind: SupportKind.fromValue(r['kind'] as String?),
      title: r['title'] as String? ?? '',
      status: SupportStatus.fromValue(r['status'] as String?),
      hasLogs: r['has_logs'] as bool? ?? false,
      appBuild: r['app_build'] as String?,
      platform: r['platform'] as String?,
      device: r['device'] as String?,
      lastMessageAt: last,
      lastMessagePreview: r['last_message_preview'] as String?,
      lastMessageAuthor: r['last_message_kind'] == null
          ? null
          : SupportAuthor.fromValue(r['last_message_kind'] as String?),
      createdAt: _date(r['created_at']) ?? last,
      closedAt: _date(r['closed_at']),
      unread: r['staff_unread'] as bool? ?? false,
      userName: r['user_name'] as String?,
      userEmail: r['user_email'] as String?,
    );
  }

  SupportTicket copyWith({SupportStatus? status, bool? unread, bool? hasLogs}) => SupportTicket(
    id: id,
    userId: userId,
    kind: kind,
    title: title,
    status: status ?? this.status,
    hasLogs: hasLogs ?? this.hasLogs,
    appBuild: appBuild,
    platform: platform,
    device: device,
    lastMessageAt: lastMessageAt,
    lastMessagePreview: lastMessagePreview,
    lastMessageAuthor: lastMessageAuthor,
    createdAt: createdAt,
    closedAt: closedAt,
    unread: unread ?? this.unread,
    userName: userName,
    userEmail: userEmail,
  );

  @override
  List<Object?> get props => [
    id,
    userId,
    kind,
    title,
    status,
    hasLogs,
    appBuild,
    platform,
    device,
    lastMessageAt,
    lastMessagePreview,
    lastMessageAuthor,
    createdAt,
    closedAt,
    unread,
    userName,
    userEmail,
  ];
}

class SupportMessage extends Equatable {
  final String id;
  final String ticketId;
  final SupportAuthor author;
  final String body;
  final DateTime createdAt;

  /// Print de tela anexado (caminho no bucket support-attachments).
  final String? attachmentPath;

  /// O print foi apagado pela retenção (90 dias depois de fechar).
  final bool attachmentRemoved;

  /// Só na demonstração: a imagem em memória, sem Storage.
  final Uint8List? localImage;

  const SupportMessage({
    required this.id,
    required this.ticketId,
    required this.author,
    required this.body,
    required this.createdAt,
    this.attachmentPath,
    this.attachmentRemoved = false,
    this.localImage,
  });

  bool get hasImage => attachmentPath != null || localImage != null;

  factory SupportMessage.fromRow(Map<String, dynamic> r) => SupportMessage(
    id: r['id'] as String,
    ticketId: r['ticket_id'] as String? ?? '',
    author: SupportAuthor.fromValue(r['author_kind'] as String?),
    body: r['body'] as String? ?? '',
    createdAt: _date(r['created_at']) ?? DateTime.now(),
    attachmentPath: r['attachment_path'] as String?,
    attachmentRemoved: r['attachment_removed_at'] != null,
  );

  @override
  List<Object?> get props => [id, ticketId, author, body, createdAt, attachmentPath, attachmentRemoved, localImage];
}

/// Imagem escolhida para anexar (print de tela).
class SupportImage extends Equatable {
  /// Limite do bucket (5 MB).
  static const maxBytes = 5 * 1024 * 1024;

  final Uint8List bytes;
  final String contentType;
  final String name;

  const SupportImage({required this.bytes, required this.contentType, required this.name});

  String get extension => switch (contentType) {
    'image/png' => 'png',
    'image/webp' => 'webp',
    _ => 'jpg',
  };

  @override
  List<Object?> get props => [bytes.length, contentType, name];
}

/// O que vai no pedido de abrir chamado.
class NewSupportTicket extends Equatable {
  final SupportKind kind;
  final String title;
  final String body;
  final String? houseId;
  final List<AppLogEntry> logs;

  /// Prints de tela: vão como mensagens logo depois da primeira.
  final List<SupportImage> images;

  const NewSupportTicket({
    required this.kind,
    required this.title,
    required this.body,
    this.houseId,
    this.logs = const [],
    this.images = const [],
  });

  @override
  List<Object?> get props => [kind, title, body, houseId, logs, images];
}

/// Sugestão da IA enquanto a pessoa escreve o chamado.
class SupportSuggestion extends Equatable {
  final SupportKind kind;
  final String title;
  final List<SupportTicket> similar;

  const SupportSuggestion({required this.kind, required this.title, this.similar = const []});

  factory SupportSuggestion.fromJson(Map<String, dynamic> j) => SupportSuggestion(
    kind: SupportKind.fromValue(j['kind'] as String?),
    title: j['title'] as String? ?? '',
    similar: [
      for (final t in (j['similar'] as List? ?? const []))
        SupportTicket(
          id: (t as Map)['id'] as String,
          userId: '',
          kind: SupportKind.fromValue(t['kind'] as String?),
          title: t['title'] as String? ?? '',
          status: SupportStatus.open,
          lastMessageAt: DateTime.now(),
          createdAt: DateTime.now(),
        ),
    ],
  );

  @override
  List<Object?> get props => [kind, title, similar];
}

/// Análise da IA para a administração.
class SupportAnalysis extends Equatable {
  final String summary;
  final String probableCause;
  final List<String> evidence;
  final List<String> nextSteps;
  final String draftReply;

  /// Modelo que fez a análise.
  final String model;

  /// Aviso para o admin, como a troca para um modelo mais rápido.
  final String notice;

  const SupportAnalysis({
    required this.summary,
    required this.probableCause,
    this.evidence = const [],
    this.nextSteps = const [],
    this.draftReply = '',
    this.model = '',
    this.notice = '',
  });

  factory SupportAnalysis.fromJson(Map<String, dynamic> j) => SupportAnalysis(
    summary: j['summary'] as String? ?? '',
    probableCause: j['probableCause'] as String? ?? '',
    evidence: [for (final e in (j['evidence'] as List? ?? const [])) e.toString()],
    nextSteps: [for (final e in (j['nextSteps'] as List? ?? const [])) e.toString()],
    draftReply: j['draftReply'] as String? ?? '',
    model: j['model'] as String? ?? '',
    notice: j['notice'] as String? ?? '',
  );

  @override
  List<Object?> get props => [summary, probableCause, evidence, nextSteps, draftReply, model, notice];
}
