import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_lar/core/ai/ai_availability.dart';
import 'package:omni_lar/core/di/service_locator.dart';
import 'package:omni_lar/features/admin/presentation/cubit/account_access_cubit.dart';
import 'package:omni_lar/features/support/data/datasources/mock_support_datasource.dart';
import 'package:omni_lar/features/support/data/datasources/support_datasource.dart';
import 'package:omni_lar/features/support/data/help_articles_repository.dart';
import 'package:omni_lar/features/support/domain/entities/help_article.dart';
import 'package:omni_lar/features/support/presentation/cubit/help_center_cubit.dart';
import 'package:omni_lar/features/support/presentation/pages/help_center_page.dart';

/// Responde como a IA de verdade: cita dois temas, um deles inventado.
class _AnsweringDataSource extends MockSupportDataSource {
  final bool confident;
  _AnsweringDataSource({this.confident = true});

  @override
  Future<HelpAnswer> ask(String question) async => HelpAnswer(
    answer: 'Estorne pelo histórico de pagamentos do empréstimo, na aba **Pessoal**.',
    confident: confident,
    topics: const ['Empréstimos entre moradores', 'Tema que não existe'],
  );
}

/// Conta quantas vezes a pergunta foi para a IA.
class _CountingDataSource extends _AnsweringDataSource {
  int calls = 0;

  @override
  Future<HelpAnswer> ask(String question) {
    calls++;
    return super.ask(question);
  }
}

/// Servidor dizendo que a IA está desligada no painel.
class _PausedAi extends AiAvailabilityService {
  _PausedAi() : super(getClient: () => null, isDemoMode: () => false);

  @override
  Future<AiAvailability> current({bool refresh = false}) async =>
      const AiAvailability(reason: AiOffReason.off);
}

