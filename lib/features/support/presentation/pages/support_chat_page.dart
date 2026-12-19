import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/ai/ai_consent.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/logging/app_log.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/datasources/support_datasource.dart';
import '../../data/support_image_picker.dart';
import '../../domain/entities/support_models.dart';
import '../cubit/support_chat_cubit.dart';
import '../cubit/support_list_cubit.dart';
import '../widgets/support_widgets.dart';

/// Conversa de um chamado. Com [staff], é a visão da administração: dados do
/// aparelho, registros técnicos, análise por IA e mudança de situação.
class SupportChatPage extends StatelessWidget {
  final String ticketId;
  final bool staff;

  /// Chamado recém-aberto: pede a resposta automática (só dúvidas).
  final bool justCreated;

  const SupportChatPage({super.key, required this.ticketId, this.staff = false, this.justCreated = false});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => sl<SupportChatCubit>(param1: ticketId, param2: staff)..load(),
      child: _ChatView(staff: staff, justCreated: justCreated),
    );
  }
}

class _ChatView extends StatefulWidget {
  final bool staff;
  final bool justCreated;

  const _ChatView({required this.staff, required this.justCreated});

  @override
  State<_ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<_ChatView> {
  final _composer = TextEditingController();
  final _scroll = ScrollController();
  bool _autoAnswerAsked = false;

  @override
  void dispose() {
    _composer.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final ok = await context.read<SupportChatCubit>().send(_composer.text);
    if (ok) _composer.clear();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _attachImage() async {
    final cubit = context.read<SupportChatCubit>();
    final messenger = ScaffoldMessenger.of(context);
    SupportImage? image;
    try {
      image = await sl<SupportImagePicker>().pick();
    } catch (e) {
      messenger.showSnackBar(SnackBar(backgroundColor: AppColors.debtRed, content: Text(e.toString())));
      return;
    }
    if (image == null || !mounted) return;
    final picked = image;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Enviar este print?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: Image.memory(picked.bytes, fit: BoxFit.contain),
            ),
            const SizedBox(height: 8),
            Text(
              widget.staff
                  ? 'A pessoa vê a imagem na conversa.'
                  : 'Confira se não aparece nada que você não queira mostrar, como valores ou nomes.',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Enviar')),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await cubit.sendImage(picked, body: _composer.text);
    if (ok) _composer.clear();
  }

  Future<void> _maybeAutoAnswer(SupportChatState state) async {
    if (_autoAnswerAsked || !widget.justCreated || widget.staff) return;
    final ticket = state.ticket;
    if (ticket == null || ticket.kind != SupportKind.duvida) return;
    _autoAnswerAsked = true;
    final cubit = context.read<SupportChatCubit>();
    if (await AiConsent.request()) await cubit.requestAutoAnswer();
  }

  Future<void> _sendLogs() async {
    final cubit = context.read<SupportChatCubit>();
    final logs = AppLog.instance.recent();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Enviar registros técnicos?'),
        content: Text(
          'Vão os últimos 30 minutos do app (${logs.length} registros): telas abertas, erros e avisos, sem e-mails, '
          'CPF, cartões, telefones, valores e senhas. Se o chamado já tinha registros, eles são trocados por estes.',
        ),
        actions: [
          TextButton(
            onPressed: () => showSupportLogsSheet(dialogContext, logs, title: 'O que vai ser enviado'),
            child: const Text('Ver'),
          ),
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Enviar')),
        ],
      ),
    );
    if (confirmed == true) await cubit.attachRecentLogs(logs);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SupportChatCubit, SupportChatState>(
      listenWhen: (a, b) =>
          a.messages.length != b.messages.length ||
          a.status != b.status ||
          (b.errorMessage != null && b.errorMessage != a.errorMessage) ||
          (b.notice != null && b.notice != a.notice),
      listener: (context, state) {
        if (state.status == SupportLoadStatus.success) _maybeAutoAnswer(state);
        if (state.errorMessage != null && state.status != SupportLoadStatus.failure) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(backgroundColor: AppColors.debtRed, content: Text(state.errorMessage!)));
        } else if (state.notice != null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(state.notice!)));
        }
        _scrollToEnd();
      },
      builder: (context, state) {
        final ticket = state.ticket;
        final cubit = context.read<SupportChatCubit>();
        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ticket?.title ?? 'Chamado',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                if (ticket != null)
                  Text(
                    '${ticket.kind.shortLabel} · ${ticket.status.label}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
              ],
            ),
            actions: [
              if (ticket != null)
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    switch (value) {
                      case 'logs':
                        await _sendLogs();
                      case 'close':
                        await cubit.setStatus(SupportStatus.closed);
                      case 'reopen':
                        await cubit.setStatus(SupportStatus.open);
                      case 'answered':
                        await cubit.setStatus(SupportStatus.answered);
                    }
                  },
                  itemBuilder: (_) => [
                    if (!widget.staff) const PopupMenuItem(value: 'logs', child: Text('Enviar registros técnicos')),
                    if (widget.staff && ticket.status == SupportStatus.open)
                      const PopupMenuItem(value: 'answered', child: Text('Marcar como respondido')),
                    if (ticket.status != SupportStatus.closed)
                      PopupMenuItem(
                        value: 'close',
                        child: Text(widget.staff ? 'Fechar chamado' : 'Resolvido, fechar chamado'),
                      )
                    else
                      const PopupMenuItem(value: 'reopen', child: Text('Reabrir chamado')),
                  ],
                ),
            ],
          ),
          body: switch (state.status) {
            SupportLoadStatus.initial ||
            SupportLoadStatus.loading when ticket == null => const Center(child: CircularProgressIndicator()),
            SupportLoadStatus.failure when ticket == null => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(state.errorMessage ?? 'Não foi possível abrir o chamado.', textAlign: TextAlign.center),
              ),
            ),
            _ => Column(
              children: [
                if (widget.staff && ticket != null) _StaffPanel(ticket: ticket, state: state, composer: _composer),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    children: [
                      for (final m in state.messages)
                        SupportMessageBubble(
                          message: m,
                          viewerIsStaff: widget.staff,
                          resolveImageUrl: sl<SupportDataSource>().attachmentUrl,
                        ),
                      if (state.waitingAutoAnswer)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                              SizedBox(width: 8),
                              Text('Buscando uma resposta automática…', style: TextStyle(color: Colors.grey)),
                            ],
                          ),
                        ),
                      if (ticket?.status == SupportStatus.closed)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'Chamado fechado. Se mandar outra mensagem, ele é reaberto.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                SupportComposer(
                  controller: _composer,
                  sending: state.sending,
                  onSend: _send,
                  onAttachImage: _attachImage,
                  hint: widget.staff ? 'Responder ao usuário' : 'Escreva uma mensagem',
                ),
              ],
            ),
          },
        );
      },
    );
  }
}

