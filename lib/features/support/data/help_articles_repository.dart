import 'package:flutter/services.dart';

import '../domain/entities/help_article.dart';

/// Lê os temas da Central de ajuda dos assets do app.
///
/// Os arquivos são os próprios `Documentacao/ajuda/usuario/*.md` (declarados
/// no pubspec), a mesma fonte que gera a base da IA do suporte. Não há cópia:
/// mudou o `.md`, mudam o app e a IA.
class HelpArticlesRepository {
  /// Pasta dos temas, igual à do pubspec e à de `scripts/gerar_base_ajuda.dart`.
  static const String assetDir = 'Documentacao/ajuda/usuario/';

  final AssetBundle _bundle;
  List<HelpArticle>? _cache;

  HelpArticlesRepository({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  /// Todos os temas, na ordem do nome do arquivo (o prefixo numérico).
  Future<List<HelpArticle>> loadAll() async {
    final cached = _cache;
    if (cached != null) return cached;
    final manifest = await AssetManifest.loadFromAssetBundle(_bundle);
    final paths = manifest.listAssets().where((p) => p.startsWith(assetDir) && p.endsWith('.md')).toList()..sort();
    final articles = <HelpArticle>[];
    for (final path in paths) {
      final id = path.substring(assetDir.length, path.length - 3);
      articles.add(HelpArticle.parse(id, await _bundle.loadString(path)));
    }
    return _cache = articles;
  }

  /// Um tema pelo id (nome do arquivo sem `.md`).
  Future<HelpArticle?> byId(String id) async {
    for (final a in await loadAll()) {
      if (a.id == id) return a;
    }
    return null;
  }
}
