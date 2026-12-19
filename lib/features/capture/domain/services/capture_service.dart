import 'package:clock/clock.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException, SupabaseClient;
import '../../../../core/network/offline_sync_service.dart';
import '../../../../core/network/supabase_config.dart';
import '../../../../core/domain/value_objects/money.dart';
import '../../../../core/services/ai_config_service.dart';
import '../entities/capture_proposal.dart';
import 'boleto_code.dart';
import 'pdf_text.dart';
import '../../../../core/ai/ai_consent.dart';

class CaptureService {
  final AiConfigService aiConfigService;
  final String? Function()? getCurrentHouseId;

  CaptureService({required this.aiConfigService, this.getCurrentHouseId});

  /// Estados cuja Sefaz pede verificação de pessoa antes de mostrar a nota:
  /// nem adianta consultar, a nota vai direto para a foto.
  static const _statesWithoutLookup = {'42': 'Santa Catarina'};

  /// Código do estado (cUF) da nota, os 2 primeiros dígitos da chave de acesso.
  static String? nfceStateCode(String qrUrl) {
    final params = Uri.tryParse(qrUrl.trim())?.queryParameters ?? const {};
    final key = (params['p'] ?? params['chNFe'] ?? '').split('|').first.replaceAll(RegExp(r'\D'), '');
    return key.length == 44 ? key.substring(0, 2) : null;
  }

  /// Nome do estado da nota quando a Sefaz dele não libera a consulta (SC):
  /// essa nota vai direto para a foto.
  static String? photoOnlyState(String qrUrl) => _statesWithoutLookup[nfceStateCode(qrUrl)];

  /// Consulta a NFC-e na Sefaz pelo link do QR (Edge Function nfce-read).
  /// Lança [NfceLookupError] com o motivo e uma mensagem simples para o usuário.
  Future<CaptureProposal> lookupNfce(String qrUrl) async {
    final host = Uri.tryParse(qrUrl.trim())?.host.toLowerCase() ?? '';
    if (!host.endsWith('.gov.br')) throw NfceLookupError.of(NfceLookupReason.invalidQr);
    final state = photoOnlyState(qrUrl);
    if (state != null) {
      throw NfceLookupError(NfceLookupReason.stateWithoutLookup, 'Em $state a Sefaz não libera a consulta automática da nota.');
    }

    final client = SupabaseConfig.client;
    if (client == null) throw NfceLookupError.of(NfceLookupReason.unavailable);

    // O layout padrão da Sefaz é lido sem IA: só pergunta a permissão se a
    // página for de um formato que precisa dela (o servidor responde needs_ai)
    var allowAi = AiConsent.isGiven();
    Object? data;
    while (true) {
      try {
        data = await _invokeNfceRead(client, qrUrl, allowAi: allowAi);
        break;
      } on NfceLookupError catch (e) {
        if (e.reason != NfceLookupReason.needsAi || allowAi) rethrow;
        if (!await AiConsent.request()) {
          throw const NfceLookupError(NfceLookupReason.needsAi, 'Para consultar esta nota, permita a leitura por IA.');
        }
        allowAi = true;
      }
    }

    final analysis = data is Map<String, dynamic> ? data['analysis'] : null;
    if (analysis is! Map<String, dynamic>) throw NfceLookupError.of(NfceLookupReason.unavailable);
    return nfceProposalFromAnalysis(analysis, qrUrl: qrUrl);
  }

  Future<Object?> _invokeNfceRead(SupabaseClient client, String qrUrl, {required bool allowAi}) async {
    final userApiKey = await aiConfigService.getUserApiKey();
    final userModel = await aiConfigService.getSelectedModel();
    try {
      final response = await client.functions.invoke(
        'nfce-read',
        body: {
          'url': qrUrl,
          'houseId': ?getCurrentHouseId?.call(),
          'allowAi': allowAi,
          if (userApiKey != null && userApiKey.isNotEmpty) 'userApiKey': userApiKey,
          'userModel': userModel,
        },
      );
      return response.data;
    } on FunctionException catch (e) {
      final details = e.details;
      throw NfceLookupError.fromServer(
        details is Map ? details['reason'] as String? : null,
        details is Map ? details['error'] as String? : null,
      );
    } catch (_) {
      throw NfceLookupError.of(NfceLookupReason.unavailable);
    }
  }

