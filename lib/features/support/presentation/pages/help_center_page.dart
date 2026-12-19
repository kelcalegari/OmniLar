import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/empty_state_view.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/cubit/auth_state.dart';
import '../../data/help_articles_repository.dart';
import '../../domain/entities/help_article.dart';
import '../cubit/help_center_cubit.dart';
import '../widgets/help_markdown.dart';

/// Link do novo chamado de dúvida já com a pergunta escrita. `ia=0` porque a
/// IA já respondeu aqui: o chamado vai direto para a equipe.
String helpTicketLink(String question) =>
    Uri(path: '/suporte/novo', queryParameters: {'tipo': 'duvida', 'texto': question, 'ia': '0'}).toString();

/// Se há alguém logado (inclui a demonstração). A Central abre sem login na
/// web, mas perguntar à IA e falar com a equipe pedem conta.
bool _isSignedIn() => sl.isRegistered<AuthCubit>() && sl<AuthCubit>().state.isAuthenticated;

/// Central de ajuda: os temas de `Documentacao/ajuda/usuario/`, busca e
/// perguntas respondidas na hora pela IA com base nesses mesmos temas.
class HelpCenterPage extends StatelessWidget {
  final String? initialQuery;

  const HelpCenterPage({super.key, this.initialQuery});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) {
        final cubit = sl<HelpCenterCubit>();
        if (initialQuery != null && initialQuery!.isNotEmpty) cubit.search(initialQuery!);
        return cubit..load();
      },
      child: _HelpCenterView(initialQuery: initialQuery),
    );
  }
}

class _HelpCenterView extends StatefulWidget {
  final String? initialQuery;

  const _HelpCenterView({this.initialQuery});

  @override
  State<_HelpCenterView> createState() => _HelpCenterViewState();
}

class _HelpCenterViewState extends State<_HelpCenterView> {
  late final TextEditingController _search = TextEditingController(text: widget.initialQuery ?? '');
  final _question = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    _question.dispose();
    super.dispose();
  }

  void _ask([String? text]) {
    final q = (text ?? _question.text).trim();
    if (text != null) _question.text = text;
    FocusScope.of(context).unfocus();
    context.read<HelpCenterCubit>().ask(q);
  }

  @override
  Widget build(BuildContext context) {
    if (!sl.isRegistered<AuthCubit>()) return _buildPage(context, false);
    // A Central abre antes de o login terminar de carregar na web: acompanha
    return BlocBuilder<AuthCubit, AuthState>(
      bloc: sl<AuthCubit>(),
      buildWhen: (a, b) => a.isAuthenticated != b.isAuthenticated,
      builder: (context, auth) => _buildPage(context, auth.isAuthenticated),
    );
  }

  Widget _buildPage(BuildContext context, bool signedIn) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Central de ajuda', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: BlocBuilder<HelpCenterCubit, HelpCenterState>(
        builder: (context, state) {
          if (state.status == HelpLoadStatus.loading && state.articles.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state.status == HelpLoadStatus.failure) {
            return EmptyStateView(
              icon: Icons.menu_book_outlined,
              title: 'Não foi possível abrir a ajuda',
              message: 'Tente de novo em instantes.',
              actionLabel: 'Tentar de novo',
              onAction: () => context.read<HelpCenterCubit>().load(),
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  _AskCard(controller: _question, signedIn: signedIn, onAsk: _ask),
                  if (state.askStatus != HelpAskStatus.idle) ...[
                    const SizedBox(height: 12),
                    _AnswerCard(state: state, signedIn: signedIn),
                  ],
                  const SizedBox(height: 20),
                  TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Buscar nos temas (ex.: fôlego negativo, convite)',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: state.query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Limpar busca',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _search.clear();
                                context.read<HelpCenterCubit>().search('');
                              },
                            ),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onChanged: context.read<HelpCenterCubit>().search,
                  ),
                  const SizedBox(height: 8),
                  if (state.query.isNotEmpty)
                    ..._searchResults(context, state, signedIn)
                  else ...[
                    if (state.faqs.isNotEmpty) ...[
                      const _SectionTitle('Perguntas frequentes'),
                      for (final faq in state.faqs.take(8)) _FaqTile(faq: faq),
                    ],
                    const _SectionTitle('Todos os temas'),
                    for (final a in state.articles) _ArticleTile(article: a),
                  ],
                  const SizedBox(height: 20),
                  _TeamCard(signedIn: signedIn),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _searchResults(BuildContext context, HelpCenterState state, bool signedIn) {
    if (state.hits.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            children: [
              const Text('Nenhum tema fala disso.', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              const Text('Tente outras palavras ou pergunte à IA.', style: TextStyle(color: Colors.grey)),
              if (signedIn && !state.aiPaused) ...[
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: () => _ask(state.query),
                  icon: const Icon(Icons.auto_awesome_rounded),
                  label: const Text('Perguntar à IA'),
                ),
              ],
            ],
          ),
        ),
      ];
    }
    return [
      _SectionTitle('${state.hits.length} ${state.hits.length == 1 ? 'tema encontrado' : 'temas encontrados'}'),
      for (final hit in state.hits) _ArticleTile(article: hit.article, snippet: hit.snippet, query: state.query),
    ];
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
  );
}