/// Topo da conversa para a administração.
class _StaffPanel extends StatelessWidget {
  final SupportTicket ticket;
  final SupportChatState state;
  final TextEditingController composer;

  const _StaffPanel({required this.ticket, required this.state, required this.composer});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SupportChatCubit>();
    final analysis = state.analysis;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  if (ticket.platform != null) ticket.platform!,
                  if (ticket.appBuild != null) 'build ${ticket.appBuild}',
                  'aberto em ${supportDateTime(ticket.createdAt)}',
                ].join(' · '),
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              if (ticket.device != null)
                Text(
                  ticket.device!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: !ticket.hasLogs || state.loadingLogs
                        ? null
                        : () async {
                            if (state.logs == null) await cubit.loadLogs();
                            if (!context.mounted) return;
                            await showSupportLogsSheet(context, cubit.state.logs ?? const []);
                          },
                    icon: const Icon(Icons.receipt_long_rounded, size: 18),
                    label: Text(ticket.hasLogs ? 'Ver registros' : 'Sem registros'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: state.analyzing ? null : cubit.analyze,
                    icon: state.analyzing
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: Text(analysis == null ? 'Analisar com IA' : 'Analisar de novo'),
                  ),
                ],
              ),
              if (analysis != null) _AnalysisCard(analysis: analysis, composer: composer),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnalysisCard extends StatelessWidget {
  final SupportAnalysis analysis;
  final TextEditingController composer;

  const _AnalysisCard({required this.analysis, required this.composer});

  Widget _section(String title, Widget child) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        const SizedBox(height: 2),
        child,
      ],
    ),
  );

  Widget _list(List<String> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final i in items) SelectableText('• $i', style: const TextStyle(fontSize: 13))],
  );

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 8),
      color: AppColors.accent.withValues(alpha: 0.06),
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
                  'Análise da IA',
                  style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.accent),
                ),
                SizedBox(width: 6),
                Expanded(
                  child: Text('confira antes de usar', style: TextStyle(fontSize: 11, color: Colors.grey)),
                ),
              ],
            ),
            if (analysis.notice.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(analysis.notice, style: const TextStyle(fontSize: 12, color: AppColors.folegoWarning)),
              ),
            if (analysis.summary.isNotEmpty) _section('Resumo', SelectableText(analysis.summary)),
            if (analysis.probableCause.isNotEmpty) _section('Causa provável', SelectableText(analysis.probableCause)),
            if (analysis.evidence.isNotEmpty) _section('Evidências nos registros', _list(analysis.evidence)),
            if (analysis.nextSteps.isNotEmpty) _section('Próximos passos', _list(analysis.nextSteps)),
            if (analysis.draftReply.isNotEmpty) ...[
              _section('Rascunho de resposta', SelectableText(analysis.draftReply)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: () {
                      composer.text = analysis.draftReply;
                      composer.selection = TextSelection.collapsed(offset: composer.text.length);
                    },
                    child: const Text('Usar rascunho'),
                  ),
                  TextButton(
                    onPressed: () => Clipboard.setData(ClipboardData(text: analysis.draftReply)),
                    child: const Text('Copiar'),
                  ),
                ],
              ),
            ],
            if (analysis.model.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Modelo: ${analysis.model}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
              ),
          ],
        ),
      ),
    );
  }
}