  /// Resposta do nfce-read vira proposta de nota já paga, com os itens.
  static CaptureProposal nfceProposalFromAnalysis(Map<String, dynamic> analysis, {required String qrUrl}) {
    final rawItems = analysis['items'] as List<dynamic>? ?? const [];
    final items = <InvoiceItemDraft>[];
    for (var i = 0; i < rawItems.length; i++) {
      final item = rawItems[i];
      if (item is! Map) continue;
      final amount = (item['amount_cents'] as num?)?.toInt() ?? 0;
      if (amount <= 0) continue;
      final rawQuantity = (item['quantity'] as num?)?.toDouble() ?? 1;
      // Peso (0,532 kg) não cabe em quantidade inteira: vira 1 pelo valor total
      final wholeUnits = rawQuantity >= 1 && rawQuantity == rawQuantity.roundToDouble();
      final quantity = wholeUnits ? rawQuantity.toInt() : 1;
      final unit = (item['unit_cents'] as num?)?.toInt() ?? 0;
      items.add(InvoiceItemDraft(
        id: 'item_$i',
        name: (item['title'] as String?)?.trim().isNotEmpty == true ? (item['title'] as String).trim() : 'Item ${i + 1}',
        quantity: quantity,
        unitPrice: Money(wholeUnits && unit > 0 ? unit : amount),
        totalPrice: Money(amount),
        isPersonal: false,
      ));
    }

    final total = (analysis['total_cents'] as num?)?.toInt() ?? 0;
    final itemsSum = items.fold<int>(0, (sum, i) => sum + i.totalPrice.cents);
    final merchant = (analysis['merchant_name'] as String?)?.trim();
    final issued = DateTime.tryParse(analysis['issue_date'] as String? ?? '');

    return CaptureProposal(
      id: 'prop_nfce_${clock.now().millisecondsSinceEpoch}',
      documentType: DocumentType.nfce,
      title: merchant != null && merchant.isNotEmpty ? merchant : 'Nota Fiscal (NFC-e)',
      totalAmount: Money(total > 0 ? total : itemsSum),
      date: issued != null ? DateTime(issued.year, issued.month, issued.day, 12) : clock.now(),
      merchantOrBeneficiary: merchant,
      rawCode: qrUrl,
      items: items,
      capturedAt: clock.now(),
    );
  }

  /// Itens (título, centavos) prontos para gravar: o banco só aceita valor
  /// maior que zero. Descontos (valores negativos) são abatidos
  /// proporcionalmente dos itens positivos, mantendo a soma; itens zerados
  /// saem. Se o desconto engolir os itens, volta vazio (sem detalhamento).
  static List<(String, int)> absorbDiscounts(List<(String, int)> lines) {
    final positives = lines.where((l) => l.$2 > 0).toList();
    final discount = lines.where((l) => l.$2 < 0).fold<int>(0, (sum, l) => sum - l.$2);
    if (discount == 0) return positives;

    final positiveSum = positives.fold<int>(0, (sum, l) => sum + l.$2);
    if (positiveSum - discount < positives.length) return const [];

    final shares = [for (final l in positives) l.$2 * discount / positiveSum];
    final cuts = [for (final s in shares) s.floor()];
    var remainder = discount - cuts.fold<int>(0, (a, b) => a + b);
    final order = List<int>.generate(positives.length, (i) => i)
      ..sort((a, b) => (shares[b] - cuts[b]).compareTo(shares[a] - cuts[a]));
    for (var k = 0; remainder > 0; k = (k + 1) % order.length) {
      final i = order[k];
      if (positives[i].$2 - cuts[i] > 1) {
        cuts[i]++;
        remainder--;
      }
    }
    return [for (var i = 0; i < positives.length; i++) (positives[i].$1, positives[i].$2 - cuts[i])];
  }

  /// Tempo máximo de uma leitura por IA: com rede ruim, melhor guardar a foto
  /// e tentar depois do que deixar a tela girando.
  static const readTimeout = Duration(seconds: 60);

  /// Boleto a partir do código (lido pela câmera, digitado, colado ou achado
  /// no texto do PDF). Lança [BoletoCodeError] quando os dígitos não conferem.
  static CaptureProposal proposalFromBoletoCode(String raw, {String? title}) {
    final code = BoletoCodeReader.read(raw);
    return CaptureProposal(
      id: 'prop_boleto_${clock.now().millisecondsSinceEpoch}',
      documentType: DocumentType.boleto,
      title: title ?? code.suggestedTitle,
      totalAmount: code.amount ?? const Money(0),
      date: code.dueDate ?? clock.now(),
      dueDate: code.dueDate,
      rawCode: code.digitableLine,
      capturedAt: clock.now(),
    );
  }

