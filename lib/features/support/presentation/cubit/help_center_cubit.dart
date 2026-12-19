import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/ai/ai_availability.dart';
import '../../../../core/ai/ai_consent.dart';
import '../../../../core/errors/failures.dart';
import '../../data/datasources/support_datasource.dart';
import '../../data/help_articles_repository.dart';
import '../../domain/entities/help_article.dart';

enum HelpLoadStatus { loading, ready, failure }

/// [local]: a Central achou a resposta nos temas, sem chamar a IA.
enum HelpAskStatus { idle, local, asking, answered, declined, failure }

class HelpCenterState extends Equatable {
  final HelpLoadStatus status;
  final List<HelpArticle> articles;
  final String query;
  final List<HelpSearchHit> hits;

  final HelpAskStatus askStatus;
  final String askedQuestion;
  final HelpAnswer? answer;
  final String? askError;

  /// O que a busca local achou para a pergunta (status [HelpAskStatus.local]).
  final HelpLocalAnswer? localAnswer;

  /// IA desligada no painel ou teto de gasto atingido: a Central troca o
  /// "Pergunte à IA" por "Fale com a equipe" (a busca segue igual).
  final bool aiPaused;
  final String? aiPausedMessage;

  const HelpCenterState({
    this.status = HelpLoadStatus.loading,
    this.articles = const [],
    this.query = '',
    this.hits = const [],
    this.askStatus = HelpAskStatus.idle,
    this.askedQuestion = '',
    this.answer,
    this.askError,
    this.localAnswer,
    this.aiPaused = false,
    this.aiPausedMessage,
  });

  /// Perguntas frequentes de todos os temas (hoje, as do tema 18).
  List<HelpFaq> get faqs => [for (final a in articles) ...a.faqs];

  /// Temas citados pela IA, já ligados aos artigos (pelo título `# `).
  List<HelpArticle> get citedArticles {
    final topics = answer?.topics ?? const [];
    return [
      for (final t in topics)
        ...articles.where((a) => HelpSearch.normalize(a.title) == HelpSearch.normalize(t)).take(1),
    ];
  }

  /// Temas para mostrar com a resposta: os citados ou, sem citação, os da
  /// busca local pela própria pergunta.
  List<HelpArticle> get relatedArticles {
    if (askStatus == HelpAskStatus.local) return localAnswer?.articles ?? const [];
    final cited = citedArticles;
    if (cited.isNotEmpty) return cited;
    if (askedQuestion.isEmpty) return const [];
    return [for (final h in HelpSearch.search(articles, askedQuestion, limit: 3)) h.article];
  }

  HelpCenterState copyWith({
    HelpLoadStatus? status,
    List<HelpArticle>? articles,
    String? query,
    List<HelpSearchHit>? hits,
    HelpAskStatus? askStatus,
    String? askedQuestion,
    HelpAnswer? answer,
    bool clearAnswer = false,
    String? askError,
    HelpLocalAnswer? localAnswer,
    bool clearLocalAnswer = false,
    bool? aiPaused,
    String? aiPausedMessage,
  }) => HelpCenterState(
    status: status ?? this.status,
    articles: articles ?? this.articles,
    query: query ?? this.query,
    hits: hits ?? this.hits,
    askStatus: askStatus ?? this.askStatus,
    askedQuestion: askedQuestion ?? this.askedQuestion,
    answer: clearAnswer ? null : (answer ?? this.answer),
    askError: askError,
    localAnswer: clearLocalAnswer ? null : (localAnswer ?? this.localAnswer),
    aiPaused: aiPaused ?? this.aiPaused,
    aiPausedMessage: aiPausedMessage ?? this.aiPausedMessage,
  );

  @override
  List<Object?> get props =>
      [status, articles, query, hits, askStatus, askedQuestion, answer, askError, localAnswer, aiPaused, aiPausedMessage];
}

/// Central de ajuda: temas, busca local e pergunta à IA.
class HelpCenterCubit extends Cubit<HelpCenterState> {
  final HelpArticlesRepository _repository;
  final SupportDataSource _ds;
  /// Nulo nos testes: a Central considera a IA ligada.
  final AiAvailabilityService? availability;

  HelpCenterCubit(this._repository, this._ds, {this.availability}) : super(const HelpCenterState());

  /// Confere se o "Pergunte à IA" está ligado ([refresh] ignora o cache).
  Future<void> refreshAi({bool refresh = false}) async {
    final service = availability;
    if (service == null) return;
    if (refresh) service.invalidate();
    final ai = await service.current();
    if (isClosed) return;
    final on = ai.isOn(AiUse.supportAsk);
    emit(state.copyWith(aiPaused: !on, aiPausedMessage: on ? null : ai.pausedMessage));
  }

  Future<void> load() async {
    emit(state.copyWith(status: HelpLoadStatus.loading));
    try {
      final articles = await _repository.loadAll();
      emit(state.copyWith(status: HelpLoadStatus.ready, articles: articles));
      if (state.query.isNotEmpty) search(state.query);
      await refreshAi();
    } catch (_) {
      emit(state.copyWith(status: HelpLoadStatus.failure));
    }
  }

  void search(String query) {
    final q = query.trim();
    emit(state.copyWith(query: q, hits: q.isEmpty ? const [] : HelpSearch.search(state.articles, q)));
  }

  /// Responde a pergunta: primeiro procura nos temas, sem IA; se achar uma
  /// pergunta frequente parecida ou temas com todas as palavras, mostra isso
  /// e para ali (a pessoa pode pedir a IA em seguida, com [skipLocal]).
  /// Sem nada seguro, manda à IA (pedindo a permissão de IA antes, se faltar).
  Future<void> ask(String question, {bool skipLocal = false}) async {
    final q = question.trim();
    if (q.length < 5 || state.askStatus == HelpAskStatus.asking) return;
    if (!skipLocal) {
      final local = HelpSearch.answerLocally(state.articles, q);
      if (!local.isEmpty) {
        emit(
          state.copyWith(
            askStatus: HelpAskStatus.local,
            askedQuestion: q,
            clearAnswer: true,
            localAnswer: local,
          ),
        );
        return;
      }
    }
    emit(
      state.copyWith(askStatus: HelpAskStatus.asking, askedQuestion: q, clearAnswer: true, clearLocalAnswer: true),
    );
    if (!await AiConsent.request()) {
      emit(state.copyWith(askStatus: HelpAskStatus.declined));
      return;
    }
    try {
      final answer = await _ds.ask(q);
      emit(state.copyWith(askStatus: HelpAskStatus.answered, answer: answer));
    } on Failure catch (e) {
      emit(state.copyWith(askStatus: HelpAskStatus.failure, askError: e.message));
      // Pode ter sido a IA desligada agora há pouco: confere para trocar o cartão
      await refreshAi(refresh: true);
    } catch (_) {
      emit(state.copyWith(askStatus: HelpAskStatus.failure, askError: 'Não foi possível perguntar à IA agora.'));
    }
  }

  void clearAnswer() => emit(
    state.copyWith(askStatus: HelpAskStatus.idle, askedQuestion: '', clearAnswer: true, clearLocalAnswer: true),
  );
}
