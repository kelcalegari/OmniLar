import '../../../../core/domain/value_objects/money.dart';
import 'import_session.dart';
import 'statement_text.dart';

/// Uma compra gravada por uma importação da fatura, para a conferência da
/// fatura fechada com a prévia.
class InvoiceCheckLine {
  /// Id da linha da importação (é o que a correção recebe).
  final String id;
  final String batchId;
  final DateTime date;

  /// Título dado na revisão ou, sem ele, a descrição do banco.
  final String title;
  final Money amount;
  final LineOutcome outcome;
  final String? expenseId;
  final String? loanId;

  /// Devedor, quando a linha virou empréstimo.
  final String? memberId;

  /// A despesa ou o empréstimo da linha ainda vale: não foi excluída, não
  /// passou para outra fatura e o empréstimo não foi cancelado.
  final bool isAlive;

  const InvoiceCheckLine({
    required this.id,
    required this.batchId,
    required this.date,
    required this.title,
    required this.amount,
    required this.outcome,
    this.expenseId,
    this.loanId,
    this.memberId,
    this.isAlive = true,
  });

  /// O que a linha aponta no app (despesa ou empréstimo).
  String? get record => expenseId ?? loanId;

  /// A linha ainda conta em uma despesa ou empréstimo do app.
  bool get hasLiveRecord => record != null && isAlive && outcome != LineOutcome.skipped;

  /// A importação criou a despesa ou o empréstimo (e não só ligou a uma que já existia).
  bool get createdLiveRecord => outcome == LineOutcome.created && hasLiveRecord;
}

/// Uma importação confirmada da fatura, com as compras que ainda valem.
class InvoiceCheckImport {
  final String batchId;
  final String fileName;
  final DateTime createdAt;
  final Money total;
  final List<InvoiceCheckLine> lines;

  /// A importação gravou também as compras que não lançou por já terem vindo
  /// na prévia. As feitas antes disso não dizem o que o arquivo tinha: uma
  /// compra que falta nelas pode ter sido só reconhecida.
  final bool recordsAlreadyImported;

  const InvoiceCheckImport({
    required this.batchId,
    required this.fileName,
    required this.createdAt,
    required this.total,
    required this.lines,
    this.recordsAlreadyImported = true,
  });
}

enum InvoiceDivergenceKind {
  /// A mesma compra (data e valor) lançada pela prévia e pela fatura fechada.
  duplicate,

  /// A prévia leu outro valor (ou outra data) para a compra da fatura fechada.
  amountDiffers,

  /// A prévia lançou uma compra que a fatura fechada não tem.
  onlyInPreview,
}

/// Uma diferença entre o que a prévia lançou e a fatura fechada.
class InvoiceDivergence {
  final InvoiceDivergenceKind kind;

  /// A linha da prévia, que é a que sai quando a diferença é resolvida.
  final InvoiceCheckLine preview;

  /// A mesma compra na fatura fechada, quando há.
  final InvoiceCheckLine? closed;

  /// A fatura fechada registrou tudo o que o arquivo tinha. Sem isso, o par
  /// de valor diferente pode ser outra compra, e não dá para tirar daqui.
  final bool closedIsComplete;

  const InvoiceDivergence({required this.kind, required this.preview, this.closed, this.closedIsComplete = true});

  /// A cópia da prévia virou empréstimo (resolver abate o valor dele).
  bool get isLoan => preview.loanId != null;

  /// Dá para resolver em um toque: tirar a cópia da prévia. Valor diferente
  /// em que a fatura fechada não lançou nada fica para ajustar à mão, senão a
  /// compra sumiria do app.
  bool get canResolve => switch (kind) {
    InvoiceDivergenceKind.duplicate => preview.createdLiveRecord && (closed?.hasLiveRecord ?? false),
    InvoiceDivergenceKind.amountDiffers =>
      closedIsComplete && preview.createdLiveRecord && (closed?.hasLiveRecord ?? false),
    InvoiceDivergenceKind.onlyInPreview => preview.createdLiveRecord,
  };

  /// Quanto a prévia soma a mais que a fatura fechada nessa compra.
  Money get extra => switch (kind) {
    InvoiceDivergenceKind.duplicate || InvoiceDivergenceKind.onlyInPreview => preview.amount,
    InvoiceDivergenceKind.amountDiffers => canResolve ? preview.amount : preview.amount - closed!.amount,
  };
}

/// O resultado da conferência da fatura fechada (a importação mais recente)
/// com as importações anteriores da mesma fatura (as prévias).
class InvoiceCheck {
  final InvoiceCheckImport? closed;
  final List<InvoiceCheckImport> previews;
  final List<InvoiceDivergence> divergences;

  const InvoiceCheck._({required this.closed, required this.previews, required this.divergences});

  static const empty = InvoiceCheck._(closed: null, previews: [], divergences: []);

  /// Há prévia para comparar.
  bool get hasPreview => closed != null && previews.isNotEmpty;

  /// A fatura fechada foi importada antes de a importação gravar as compras
  /// já vindas da prévia: só a compra lançada duas vezes é certa.
  bool get closedIsLegacy => closed != null && !closed!.recordsAlreadyImported;