  // Linha do boleto bancário: 00000.00000 00000.000000 00000.000000 0 00000000000000
  static final _bankLine = RegExp(r'\d{5}\.?\d{5}\s*\d{5}\.?\d{6}\s*\d{5}\.?\d{6}\s*\d\s*\d{14}');
  // Linha da conta de consumo: 4 blocos de 11 dígitos + verificador, começando com 8
  static final _utilityLine = RegExp(r'8\d{10}[\s-]*\d\s*\d{11}[\s-]*\d\s*\d{11}[\s-]*\d\s*\d{11}[\s-]*\d');
  static final _digitRun = RegExp(r'(?<!\d)(\d{44}|\d{47}|\d{48})(?!\d)');

  /// Procura no texto um código de boleto que confere (bancário ou conta de
  /// consumo, com ou sem pontuação). Nulo quando nenhum confere.
  static CaptureProposal? findBoletoInText(String text) {
    final candidates = [
      for (final m in _bankLine.allMatches(text)) m.group(0)!,
      for (final m in _utilityLine.allMatches(text)) m.group(0)!,
      for (final m in _digitRun.allMatches(text)) m.group(1)!,
    ];
    for (final candidate in candidates) {
      try {
        return proposalFromBoletoCode(candidate);
      } on BoletoCodeError {
        continue;
      }
    }
    return null;
  }

  /// Boleto lido só no aparelho, sem IA: procura o código no texto do PDF
  /// (descomprimido) ou nos bytes do arquivo.
  static CaptureProposal? localBoletoFromFile(Uint8List bytes, {required String fileName}) {
    try {
      final isPdf = fileName.toLowerCase().endsWith('.pdf') || PdfText.looksLikePdf(bytes);
      final text = isPdf ? PdfText.extract(bytes) : latin1.decode(bytes, allowInvalid: true);
      final proposal = findBoletoInText(text);
      if (proposal == null) return null;
      return fileName.toLowerCase().contains('condom') ? proposal.copyWith(title: 'Taxa de Condomínio') : proposal;
    } catch (_) {
      return null;
    }
  }

  /// Processa arquivo de imagem ou documento PDF via Edge Function e Gemini Vision OCR.
  /// Aplica a regra "Código Primeiro": procura o código do boleto no próprio
  /// arquivo; a IA completa (itens, beneficiário) e, se ela falhar, o código vale.
  ///
  /// Sem internet, servidor fora do ar ou tempo esgotado lança [CaptureAiError]
  /// (escopo offline ou server) para a tela guardar o arquivo e tentar depois.
  Future<CaptureProposal> processDocumentFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    // 1. CÓDIGO PRIMEIRO (RN do Omni Lar): boleto achado no próprio arquivo
    final codeProposal = localBoletoFromFile(bytes, fileName: fileName);
    CaptureAiError? aiError;

    final client = SupabaseConfig.client;

