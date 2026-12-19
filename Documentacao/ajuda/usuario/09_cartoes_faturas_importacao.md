# Cartões, faturas e importação

## Cartões e formas de pagamento
- Ajustes › Pagamentos e contas › Cartões e Formas de Pagamento › Cadastrar Cartão ou VR. Tipos: cartão de crédito, vale-refeição (VR), vale-alimentação (VA), Pix / débito em conta, conta corrente / Caixa da Casa, dinheiro e outro.
- Cada forma tem dono: a Casa (compartilhado) ou um morador. O cartão precisa do dia de fechamento e do dia de vencimento da fatura para o app saber em que ciclo cada compra conta.
- **Quem costuma pagar a fatura** é só uma sugestão: ao registrar o pagamento você escolhe.
- Não dá para excluir a única forma de pagamento da casa. Excluir uma forma mantém as despesas antigas ligadas a ela.

## Compras no cartão e fatura
- Compra no cartão entra na fatura do cartão, no ciclo em que a fatura vence. Quem paga é definido no pagamento da fatura: o titular ou o Caixa da Casa.
- **Registrar pagamento da fatura**: no menu do cartão em Ajustes › Pagamentos e contas. Fatura sem pagamento registrado aparece no Fechamento para você decidir.
- **Compra parcelada**: uma parcela em cada fatura. Compra parcelada nova da Casa já deixa as próximas parcelas como contas pendentes, e a importação da fatura só confirma.

## Importar fatura ou extrato
- Onde: card **Importar fatura ou extrato** na aba A Casa, ou no menu de cada cartão e conta em Ajustes › Pagamentos e contas. No computador, dá para arrastar o arquivo para a tela.
- Escolha primeiro o cartão ou a conta de origem. Sem cartão ou conta cadastrados, cadastre em Ajustes › Pagamentos e contas.
- Formatos: **OFX e CSV** são lidos direto. **PDF e foto** são lidos por IA (precisam da permissão de IA e contam na cota diária); confira as linhas antes de confirmar. CSV com colunas desconhecidas: o app pergunta o que é cada coluna.
- Nada é gravado antes de você revisar. Cada linha pode ser da Casa, de um morador (vira empréstimo ou acerto) ou pessoal, e uma linha pode ser **dividida** em partes com destinos diferentes.
- O app **concilia** com o que já foi lançado (mesma data e valor, com tolerâncias) e **aprende regras**: o que você decidiu para cada estabelecimento daquele cartão ou conta já vem assim na próxima importação. As tolerâncias ficam em Ajustes › Pagamentos e contas.
- **Prévia e fatura fechada contam uma vez só**: dá para importar a prévia durante o mês e depois a fatura fechada; as linhas que já vieram aparecem como "Já veio em uma importação anterior" e não são lançadas de novo. Confira as que sobrarem: podem ser a mesma compra com valor lido diferente.
- **Estorno ou crédito** na fatura abate de uma compra do mesmo cartão. **Pagamento de fatura** no extrato e **entrada na conta** não são despesas novas.
- Linha de um ciclo já fechado: reabra o ciclo no Fechamento e importe de novo, ou lance no ciclo atual como ajuste.
- **Desfazer importação**: dá para desfazer uma importação gravada. Correções feitas em despesas que já existiam continuam como estão.
- Botão "Sugerir nome e categoria com IA" para linhas sem categoria.
