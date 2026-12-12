import 'package:equatable/equatable.dart';
import '../../../../core/domain/value_objects/money.dart';

/// Um pagamento/abatimento registrado para um empréstimo P2P.
class P2PPaymentRecord extends Equatable {
  final Money amount;
  final DateTime paidAt;

  /// Pagamento no ledger (null em fontes que não o identificam).
  final String? paymentId;

  /// Observação gravada com o pagamento ("Fechamento do ciclo", "Baixa do ciclo"...).
  final String? notes;

  /// Estornado (0128): não vale mais.
  final bool reversed;

  /// Baixa pelo aporte do ciclo (0127).
  final bool fromContribution;

  const P2PPaymentRecord({
    required this.amount,
    required this.paidAt,
    this.paymentId,
    this.notes,
    this.reversed = false,
    this.fromContribution = false,
  });

  /// Gravado pelo Fechamento do Ciclo: só reabrindo o ciclo.
  bool get isFromCycleClosing => notes == 'Fechamento do ciclo';

  /// Pode ser estornado no app (o banco ainda confere ciclo e permissão).
  bool get canReverse => paymentId != null && !reversed && !isFromCycleClosing;

  @override
  List<Object?> get props => [amount, paidAt, paymentId, notes, reversed, fromContribution];
}