    try {
      if (client != null && await AiConsent.request()) {
        final userApiKey = await aiConfigService.getUserApiKey();
        final userModel = await aiConfigService.getSelectedModel();

        final base64Content = base64Encode(bytes);

        final response = await client.functions.invoke(
          'capture-read',
          body: {
            'imageBase64': base64Content,
            'mimeType': mimeType,
            'fileName': fileName,
            'houseId': ?getCurrentHouseId?.call(),
            if (userApiKey != null && userApiKey.isNotEmpty) 'userApiKey': userApiKey,
            'userModel': userModel,
          },
        ).timeout(readTimeout);

        final data = response.data;
        if (data is Map<String, dynamic> && data['error'] == null) {
          // Desempacota o payload retornado pela Edge Function ({ success: true, analysis: { ... } })
          final analysis = (data['analysis'] is Map<String, dynamic>)
              ? data['analysis'] as Map<String, dynamic>
              : data;

          final totalCents = (analysis['total_cents'] as num?)?.toInt() ?? 0;
          final title = (analysis['title'] as String?)?.trim().isNotEmpty == true
              ? analysis['title'] as String
              : (fileName.toLowerCase().endsWith('.pdf') ? 'Fatura / Boleto' : 'Recibo / Cupom');
          final merchant = analysis['merchant_name'] as String?;
          final rawBarcode = analysis['barcode'] as String? ?? codeProposal?.rawCode;
          // Código conferido vira a linha digitável formatada, pronta para copiar
          String? barcode = rawBarcode;
          if (rawBarcode != null) {
            try {
              barcode = BoletoCodeReader.read(rawBarcode).digitableLine;
            } catch (_) {}
          }
          final isItemized = analysis['is_itemized'] as bool? ?? false;

          DateTime date = clock.now();
          DateTime? dueDate;
          final dueDateStr = analysis['due_date'] as String?;
          if (dueDateStr != null && dueDateStr.isNotEmpty) {
            dueDate = DateTime.tryParse(dueDateStr);
            if (dueDate != null) date = dueDate;
          } else if (codeProposal != null) {
            date = codeProposal.date;
            dueDate = codeProposal.dueDate;
          }

          final rawItems = analysis['items'] as List<dynamic>? ?? [];
          final items = <InvoiceItemDraft>[];

          // Desconto do boleto (linha negativa) é abatido dos demais itens:
          // o banco só aceita itens com valor maior que zero
          final lines = absorbDiscounts([
            for (final (i, raw) in rawItems.indexed)
              if (raw is Map)
                (
                  (raw['title'] as String?) ?? 'Item ${i + 1}',
                  (raw['amount_cents'] as num?)?.round() ?? 0,
                ),
          ]);

          for (int i = 0; i < lines.length; i++) {
            final (itemTitle, itemAmountCents) = lines[i];

            items.add(
              InvoiceItemDraft(
                id: 'item_$i',
                name: itemTitle,
                quantity: 1,
                unitPrice: Money(itemAmountCents),
                totalPrice: Money(itemAmountCents),
                // Todo item entra como da casa (fundo de reserva inclusive);
                // quem quiser marca um como pessoal na revisão
                isPersonal: false,
              ),
            );
          }

          final finalTotalCents = totalCents > 0 ? totalCents : (codeProposal?.totalAmount.cents ?? 0);

          final isBoleto = barcode != null && barcode.isNotEmpty ||
              fileName.toLowerCase().endsWith('.pdf') ||
              title.toLowerCase().contains('boleto') ||
              title.toLowerCase().contains('condomínio') ||
              title.toLowerCase().contains('fatura');

          return CaptureProposal(
            id: 'prop_${clock.now().millisecondsSinceEpoch}',
            documentType: isBoleto ? DocumentType.boleto : (isItemized ? DocumentType.nfce : DocumentType.generic),
            title: title,
            totalAmount: Money(finalTotalCents),
            date: date,
            dueDate: dueDate,
            merchantOrBeneficiary: merchant ?? codeProposal?.merchantOrBeneficiary,
            rawCode: barcode,
            items: items,
            capturedAt: clock.now(),
          );
        }
      }
    } on FunctionException catch (e) {
      // Limite ou instabilidade do Gemini: a tela oferece esperar ou preencher à mão
      aiError = CaptureAiError.fromServer(e.status, e.details);
    } catch (e) {
      // Sem internet ou tempo esgotado: guardar e tentar quando a conexão voltar
      if (OfflineSyncService.isNetworkError(e)) aiError = CaptureAiError.offline();
    }

    // Se a IA não retornou, mas o leitor por código local identificou o boleto:
    if (codeProposal != null && codeProposal.totalAmount.cents > 0) return codeProposal;

    // Sem código que resolva: a tela decide entre tentar de novo e preencher à mão
    if (aiError != null) throw aiError;

    return manualProposal(fileName);
  }

  /// Proposta vazia e editável, para quando a IA não leu o documento e a pessoa
  /// escolhe preencher à mão.
  static CaptureProposal manualProposal(String fileName) {
    final cleanName = fileName.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '');
    final isPdf = fileName.toLowerCase().endsWith('.pdf');

    return CaptureProposal(
      id: 'prop_${clock.now().millisecondsSinceEpoch}',
      documentType: isPdf ? DocumentType.boleto : DocumentType.generic,
      title: cleanName.isNotEmpty ? cleanName : (isPdf ? 'Boleto / Documento PDF' : 'Cupom / Recibo'),
      totalAmount: const Money(0),
      date: clock.now(),
      merchantOrBeneficiary: null,
      rawCode: null,
      items: const [],
      capturedAt: clock.now(),
    );
  }
}

