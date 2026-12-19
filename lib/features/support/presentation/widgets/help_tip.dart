import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/di/service_locator.dart';
import '../../data/help_articles_repository.dart';
import '../../domain/entities/help_article.dart';
import '../../domain/entities/help_topic.dart';
import 'help_markdown.dart';

/// Ícone discreto de ajuda (`?`) que explica, numa folha curta, o que aquela
/// parte da tela faz, com atalho para o tema completo na Central de ajuda.
///
/// O texto vem do próprio tema em `Documentacao/ajuda/usuario/` (ver
/// [HelpArticle.excerpt]): nada é escrito aqui.
class HelpTip extends StatelessWidget {
  final HelpTopic topic;

  /// Tamanho do ícone. 18 dentro de cartões; 20 na barra do topo.
  final double size;

  const HelpTip(this.topic, {super.key, this.size = 18});

  /// Para a barra do topo das telas.
  const HelpTip.appBar(this.topic, {super.key}) : size = 20;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.6);
    return IconButton(
      key: ValueKey('help_tip_${topic.articleId}_${topic.section ?? ''}'),
      tooltip: 'O que é isto?',
      iconSize: size,
      visualDensity: VisualDensity.compact,
      // Dentro de cartões ocupa pouco: só a barra do topo usa o tamanho padrão
      padding: size < 20 ? EdgeInsets.zero : null,
      constraints: size < 20 ? BoxConstraints.tightFor(width: size + 12, height: size + 12) : null,
      icon: Icon(Icons.help_outline_rounded, color: color),
      onPressed: () => showHelpTip(context, topic),
    );
  }
}

/// Abre a explicação de [topic]. Também serve para abrir a partir de um menu.
Future<void> showHelpTip(BuildContext context, HelpTopic topic) {
  final repository = sl.isRegistered<HelpArticlesRepository>()
      ? sl<HelpArticlesRepository>()
      : HelpArticlesRepository();
  final router = GoRouter.maybeOf(context);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (sheetContext) => HelpTipSheet(
      topic: topic,
      article: repository.byId(topic.articleId),
      onOpenArticle: router == null
          ? null
          : () {
              Navigator.of(sheetContext).pop();
              router.push('/ajuda/${topic.articleId}');
            },
    ),
  );
}

/// Conteúdo da folha: título da seção, o resumo e o link para o tema.
class HelpTipSheet extends StatelessWidget {
  final HelpTopic topic;
  final Future<HelpArticle?> article;
  final VoidCallback? onOpenArticle;

  const HelpTipSheet({super.key, required this.topic, required this.article, this.onOpenArticle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: FutureBuilder<HelpArticle?>(
        future: article,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
          }
          final found = snapshot.data;
          final excerpt = found?.excerpt(topic.section);
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Icons.help_outline_rounded, size: 20, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        found == null ? 'Ajuda' : (topic.section ?? found.title),
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (excerpt == null)
                  const Text('Não encontrei a explicação desta parte. Veja a Central de ajuda.')
                else
                  HelpMarkdown(excerpt),
                if (onOpenArticle != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: onOpenArticle,
                      icon: const Icon(Icons.menu_book_outlined, size: 18),
                      label: Text(found == null ? 'Abrir a Central de ajuda' : 'Ver o tema completo: ${found.title}'),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