void main() {
  group('HelpArticle e HelpSearch', () {
    const md = '# Fôlego\n\nIntro.\n\n## Por que fica negativo\n- Despesas passaram do Caixa.\n';

    test('separa título, corpo e seções', () {
      final a = HelpArticle.parse('05_folego', md);
      expect(a.title, 'Fôlego');
      expect(a.body.startsWith('Intro.'), isTrue);
      expect(a.sections, ['Por que fica negativo']);
    });

    test('lê perguntas frequentes no formato da base', () {
      final a = HelpArticle.parse(
        '18_faq',
        '# Perguntas frequentes\n\n**Como corrijo?**\nAbra e edite.\nOu estorne.\n\n**Sem resposta?**\n\n**Outra?**\nSim.',
      );
      expect(a.faqs.map((f) => f.question), ['Como corrijo?', 'Outra?']);
      expect(a.faqs.first.answer, 'Abra e edite.\nOu estorne.');
    });

    test('busca ignora acentos e põe o título na frente', () {
      final articles = [
        HelpArticle.parse('01_geral', '# Visão geral\n\nO fôlego aparece na Casa.'),
        HelpArticle.parse('05_folego', md),
        HelpArticle.parse('08_caixinhas', '# Caixinhas\n\nGuardar dinheiro.'),
      ];
      final hits = HelpSearch.search(articles, 'folego negativo');
      expect(hits.map((h) => h.article.id), ['05_folego', '01_geral']);
      expect(hits.first.snippet, 'Por que fica negativo');
      expect(HelpSearch.search(articles, 'como o que'), isEmpty);
    });

    group('resposta sem IA', () {
      final articles = [
        HelpArticle.parse(
          '18_faq',
          '# Perguntas frequentes\n\n**Por que o meu Fôlego está negativo?**\nPorque as despesas passaram do Caixa.',
        ),
        HelpArticle.parse('05_folego', md),
        HelpArticle.parse('09_cartoes', '# Cartões e faturas\n\n## Importar fatura\nEnvie o PDF da fatura do cartão.'),
        HelpArticle.parse('01_geral', '# Visão geral\n\nVocê pode importar quase tudo, até uma fatura antiga.'),
      ];

      test('pergunta frequente parecida responde direto, com o tema dela na frente', () {
        final local = HelpSearch.answerLocally(articles, 'Como funciona o fôlego negativo?');
        expect(local.faq?.question, 'Por que o meu Fôlego está negativo?');
        expect(local.articles.map((a) => a.id), ['18_faq', '05_folego']);
      });

      test('temas com todas as palavras e uma delas no título ou seção', () {
        final local = HelpSearch.answerLocally(articles, 'como importar fatura');
        expect(local.faq, isNull);
        // 01_geral tem as palavras, mas só no meio do texto
        expect(local.articles.map((a) => a.id), ['09_cartoes']);
      });

      test('pergunta vaga, de uma palavra ou sem tema que cubra tudo, fica para a IA', () {
        expect(HelpSearch.answerLocally(articles, 'fatura').isEmpty, isTrue);
        expect(HelpSearch.answerLocally(articles, 'como funciona isso').isEmpty, isTrue);
        expect(HelpSearch.answerLocally(articles, 'estornei e sumiu o fôlego').isEmpty, isTrue);
      });
    });
  });

  group('base real (Documentacao/ajuda/usuario)', () {
    test('todo .md da pasta vira um tema com título', () async {
      final files = Directory('Documentacao/ajuda/usuario').listSync().where((f) => f.path.endsWith('.md')).toList();
      final articles = await HelpArticlesRepository().loadAll();
      expect(articles.length, files.length);
      expect(articles.every((a) => a.title.isNotEmpty && a.title != a.id), isTrue);
      expect(articles.first.id, '01_visao_geral');
      expect(articles.expand((a) => a.faqs).length, greaterThan(5));
    });

    test('o pubspec declara a pasta da base como asset', () {
      expect(File('pubspec.yaml').readAsStringSync(), contains('- ${HelpArticlesRepository.assetDir}'));
    });
  });

  group('Central de ajuda', () {
    setUpAll(() async {
      await initializeDateFormatting('pt_BR');
      if (!sl.isRegistered<AccountAccessCubit>()) await initServiceLocator();
    });

    void useDataSource(SupportDataSource ds) {
      sl.unregister<SupportDataSource>();
      sl.registerSingleton<SupportDataSource>(ds);
    }

    test('a resposta cita só temas que existem', () async {
      useDataSource(_AnsweringDataSource());
      final cubit = HelpCenterCubit(HelpArticlesRepository(), sl());
      await cubit.load();
      await cubit.ask('Registrei um pagamento errado');
      expect(cubit.state.askStatus, HelpAskStatus.answered);
      expect(cubit.state.citedArticles.map((a) => a.id), ['07_emprestimos']);
    });

    test('pergunta que os temas respondem não chama a IA', () async {
      final ds = _CountingDataSource();
      useDataSource(ds);
      final cubit = HelpCenterCubit(HelpArticlesRepository(), sl());
      await cubit.load();
      await cubit.ask('Por que meu fôlego está negativo?');
      expect(cubit.state.askStatus, HelpAskStatus.local);
      expect(cubit.state.localAnswer?.faq, isNotNull);
      expect(cubit.state.relatedArticles, isNotEmpty);
      expect(ds.calls, 0);

      // "Não resolveu? Perguntar à IA"
      await cubit.ask('Por que meu fôlego está negativo?', skipLocal: true);
      expect(cubit.state.askStatus, HelpAskStatus.answered);
      expect(cubit.state.localAnswer, isNull);
      expect(ds.calls, 1);
    });

    test('IA desligada no painel troca o Pergunte à IA pela equipe', () async {
      useDataSource(_AnsweringDataSource());
      final cubit = HelpCenterCubit(HelpArticlesRepository(), sl(), availability: _PausedAi());
      await cubit.load();
      expect(cubit.state.aiPaused, isTrue);
      expect(cubit.state.aiPausedMessage, contains('pausada'));
    });

    test('link do chamado leva a pergunta e não pede outra resposta da IA', () {
      final uri = Uri.parse(helpTicketLink('Como faço?'));
      expect(uri.path, '/suporte/novo');
      expect(uri.queryParameters, {'tipo': 'duvida', 'texto': 'Como faço?', 'ia': '0'});
    });

    Future<void> pump(WidgetTester tester, {Size size = const Size(390, 844)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: HelpCenterPage()));
      await tester.runAsync(() => sl<HelpArticlesRepository>().loadAll());
      await tester.pumpAndSettle();
    }

    for (final size in const [Size(390, 844), Size(1366, 900)]) {
      testWidgets('lista temas, perguntas frequentes e busca (${size.width.toInt()})', (tester) async {
        useDataSource(MockSupportDataSource());
        await pump(tester, size: size);
        expect(find.text('Pergunte à IA'), findsOneWidget);
        expect(find.text('Perguntas frequentes'), findsWidgets);

        await tester.enterText(
          find.widgetWithText(TextField, 'Buscar nos temas (ex.: fôlego negativo, convite)'),
          'super pix',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('encontrado'), findsOneWidget);
        expect(find.text('Fechamento do ciclo (Super Pix)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('IA insegura oferece perguntar à equipe', (tester) async {
      useDataSource(_AnsweringDataSource(confident: false));
      await pump(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Ex.: Como corrijo um pagamento de empréstimo lançado errado?'),
        'Estornei e sumiu',
      );
      await tester.tap(find.byTooltip('Perguntar'));
      await tester.pumpAndSettle();
      expect(find.text('Resposta automática'), findsOneWidget);
      expect(find.text('Com base em:'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Perguntar à equipe'), findsOneWidget);
    });

    testWidgets('resposta dos temas oferece perguntar à IA em seguida', (tester) async {
      final ds = _CountingDataSource();
      useDataSource(ds);
      await pump(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Ex.: Como corrijo um pagamento de empréstimo lançado errado?'),
        'Por que meu fôlego está negativo?',
      );
      await tester.tap(find.byTooltip('Perguntar'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('help_local_answer')), findsOneWidget);
      expect(find.text('Temas que podem ajudar:'), findsOneWidget);
      expect(ds.calls, 0);

      await tester.ensureVisible(find.byKey(const Key('help_local_ask_ai')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('help_local_ask_ai')));
      await tester.pumpAndSettle();
      expect(ds.calls, 1);
      expect(find.byKey(const Key('help_local_answer')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('abre um tema inteiro', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: HelpArticlePage(articleId: '15_conta_planos_privacidade')));
      await tester.runAsync(() => sl<HelpArticlesRepository>().loadAll());
      await tester.pumpAndSettle();
      expect(find.text('Conta, planos e privacidade'), findsOneWidget);
      expect(find.text('Planos Free e Premium'), findsOneWidget);
      expect(find.byType(Table), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
