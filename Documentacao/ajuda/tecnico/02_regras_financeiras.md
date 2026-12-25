# Regras financeiras por dentro

- **Valores em centavos** inteiros. Status de parcelas, contas e tarefas é derivado, não gravado à mão.
- **Competência das despesas**: compra no cartão conta pelo vencimento ou pagamento da fatura; despesa paga conta pela baixa; pendente atrasada é arrastada para os ciclos seguintes; despesa de projeto fica fora do Caixa e do fechamento da casa; ajuste de conciliação não entra no rateio.
- **Ciclo**: dia de início de 1 a 31 (29 a 31 caem no último dia do mês curto). A troca do dia vale a partir do próximo ciclo e pode criar um ciclo de transição (mínimo configurável de 15 a 30 dias).
- **Rateio**: percentual (cada despesa pelo rateio dela, sub-itens pelo rateio do item, opção por renda) ou aportes fixos (balde). Categoria com dono vai 100% para ele. No balde, o excedente é coberto pela sobra anterior, por caixinha ou por rateio (proporcional ao aporte ou igual); itens pessoais e despesas de responsável único são cobrados por cima do aporte.
- **Ex-morador no fechamento**: entra com percentual 0 se pagou do bolso e não foi reembolsado, se tem parcela cobrada no ciclo, aporte ou rateio que o cita em despesa até o dia da saída (`departed_members.dart`). Regra que só cita quem saiu volta ao rateio padrão. Valores fixos que não somam o total valem como proporção.
- **Pago do bolso**: despesa da casa paga com meio de um morador (`paid_out_of_pocket`) é reembolsada no fechamento e conta como aporte; não reembolsa de novo o que já entrou num fechamento anterior do mesmo ciclo. No Fôlego fica fora de "Despesas Pagas", na linha "Pago direto pelos moradores".
- **Saldo próprio** (VA marcado como saldo próprio): conta como despesa da casa, mas não entra em rateio, reembolso nem Caixa.
- **Fôlego**: aportes e entradas do ciclo menos despesas pagas e o que ainda vence no ciclo. Limites em `houses.folego_params`. Limite conhecido: se o morador aportar o valor cheio e for reembolsado no fechamento, no meio do ciclo o reembolso aparece como dinheiro livre.
- **Sobra**: caixinha, folga para o próximo ciclo ou devolução proporcional ao aporte. Devolução fica bloqueada com pagamento parcial ao Caixa.
- **Empréstimos**: parcelas que vencem no ciclo e as atrasadas entram no Super Pix, se o empréstimo foi aceito (quando a casa pede aceite) e aprovado (acima do limite de valor). Empréstimos com o Caixa só viram pagos ao confirmar o fechamento ou pela baixa do ciclo (`settle_cycle_loans`, 0127). "Antecipar ou abater" (`pay_p2p_loan`) registra dinheiro novo; usar para valor que já veio no aporte conta duas vezes. Estorno em `reverse_p2p_payment` (0128).
- **Acordo com o Lar**: dívida de um morador com o Caixa. Parcelas cobradas no fechamento entram no Caixa; reposição de caixinha volta para a caixinha de origem e não conta como sobra.
- **Pagamento parcial do Super Pix**: o restante é financiado (vira acordo), fica pendente, é perdoado ou coberto por caixinha.
- **Ciclo reaberto**: fechar de novo cobra só a diferença; o que o fechamento anterior já acertou não volta a ser contado.
- **Importação**: prévia e fatura fechada do mesmo cartão contam uma vez (linha "Já veio em uma importação anterior"). Duplicidade costuma vir de valores lidos diferentes por IA entre as duas, ou de parcela já prevista e confirmada de novo.
- **Repasses de terceiros**: entram numa caixinha e saem quando a fatura é paga; não viram aporte.
