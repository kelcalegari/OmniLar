// Gera supabase/functions/support-ai/knowledge.ts a partir de Documentacao/ajuda/.
//
// Uso, na raiz do repositório:
//   dart run scripts/gerar_base_ajuda.dart          (reescreve o knowledge.ts)
//   dart run scripts/gerar_base_ajuda.dart --check  (só confere; sai com 1 se estiver defasado)
//
// O teste test/support_knowledge_test.dart usa as mesmas funções para falhar na
// CI quando os .md e o knowledge.ts saem de sincronia ou falta um tema.
import 'dart:convert';
import 'dart:io';

/// Pasta da base de ajuda, relativa à raiz do repositório.
const String helpDir = 'Documentacao/ajuda';

/// Arquivo gerado que a Edge Function `support-ai` importa.
const String knowledgeTsPath = 'supabase/functions/support-ai/knowledge.ts';

/// Teto da base inteira (usuário + técnico), em bytes, para o prompt não crescer sem perceber.
const int maxTotalBytes = 120 * 1024;

/// Teto de cada arquivo, em bytes.
const int maxFileBytes = 8 * 1024;

/// Temas que a base de usuário sempre precisa cobrir. Cada entrada é um termo
/// que tem de aparecer no texto (sem diferenciar maiúsculas). Tema novo e
/// essencial entra aqui também.
const List<String> requiredTopics = [
  'Caixa da Casa',
  'aporte',
  'rateio',
  'categoria com dono',
  'Fôlego',
  'Fechamento do Ciclo',
  'Super Pix',
  'Pagamento parcial',
  'Reabrir',
  'Acordo com o Lar',
  'Empréstimo',
  'Estornar',
  'Baixar empréstimos do ciclo',
  'Caixinha',
  'Repasses de terceiros',
  'Chave Pix',
  'convite',
  'Permissões',
  'Arquivar casa',
  'Importar fatura ou extrato',
  'prévia',
  'NFC-e',
  'boleto',
  'Assistente IA',
  'Projeto',
  'Agenda',
  'Tarefas',
  'Lista de compras',
  'Relatórios',
  'Notificações',
  'Premium',
  'Excluir a conta',
  'Termos de uso',
  'APK',
  'Tela de Início',
  'Sem internet',
  'Ajuda e feedback',
  'Central de ajuda',
];

/// Um arquivo da base, já normalizado.
class HelpFile {
  final String path;
  final String content;
  const HelpFile(this.path, this.content);
}

/// Troca CRLF por LF e garante uma quebra de linha no fim.
String normalizeText(String text) {
  final lf = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trimRight();
  return '$lf\n';
}

/// Lê os .md de [subdir] (usuario ou tecnico) na ordem do nome.
List<HelpFile> readHelpFiles(String root, String subdir) {
  final dir = Directory('$root/$helpDir/$subdir');
  if (!dir.existsSync()) return const [];
  final files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.toLowerCase().endsWith('.md'))
      .toList()
    ..sort((a, b) => a.uri.pathSegments.last.compareTo(b.uri.pathSegments.last));
  return [
    for (final f in files)
      HelpFile('$subdir/${f.uri.pathSegments.last}', normalizeText(f.readAsStringSync())),
  ];
}

/// Junta os arquivos num texto só, separados por uma linha em branco.
String joinHelp(List<HelpFile> files) => files.map((f) => f.content.trimRight()).join('\n\n');

/// Escapa o texto para caber num template literal do TypeScript.
String escapeTemplateLiteral(String text) =>
    text.replaceAll(r'\', r'\\').replaceAll('`', r'\`').replaceAll(r'${', r'\${');

/// Conteúdo completo do knowledge.ts para a base em [root].
String buildKnowledgeTs(String root) {
  final user = joinHelp(readHelpFiles(root, 'usuario'));
  final tech = joinHelp(readHelpFiles(root, 'tecnico'));
  return '''// ARQUIVO GERADO por scripts/gerar_base_ajuda.dart a partir de Documentacao/ajuda/.
// Não edite à mão: mude os .md e rode `dart run scripts/gerar_base_ajuda.dart`.

/** O que o app faz, em linguagem de usuário (Documentacao/ajuda/usuario). */
export const SUPPORT_KNOWLEDGE = `
${escapeTemplateLiteral(user)}
`;

/** Como o app funciona por dentro, só para a análise no /admin (Documentacao/ajuda/tecnico). */
export const SUPPORT_TECH_KNOWLEDGE = `
${escapeTemplateLiteral(tech)}
`;
''';
}

/// Problemas da base em [root]: temas faltando, arquivo sem título, tamanhos.
/// Lista vazia quer dizer que está tudo certo.
List<String> validateHelp(String root) {
  final problems = <String>[];
  final user = readHelpFiles(root, 'usuario');
  final tech = readHelpFiles(root, 'tecnico');
  if (user.isEmpty) problems.add('Nenhum .md em $helpDir/usuario.');
  if (tech.isEmpty) problems.add('Nenhum .md em $helpDir/tecnico.');

  var total = 0;
  for (final f in [...user, ...tech]) {
    final bytes = utf8.encode(f.content).length;
    total += bytes;
    if (!f.content.startsWith('# ')) problems.add('${f.path} precisa começar com um título "# ".');
    if (bytes > maxFileBytes) problems.add('${f.path} tem $bytes bytes (máximo $maxFileBytes): divida o tema.');
  }
  if (total > maxTotalBytes) problems.add('A base tem $total bytes (máximo $maxTotalBytes).');

  final userText = joinHelp(user).toLowerCase();
  for (final topic in requiredTopics) {
    if (!userText.contains(topic.toLowerCase())) {
      problems.add('Tema obrigatório ausente na base de usuário: "$topic".');
    }
  }
  return problems;
}

void main(List<String> args) {
  final root = Directory.current.path;
  final problems = validateHelp(root);
  if (problems.isNotEmpty) {
    for (final p in problems) {
      stderr.writeln('- $p');
    }
    exitCode = 1;
    return;
  }

  final expected = buildKnowledgeTs(root);
  final file = File('$root/$knowledgeTsPath');
  final current = file.existsSync() ? normalizeText(file.readAsStringSync()) : '';

  if (args.contains('--check')) {
    if (current != normalizeText(expected)) {
      stderr.writeln('$knowledgeTsPath está defasado. Rode: dart run scripts/gerar_base_ajuda.dart');
      exitCode = 1;
    } else {
      stdout.writeln('$knowledgeTsPath em dia.');
    }
    return;
  }

  file.writeAsStringSync(expected);
  stdout.writeln('$knowledgeTsPath gerado (${expected.length} caracteres).');
}
