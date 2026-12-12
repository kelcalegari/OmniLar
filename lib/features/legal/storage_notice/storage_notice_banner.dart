import 'package:flutter/material.dart';

import 'storage_notice_store.dart';

/// Aviso, na versão web, de que o site guarda dados no navegador só para
/// funcionar (sessão, preferências e a cópia cifrada para abrir sem internet).
///
/// Não é um pedido de consentimento: o site não usa cookies de publicidade nem
/// de rastreamento, só armazenamento necessário. Se um dia entrar algo opcional
/// (analytics, por exemplo), este aviso precisa virar escolha de aceitar ou recusar.
class StorageNoticeBanner extends StatefulWidget {
  final Widget child;
  final VoidCallback onLearnMore;
  final StorageNoticeStore? store;

  const StorageNoticeBanner({super.key, required this.child, required this.onLearnMore, this.store});

  @override
  State<StorageNoticeBanner> createState() => _StorageNoticeBannerState();
}

class _StorageNoticeBannerState extends State<StorageNoticeBanner> {
  late final StorageNoticeStore _store = widget.store ?? StorageNoticeStore.platform();
  late bool _visible = _store.shouldShow;

  void _dismiss() {
    _store.dismiss();
    setState(() => _visible = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return widget.child;
    final theme = Theme.of(context);
    return Stack(
      children: [
        widget.child,
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Material(
                  key: const Key('storage_notice_banner'),
                  elevation: 6,
                  borderRadius: BorderRadius.circular(16),
                  color: theme.colorScheme.surfaceContainerHigh,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.cookie_outlined, color: theme.colorScheme.primary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Este site guarda dados no seu navegador só para funcionar: a sua sessão de login, '
                                'as suas preferências e uma cópia cifrada das contas para abrir sem internet. '
                                'Não usamos cookies de publicidade nem de rastreamento.',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          alignment: WrapAlignment.end,
                          children: [
                            TextButton(
                              key: const Key('storage_notice_learn_more'),
                              onPressed: widget.onLearnMore,
                              child: const Text('Política de privacidade'),
                            ),
                            FilledButton(
                              key: const Key('storage_notice_ok'),
                              onPressed: _dismiss,
                              child: const Text('Entendi'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
