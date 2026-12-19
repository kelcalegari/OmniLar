import 'package:equatable/equatable.dart';

/// Um tema da Central de ajuda, lido de `Documentacao/ajuda/usuario/*.md`.
///
/// É o mesmo arquivo que vira a base da IA do suporte (`knowledge.ts`), então
/// o que a pessoa lê aqui é exatamente o que a IA sabe.
class HelpArticle extends Equatable {
  /// Nome do arquivo sem `.md` (ex.: `05_folego`). Usado na rota `/ajuda/:id`.
  final String id;

  /// Texto da primeira linha `# ` do arquivo.
  final String title;

  /// O resto do arquivo, em Markdown, sem a linha do título.
  final String body;

  const HelpArticle({required this.id, required this.title, required this.body});

  /// Lê um arquivo da base. Sem título `# `, usa o nome do arquivo.
  factory HelpArticle.parse(String id, String markdown) {
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    final titleIndex = lines.indexWhere((l) => l.startsWith('# '));
    if (titleIndex < 0) return HelpArticle(id: id, title: id, body: markdown.trim());
    return HelpArticle(
      id: id,
      title: lines[titleIndex].substring(2).trim(),
      body: [...lines.sublist(0, titleIndex), ...lines.sublist(titleIndex + 1)].join('\n').trim(),
    );
  }

  /// Títulos das seções (`## `), para a lista de temas e a busca.
  List<String> get sections => [
    for (final l in body.split('\n'))
      if (l.startsWith('## ')) l.substring(3).trim(),
  ];

  /// Resumo curto de uma seção (`## [section]`) ou, sem [section], do começo
  /// do tema: o parágrafo de abertura, ou o primeiro item da lista quando a
  /// seção começa direto por ela. É o texto da ajuda contextual (ícone `?`
  /// nas telas), tirado do próprio tema para não haver texto duplicado.
  /// Null quando a seção não existe ou não tem texto de abertura.
  String? excerpt([String? section]) {
    final lines = body.split('\n');
    var start = 0;
    if (section != null) {
      final index = lines.indexWhere((l) => l.startsWith('## ') && l.substring(3).trim() == section);
      if (index < 0) return null;
      start = index + 1;
    }
    final listItem = RegExp(r'^([-*]|\d+\.)\s+');
    final paragraph = <String>[];
    for (var i = start; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();
      if (line.startsWith('#')) break;
      if (trimmed.isEmpty) {
        if (paragraph.isNotEmpty) break;
        continue;
      }
      final item = listItem.firstMatch(line);
      if (item != null) {
        if (paragraph.isNotEmpty) break;
        return line.substring(item.end).trim();
      }
      if (trimmed.startsWith('|') || trimmed.startsWith('```')) break;
      paragraph.add(trimmed);
    }
    return paragraph.isEmpty ? null : paragraph.join(' ');
  }

  /// Perguntas e respostas no formato da base (`**Pergunta?**` numa linha e a
  /// resposta nas linhas seguintes). Vazio se o tema não tiver esse formato.
  List<HelpFaq> get faqs {
    final result = <HelpFaq>[];
    String? question;
    final answer = <String>[];
    void flush() {
      final q = question;
      if (q != null && answer.isNotEmpty) {
        result.add(HelpFaq(question: q, answer: answer.join('\n').trim(), articleId: id));
      }
      question = null;
      answer.clear();
    }

    final faqLine = RegExp(r'^\*\*(.+\?)\*\*\s*$');
    for (final line in body.split('\n')) {
      final match = faqLine.firstMatch(line.trim());
      if (match != null) {
        flush();
        question = match.group(1)!.trim();
      } else if (line.startsWith('#')) {
        flush();
      } else if (question != null && line.trim().isNotEmpty) {
        answer.add(line);
      }
    }
    flush();
    return result;
  }

  @override
  List<Object?> get props => [id, title, body];
}

/// Uma pergunta frequente de um tema.
class HelpFaq extends Equatable {
  final String question;
  final String answer;
  final String articleId;

  const HelpFaq({required this.question, required this.answer, required this.articleId});

  @override
  List<Object?> get props => [question, answer, articleId];
}