class _AskCard extends StatelessWidget {
  final TextEditingController controller;
  final bool signedIn;
  final void Function([String? text]) onAsk;

  const _AskCard({required this.controller, required this.signedIn, required this.onAsk});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final asking = context.select<HelpCenterCubit, bool>((c) => c.state.askStatus == HelpAskStatus.asking);
    final paused = context.select<HelpCenterCubit, String?>(
      (c) => c.state.aiPaused ? (c.state.aiPausedMessage ?? 'A IA está pausada no momento.') : null,
    );
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.primaryContainer.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: scheme.primary),
                const SizedBox(width: 8),
                const Text('Pergunte à IA', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Primeiro procuro a resposta nos temas desta Central. Se não achar, a IA responde usando só esses temas e mostra de onde tirou.',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 10),
            if (!signedIn)
              Row(
                children: [
                  const Expanded(child: Text('Entre na sua conta para perguntar.', style: TextStyle(fontSize: 13))),
                  FilledButton(onPressed: () => context.go('/login'), child: const Text('Entrar')),
                ],
              )
            else if (paused != null)
              // IA desligada no painel ou teto de gasto: a dúvida vai para a equipe
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$paused Use a busca abaixo ou fale com a equipe.',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const Key('help_ai_paused_team'),
                    onPressed: () => context.push(helpTicketLink(controller.text.trim())),
                    child: const Text('Fale com a equipe'),
                  ),
                ],
              )
            else
              TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                maxLength: 500,
                enabled: !asking,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onAsk(),
                decoration: InputDecoration(
                  hintText: 'Ex.: Como corrijo um pagamento de empréstimo lançado errado?',
                  counterText: '',
                  filled: true,
                  fillColor: scheme.surface,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  suffixIcon: asking
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : IconButton(
                          tooltip: 'Perguntar',
                          icon: const Icon(Icons.send_rounded),
                          onPressed: () => onAsk(),
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AnswerCard extends StatelessWidget {
  final HelpCenterState state;
  final bool signedIn;

  const _AnswerCard({required this.state, required this.signedIn});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final answer = state.answer;
    final related = state.relatedArticles;
    final cited = state.citedArticles.isNotEmpty;

    Widget body;
    switch (state.askStatus) {
      case HelpAskStatus.asking:
        body = const Row(
          children: [
            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 10),
            Text('Procurando a resposta nos temas…'),
          ],
        );
      case HelpAskStatus.local:
        final faq = state.localAnswer?.faq;
        body = Column(
          key: const Key('help_local_answer'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.menu_book_outlined, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Achei nos temas da Central',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (faq != null) ...[
              Text(faq.question, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              HelpMarkdown(faq.answer),
            ] else
              const Text('Estes temas falam do que você perguntou. Abra o que fizer mais sentido.'),
          ],
        );
      case HelpAskStatus.declined:
        body = const Text('Sem a permissão de IA a pergunta não é enviada. Use a busca abaixo ou pergunte à equipe.');
      case HelpAskStatus.failure:
        body = Text(state.askError ?? 'Não foi possível perguntar à IA agora.');
      case HelpAskStatus.answered:
      case HelpAskStatus.idle:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.smart_toy_outlined, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Text(
                  'Resposta automática',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            HelpMarkdown(answer?.answer ?? ''),
            if (answer != null && !answer.confident)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'A IA não achou isso com segurança nos temas. A equipe pode responder.',
                  style: TextStyle(fontSize: 12, color: theme.colorScheme.error),
                ),
              ),
          ],
        );
    }

    final local = state.askStatus == HelpAskStatus.local;
    final showTeam = signedIn && state.askStatus != HelpAskStatus.asking;
    final unsure = !local && (state.askStatus != HelpAskStatus.answered || answer == null || !answer.confident);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '“${state.askedQuestion}”',
              style: const TextStyle(fontStyle: FontStyle.italic, color: Colors.grey),
            ),
            const SizedBox(height: 10),
            body,
            if (state.askStatus != HelpAskStatus.asking && related.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                cited && !local ? 'Com base em:' : 'Temas que podem ajudar:',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final a in related)
                    ActionChip(
                      avatar: const Icon(Icons.menu_book_outlined, size: 16),
                      label: Text(a.title),
                      onPressed: () => context.push('/ajuda/${a.id}'),
                    ),
                ],
              ),
            ],
            if (local && signedIn && !state.aiPaused) ...[
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                key: const Key('help_local_ask_ai'),
                onPressed: () => context.read<HelpCenterCubit>().ask(state.askedQuestion, skipLocal: true),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text('Não resolveu? Perguntar à IA'),
              ),
            ],
            if (showTeam) ...[
              SizedBox(height: local ? 4 : 12),
              if (unsure)
                FilledButton.icon(
                  onPressed: () => context.push(helpTicketLink(state.askedQuestion)),
                  icon: const Icon(Icons.support_agent_rounded),
                  label: const Text('Perguntar à equipe'),
                )
              else
                TextButton.icon(
                  onPressed: () => context.push(helpTicketLink(state.askedQuestion)),
                  icon: const Icon(Icons.support_agent_rounded, size: 18),
                  label: const Text('Não resolveu? Perguntar à equipe'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FaqTile extends StatelessWidget {
  final HelpFaq faq;

  const _FaqTile({required this.faq});

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 6),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      shape: const Border(),
      title: Text(faq.question, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [HelpMarkdown(faq.answer)],
    ),
  );
}

class _ArticleTile extends StatelessWidget {
  final HelpArticle article;
  final String? snippet;
  final String? query;

  const _ArticleTile({required this.article, this.snippet, this.query});

  @override
  Widget build(BuildContext context) {
    final sections = article.sections;
    final subtitle = snippet ?? (sections.isEmpty ? null : sections.take(4).join(' · '));
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        leading: const Icon(Icons.menu_book_outlined),
        title: Text(article.title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: subtitle == null || subtitle.isEmpty
            ? null
            : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => context.push('/ajuda/${article.id}'),
      ),
    );
  }
}

