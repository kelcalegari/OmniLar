import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/ai/ai_consent.dart';
import '../../../../core/errors/failures.dart';
import '../../data/datasources/support_datasource.dart';
import '../../data/help_articles_repository.dart';
import '../../domain/entities/help_article.dart';

enum HelpLoadStatus { loading, ready, failure }

enum HelpAskStatus { idle, asking, answered, declined, failure }

class HelpCenterState extends Equatable {
  final HelpLoadStatus status;
  final List<HelpArticle> articles;
  final String query;
  final List<HelpSearchHit> hits;

  final HelpAskStatus askStatus;
  final String askedQuestion;
  final HelpAnswer? answer;
  final String? askError;

  const HelpCenterState({
    this.status = HelpLoadStatus.loading,
    this.articles = const [],
    this.query = '',
    this.hits = const [],
    this.askStatus = HelpAskStatus.idle,
    this.askedQuestion = '',
    this.answer,
    this.askError,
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
  }) => HelpCenterState(
    status: status ?? this.status,
    articles: articles ?? this.articles,
    query: query ?? this.query,
    hits: hits ?? this.hits,
    askStatus: askStatus ?? this.askStatus,
    askedQuestion: askedQuestion ?? this.askedQuestion,
    answer: clearAnswer ? null : (answer ?? this.answer),
    askError: askError,
  );

  @override
  List<Object?> get props => [status, articles, query, hits, askStatus, askedQuestion, answer, askError];
}

/// Central de ajuda: temas, busca local e pergunta à IA.
class HelpCenterCubit extends Cubit<HelpCenterState> {
  final HelpArticlesRepository _repository;
  final SupportDataSource _ds;

  HelpCenterCubit(this._repository, this._ds) : super(const HelpCenterState());

  Future<void> load() async {
    emit(state.copyWith(status: HelpLoadStatus.loading));
    try {
      final articles = await _repository.loadAll();
      emit(state.copyWith(status: HelpLoadStatus.ready, articles: articles));
      if (state.query.isNotEmpty) search(state.query);
    } catch (_) {
      emit(state.copyWith(status: HelpLoadStatus.failure));
    }
  }

  void search(String query) {
    final q = query.trim();
    emit(state.copyWith(query: q, hits: q.isEmpty ? const [] : HelpSearch.search(state.articles, q)));
  }

  /// Manda a pergunta à IA (pedindo a permissão de IA antes, se faltar).
  Future<void> ask(String question) async {
    final q = question.trim();
    if (q.length < 5 || state.askStatus == HelpAskStatus.asking) return;
    emit(state.copyWith(askStatus: HelpAskStatus.asking, askedQuestion: q, clearAnswer: true));
    if (!await AiConsent.request()) {
      emit(state.copyWith(askStatus: HelpAskStatus.declined));
      return;
    }
    try {
      final answer = await _ds.ask(q);
      emit(state.copyWith(askStatus: HelpAskStatus.answered, answer: answer));
    } on Failure catch (e) {
      emit(state.copyWith(askStatus: HelpAskStatus.failure, askError: e.message));
    } catch (_) {
      emit(state.copyWith(askStatus: HelpAskStatus.failure, askError: 'Não foi possível perguntar à IA agora.'));
    }
  }

  void clearAnswer() => emit(state.copyWith(askStatus: HelpAskStatus.idle, askedQuestion: '', clearAnswer: true));
}
