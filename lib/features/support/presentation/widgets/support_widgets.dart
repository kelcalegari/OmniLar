import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../../core/logging/app_log.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/entities/support_models.dart';

final _time = DateFormat('dd/MM HH:mm', 'pt_BR');
final _clock = DateFormat('HH:mm:ss', 'pt_BR');

String supportDateTime(DateTime d) => _time.format(d);

Color supportStatusColor(SupportStatus s) => switch (s) {
  SupportStatus.open => Colors.orange,
  SupportStatus.answered => AppColors.creditGreen,
  SupportStatus.closed => Colors.grey,
};

/// Etiqueta pequena (tipo ou situação).
class SupportChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const SupportChip({super.key, required this.label, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Text(
            label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }
}

/// Linha de chamado nas listas (da pessoa e da administração).
class SupportTicketTile extends StatelessWidget {
  final SupportTicket ticket;
  final VoidCallback onTap;
  final bool showRequester;

  const SupportTicketTile({super.key, required this.ticket, required this.onTap, this.showRequester = false});

  @override
  Widget build(BuildContext context) {
    final who = ticket.userName?.trim().isNotEmpty == true ? ticket.userName! : (ticket.userEmail ?? 'Usuário');
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: AppColors.primary.withValues(alpha: 0.1),
        child: Icon(ticket.kind.icon, color: AppColors.primary),
      ),
      title: Text(
        ticket.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontWeight: ticket.unread ? FontWeight.bold : FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showRequester)
            Text(
              ticket.userEmail != null && ticket.userName != null ? '$who · ${ticket.userEmail}' : who,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          if (ticket.lastMessagePreview != null)
            Text(
              ticket.lastMessagePreview!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              SupportChip(label: ticket.kind.shortLabel, color: AppColors.accent),
              SupportChip(label: ticket.status.label, color: supportStatusColor(ticket.status)),
              if (ticket.hasLogs)
                const SupportChip(label: 'Registros', color: Colors.blueGrey, icon: Icons.receipt_long),
            ],
          ),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(supportDateTime(ticket.lastMessageAt), style: const TextStyle(fontSize: 11, color: Colors.grey)),
          if (ticket.unread) ...[
            const SizedBox(height: 6),
            Container(
              width: 10,
              height: 10,
              decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
            ),
          ],
        ],
      ),
      isThreeLine: true,
    );
  }
}

/// Balão da conversa. As quebras de linha aparecem como foram escritas e o
/// texto pode ser selecionado para copiar.
class SupportMessageBubble extends StatelessWidget {
  final SupportMessage message;

  /// Visto por quem: a administração vê as próprias mensagens à direita.
  final bool viewerIsStaff;

  /// Gera o endereço temporário do print de tela.
  final Future<String> Function(String path)? resolveImageUrl;

  const SupportMessageBubble({super.key, required this.message, this.viewerIsStaff = false, this.resolveImageUrl});

