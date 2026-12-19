import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/gerar_base_ajuda.dart';

/// A base de ajuda da IA do suporte (Documentacao/ajuda/) e o arquivo que a
/// Edge Function usa (supabase/functions/support-ai/knowledge.ts) andam juntos.
void main() {
  final root = Directory.current.path;

  test('a base de ajuda cobre os temas obrigatórios e respeita os tamanhos', () {
    final problems = validateHelp(root);
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('knowledge.ts está em dia com Documentacao/ajuda', () {
    final file = File('$root/$knowledgeTsPath');
    expect(file.existsSync(), isTrue, reason: '$knowledgeTsPath não existe.');
    expect(
      normalizeText(file.readAsStringSync()),
      normalizeText(buildKnowledgeTs(root)),
      reason: 'Rode `dart run scripts/gerar_base_ajuda.dart` e faça commit do knowledge.ts.',
    );
  });

  test('o texto escapado não quebra o template literal do TypeScript', () {
    expect(escapeTemplateLiteral(r'a `b` ${c} \d'), r'a \`b\` \${c} \\d');
  });
}