  List<InvoiceDivergence> get resolvable => [
    for (final d in divergences)
      if (d.canResolve) d,
  ];

  /// Quanto o app soma a mais por causa da prévia, se tudo for resolvido.
  Money get resolvableExtra => resolvable.fold(const Money.zero(), (acc, d) => acc + d.extra);

  /// Até quantos dias de diferença a prévia e a fatura fechada podem dar para
  /// a mesma compra (a prévia às vezes mostra o dia do processamento).
  static const maxDayGap = 2;

  /// Compara as importações da fatura, da mais antiga para a mais nova.
  ///
  /// 1. Mesma data e valor: é a mesma compra. Se as duas importações lançaram
  ///    (ou ligaram a uma despesa) cada uma a sua, a da prévia está repetida.
  /// 2. Das que sobraram, a compra da prévia com data próxima e valor parecido
  ///    (ou com a mesma data e o mesmo estabelecimento) é a da fatura fechada
  ///    com o valor lido diferente.
  /// 3. O que a prévia lançou e não casou com nada não está na fatura fechada.
  static InvoiceCheck compare(List<InvoiceCheckImport> imports) {
    if (imports.length < 2) {
      return InvoiceCheck._(closed: imports.lastOrNull, previews: const [], divergences: const []);
    }
    final closed = imports.last;
    final previews = imports.sublist(0, imports.length - 1);
    final pending = [for (final p in previews) ...p.lines];
    final open = [...closed.lines];
    final divergences = <InvoiceDivergence>[];

    // 1. Mesma data e mesmo valor, uma a uma
    for (final preview in [...pending]) {
      final match = open.where((c) => _sameDay(c.date, preview.date) && c.amount == preview.amount).firstOrNull;
      if (match == null) continue;
      pending.remove(preview);
      open.remove(match);
      // A fatura fechada ligou à própria despesa da prévia: é uma só
      if (match.record != null && match.record == preview.record) continue;
      if (preview.createdLiveRecord && match.hasLiveRecord) {
        divergences.add(InvoiceDivergence(kind: InvoiceDivergenceKind.duplicate, preview: preview, closed: match));
      }
    }

    // 2. Data próxima e valor parecido: o melhor par primeiro
    final candidates = <({InvoiceCheckLine preview, InvoiceCheckLine closed, double score})>[];
    for (final preview in pending) {
      for (final c in open) {
        final score = _nearScore(preview, c);
        if (score != null) candidates.add((preview: preview, closed: c, score: score));
      }
    }
    candidates.sort((a, b) => a.score.compareTo(b.score));
    final pairedPreview = <InvoiceCheckLine>{};
    final pairedClosed = <InvoiceCheckLine>{};
    for (final candidate in candidates) {
      if (pairedPreview.contains(candidate.preview) || pairedClosed.contains(candidate.closed)) continue;
      pairedPreview.add(candidate.preview);
      pairedClosed.add(candidate.closed);
      final preview = candidate.preview;
      final match = candidate.closed;
      if (match.record != null && match.record == preview.record) continue;
      if (preview.createdLiveRecord) {
        divergences.add(
          InvoiceDivergence(
            kind: InvoiceDivergenceKind.amountDiffers,
            preview: preview,
            closed: match,
            closedIsComplete: closed.recordsAlreadyImported,
          ),
        );
      }
    }

    // 3. Só na prévia (sem o registro completo da fatura fechada, a falta da
    // compra nela não quer dizer nada)
    for (final preview in closed.recordsAlreadyImported ? pending : const <InvoiceCheckLine>[]) {
      if (pairedPreview.contains(preview) || !preview.createdLiveRecord) continue;
      divergences.add(InvoiceDivergence(kind: InvoiceDivergenceKind.onlyInPreview, preview: preview));
    }

    divergences.sort((a, b) {
      final byKind = a.kind.index.compareTo(b.kind.index);
      return byKind != 0 ? byKind : a.preview.date.compareTo(b.preview.date);
    });
    return InvoiceCheck._(closed: closed, previews: previews, divergences: divergences);
  }

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  static int _dayGap(DateTime a, DateTime b) =>
      DateTime.utc(a.year, a.month, a.day).difference(DateTime.utc(b.year, b.month, b.day)).inDays.abs();

  /// Quanto um par parece a mesma compra (menor é melhor), ou null se não parece.
  static double? _nearScore(InvoiceCheckLine preview, InvoiceCheckLine closed) {
    final gap = _dayGap(preview.date, closed.date);
    if (gap > maxDayGap) return null;
    final a = preview.amount.cents;
    final b = closed.amount.cents;
    final diff = (a - b).abs();
    final ratio = diff / (a > b ? a : b);
    // R$ 4,90 lido no lugar de R$ 4,80; R$ 18,09 no lugar de R$ 18,90
    final closeAmount = diff <= 200 || ratio <= 0.25;
    final similarity = StatementText.similarity(preview.title, closed.title);
    final sameMerchant = gap == 0 && similarity >= 0.5;
    if (!closeAmount && !sameMerchant) return null;
    return gap + ratio - similarity / 2;
  }
}
