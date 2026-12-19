import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/features/support/domain/entities/help_article.dart';
import 'package:omni_lar/features/support/domain/entities/help_topic.dart';
import 'package:omni_lar/features/support/presentation/widgets/help_tip.dart';

/// Lê um tema direto de `Documentacao/ajuda/usuario/`, a mesma fonte que o app
/// carrega como asset.
HelpArticle? _load(String id) {
  final file = File('Documentacao/ajuda/usuario/$id.md');
  if (!file.existsSync()) return null;
  return HelpArticle.parse(id, file.readAsStringSync());
}

void main() {
  group('HelpArticle.excerpt', () {
    final article = HelpArticle.parse(
      'x',
      '# Tema\n\nAbertura do tema\nem duas linhas.\n\n- item solto\n\n'
          '## Com parágrafo\nResumo da seção.\n\n- detalhe\n\n'
          '## Só lista\n- **Primeiro**: o que importa.\n  - sub item\n- Segundo.\n\n'
          '## Só tabela\n| a | b |\n|---|---|\n',
    );

    test('sem seção usa o parágrafo de abertura do tema', () {
      expect(article.excerpt(), 'Abertura do tema em duas linhas.');
    });

    test('seção com parágrafo usa só o parágrafo', () {
      expect(article.excerpt('Com parágrafo'), 'Resumo da seção.');
    });

    test('seção que começa por lista usa o primeiro item', () {
      expect(article.excerpt('Só lista'), '**Primeiro**: o que importa.');
    });

    test('seção sem texto de abertura ou inexistente dá null', () {
      expect(article.excerpt('Só tabela'), isNull);
      expect(article.excerpt('Não existe'), isNull);
    });
  });

  group('HelpTopics', () {
    for (final entry in HelpTopics.all.entries) {
      final topic = entry.value;
      test('${entry.key} aponta para um tema com resumo (${topic.articleId} › ${topic.section ?? 'início'})', () {
        final article = _load(topic.articleId);
        expect(article, isNotNull, reason: 'Tema ${topic.articleId}.md não existe');
        if (topic.section != null) {
          expect(article!.sections, contains(topic.section), reason: 'Seção mudou de nome no .md');
        }
        final excerpt = article!.excerpt(topic.section);
        expect(excerpt, isNotNull, reason: 'Seção sem parágrafo de abertura nem item de lista');
        // Ajuda contextual é curta: o resto fica no tema completo
        expect(excerpt!.length, lessThan(420), reason: 'Resumo longo demais: $excerpt');
      });
    }
  });

  group('HelpTip', () {
    final article = _load('05_folego')!;

    testWidgets('o ícone abre o resumo lido do próprio tema', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: HelpTip(
                  HelpTopics.folego,
                  key: const Key('tip'),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byTooltip('O que é isto?'), findsOneWidget);
      // Tocar abre a folha com o tema lido dos assets (o próprio .md)
      await tester.tap(find.byKey(const Key('tip')));
      await tester.pumpAndSettle();
      expect(find.byType(HelpTipSheet), findsOneWidget);
      expect(find.textContaining('quanto a casa ainda tem para o resto do ciclo'), findsOneWidget);
    });

    testWidgets('a folha mostra o resumo e o atalho para o tema completo', (tester) async {
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HelpTipSheet(
              topic: HelpTopics.folego,
              article: Future.value(article),
              onOpenArticle: () => opened = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fôlego'), findsOneWidget);
      expect(find.textContaining('quanto a casa ainda tem para o resto do ciclo'), findsOneWidget);
      await tester.tap(find.text('Ver o tema completo: Fôlego'));
      expect(opened, isTrue);
    });

    testWidgets('seção usa o título da seção', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HelpTipSheet(topic: const HelpTopic('05_folego', 'Como ler'), article: Future.value(article)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Como ler'), findsOneWidget);
      expect(find.textContaining('Saldo livre'), findsOneWidget);
    });

    testWidgets('tema que sumiu mostra aviso em vez de quebrar', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HelpTipSheet(
              topic: const HelpTopic('99_nao_existe'),
              article: Future.value(null),
              onOpenArticle: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Não encontrei a explicação'), findsOneWidget);
      expect(find.text('Abrir a Central de ajuda'), findsOneWidget);
    });
  });
}