class _TeamCard extends StatelessWidget {
  final bool signedIn;

  const _TeamCard({required this.signedIn});

  @override
  Widget build(BuildContext context) {
    if (!signedIn) return const SizedBox.shrink();
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(Icons.support_agent_rounded),
        title: const Text('Não achou o que precisava?', style: TextStyle(fontWeight: FontWeight.w600)),
        subtitle: const Text('Fale com a equipe, relate um problema ou sugira algo em Ajuda e feedback.'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => context.push('/suporte'),
      ),
    );
  }
}

/// Um tema da Central, inteiro.
class HelpArticlePage extends StatefulWidget {
  final String articleId;

  const HelpArticlePage({super.key, required this.articleId});

  @override
  State<HelpArticlePage> createState() => _HelpArticlePageState();
}

class _HelpArticlePageState extends State<HelpArticlePage> {
  late final Future<HelpArticle?> _article = sl<HelpArticlesRepository>().byId(widget.articleId);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<HelpArticle?>(
      future: _article,
      builder: (context, snapshot) {
        final article = snapshot.data;
        return Scaffold(
          appBar: AppBar(
            title: Text(article?.title ?? 'Central de ajuda', style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          body: snapshot.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : article == null
              ? EmptyStateView(
                  icon: Icons.menu_book_outlined,
                  title: 'Tema não encontrado',
                  message: 'Ele pode ter mudado de nome. Veja a lista na Central de ajuda.',
                  actionLabel: 'Abrir a Central de ajuda',
                  onAction: () => context.go('/ajuda'),
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                      children: [
                        HelpMarkdown(article.body),
                        const SizedBox(height: 24),
                        const Divider(),
                        const SizedBox(height: 8),
                        const Text('Ainda com dúvida?', style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => context.canPop() ? context.pop() : context.go('/ajuda'),
                              icon: const Icon(Icons.auto_awesome_rounded),
                              label: const Text('Perguntar à IA'),
                            ),
                            if (_isSignedIn())
                              OutlinedButton.icon(
                                onPressed: () => context.push('/suporte'),
                                icon: const Icon(Icons.support_agent_rounded),
                                label: const Text('Falar com a equipe'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}
