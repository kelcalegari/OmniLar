import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/features/support/data/datasources/supabase_support_datasource.dart';
import 'package:omni_lar/features/support/domain/entities/support_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  String describe(Object e) => SupabaseSupportDataSource.describeSupportError(e);

  test('conexão perdida não vira mais "Falha 0"', () {
    final text = describe(const FunctionsFetchException(details: 'Connection closed'));
    expect(text, isNot(contains('Falha 0')));
    expect(text, contains('conexão com o servidor caiu'));
  });

  test('tempo esgotado no app diz quanto esperou', () {
    expect(describe(RequestAbortedException()), contains('75 s'));
  });

  test('mensagem da função vale quando vem no corpo', () {
    const e = FunctionsHttpException(
      status: 504,
      details: {'error': 'O modelo gemini-4-hydrogen não respondeu em 35 s.'},
    );
    expect(describe(e), 'O modelo gemini-4-hydrogen não respondeu em 35 s.');
  });

  test('sem corpo JSON, explica o status', () {
    expect(describe(const FunctionsHttpException(status: 546, details: 'WORKER_LIMIT')), contains('tempo máximo'));
    expect(
      describe(const FunctionsHttpException(status: 502, details: 'Bad Gateway')),
      contains('erro 502: Bad Gateway'),
    );
  });

  test('análise lê o modelo e o aviso da troca', () {
    final a = SupportAnalysis.fromJson({
      'summary': 's',
      'probableCause': 'c',
      'model': 'gemini-3.1-flash-lite',
      'notice': 'trocou',
    });
    expect(a.model, 'gemini-3.1-flash-lite');
    expect(a.notice, 'trocou');
  });
}
