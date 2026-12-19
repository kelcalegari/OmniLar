# Registros técnicos e erros comuns

## Formato dos registros
Cada linha é `horário [NÍVEL] categoria: mensagem`. Categorias:
- `flutter`: erro do framework (exceção de widget, layout). `plataforma`: erro não tratado da plataforma (assíncrono, rede).
- `tela`: caminho da tela aberta (ex.: `/casa/fechamento`, `/casa/importar`, `/pessoal`). Mostra o que a pessoa fazia antes do erro.
- `app`: ciclo de vida (resumed, paused, detached).
- `bloc:<Cubit>`: troca de estado de um cubit (ex.: `bloc:FinanceCubit loaded → loading`) e erros dos cubits.
- `debug`: `debugPrint` do app.
Os registros já chegam limpos: tokens, e-mails, CPF, cartão, telefone, boleto e valores em reais são trocados por marcadores. Ids e horários ficam. São no máximo os últimos 30 minutos (até 500 linhas).

## Pistas comuns
- **PostgrestException / código 42501 / "row-level security"**: a pessoa tentou algo que a RLS não deixa (não é admin, não é da casa, casa arquivada).
- **Mensagem sobre plano ("No plano Free...")**: limite de casas, moradores ou projetos do plano, vindo do banco.
- **"settlement_data_version" ou pedido de revisão no fechamento**: alguém lançou algo enquanto o fechamento estava aberto; recarregar e fechar de novo.
- **Ciclo fechado**: tentativa de lançar, editar ou importar em ciclo fechado. Resolver reabrindo o ciclo ou lançando ajuste no ciclo atual.
- **429 / "limite de leituras"**: cota diária de IA da casa. **503 / "ocupada"**: Gemini sobrecarregado, temporário. **404 do Gemini**: modelo desativado; a IA troca sozinha por outro e o aviso aparece em /admin › Configurações › Modelo da IA (escolher outro e salvar tira o aviso).
- **Sefaz**: nota ainda não disponível, estado sem consulta automática (SC) ou Sefaz fora do ar; o app pede foto.
- **SocketException / ClientException / timeout**: sem rede ou rede instável; a fila offline reenvia lançamentos simples.
- **Build antigo no Android**: o APK não se atualiza sozinho. Se o build do chamado é antigo e o problema já foi corrigido, a resposta é instalar o APK novo.
- **Push não chega**: permissão bloqueada no aparelho, iPhone sem o app na Tela de Início ou iOS abaixo de 16.4, modo demo.

## Ao responder
- Use os nomes das telas do app, não os da tabela ou do código.
- Não prometa prazo. Se faltar informação, peça: o que a pessoa tocou, o ciclo, o valor aproximado e um print.