/// Por que a IA não leu o documento: minute e server passam esperando;
/// offline (sem internet) passa quando a conexão volta; day (cota diária) e
/// off (IA desligada no painel ou teto de gasto) não passam esperando.
enum CaptureAiScope { minute, day, server, off, offline }

/// Limite ou instabilidade do Gemini na leitura de um documento. A captura não
/// se perde: a tela oferece tentar de novo (com contagem) ou preencher à mão.
class CaptureAiError implements Exception {
  final CaptureAiScope scope;
  final String message;

  /// Espera sugerida pelo servidor. Nulo quando esperar não adianta (day).
  final int? retryAfterSeconds;
  const CaptureAiError(this.scope, this.message, {this.retryAfterSeconds});

  bool get canRetry => scope != CaptureAiScope.day && scope != CaptureAiScope.off;

  /// Sem internet (ou rede tão ruim que o tempo esgotou).
  factory CaptureAiError.offline() => const CaptureAiError(
        CaptureAiScope.offline,
        'Sem conexão com a internet agora.',
        retryAfterSeconds: 30,
      );

  /// Status de servidor fora do ar ou sobrecarregado: vale tentar de novo.
  static const _serverDown = {500, 502, 503, 504, 546};

  /// Resposta de erro do capture-read. Nulo quando é uma recusa (4xx) que
  /// tentar de novo não resolve.
  static CaptureAiError? fromServer(int status, Object? details) {
    final map = details is Map ? details : const {};
    final scope = switch (map['scope']) {
      'minute' => CaptureAiScope.minute,
      'day' => CaptureAiScope.day,
      'server' => CaptureAiScope.server,
      'off' => CaptureAiScope.off,
      _ => status == 429
          ? CaptureAiScope.minute
          : (_serverDown.contains(status) ? CaptureAiScope.server : null),
    };
    if (scope == null) return null;
    final retry = (map['retry_after_s'] as num?)?.toInt();
    final message = (map['error'] as String?)?.trim();
    return CaptureAiError(
      scope,
      message != null && message.isNotEmpty ? message : 'A leitura por IA não está disponível agora.',
      retryAfterSeconds: scope == CaptureAiScope.day || scope == CaptureAiScope.off ? null : (retry ?? 30),
    );
  }

  @override
  String toString() => message;
}

enum NfceLookupReason { unavailable, captcha, stateWithoutLookup, notFound, invalidQr, quota, needsAi, other }

/// Falha ao consultar a NFC-e na Sefaz: o motivo e o que aconteceu, em
/// palavras simples (o que fazer em seguida fica com a tela).
class NfceLookupError implements Exception {
  final NfceLookupReason reason;
  final String message;
  const NfceLookupError(this.reason, this.message);

  static const _messages = {
    NfceLookupReason.unavailable: 'A Sefaz não respondeu agora.',
    NfceLookupReason.captcha: 'A Sefaz deste estado não libera a consulta automática da nota.',
    NfceLookupReason.notFound: 'A nota ainda não aparece na Sefaz; pode levar alguns minutos depois da compra.',
    NfceLookupReason.invalidQr: 'Esse QR não parece ser de uma nota fiscal.',
  };

  factory NfceLookupError.of(NfceLookupReason reason) =>
      NfceLookupError(reason, _messages[reason] ?? _messages[NfceLookupReason.unavailable]!);

  /// Resposta de erro do nfce-read. Motivo conhecido usa a mensagem do app;
  /// cota e sessão usam a do servidor, que já diz o que fazer.
  factory NfceLookupError.fromServer(String? reason, String? serverMessage) {
    final known = switch (reason) {
      'unavailable' => NfceLookupReason.unavailable,
      'captcha' => NfceLookupReason.captcha,
      'not_found' => NfceLookupReason.notFound,
      'invalid_qr' => NfceLookupReason.invalidQr,
      'quota' => NfceLookupReason.quota,
      'needs_ai' => NfceLookupReason.needsAi,
      _ => null,
    };
    if (known != null && _messages.containsKey(known)) return NfceLookupError.of(known);
    final message = serverMessage?.trim();
    return NfceLookupError(
      known ?? NfceLookupReason.other,
      message != null && message.isNotEmpty ? message : _messages[NfceLookupReason.unavailable]!,
    );
  }

  @override
  String toString() => message;
}