/// Um tema encontrado na busca, com o trecho que casou.
class HelpSearchHit extends Equatable {
  final HelpArticle article;
  final String snippet;
  final int score;

  /// Quantas palavras da busca o tema tem (de [totalTerms]).
  final int matchedTerms;
  final int totalTerms;

  /// Alguma palavra da busca está no título ou num título de seção.
  final bool inHeading;

  const HelpSearchHit({
    required this.article,
    required this.snippet,
    required this.score,
    this.matchedTerms = 0,
    this.totalTerms = 0,
    this.inHeading = false,
  });

  /// O tema tem todas as palavras que valem da busca.
  bool get matchesAll => totalTerms > 0 && matchedTerms == totalTerms;

  @override
  List<Object?> get props => [article, snippet, score, matchedTerms, totalTerms, inHeading];
}

/// O que a Central achou sozinha, sem IA, para uma pergunta.
class HelpLocalAnswer extends Equatable {
  /// Pergunta frequente que responde a pergunta, quando há uma bem parecida.
  final HelpFaq? faq;

  /// Temas que têm todas as palavras da pergunta (até 3).
  final List<HelpArticle> articles;

  const HelpLocalAnswer({this.faq, this.articles = const []});

  bool get isEmpty => faq == null && articles.isEmpty;

  @override
  List<Object?> get props => [faq, articles];
}

/// Busca local nos temas: sem rede, sem IA, ignora acentos e maiúsculas.
class HelpSearch {
  HelpSearch._();

  static const _accents = {
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
  };

  /// Palavras que não ajudam a achar o tema.
  static const _stopWords = {
    'a',
    'o',
    'as',
    'os',
    'um',
    'uma',
    'de',
    'do',
    'da',
    'dos',
    'das',
    'e',
    'em',
    'no',
    'na',
    'nos',
    'nas',
    'por',
    'para',
    'pra',
    'com',
    'que',
    'como',
    'onde',
    'qual',
    'quais',
    'quando',
    'se',
    'eu',
    'meu',
    'minha',
    'ao',
    'aos',
    'ou',
    'nao',
    'sim',
    'ser',
    'tem',
    'ter',
    'faco',
    'fazer',
    'consigo',
    'posso',
    'isso',
    'esse',
    'essa',
    'mais',
    'muito',
    'mesmo',
    'sao',
    'foi',
    'esta',
    'estou',
  };

  /// Palavras de pergunta que não dizem o assunto ("como funciona", "por que
  /// acontece"). Só a resposta sem IA as ignora; a busca normal não.
  static const _vagueWords = {
    'funciona',
    'acontece',
    'aconteceu',
    'porque',
    'pq',
    'fica',
    'ficou',
    'ta',
    'sei',
    'saber',
    'quero',
    'preciso',
    'ajuda',
    'vai',
    'devo',
    'deu',
    'certo',
  };