  @override
  Widget build(BuildContext context) {
    final mine = viewerIsStaff ? message.author == SupportAuthor.staff : message.author == SupportAuthor.user;
    final isAi = message.author == SupportAuthor.ai;
    final scheme = Theme.of(context).colorScheme;
    final background = isAi
        ? AppColors.accent.withValues(alpha: 0.10)
        : mine
        ? AppColors.primary.withValues(alpha: 0.14)
        : scheme.surfaceContainerHighest;
    final label = switch (message.author) {
      SupportAuthor.ai => 'Resposta automática (IA)',
      SupportAuthor.staff => viewerIsStaff ? 'Você (equipe)' : 'Equipe Omni Lar',
      SupportAuthor.user => viewerIsStaff ? 'Usuário' : 'Você',
    };

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(14),
              topRight: const Radius.circular(14),
              bottomLeft: Radius.circular(mine ? 14 : 4),
              bottomRight: Radius.circular(mine ? 4 : 14),
            ),
            border: isAi ? Border.all(color: AppColors.accent.withValues(alpha: 0.35)) : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isAi) ...[
                    const Icon(Icons.auto_awesome_rounded, size: 13, color: AppColors.accent),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isAi ? AppColors.accent : Colors.grey,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (message.localImage != null)
                SupportImageThumb(child: Image.memory(message.localImage!, fit: BoxFit.cover))
              else if (message.attachmentPath != null && resolveImageUrl != null)
                SupportRemoteImage(path: message.attachmentPath!, resolveUrl: resolveImageUrl!)
              else if (message.attachmentRemoved)
                const Text(
                  'Print de tela apagado (prazo de 90 dias depois de fechar o chamado).',
                  style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.grey),
                ),
              if (message.body.trim().isNotEmpty) ...[
                if (message.hasImage) const SizedBox(height: 6),
                SelectableText(message.body, style: const TextStyle(fontSize: 14, height: 1.35)),
              ],
              const SizedBox(height: 4),
              Text(supportDateTime(message.createdAt), style: const TextStyle(fontSize: 10, color: Colors.grey)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Miniatura que abre a imagem em tela cheia (com zoom) ao tocar.
class SupportImageThumb extends StatelessWidget {
  final Widget child;

  const SupportImageThumb({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(maxScale: 5, child: Center(child: child)),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  tooltip: 'Fechar',
                  color: Colors.white,
                  onPressed: () => Navigator.pop(dialogContext),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260, maxWidth: 320), child: child),
      ),
    );
  }
}

/// Print guardado no Storage, carregado por um endereço temporário.
class SupportRemoteImage extends StatefulWidget {
  final String path;
  final Future<String> Function(String path) resolveUrl;

  const SupportRemoteImage({super.key, required this.path, required this.resolveUrl});

  @override
  State<SupportRemoteImage> createState() => _SupportRemoteImageState();
}

class _SupportRemoteImageState extends State<SupportRemoteImage> {
  late Future<String> _url = widget.resolveUrl(widget.path);

  @override
  void didUpdateWidget(covariant SupportRemoteImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _url = widget.resolveUrl(widget.path);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _url,
      builder: (context, snap) {
        if (snap.hasError) {
          return TextButton.icon(
            onPressed: () => setState(() => _url = widget.resolveUrl(widget.path)),
            icon: const Icon(Icons.broken_image_outlined, size: 18),
            label: const Text('Não abriu a imagem. Tentar de novo'),
          );
        }
        if (!snap.hasData) {
          return const SizedBox(
            width: 160,
            height: 100,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return SupportImageThumb(
          child: Image.network(
            snap.data!,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) =>
                const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.broken_image_outlined)),
          ),
        );
      },
    );
  }
}

/// Se Enter envia (teclado físico: computador e web no computador). No
/// celular, Enter só pula linha e a mensagem sai pelo botão.
bool supportEnterSends([TargetPlatform? platform]) {
  final p = platform ?? defaultTargetPlatform;
  return p == TargetPlatform.windows || p == TargetPlatform.macOS || p == TargetPlatform.linux;
}

/// Campo de mensagem com várias linhas: cresce até 6 linhas e depois rola.
class SupportComposer extends StatefulWidget {
  final TextEditingController controller;
  final Future<void> Function() onSend;
  final bool sending;
  final bool enabled;
  final String hint;
  final TargetPlatform? platform;

  /// Anexar print de tela (nulo esconde o botão).
  final VoidCallback? onAttachImage;

  const SupportComposer({
    super.key,
    required this.controller,
    required this.onSend,
    this.sending = false,
    this.enabled = true,
    this.hint = 'Escreva uma mensagem',
    this.platform,
    this.onAttachImage,
  });

  @override
  State<SupportComposer> createState() => _SupportComposerState();
}

