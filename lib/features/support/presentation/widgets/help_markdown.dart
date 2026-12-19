import 'package:flutter/material.dart';

/// Mostra o Markdown simples da base de ajuda: títulos `##`/`###`, listas
/// (com um nível de recuo), listas numeradas, tabelas, `**negrito**` e
/// `código`. É o que `Documentacao/ajuda/README.md` usa; nada além disso.
class HelpMarkdown extends StatelessWidget {
  final String data;

  const HelpMarkdown(this.data, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final children = <Widget>[];
    final lines = data.replaceAll('\r\n', '\n').split('\n');
    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        i++;
        continue;
      }
      if (trimmed.startsWith('```')) {
        final code = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          code.add(lines[i]);
          i++;
        }
        i++;
        children.add(_block(_CodeBlock(code.join('\n'))));
        continue;
      }
      if (trimmed.startsWith('|')) {
        final rows = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          rows.add(lines[i].trim());
          i++;
        }
        children.add(_block(_MarkdownTable(rows)));
        continue;
      }
      if (trimmed.startsWith('### ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text.rich(
              inlineSpan(trimmed.substring(4), theme.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.bold)),
            ),
          ),
        );
      } else if (trimmed.startsWith('## ') || trimmed.startsWith('# ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 6),
            child: Text.rich(
              inlineSpan(
                trimmed.replaceFirst(RegExp(r'^#+\s+'), ''),
                theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        );
      } else {
        final bullet = RegExp(r'^(\s*)([-*]|\d+\.)\s+(.*)$').firstMatch(line);
        if (bullet != null) {
          final indent = bullet.group(1)!.length >= 2 ? 1 : 0;
          final marker = bullet.group(2)!;
          children.add(
            Padding(
              padding: EdgeInsets.only(left: 4.0 + indent * 18, top: 2, bottom: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: marker.endsWith('.') ? 22 : 14,
                    child: Text(
                      marker.endsWith('.') ? marker : (indent == 0 ? '•' : '◦'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Expanded(child: Text.rich(inlineSpan(bullet.group(3)!, theme.textTheme.bodyMedium!))),
                ],
              ),
            ),
          );
        } else {
          children.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text.rich(inlineSpan(trimmed, theme.textTheme.bodyMedium!)),
            ),
          );
        }
      }
      i++;
    }
    return SelectionArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  static Widget _block(Widget child) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: child);

  /// Texto com `**negrito**` e `código`.
  static TextSpan inlineSpan(String text, TextStyle style) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`');
    var start = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > start) spans.add(TextSpan(text: text.substring(start, m.start)));
      if (m.group(1) != null) {
        spans.add(
          TextSpan(
            text: m.group(1),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: m.group(2),
            style: const TextStyle(fontFamily: 'monospace'),
          ),
        );
      }
      start = m.end;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return TextSpan(style: style, children: spans);
  }
}

class _MarkdownTable extends StatelessWidget {
  final List<String> rows;

  const _MarkdownTable(this.rows);

  static List<String> _cells(String row) {
    var r = row.trim();
    if (r.startsWith('|')) r = r.substring(1);
    if (r.endsWith('|')) r = r.substring(0, r.length - 1);
    return r.split('|').map((c) => c.trim()).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parsed = [
      for (final r in rows)
        if (!RegExp(r'^\|?\s*:?-{2,}').hasMatch(r)) _cells(r),
    ];
    if (parsed.isEmpty) return const SizedBox.shrink();
    final columns = parsed.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    final border = theme.dividerColor;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: constraints.maxWidth,
            maxWidth: constraints.maxWidth < 480 ? 560 : constraints.maxWidth,
          ),
          child: Table(
            border: TableBorder.all(color: border, width: 0.6, borderRadius: BorderRadius.circular(8)),
            columnWidths: {
              0: const FlexColumnWidth(2.2),
              for (var c = 1; c < columns; c++) c: const FlexColumnWidth(1),
            },
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              for (var r = 0; r < parsed.length; r++)
                TableRow(
                  decoration: r == 0 ? BoxDecoration(color: theme.colorScheme.surfaceContainerHighest) : null,
                  children: [
                    for (var c = 0; c < columns; c++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Text.rich(
                          HelpMarkdown.inlineSpan(
                            c < parsed[r].length ? parsed[r][c] : '',
                            (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                              fontWeight: r == 0 ? FontWeight.bold : null,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CodeBlock extends StatelessWidget {
  final String code;

  const _CodeBlock(this.code);

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(code, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
  );
}
