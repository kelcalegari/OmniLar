import '../../../../core/domain/value_objects/money.dart';

enum TransferStatus { pending, paid, confirmed }

class SuperPixTransfer {
  final String id;
  final String fromMemberId;
  final String fromMemberName;
  final String toMemberId;
  final String toMemberName;
  final Money amount;
  final String description;
  final TransferStatus status;
  final String? pixKey;

  /// Nome do titular da chave Pix, usado no Pix copia-e-cola (campo 59 do
  /// BR Code). No Caixa da Casa é o titular cadastrado; nos moradores, o nome.
  final String? pixReceiverName;
  final DateTime? paidAt;
  final String? explanation;

  /// Linha gravada em settlement_transfers (só em ciclo fechado; null no
  /// Caixa da Casa e no fechamento ainda não confirmado).
  final String? recordId;

  /// Quando alguém marcou "Já mandei o Pix" ou "Recebi" (migration 0084).
  final DateTime? pixSentAt;

  const SuperPixTransfer({
    required this.id,
    required this.fromMemberId,
    required this.fromMemberName,
    required this.toMemberId,
    required this.toMemberName,
    required this.amount,
    required this.description,
    this.status = TransferStatus.pending,
    this.pixKey,
    this.pixReceiverName,
    this.paidAt,
    this.explanation,
    this.recordId,
    this.pixSentAt,
  });

  SuperPixTransfer copyWith({
    String? id,
    String? fromMemberId,
    String? fromMemberName,
    String? toMemberId,
    String? toMemberName,
    Money? amount,
    String? description,
    TransferStatus? status,
    String? pixKey,
    String? pixReceiverName,
    DateTime? paidAt,
    String? explanation,
    String? recordId,
    DateTime? pixSentAt,
  }) {
    return SuperPixTransfer(
      id: id ?? this.id,
      fromMemberId: fromMemberId ?? this.fromMemberId,
      fromMemberName: fromMemberName ?? this.fromMemberName,
      toMemberId: toMemberId ?? this.toMemberId,
      toMemberName: toMemberName ?? this.toMemberName,
      amount: amount ?? this.amount,
      description: description ?? this.description,
      status: status ?? this.status,
      pixKey: pixKey ?? this.pixKey,
      pixReceiverName: pixReceiverName ?? this.pixReceiverName,
      paidAt: paidAt ?? this.paidAt,
      explanation: explanation ?? this.explanation,
      recordId: recordId ?? this.recordId,
      pixSentAt: pixSentAt ?? this.pixSentAt,
    );
  }
}
