import 'package:clock/clock.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Recursos de IA que o admin liga e desliga um a um no painel
/// (Configurações › IA, migration 0134).
enum AiUse {
  capture('capture', 'Digitalizar (foto ou PDF)'),
  import('import', 'Importar fatura ou extrato (PDF ou foto)'),
  nfce('nfce', 'Nota fiscal pelo QR, quando a Sefaz não lê'),
  assistant('assistant', 'Assistente'),
  supportAsk('support_ask', 'Central de ajuda: Pergunte à IA'),
  supportAnswer('support_answer', 'Chamado: resposta automática a dúvidas'),
  supportSuggest('support_suggest', 'Chamado: sugestão de tipo e título'),
  supportAnalyze('support_analyze', 'Painel: Analisar chamado com IA');

  final String value;
  final String label;
  const AiUse(this.value, this.label);

  static AiUse? fromValue(String? value) {
    for (final u in values) {
      if (u.value == value) return u;
    }
    return null;
  }

  /// Usos que aceitam a chave própria do usuário (o suporte usa só a do app).
  bool get acceptsOwnKey => this == capture || this == import || this == nfce || this == assistant;
}

/// Por que a IA não está disponível.
enum AiOffReason { off, budget }

/// O que o app sabe sobre a IA agora (public_ai_status). Sem valores de gasto.
class AiAvailability {
  /// Nulo quando a IA está ligada e dentro do teto.
  final AiOffReason? reason;
  final Set<AiUse> disabled;

  /// Com a IA desligada ou o teto atingido, quem tem chave própria segue usando.
  final bool ownKeyWhenOff;

  const AiAvailability({this.reason, this.disabled = const {}, this.ownKeyWhenOff = true});

  /// Tudo ligado: usado no modo demo e quando não dá para perguntar ao servidor
  /// (o servidor confere de novo antes de chamar a IA).
  static const allOn = AiAvailability();

  factory AiAvailability.fromJson(Map<String, dynamic> json) {
    final raw = json['disabled_features'];
    return AiAvailability(
      reason: switch (json['reason']) {
        'off' => AiOffReason.off,
        'budget' => AiOffReason.budget,
        _ => null,
      },
      disabled: {
        if (raw is List)
          for (final v in raw) ?AiUse.fromValue(v?.toString()),
      },
      ownKeyWhenOff: json['own_key_when_off'] != false,
    );
  }

  /// Se o uso pode chamar a IA. [ownKey] = a pessoa cadastrou chave própria.
  bool isOn(AiUse use, {bool ownKey = false}) {
    final blocked = reason == AiOffReason.off || disabled.contains(use) ||
        (reason == AiOffReason.budget && !(ownKey && use.acceptsOwnKey));
    if (!blocked) return true;
    return ownKey && use.acceptsOwnKey && ownKeyWhenOff;
  }

  /// Frase curta para quem tentou usar.
  String get pausedMessage => reason == AiOffReason.budget
      ? 'A IA do Omni Lar atingiu o limite de uso por agora.'
      : 'A IA do Omni Lar está pausada no momento.';
}

/// Lê public_ai_status com cache curto. Falha de rede = tudo ligado (o
/// servidor recusa de novo, com mensagem, se de fato estiver desligado).
class AiAvailabilityService {
  final SupabaseClient? Function() getClient;
  final bool Function() isDemoMode;
  final Duration cacheFor;

  AiAvailabilityService({
    required this.getClient,
    required this.isDemoMode,
    this.cacheFor = const Duration(minutes: 2),
  });

  AiAvailability? _cached;
  DateTime? _cachedAt;

  Future<AiAvailability> current({bool refresh = false}) async {
    final client = getClient();
    if (client == null || isDemoMode()) return AiAvailability.allOn;
    final at = _cachedAt;
    if (!refresh && _cached != null && at != null && clock.now().difference(at) < cacheFor) return _cached!;
    try {
      final data = await client.rpc('public_ai_status');
      final status = data is Map ? AiAvailability.fromJson(Map<String, dynamic>.from(data)) : AiAvailability.allOn;
      _cached = status;
      _cachedAt = clock.now();
      return status;
    } catch (_) {
      return _cached ?? AiAvailability.allOn;
    }
  }

  /// Depois que o servidor recusou por IA desligada: a próxima leitura busca de novo.
  void invalidate() => _cachedAt = null;
}