  /// Minúsculas e sem acento.
  static String normalize(String text) {
    final lower = text.toLowerCase();
    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final ch = String.fromCharCode(rune);
      buffer.write(_accents[ch] ?? ch);
    }
    return buffer.toString();
  }

  /// Palavras da busca que valem (sem pontuação, sem palavras vazias).
  static List<String> terms(String query) => normalize(
    query,
  ).split(RegExp(r'[^a-z0-9]+')).where((t) => t.length >= 2 && !_stopWords.contains(t)).toSet().toList();

  /// Temas que falam de [query], do mais para o menos relevante.
  static List<HelpSearchHit> search(List<HelpArticle> articles, String query, {int limit = 20}) {
    final words = terms(query);
    if (words.isEmpty) return const [];
    final hits = <HelpSearchHit>[];
    for (final article in articles) {
      final title = normalize(article.title);
      final sections = normalize(article.sections.join(' '));
      final lines = article.body.split('\n').where((l) => l.trim().isNotEmpty).toList();
      final normalizedLines = lines.map(normalize).toList();
      var score = 0;
      var matched = 0;
      var inHeading = false;
      for (final w in words) {
        var wordScore = 0;
        if (title.contains(w)) wordScore += 8;
        if (sections.contains(w)) wordScore += 4;
        if (wordScore > 0) inHeading = true;
        for (final l in normalizedLines) {
          if (l.contains(w)) wordScore += 1;
        }
        if (wordScore > 0) matched++;
        score += wordScore > 12 ? 12 : wordScore;
      }
      if (matched == 0) continue;
      // Quem tem todas as palavras vem antes de quem tem só algumas
      score += matched * 10;
      hits.add(
        HelpSearchHit(
          article: article,
          snippet: _snippet(lines, normalizedLines, words),
          score: score,
          matchedTerms: matched,
          totalTerms: words.length,
          inHeading: inHeading,
        ),
      );
    }
    hits.sort((a, b) => b.score != a.score ? b.score.compareTo(a.score) : a.article.id.compareTo(b.article.id));
    return hits.take(limit).toList();
  }

  /// Resposta sem IA para uma pergunta: a pergunta frequente mais parecida
  /// (quando cobre quase toda a pergunta) e os temas que têm todas as
  /// palavras dela. Vazia quando não há nada seguro: aí a IA é chamada.
  ///
  /// Pergunta de uma palavra só não conta: é vaga demais para dispensar a IA.
  static HelpLocalAnswer answerLocally(List<HelpArticle> articles, String question) {
    final words = terms(question).where((t) => !_vagueWords.contains(t)).toList();
    if (words.length < 2) return const HelpLocalAnswer();

    HelpFaq? bestFaq;
    var bestFaqScore = 0.0;
    for (final faq in [for (final a in articles) ...a.faqs]) {
      final faqWords = terms(faq.question).toSet();
      if (faqWords.isEmpty) continue;
      final common = words.where(faqWords.contains).length;
      if (common < 2) continue;
      // Parecida dos dois lados: a pergunta cabe na frequente e vice-versa
      final coverage = common / words.length;
      final precision = common / faqWords.length;
      if (coverage < 0.75 || precision < 0.6) continue;
      final score = coverage + precision;
      if (score > bestFaqScore) {
        bestFaq = faq;
        bestFaqScore = score;
      }
    }

    final strong = [
      for (final hit in search(articles, words.join(' '), limit: 10))
        if (hit.matchesAll && hit.inHeading) hit.article,
    ].take(3).toList();

    // Com a pergunta frequente, o tema dela vem primeiro
    if (bestFaq != null) {
      final faqArticle = articles.where((a) => a.id == bestFaq!.articleId).take(1);
      strong
        ..removeWhere((a) => a.id == bestFaq!.articleId)
        ..insertAll(0, faqArticle);
    }
    return HelpLocalAnswer(faq: bestFaq, articles: strong.take(3).toList());
  }

  /// Linha com mais palavras da busca, sem a marcação do Markdown.
  static String _snippet(List<String> lines, List<String> normalized, List<String> words) {
    var best = -1;
    var bestCount = 0;
    for (var i = 0; i < normalized.length; i++) {
      final count = words.where(normalized[i].contains).length;
      if (count > bestCount) {
        best = i;
        bestCount = count;
      }
    }
    if (best < 0) return '';
    final plain = stripMarkdown(lines[best]);
    return plain.length > 160 ? '${plain.substring(0, 157)}…' : plain;
  }

  /// Texto sem `#`, `-`, `**`, `|` e crases.
  static String stripMarkdown(String line) => line
      .replaceFirst(RegExp(r'^\s*(#+|[-*]|\d+\.)\s+'), '')
      .replaceAll('**', '')
      .replaceAll('`', '')
      .replaceAll(RegExp(r'\s*\|\s*'), ' · ')
      .replaceAll(RegExp(r'^ · | · $'), '')
      .trim();
}

/// Resposta da IA na Central de ajuda (função support-ai, ação `ask`).
class HelpAnswer extends Equatable {
  final String answer;

  /// A IA achou a resposta na base com segurança.
  final bool confident;

  /// Títulos dos temas que a IA usou (os mesmos `# ` dos artigos).
  final List<String> topics;

  const HelpAnswer({required this.answer, required this.confident, this.topics = const []});

  factory HelpAnswer.fromJson(Map<String, dynamic> j) => HelpAnswer(
    answer: (j['answer'] as String? ?? '').trim(),
    confident: j['confident'] == true,
    topics: [for (final t in (j['topics'] as List? ?? const [])) t.toString()],
  );

  @override
  List<Object?> get props => [answer, confident, topics];
}