class _SupportComposerState extends State<SupportComposer> {
  late final FocusNode _focus = FocusNode(onKeyEvent: _onKey);

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!supportEnterSends(widget.platform)) return KeyEventResult.ignored;
    final isEnter = event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter || event is! KeyDownEvent) return KeyEventResult.ignored;
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored; // Shift+Enter: nova linha
    if (widget.enabled && !widget.sending) widget.onSend();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enterSends = supportEnterSends(widget.platform);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (widget.onAttachImage != null)
              Padding(
                padding: EdgeInsets.only(bottom: enterSends ? 22 : 0),
                child: IconButton(
                  tooltip: 'Anexar print de tela',
                  onPressed: widget.enabled && !widget.sending ? widget.onAttachImage : null,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                ),
              ),
            Expanded(
              child: TextField(
                controller: widget.controller,
                focusNode: _focus,
                enabled: widget.enabled,
                minLines: 1,
                maxLines: 6,
                maxLength: 8000,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: widget.hint,
                  helperText: enterSends ? 'Enter envia · Shift+Enter pula linha' : null,
                  counterText: '',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Padding(
              padding: EdgeInsets.only(bottom: enterSends ? 22 : 0),
              child: IconButton.filled(
                tooltip: 'Enviar',
                onPressed: widget.enabled && !widget.sending ? () => widget.onSend() : null,
                icon: widget.sending
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color _levelColor(AppLogLevel l) => switch (l) {
  AppLogLevel.error => AppColors.debtRed,
  AppLogLevel.warning => Colors.orange,
  AppLogLevel.info => Colors.blueGrey,
};

/// Lista de registros técnicos (prévia antes de enviar e leitura no painel).
class SupportLogsView extends StatefulWidget {
  final List<AppLogEntry> entries;
  final ScrollController? scrollController;

  const SupportLogsView({super.key, required this.entries, this.scrollController});

  /// Texto simples, para copiar.
  static String asText(List<AppLogEntry> entries) => entries
      .map((e) => '${e.time.toIso8601String()} [${e.level.name.toUpperCase()}] ${e.category}: ${e.message}')
      .join('\n');

  @override
  State<SupportLogsView> createState() => _SupportLogsViewState();
}

class _SupportLogsViewState extends State<SupportLogsView> {
  bool _onlyProblems = false;

  @override
  Widget build(BuildContext context) {
    final shown = _onlyProblems ? widget.entries.where((e) => e.level != AppLogLevel.info).toList() : widget.entries;
    final errors = widget.entries.where((e) => e.level == AppLogLevel.error).length;
    final warnings = widget.entries.where((e) => e.level == AppLogLevel.warning).length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.entries.length} registros · $errors erros · $warnings avisos',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
              FilterChip(
                label: const Text('Só problemas'),
                selected: _onlyProblems,
                onSelected: (v) => setState(() => _onlyProblems = v),
              ),
              IconButton(
                tooltip: 'Copiar tudo',
                icon: const Icon(Icons.copy_rounded, size: 20),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: SupportLogsView.asText(widget.entries)));
                  ScaffoldMessenger.maybeOf(
                    context,
                  )?.showSnackBar(const SnackBar(content: Text('Registros copiados.')));
                },
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: shown.isEmpty
              ? const Center(
                  child: Text('Nenhum registro.', style: TextStyle(color: Colors.grey)),
                )
              : ListView.builder(
                  controller: widget.scrollController,
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final e = shown[i];
                    final color = _levelColor(e.level);
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        border: Border(left: BorderSide(color: color, width: 3)),
                      ),
                      child: SelectableText.rich(
                        TextSpan(
                          style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.3),
                          children: [
                            TextSpan(
                              text: '${_clock.format(e.time)} ',
                              style: const TextStyle(color: Colors.grey),
                            ),
                            TextSpan(
                              text: '${e.level.name.toUpperCase()} ',
                              style: TextStyle(color: color, fontWeight: FontWeight.bold),
                            ),
                            TextSpan(
                              text: '${e.category}\n',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            TextSpan(text: e.message),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Abre os registros numa folha de baixo.
Future<void> showSupportLogsSheet(BuildContext context, List<AppLogEntry> entries, {String? title}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              title ?? 'Registros técnicos',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
          Expanded(
            child: SupportLogsView(entries: entries, scrollController: controller),
          ),
        ],
      ),
    ),
  );
}
