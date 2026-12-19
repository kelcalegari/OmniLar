import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/support_image_picker.dart';
import '../../domain/entities/support_models.dart';
import '../cubit/new_support_ticket_cubit.dart';
import '../widgets/support_widgets.dart';

/// Abrir chamado: tipo, mensagem (várias linhas), registros técnicos no caso
/// de problema e sugestão da IA (tipo, título e chamados parecidos).
class NewSupportTicketPage extends StatelessWidget {
  final SupportKind? initialKind;

  /// Mensagem já escrita (a pergunta feita na Central de ajuda).
  final String? initialText;

  /// Pede a resposta automática da IA em dúvidas. Desligado quando a pessoa
  /// vem da Central, onde a IA já respondeu.
  final bool autoAnswer;

  const NewSupportTicketPage({super.key, this.initialKind, this.initialText, this.autoAnswer = true});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => sl<NewSupportTicketCubit>(param1: initialKind),
      child: _NewTicketView(initialText: initialText, autoAnswer: autoAnswer),
    );
  }
}

class _NewTicketView extends StatefulWidget {
  final String? initialText;
  final bool autoAnswer;

  const _NewTicketView({this.initialText, this.autoAnswer = true});

  @override
  State<_NewTicketView> createState() => _NewTicketViewState();
}

class _NewTicketViewState extends State<_NewTicketView> {
  final _title = TextEditingController();
  late final _body = TextEditingController(text: widget.initialText ?? '');
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _body.addListener(_onBodyChanged);
    if (_body.text.trim().isNotEmpty) _onBodyChanged();
  }

  void _onBodyChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) context.read<NewSupportTicketCubit>().suggest(_body.text);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _submit() {
    _debounce?.cancel();
    context.read<NewSupportTicketCubit>().submit(title: _title.text, body: _body.text);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<NewSupportTicketCubit, NewSupportTicketState>(
      listenWhen: (a, b) =>
          a.createdTicketId != b.createdTicketId || (b.errorMessage != null && a.errorMessage != b.errorMessage),
      listener: (context, state) {
        if (state.createdTicketId != null) {
          final query = state.kind == SupportKind.duvida && widget.autoAnswer ? '?novo=1' : '';
          context.pushReplacement('/suporte/${state.createdTicketId}$query');
          return;
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(backgroundColor: AppColors.debtRed, content: Text(state.errorMessage!)));
      },
      builder: (context, state) {
        final cubit = context.read<NewSupportTicketCubit>();
        final suggestion = state.suggestion;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Novo chamado', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('O que você quer fazer?', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final kind in SupportKind.values)
                    ChoiceChip(
                      avatar: Icon(kind.icon, size: 18),
                      label: Text(kind.label),
                      selected: state.kind == kind,
                      onSelected: (_) => cubit.chooseKind(kind),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _body,
                minLines: 5,
                maxLines: 12,
                maxLength: 8000,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Mensagem',
                  alignLabelWithHint: true,
                  hintText: switch (state.kind) {
                    SupportKind.bug => 'O que você estava fazendo, o que esperava e o que aconteceu?',
                    SupportKind.melhoria => 'O que poderia ficar melhor e por quê?',
                    SupportKind.funcionalidade => 'O que você gostaria que o app fizesse?',
                    SupportKind.duvida => 'Qual é a sua dúvida?',
                    null => 'Conte com as suas palavras. Pode usar várias linhas.',
                  },
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _title,
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: 'Título (opcional)',
                  hintText: suggestion?.title.isNotEmpty == true ? suggestion!.title : 'Resumo em poucas palavras',
                  border: const OutlineInputBorder(),
                ),
              ),
              if (state.suggesting)
                const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(minHeight: 2)),
              if (suggestion != null) _SuggestionCard(suggestion: suggestion, kindChosen: state.kindChosenByUser),
              _ImagesSection(images: state.images),
              if (state.kind == SupportKind.bug) _LogsConsent(state: state),
              if (state.kind == SupportKind.duvida && widget.autoAnswer)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.auto_awesome_rounded, size: 18, color: AppColors.accent),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Uma resposta automática da IA pode chegar na hora. A equipe vê o chamado do mesmo jeito '
                          'e continua a conversa se precisar.',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: state.submitting ? null : _submit,
                icon: state.submitting
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_rounded),
                label: const Text('Enviar'),
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  final SupportSuggestion suggestion;
  final bool kindChosen;

  const _SuggestionCard({required this.suggestion, required this.kindChosen});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.accent.withValues(alpha: 0.06),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 16, color: AppColors.accent),
                SizedBox(width: 6),
                Text(
                  'Sugestão da IA',
                  style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.accent),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              kindChosen
                  ? 'Parece ser: ${suggestion.kind.shortLabel}.'
                  : 'Marquei como ${suggestion.kind.shortLabel}. Troque acima se não for.',
              style: const TextStyle(fontSize: 13),
            ),
            if (suggestion.similar.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Você já tem um chamado aberto parecido. Talvez seja melhor continuar nele:',
                style: TextStyle(fontSize: 13),
              ),
              for (final t in suggestion.similar)
                TextButton.icon(
                  onPressed: () => context.push('/suporte/${t.id}'),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                  label: Text(t.title, overflow: TextOverflow.ellipsis),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Prints de tela do chamado novo (opcional).
class _ImagesSection extends StatelessWidget {
  final List<SupportImage> images;

  const _ImagesSection({required this.images});

  Future<void> _add(BuildContext context) async {
    final cubit = context.read<NewSupportTicketCubit>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final image = await sl<SupportImagePicker>().pick();
      if (image != null) cubit.addImage(image);
    } catch (e) {
      messenger.showSnackBar(SnackBar(backgroundColor: AppColors.debtRed, content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<NewSupportTicketCubit>();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < images.length; i++)
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(images[i].bytes, width: 72, height: 72, fit: BoxFit.cover),
                    ),
                    Positioned(
                      top: -10,
                      right: -10,
                      child: IconButton(
                        tooltip: 'Tirar este print',
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                        iconSize: 16,
                        onPressed: () => cubit.removeImage(i),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                  ],
                ),
              if (images.length < NewSupportTicketCubit.maxImages)
                OutlinedButton.icon(
                  onPressed: () => _add(context),
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(images.isEmpty ? 'Anexar print de tela' : 'Outro print'),
                ),
            ],
          ),
          if (images.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Confira se o print não mostra nada que você não queira enviar, como valores ou nomes.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
        ],
      ),
    );
  }
}

/// Permissão para mandar os registros técnicos, com a prévia do que vai.
class _LogsConsent extends StatelessWidget {
  final NewSupportTicketState state;

  const _LogsConsent({required this.state});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<NewSupportTicketCubit>();
    final count = cubit.recentLogs.length;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          SwitchListTile(
            value: state.attachLogs,
            onChanged: cubit.setAttachLogs,
            title: const Text('Enviar registros técnicos', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              'Os últimos 30 minutos do app ($count registros): telas abertas, erros e avisos. Antes de sair do '
              'aparelho, tiramos e-mails, CPF, cartões, telefones, valores e senhas. Ajuda muito a achar o problema.',
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => showSupportLogsSheet(context, cubit.recentLogs, title: 'O que vai ser enviado'),
              child: const Text('Ver o que vai ser enviado'),
            ),
          ),
        ],
      ),
    );
  }
}
