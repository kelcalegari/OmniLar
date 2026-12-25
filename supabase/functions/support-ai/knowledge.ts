// ARQUIVO GERADO por scripts/gerar_base_ajuda.dart a partir de Documentacao/ajuda/.
// Não edite à mão: mude os .md e rode `dart run scripts/gerar_base_ajuda.dart`.

/** O que o app faz, em linguagem de usuário (Documentacao/ajuda/usuario). */
export const SUPPORT_KNOWLEDGE = `
# Visão geral do Omni Lar

O Omni Lar organiza o dinheiro e a rotina de quem mora junto: casais, famílias e repúblicas. Ele junta as despesas da casa, o que cada um passou no próprio cartão e o que um emprestou para o outro. No fim do ciclo, o Fechamento mostra quem paga quanto para quem, e cada morador faz no máximo um Pix (o "Super Pix").

## Abas
- **A Casa**: Caixa da Casa e Fôlego do ciclo, despesas e entradas, atalhos para Compras, Caixinhas, Tarefas e Viagens e Projetos, card de importar fatura ou extrato e o Fechamento do Ciclo.
- **Compras**: listas de compras compartilhadas.
- **Agenda**: eventos da casa e tarefas com data.
- **Pessoal**: empréstimos entre moradores (o que eu devo e o que me devem).
- **Relatórios**: prévia do fechamento, calendário de pagamentos, próximos ciclos, evolução e exportação.
- **Ajustes**: grupos Casa, Divisão das despesas, Pagamentos e contas, Aplicativo e Conta e segurança, mais Central de ajuda e Ajuda e feedback. Há uma busca no topo dos Ajustes.

## Botão + (ações rápidas)
O botão + muda conforme a aba. Na Casa ele oferece despesa compartilhada, aporte, entrada de fora, empréstimo, escanear nota ou boleto (Digitalizar com IA), extrato, fechamento e o Assistente IA. Na Agenda, Compras e Pessoal ele traz as ações daquela área.

## Princípios que valem no app todo
- A IA só sugere: nada de dinheiro é gravado sem a pessoa revisar e confirmar.
- Os valores são calculados pelo app, nunca pela IA.
- Lançamento financeiro não some: correções são estornos ou novos lançamentos, e o histórico fica na auditoria.
- Tudo tem caminho manual. Se a IA falhar ou passar do limite, dá para lançar à mão.

## Demonstração
Em omnilar.web.app dá para abrir uma casa de exemplo sem cadastro. Uma faixa no topo avisa que é a demonstração e nada do que se mexe lá fica salvo.

# Casa, moradores e permissões

## Casas
- Uma pessoa pode participar de mais de uma casa. Para trocar, toque no nome da casa no topo da aba A Casa (ou no botão de alternar casa no cartão do perfil em Ajustes) e escolha outra. No mesmo seletor ficam **Criar nova casa** e **Entrar com código de convite**.
- O plano limita quantas casas a conta pode criar e quantos moradores cada casa tem (veja Planos).

## Convidar alguém
- Ajustes › Casa › Membros da Casa e Convites › **Gerar código de convite**. Cada código vale para uma pessoa só; para outra pessoa, gere outro.
- Só o dono ou um administrador gera convites.
- Quem foi convidado entra pelo seletor de casas › Entrar com código de convite. Código inválido ou expirado mostra erro: peça um novo.

## Papéis
- **Dono** (quem criou a casa), **administradores** e **moradores**. O dono ou um admin pode tornar alguém administrador em Membros da Casa. Só o dono dá ou tira o papel de dono e remove outro dono.
- Administradores sempre podem tudo. Em Ajustes › Casa › Permissões dá para abrir a todos ou a moradores escolhidos estas ações: mudar os ajustes da casa, fechar o ciclo, reabrir um ciclo fechado, mudar o dia do ciclo, apagar categorias com despesas, emprestar do Caixa da Casa, informar o saldo inicial e ajustar a cota das caixinhas.

## Ciclo da casa
- O ciclo financeiro agrupa despesas e faturas de um período (por exemplo, do dia 5 ao dia 4) para o acerto. O dia de início fica em Ajustes › Casa › Ciclo Financeiro. Aceita qualquer dia, inclusive 29 a 31.
- Mudar o dia vale a partir do próximo ciclo; entre os dois pode haver um ciclo de transição.

## Chave Pix
- **Chave Pix da Residência** (Ajustes › Casa): conta conjunta ou responsável financeiro. Recebe os aportes do Caixa e aparece no Super Pix.
- **Chave Pix pessoal** (Ajustes › cartão do perfil › editar perfil): para receber acertos e Super Pix de outros moradores.

## Saldo inicial
Se a casa já tinha dinheiro guardado ou na conta quando começou a usar o app, um administrador informa em Ajustes › Divisão das despesas › Saldo inicial da casa. Ele vale como a sobra do primeiro ciclo.

## Sair, arquivar e excluir
- **Sair da casa**: você deixa de ser morador; seu histórico financeiro continua para os outros, e o que ficou a acertar (conta paga do bolso, parcela de empréstimo) entra no próximo fechamento. Para voltar, é preciso um convite novo. É preciso ter pelo menos uma casa ativa.
- **Arquivar casa**: só quem criou a casa. Arquivar vale para todos os moradores: a casa some da lista de todos, eles recebem um aviso e o histórico e os relatórios ficam guardados. Casa arquivada não recebe lançamentos novos. Quem criou pode desarquivar depois (a casa arquivada aparece nos Ajustes com o botão Desarquivar).
- **Excluir casa definitivamente**: só o dono, pede para digitar o nome da casa e apaga tudo da casa para todos (os comprovantes anexados saem em até um dia). Não dá para desfazer.

## Auditoria
Ajustes › Aplicativo › Auditoria e Histórico da Casa mostra quem criou, editou ou excluiu cada lançamento.

# Caixa da Casa, aportes e despesas

## Caixa da Casa e aportes
- O Caixa da Casa é o dinheiro comum do ciclo. Os moradores fazem **aportes** (depósitos) e as despesas da casa saem dele.
- Lançar aporte: botão + › Aporte. O planejamento de aportes mostra quanto cada um deve aportar no ciclo, pelo modelo de rateio da casa.
- **Entrada de fora** (botão +): dinheiro que entra na casa sem ser aporte de um morador.
- **Repasses de terceiros** (card na aba A Casa): dinheiro de quem não mora na casa para pagar uma compra no cartão (ex.: o Pix das marmitas). Fica guardado numa caixinha até a fatura ser paga, não vira aporte de ninguém e não entra no Caixa do ciclo.
- Uma entrada lançada por engano pode ser desfeita no menu da própria entrada.

## Lançar despesa
Uma despesa da casa registra o que foi gasto, quem pagou e como o valor se divide entre os moradores. Ela entra no ciclo e é acertada no fechamento.

- Botão + › Despesa compartilhada (Lançar Gasto da Casa): nome, valor, categoria, divisão e forma de pagamento.
- **Categoria com dono**: a despesa vai 100% para o dono da categoria e sobrepõe o rateio.
- **Desmembrar sub-itens (boleto composto)**: uma conta com várias partes, cada uma com responsável ou categoria (ex.: condomínio com água, gás e fundo de obras).
- **Item pessoal** numa compra da casa: é cobrado de quem ficou com ele no fechamento.
- **Pagar com mais de um meio**: uma nota paga em parte no VA e o resto no cartão, por exemplo. Cada parte segue a regra do próprio meio.
- **Converter moeda estrangeira**: USD, EUR, GBP e outras.
- **Vincular a Projeto / Viagem**: a despesa sai do Caixa da Casa e vai para o acerto do projeto.
- **Comprovante**: anexar a foto da nota ou do comprovante é recurso Premium. Fica guardado durante o ciclo e 30 dias depois. Fotos grandes são reduzidas antes de subir (lado maior com 1.600 pixels, em JPEG), o que mantém valor, data e CNPJ legíveis; PDF e WebP vão como estão. Arquivo de até 10 MB.
- Meus padrões de lançamento (Ajustes › Conta e segurança): o gasto novo já abre com as suas escolhas. Vale só para você.

## Quem pagou
- **Meio da Casa** (conta da casa, Pix da casa): despesa conjunta, sai do Caixa.
- **Meio de um morador** (conta ou cartão pessoal): o valor inteiro volta para ele no acerto do ciclo (Super Pix). Boleto da casa pago da conta pessoal de um morador conta como aporte dele e não sai do Caixa duas vezes; no Fôlego ele aparece em "Pago direto pelos moradores (fora do Caixa)".
- **Lançar como Empréstimo**: compra no cartão de um morador que é de outra pessoa vira empréstimo (aba Pessoal) em vez de despesa da casa.
- **Saldo próprio** (como o vale-alimentação): a despesa conta na casa, mas não entra no rateio nem no Caixa.

## Contas recorrentes e a pagar
Contas que se repetem todo mês, como aluguel, internet e luz, são lançadas uma vez e o app gera as próximas sozinho.

- Ative **Repetir todo mês (Recorrente)** ao lançar, ou use Ajustes › Pagamentos e contas › Assinaturas & Contas Fixas.
- Assinatura fixa (aluguel, internet) tem valor fixo. Conta de consumo (luz, água, gás) nasce com valor estimado e você confirma o valor real quando chega.
- As contas recorrentes são geradas sozinhas alguns meses à frente.
- Conta a pagar pode guardar o código do boleto: no item, use **Copiar código do boleto**. Para marcar como paga, use Confirmar Pagamento; Reverter p/ Pendente desfaz.

## Busca e extrato
Na aba A Casa há busca nos lançamentos e nas entradas e o Extrato & Transações com filtros avançados. No computador, Ctrl + F abre a busca.

# Divisão das despesas (rateio)

Fica em Ajustes › Divisão das despesas › Modelos de Rateio. Só o dono ou um administrador muda (a casa pode liberar para outros em Permissões).

## Os três modelos
O modelo de rateio diz quanto de cada despesa da casa fica com cada morador. A casa usa um modelo por vez, e uma despesa pode ter outra divisão na hora de lançar.

- **Porcentagem personalizada**: cada morador tem um percentual (ex.: 60% / 40%). Há atalhos para dividir igualmente, 50/50, 60/40 e 70/30. Cada despesa é dividida por esses percentuais.
  - **Divisão proporcional à renda**: em Renda e divisão, cada um informa a renda mensal e o app calcula o percentual. Quem vê a renda é escolha da casa: todos, só administradores ou cada um só a sua (padrão). Enquanto alguém não informar a renda, vale o rateio atual.
- **Aportes fixos (balde comum)**: cada morador aporta um valor fixo por ciclo. Se os gastos forem menores que o balde, a sobra fica no Caixa ou numa caixinha. Se passarem, quem fecha o ciclo escolhe como cobrir o excedente (usar uma caixinha ou dividir).
- **Por categoria de gasto**: categorias com dono (ex.: Carro) vão 100% para ele; o resto é dividido igualmente.

## Categorias
- Ajustes › Divisão das despesas › Categorias de Gastos. Cada categoria pode ter **dono** (100% dele, sobrepõe o modelo) e uma **divisão padrão** própria (compartilhado, 100% de um morador ou percentuais próprios). Quem lança ainda pode escolher outra divisão na hora.
- Não dá para excluir a única categoria da casa. Apagar uma categoria com despesas pede para mover as despesas para outra.
- **Alertas de orçamento**: percentuais da média dos ciclos anteriores (ex.: 80, 100). Abaixo de 100 avisa ao chegar; de 100 em diante, ao passar.

## Mudar a divisão numa despesa só
Ao lançar, escolha outra divisão (pela divisão da casa, percentuais, valores ou um responsável). Se os valores não somarem o total da despesa (o valor mudou ou alguém saiu da casa), eles valem como proporção. Depois que a despesa entra num fechamento, a divisão dela não muda mais. Compra parcelada aceita percentual ou responsável, não valores fixos.

## Pagamento cruzado
Se uma despesa é de um morador (pela categoria ou pela divisão) mas outro pagou do próprio bolso, o app registra e acerta a diferença no fechamento, sem precisar de empréstimo.

# Fôlego

O Fôlego, no topo da aba A Casa, mostra quanto a casa ainda tem para o resto do ciclo: o saldo livre do Caixa depois de reservar o que ainda vence no ciclo.

## Como ler
- **Saldo livre**: aportes e entradas do ciclo menos as despesas pagas e as contas que ainda vencem no ciclo.
- **Barra de comprometimento**: quanto do dinheiro do ciclo já está gasto ou reservado. Passa para atenção e depois para crítico conforme os limites da casa (padrão 65% e 85%).
- **Selo**: confortável, atenção (Fôlego abaixo de 15% dos aportes do ciclo, por padrão) ou crítico (no limite ou negativo). "Déficit no ciclo" quer dizer que os gastos passaram do que entrou e é preciso um novo aporte.
- **Gasto diário confortável**: quanto dá para gastar por dia até o fim do ciclo.
- Os limites ficam em Ajustes › Divisão das despesas › Fôlego e Ciclo. Só administradores mudam.

## Casos que confundem
- **Boleto da casa pago do bolso de um morador**: não sai do Caixa. Aparece na linha "Pago direto pelos moradores (fora do Caixa)" e conta como aporte dele no fechamento.
- **Caixinhas** não entram no Fôlego: o dinheiro guardado nelas está separado.
- **Ciclo passado ou futuro**: ao navegar pelas setas, o selo mostra a situação do ciclo ("Fechado" ou "Em aberto") em vez da saúde do caixa. Use "Voltar ao ciclo atual".
- **Primeiro ciclo da casa**: aparece um aviso; o saldo inicial informado vale como sobra.
- **Saldo diferente do banco**: use "Conciliar saldo com o banco" no card do Fôlego para lançar um ajuste.

# Fechamento do ciclo (Super Pix)

Fica em A Casa › Fechamento do Ciclo (também no botão +). No fim do ciclo, o app cruza o Caixa da Casa, as despesas pagas do bolso, as compras no cartão de cada um e as parcelas de empréstimos entre moradores e mostra **um único Pix por pessoa**: o Super Pix.

## O que a tela mostra
- **Resumo do Caixa da Casa**: aportes realizados, despesas da casa no ciclo, contas pagas do bolso (contam como aporte), empréstimos pagos pelo Caixa, acordos com o Lar recebidos, entradas de fora, sobra do ciclo anterior e o saldo final (sobra ou déficit).
- **Compensação de empréstimos**: as parcelas entre moradores que vencem no ciclo.
- **O Veredito (Super Pix)**: quem paga quanto para quem, com a chave Pix e o "Pix copia e cola". Quem pagou pode tocar em **Já mandei o Pix** para avisar os outros.
- **Auditar memória de cálculo**: a conta detalhada de cada morador.
- **Quem saiu da casa** aparece enquanto tiver algo a acertar no ciclo: conta paga do bolso, parcela de empréstimo ou despesa de antes da saída dividida com ele. O resto é dividido só entre quem mora na casa.
- Se todos os saldos estiverem zerados, nenhuma transferência é necessária.

## Antes de fechar
- **Faturas de cartão e contas sem pagamento registrado** pesam no ciclo. Para cada uma, escolha: dar baixa como paga pelo Caixa da Casa, deixar pendente para o próximo fechamento ou levar para o próximo ciclo. Também dá para dizer com que meio cada uma foi paga: o da casa sai do Caixa; o de um morador conta para ele.
- **Sobra do Caixa**: deixar no Caixa como folga do próximo ciclo, guardar numa caixinha (recomendado) ou devolver aos moradores, na proporção do aporte.
- **Excedente** (gastos acima do balde): usar a reserva de uma caixinha ou dividir o que falta entre os moradores.
- **Lembrar como padrão da casa** faz os próximos fechamentos já abrirem com essas escolhas. Os padrões ficam em Ajustes › Divisão das despesas › Padrões do fechamento.

## Confirmar
- Só o dono ou um administrador fecha o ciclo (a casa pode liberar em Permissões). O app pede para confirmar a identidade.
- Fechar precisa de internet: o app confere os valores no servidor na hora e não usa a cópia guardada no aparelho.
- A confirmação grava tudo de uma vez e marca as parcelas e faturas do ciclo como pagas. Empréstimos com o Caixa da Casa só ficam quitados aqui.
- **Pagamento parcial** (Pagar Parcial): o morador paga agora só parte do Super Pix e o restante vira um **Acordo com o Lar**, uma dívida com o Caixa da Casa que aparece na aba Pessoal e é paga depois. Com pagamento parcial ao Caixa, a sobra não pode ser devolvida aos moradores: guarde numa caixinha ou deixe no Caixa.

## Reabrir
- **Reabrir o ciclo** volta a aceitar lançamentos naquele ciclo. O que já foi acertado no fechamento anterior continua valendo.
- Despesa de ciclo fechado não pode ser excluída nem ter valor, pagador ou divisão alterados. Título e observações podem.
- Precisa de permissão (dono, admin ou quem a casa liberou).
- Importar ou lançar algo num ciclo fechado: reabra o ciclo no Fechamento ou lance no ciclo atual como ajuste.

## Dúvidas comuns
- "Por que o valor do meu Pix mudou?" Algo foi lançado, editado ou importado depois. A memória de cálculo mostra cada parcela da conta.
- "Por que um empréstimo não entrou?" Ele pode estar esperando o aceite de quem deve, a aprovação de um administrador (valor acima do limite), estar fora do fechamento ou ter parcela que não vence neste ciclo.
- Despesas de projetos e viagens não entram no fechamento da casa: cada projeto tem o próprio acerto.

# Empréstimos entre moradores

Ficam na aba **Pessoal**, com o saldo pessoal líquido (o que eu devo e o que me devem). Para criar: botão + › Empréstimo.

## Criar
Um empréstimo registra dinheiro que um morador deve a outro, com ou sem parcelas, e diz se ele é cobrado no fechamento do ciclo ou pago à parte.

- Escolha quem emprestou (credor) e quem tomou (devedor); não podem ser a mesma pessoa. "Inverter Credor e Devedor" troca os dois.
- **Com parcelas**: valor total, número de parcelas e vencimento da 1ª parcela.
- **Cobrar no Fechamento do Ciclo**: cada parcela entra no fechamento do ciclo em que vence. Dá para antecipar quando quiser.
- **Fora do Fechamento do Ciclo**: as datas são só lembrete e o pagamento é sempre manual.
- **Sem prazo**: sem parcelas e sem vencimento; o devedor abate o que puder, quando puder. Não entra no fechamento e nunca fica "vencido".
- **Empréstimo iniciado no passado**: dá para cadastrar um contrato com parcelas já quitadas antes de usar o Omni Lar.
- Uma compra no cartão de um morador feita para outra pessoa pode ser lançada como empréstimo (também parcelada).

## Aceite e aprovação
- **Aceite de quem deve**: um empréstimo lançado por outra pessoa fica fora do fechamento e não recebe pagamentos até o devedor aceitar. Um pagamento feito pelo próprio devedor vale como aceite. Quem criou a casa pode desligar isso em Ajustes › Divisão das despesas (Pedir aceite de quem deve); desligado, todo empréstimo já nasce aceito.
- **Aprovação por valor**: acima do limite da casa, o empréstimo só entra no fechamento depois que um administrador aprova. O limite fica em Ajustes › Divisão das despesas.

## Pagar
- **Pagar ou abater parcela** e **Antecipar ou abater valor** registram dinheiro novo recebido. Não use para um valor que já entrou como aporte, senão ele conta duas vezes.
- **Baixar empréstimos do ciclo** (tela Pessoal): baixa de uma vez as parcelas do ciclo, com origem **Pix à parte** ou **Já veio no aporte**. "Já veio no aporte" vale só para empréstimos com o Caixa, até o que cada um pagou acima da meta (aporte e contas da casa pagas do bolso). Se a meta subir até o fechamento, a diferença vira aporte a pagar.
- **Estornar um pagamento lançado errado**: no histórico de pagamentos do empréstimo. A parcela volta a ficar em aberto e entra de novo no fechamento; o registro fica no histórico, marcado como estornado.

## Mudar o combinado
- **Renegociar** (Propor Novo Parcelamento): define um novo número de parcelas para o saldo; as parcelas antigas não pagas são substituídas.
- **Perdoar restante da dívida**: só o credor. Pede confirmação de identidade.
- Excluir um empréstimo é controlado: com pagamentos registrados, prefira estornar ou perdoar.

## Empréstimos com o Caixa da Casa
- A casa pode emprestar dinheiro do Caixa ou de uma caixinha a um morador (Emprestar do Caixa da Casa, permissão de administrador por padrão). O que for pago volta ao Caixa nos fechamentos, ou para a caixinha de onde saiu.
- Compra pessoal no cartão da casa também vira dívida com o Caixa e é cobrada no fechamento.
- Empréstimos com o Caixa só ficam quitados quando o fechamento é confirmado (ou pela baixa do ciclo).

# Caixinhas e metas

Atalho **Caixinhas** na aba A Casa (Caixinhas & Metas da Casa). É dinheiro protegido e separado para reservas e metas. Não entra no Fôlego do mês.

- **Nova caixinha**: nome, meta em dinheiro (opcional) e prazo (opcional). Com meta e prazo, o app sugere quanto guardar por mês.
- **Meta mensal na cota**: ligada, a meta mensal da caixinha entra no planejamento de aportes (aumenta o que cada um aporta). Desligada, a caixinha não muda a cota. Ajustar a cota é permissão de administrador por padrão.
- **Depositar**: escolha de onde vem o dinheiro (do Caixa do ciclo ou dinheiro novo de um morador) e quem está guardando.
- **Resgatar**: o valor sai da caixinha. Pode reforçar o Caixa do ciclo ou sair sem entrar no Caixa. A regra geral para resgates fica em Ajustes › Divisão das despesas.
- **Transferir** entre caixinhas, com motivo.
- **Histórico de entradas e saídas** em cada caixinha.
- Para excluir uma caixinha, resgate ou transfira o saldo antes.
- No fechamento, a sobra pode ir para uma caixinha, e uma caixinha pode cobrir o excedente do ciclo.
- Repasses de terceiros (dinheiro de quem não mora na casa para uma fatura) ficam guardados numa caixinha até a fatura ser paga.

# Cartões, faturas e importação

## Cartões e formas de pagamento
As formas de pagamento dizem de onde saiu o dinheiro de cada despesa: cartão, vale, Pix, conta ou dinheiro. É por elas que o app sabe se a despesa sai do Caixa da Casa ou do bolso de um morador, e em que fatura entra.

- Ajustes › Pagamentos e contas › Cartões e Formas de Pagamento › Cadastrar Cartão ou VR. Tipos: cartão de crédito, vale-refeição (VR), vale-alimentação (VA), Pix / débito em conta, conta corrente / Caixa da Casa, dinheiro e outro.
- Cada forma tem dono: a Casa (compartilhado) ou um morador. O cartão precisa do dia de fechamento e do dia de vencimento da fatura para o app saber em que ciclo cada compra conta.
- **Quem costuma pagar a fatura** é só uma sugestão: ao registrar o pagamento você escolhe.
- Não dá para excluir a única forma de pagamento da casa. Excluir uma forma mantém as despesas antigas ligadas a ela.

## Compras no cartão e fatura
- Compra no cartão entra na fatura do cartão, no ciclo em que a fatura vence. Quem paga é definido no pagamento da fatura: o titular ou o Caixa da Casa.
- **Registrar pagamento da fatura**: no menu do cartão em Ajustes › Pagamentos e contas. Fatura sem pagamento registrado aparece no Fechamento para você decidir.
- **Compra parcelada**: uma parcela em cada fatura. Compra parcelada nova da Casa já deixa as próximas parcelas como contas pendentes, e a importação da fatura só confirma.

## Importar fatura ou extrato
A importação lê a fatura do cartão ou o extrato da conta, compara com o que já foi lançado e deixa você decidir o destino de cada linha antes de gravar.

- Onde: card **Importar fatura ou extrato** na aba A Casa, ou no menu de cada cartão e conta em Ajustes › Pagamentos e contas. No computador, dá para arrastar o arquivo para a tela.
- Escolha primeiro o cartão ou a conta de origem. Sem cartão ou conta cadastrados, cadastre em Ajustes › Pagamentos e contas.
- Formatos: **OFX e CSV** são lidos direto. **PDF e foto** são lidos por IA (precisam da permissão de IA e contam na cota diária); confira as linhas antes de confirmar. Quando a fatura mostra só dia e mês, o ano vem do vencimento: compra de dezembro em fatura de janeiro fica no ano anterior. CSV com colunas desconhecidas: o app pergunta o que é cada coluna.
- Nada é gravado antes de você revisar. Cada linha pode ser da Casa, de um morador (vira empréstimo ou acerto) ou pessoal, e uma linha pode ser **dividida** em partes com destinos diferentes.
- O app **concilia** com o que já foi lançado (mesma data e valor, com tolerâncias) e **aprende regras**: o que você decidiu para cada estabelecimento daquele cartão ou conta já vem assim na próxima importação. As tolerâncias ficam em Ajustes › Pagamentos e contas.
- **Prévia e fatura fechada contam uma vez só**: dá para importar a prévia durante o mês e depois a fatura fechada; as linhas que já vieram aparecem como "Já veio em uma importação anterior" e não são lançadas de novo. Confira as que sobrarem: podem ser a mesma compra com valor lido diferente.
- **Conferir a fatura fechada com a prévia**: depois de importar a fatura fechada de uma fatura que já tinha prévia, aparece o aviso com o botão **Conferir com a prévia**. Também dá para abrir pelo botão **Conferir** em Importações anteriores, na importação mais recente da fatura. A conferência mostra as compras **lançadas duas vezes** (mesma data e valor), as de **valor lido diferente** (vale o da fatura fechada) e as que estão **só na prévia** (podem ter ido para a próxima fatura). Isso inclui as compras que viraram empréstimo.
- **Tirar** (uma compra ou todas) exclui a despesa da prévia ou desconta o valor do empréstimo, que é cancelado se não sobrar nada. A fatura fechada não muda. Não sai daqui: despesa já acertada num fechamento, compra de ciclo fechado, empréstimo que já teve pagamento ou foi parcelado ou renegociado. Ajuste esses à mão.
- Fatura fechada importada antes de 19/12/2026: a conferência só deixa tirar as compras lançadas duas vezes.
- **Estorno ou crédito** na fatura abate de uma compra do mesmo cartão. **Pagamento de fatura** no extrato e **entrada na conta** não são despesas novas.
- Linha de um ciclo já fechado: reabra o ciclo no Fechamento e importe de novo, ou lance no ciclo atual como ajuste.
- **Desfazer importação**: dá para desfazer uma importação gravada. Correções feitas em despesas que já existiam continuam como estão.
- Botão "Sugerir nome e categoria com IA" para linhas sem categoria.

# Captura de notas e boletos, Assistente e IA

## Escanear
Botão + › Digitalizar com IA (Escanear Nota). O visor lê o QR Code da nota fiscal e o código de barras do boleto. Também aceita foto e PDF. **Sempre há uma tela de revisão antes de gravar.**
- **Nota fiscal (NFC-e)**: o app consulta a nota na Sefaz pelo QR Code. A nota pode levar alguns minutos para aparecer depois da compra. Em estados onde a Sefaz não libera a consulta automática (por exemplo SC) ou quando ela não responde, o app pede uma foto do cupom para a IA ler.
- **Boleto**: código de barras ou linha digitável, conferidos pelo dígito. Código que não confere pede para escanear ou digitar de novo. Código sem vencimento pede a data impressa. O boleto fica em "A Vencer" até ser pago.
- **Foto ou PDF**: antes da IA, o próprio aparelho procura o código do boleto (código de barras na foto, linha digitável no PDF). Achou e o código confere, o boleto sai completo sem IA e sem internet. O resto (cupom, nota sem QR, demonstrativo) é lido pela IA (Gemini).
- **Sem internet ou servidor fora do ar**: aparece "Sem internet" com **Ler quando voltar**. A foto fica guardada no aparelho, mesmo se fechar o app, e é lida sozinha quando a conexão volta; um aviso chega quando a leitura fica pronta. Dá para **Preencher à mão** na hora: a leitura chega depois e completa só os campos vazios.
- Nota pelo QR em layout padrão da Sefaz não usa IA nem pede a permissão dela; só a Sefaz com formato diferente pede a permissão.
- Itens da nota podem ser da casa ou pessoais (cobrados de quem ficou com eles).

## Assistente IA
- Botão + › Assistente IA. Responde perguntas sobre a casa ("Quanto sobrou no Caixa?", "Quem deve para quem?", "O que falta na lista de compras?") e propõe ações como lançar despesa ou adicionar item na lista. **A proposta só grava depois que você confirma.**
- Comandos diretos com um valor ("gastei 45 na farmácia no Nubank", "aporte de 500 via Pix", "adicionar leite na lista", "dá para comprar uma TV de 1.500?") são entendidos pelo próprio app, sem IA, e funcionam sem internet.
- Sem internet, com a IA no limite ou pausada, o Assistente responde com o **entendimento simples do app** e avisa no começo da resposta. Ele entende perguntas sobre Caixa, empréstimos, lista de compras e agenda, e os comandos de despesa, aporte e item da lista. Frases com dois valores ou perguntas abertas precisam da IA.
- Para ditar, use a tecla de microfone do teclado (Win + H no computador).

## Permissão e privacidade
- A leitura por IA precisa da permissão do usuário, pedida antes da primeira leitura. Ela pode ser retirada em Ajustes › Aplicativo › Assistente IA. Sem a permissão, nada é enviado à IA: o Assistente usa só o entendimento do próprio app e o resto é manual.
- Fotos e arquivos vão para a IA do Google (Gemini) e não ficam guardados por ela. CPF, cartão e conta são mascarados nos textos.

## Limites de uso
- Leituras de IA com a chave do app (escâner, importação por PDF ou foto e Assistente) têm cota diária **por casa**: 10 por dia no Free e 100 no Premium. Passou do limite, a mensagem "Limite de leituras de hoje" aparece: lance à mão ou espere o dia seguinte (a cota renova à meia-noite de Brasília). Leitura que falha não gasta a cota. No Assistente, o entendimento simples do app continua respondendo.
- **Chave própria (BYOK)**: em Ajustes › Aplicativo › Assistente IA › Chave de IA & Modelo, dá para cadastrar uma chave do Google AI Studio (gratuita em aistudio.google.com) e usar sem o limite do app. "Testar Conexão da Chave" confere. Remover a chave volta para a cota padrão. O modelo escolhido ali só vale com a chave própria: com a chave do app, quem decide o modelo é a administração do Omni Lar.
- "A IA está ocupada" é temporário: tente de novo em instantes.

## Quando a IA está pausada
A administração do Omni Lar pode pausar a IA, no geral ou só um recurso, e ela também para sozinha se o limite de gasto do app for atingido (volta no dia ou no mês seguinte). Nada se perde e cada tela mostra o caminho sem IA:
- **Escanear foto ou PDF**: aparece "Leitura por IA pausada" e a foto fica guardada para **Preencher à mão**. QR Code da nota e código de barras do boleto continuam funcionando, porque não usam IA (só a nota que a Sefaz não entrega depende dela).
- **Importar fatura ou extrato**: PDF e foto ficam indisponíveis; **OFX e CSV continuam**.
- **Assistente**: responde só com o entendimento do próprio app (perguntas e comandos básicos) e avisa que a IA está pausada.
- **Com chave própria (BYOK)**: escâner, importação, NFC-e e Assistente seguem funcionando, a menos que a administração tenha bloqueado também a chave própria. No limite de gasto, a chave própria sempre funciona.

# Viagens e projetos compartilhados

Atalho **Viagens e Projetos** na aba A Casa. Para viagens, reformas, compra de imóvel, eventos ou investimentos com rateio próprio, separado do Caixa da Casa.

- **Novo Projeto / Viagem**: nome, tipo, período previsto (opcional), descrição e, se quiser, uma caixinha ou reserva vinculada.
- **Participantes**: moradores da casa e também **convidados de fora da casa** (com WhatsApp e chave Pix opcionais). Cada um tem um percentual; as despesas do projeto são divididas por esses percentuais. Mudar os participantes refaz o acerto.
- **Despesas**: lance pelo próprio projeto (Nova Despesa) ou, ao lançar um gasto, use "Vincular a Projeto / Viagem". Despesa de projeto não entra no fechamento da casa.
- **Acerto do projeto**: balanço por participante e transferências mínimas (Super Pix do projeto). Dá para copiar o resumo do rateio, mandar a cobrança pelo WhatsApp e exportar o relatório em PDF ou planilha CSV.
- **Marcar como Concluído** e reabrir depois.
- Limite: no Free, 1 projeto ativo por vez; no Premium, sem limite.

# Agenda, tarefas e lista de compras

Agenda de eventos, tarefas com responsável e listas de compras coletivas. Tudo é compartilhado com a casa e atualizado na hora para todos.

## Agenda
- Aba **Agenda**: eventos da casa com data, hora, local, participantes e respostas (vou / não vou).
- Evento "Casa": todos os moradores veem.
- **Repetição** (diária, semanal, mensal...) com "repetir até". Ao editar um evento repetido, escolha se vale só para este, para este e os próximos ou para todos.
- Tarefas com data aparecem na agenda.

## Tarefas
- Atalho Tarefas na aba A Casa. Título, detalhes, responsável, data e repetição.
- **Rodízio**: marque 2 ou mais moradores para revezar; ao concluir, a próxima vai para o seguinte da ordem.
- Tarefa pode ter custo estimado. As concluídas dos últimos 15 dias ficam visíveis, com opção de ver o histórico completo.

## Lista de compras
- Aba **Compras**: listas coletivas, com quantidade e unidade. Marque os itens ao comprar.
- **Finalizar Compra da Casa**: lança o gasto no Caixa da Casa com o valor total e calcula o ressarcimento dos itens pessoais (de quem são os itens pessoais). Ou escolha "Apenas dar baixa na lista", que arquiva os itens sem lançar despesa (por exemplo, quando a nota já foi escaneada).
- Cada lista pode ter categoria e divisão padrão (Ajustes › Casa › Compras de mercado por lista).
- É preciso ter uma forma de pagamento cadastrada para lançar a compra.

## Sem internet
Marcar e excluir itens e tarefas entra na fila e é enviado quando a conexão volta.

# Relatórios

Aba **Relatórios**: mostra como o ciclo está indo e o que ainda vem pela frente, com setas para trocar de ciclo.

- **Prévia do fechamento**: como o fechamento ficaria se o ciclo fechasse hoje, incluindo faturas e contas em aberto pela escolha padrão do fechamento.
- **Calendário de pagamentos**: o que vence até o fim do ciclo (contas, faturas e parcelas de empréstimo).
- **Próximos ciclos**: previsão de contas recorrentes e parcelas já conhecidas.
- **Saldo do Caixa por dia** e **evolução dos últimos ciclos** por categoria.
- **Aportes realizados por membro**.
- **Exportar relatório do ciclo** em CSV e PDF. O PDF de prestação de contas pode ser compartilhado (ou é baixado, quando o aparelho ou navegador não compartilha arquivos). A exportação não é limitada no Free.
- Fechamento antigo, gravado antes do detalhe por morador, mostra os valores só no Fechamento.

# Notificações

- O **sino** no topo mostra todos os avisos da casa, com "Marcar todas como lidas". Tocar num aviso abre a tela certa.
- Ajustes › Aplicativo › Notificações:
  - **Ativar notificações** neste aparelho (push). Os avisos sempre ficam no sino; ativando, chegam também no aparelho com o app fechado.
  - **Avisos por grupo**: contas a vencer e atrasadas, faturas do cartão, ciclo e aportes, parcelas de empréstimo, tarefas e alertas de orçamento. Avisos essenciais (contas vencendo, fechamento, empréstimos, convites e casa arquivada) continuam chegando mesmo com o grupo desligado.
  - **Horário silencioso** e **esconder valores no celular** (o aviso no celular não mostra quantias; o sino mostra tudo).
  - **Resumo semanal**: domingo às 18h, com os gastos da semana e as contas que vencem na próxima.
- Horário dos lembretes do dia: Ajustes › Conta e segurança (lembretes). Valem só para você, no fuso da casa.
- Onde o push funciona: Android, navegador e iPhone com o Omni Lar instalado na Tela de Início (iOS 16.4 ou mais novo). No modo demonstração as notificações ficam só no sino.
- **Bloqueou sem querer?**
  - Android: Configurações do Android › Apps › Omni Lar › Notificações.
  - iPhone: Ajustes do iPhone › Notificações › Omni Lar › Permitir Notificações.
  - Navegador: toque no cadeado ao lado do endereço do site, em Notificações escolha Permitir e recarregue a página.

# Conta, planos e privacidade

## Cadastro e acesso
- Cadastro com e-mail e senha, confirmado por um código de 6 dígitos enviado por e-mail. Não chegou? Use "Usar outro e-mail ou reenviar" e olhe o spam.
- **Contas novas passam por aprovação** da administração do Omni Lar antes de usar o app. Enquanto isso, aparece a tela de conta em análise.
- **Esqueci minha senha** na tela de login.
- Ajustes › Conta e segurança: trocar e-mail de acesso e senha (para trocar a senha é preciso a atual; esqueceu, saia e use "Esqueci minha senha"), meus padrões de lançamento, lembretes, baixar meus dados e excluir a conta.

## Planos Free e Premium
O plano define os limites da conta: leituras de IA por dia, quantas casas, moradores e projetos e se dá para anexar comprovante. Aparece no fim da tela de Ajustes ("Seu plano"). Na casa vale o plano de quem é o dono dela.

| Recurso | Free | Premium |
|---|---|---|
| Leituras de IA por dia, por casa (escâner, importação por PDF/foto, Assistente) | 10 | 100 |
| Usar a própria chave de IA (sem limite) | Sim | Sim |
| Casas que a conta pode criar | 1 | 3 |
| Moradores por casa | 4 | 20 |
| Projetos ativos | 1 | Sem limite |
| Anexar comprovante às despesas | Não | Sim |
| Importação OFX/CSV, relatórios e PDF, fechamento, empréstimos, rotina | Sim | Sim |

- O essencial para dividir as contas da casa nunca é cortado no Free. Voltar para o Free não apaga nada: o que passou do limite continua visível, só não dá para criar mais.
- O Premium é liberado pela administração do Omni Lar, com ou sem validade. Para pedir, abra um chamado em Ajuda e feedback. O app avisa 7 dias antes de o Premium vencer.

## Privacidade
- **Termos de uso** e **Política de privacidade** ficam em Ajustes › Conta e segurança e na tela de login. Quando uma versão nova sai, o app pede um novo aceite.
- **Baixar meus dados**: um arquivo com os dados da conta e o que você lançou ou de que participa nas casas, incluindo chamados de suporte.
- **Excluir a conta**: apaga nome, e-mail, telefone e chave Pix. O que você lançou continua no histórico dos outros moradores como "Ex-morador". O app mostra o que muda antes de confirmar, e não dá para desfazer. Conta que entra só pelo Google: peça a exclusão pelo suporte.
- No site, o app só usa armazenamento necessário para funcionar (aviso de armazenamento no navegador).
- A renda informada para a divisão proporcional é privada por padrão: só o percentual aparece.

# Instalação, atualização e uso sem internet

## Android
- Baixe o APK pelo botão de download do site (omnilar.web.app) ou em Ajustes › Aplicativo › Versão do Aplicativo › Baixar App para Android (.apk). O Android pode pedir para permitir a instalação desse arquivo.
- O app não está na Google Play e **não se atualiza sozinho**: para atualizar, baixe e instale o APK novo por cima. Os dados ficam na nuvem, nada se perde.

## iPhone
- Não há app na App Store. Abra omnilar.web.app no **Safari**, toque em Compartilhar e depois em "Adicionar à Tela de Início". O Omni Lar passa a abrir como um app.
- As notificações no iPhone só funcionam com o app instalado assim (iOS 16.4 ou mais novo).

## Computador
Use pelo navegador em omnilar.web.app. Atalhos: Ctrl + F para buscar, arrastar arquivo para importar.

## Aparência
Ajustes › Aplicativo › Aparência & Tema: sistema, claro ou escuro. A troca de tema fica só aí; o cabeçalho das telas não tem mais o botão de sol/lua.

## Sem internet
- O app abre com a última cópia salva no aparelho (cifrada).
- Lançamentos simples, marcar e excluir itens de compras e tarefas entram numa fila e são enviados quando a conexão volta.
- Escanear: boleto pelo visor, pela foto (código de barras) ou PDF com linha digitável funciona sem internet. Foto de cupom fica guardada e é lida pela IA quando a conexão volta.
- Assistente: responde com o entendimento simples do app (Caixa, empréstimos, lista, agenda e comandos de despesa, aporte e item da lista).
- Se aparecer "Não foi possível abrir o Omni Lar agora", confira a internet e toque em Tentar de novo.
- Editar lançamentos, fechar o ciclo e importar precisam de internet.

# Ajuda e feedback (suporte)

## Central de ajuda
- Ajustes › **Central de ajuda** (também no topo de Ajuda e feedback e na busca dos Ajustes). Na web, o endereço omnilar.web.app/ajuda abre sem login.
- Mostra todos os temas desta ajuda, as perguntas frequentes e uma busca que ignora acentos. Toque num tema para ler inteiro.
- **Ícone ? nas telas**: as telas e blocos principais (Fôlego, Fechamento, Importar fatura, Empréstimos, Caixinhas, Projetos, Relatórios, rateio, cartões, plano e outros) têm um ícone **?** discreto. Ele mostra em poucas linhas o que aquela parte faz e tem o atalho para o tema completo aqui na Central.
- **Pergunte à IA**: escreva a dúvida. Primeiro a Central procura sozinha nos temas, sem IA: se a pergunta for parecida com uma pergunta frequente, a resposta dela aparece na hora ("Achei nos temas da Central"), junto com os temas que falam do assunto. Se isso não resolver, toque em **Não resolveu? Perguntar à IA**.
- Quando os temas não respondem com segurança, a pergunta vai direto para a IA, que responde usando só esses temas. Embaixo da resposta aparece "Com base em:" com os temas usados; toque para abrir. Perguntar pede login; a permissão de IA só é pedida quando a pergunta vai para a IA.
- Se a IA não tiver certeza, ou se a resposta depender dos dados da sua casa, aparece **Perguntar à equipe**: abre um chamado de dúvida com a sua pergunta já escrita. Esse chamado vai direto para a equipe, sem outra resposta automática.
- A pergunta não abre chamado sozinha e não fica guardada (perguntas repetidas podem ter a mesma resposta de outra pessoa, guardada por alguns dias sem o texto da pergunta). Limite: 10 perguntas à IA por dia por pessoa (a administração pode mudar); as respostas achadas nos temas não contam. Na demonstração a pergunta não vai para a IA.
- Com a IA pausada pela administração (ou no limite de gasto do app), o cartão mostra **Fale com a equipe** no lugar da pergunta: a busca e os temas continuam iguais, e a dúvida vira um chamado. A resposta automática e a sugestão de tipo no chamado também param; a equipe responde normalmente.

## Chamados
- Ajustes › **Ajuda e feedback**. Atalhos para relatar problema, sugerir melhoria, pedir funcionalidade e tirar dúvida.
- Novo chamado: mensagem com várias linhas, título opcional e até 3 prints de tela. Em problema, a chave "Enviar registros técnicos" manda os registros dos últimos 30 minutos do aparelho, limpos de dados pessoais (sem e-mail, CPF, cartão, valores ou senhas). Dá para ver a prévia antes.
- Na conversa dá para anexar print, mandar os registros depois (menu) e fechar ou reabrir o chamado. Mensagem nova reabre um chamado fechado.
- A equipe responde pela conversa, e chega um aviso no sino e no celular.
- **Resposta automática**: em dúvidas, uma IA pode responder na hora, sempre identificada como automática. Ela só responde a primeira mensagem e só se você deu a permissão de IA. Se não resolver, responda na conversa que a equipe continua. A IA nunca pede senha, código ou dados bancários.
- Limites: 10 chamados por dia e 60 mensagens por hora por pessoa.
- Os registros técnicos e os prints são apagados 90 dias depois de o chamado ser fechado.

# Perguntas frequentes

**Lancei uma despesa errada. Como corrijo?**
Abra a despesa e edite ou exclua. Se o ciclo já foi fechado, é preciso reabrir o ciclo no Fechamento (permissão de dono ou administrador) ou lançar um ajuste no ciclo atual. Toda mudança fica na auditoria.

**Registrei um pagamento de empréstimo errado.**
Estorne pelo histórico de pagamentos do empréstimo (aba Pessoal). A parcela volta a ficar em aberto.

**Por que o meu Fôlego está negativo?**
As despesas e contas do ciclo passaram do que entrou no Caixa. Confira se todos os aportes foram lançados e se algum boleto pago do bolso de um morador foi lançado com a forma da casa. Detalhes em Fôlego.

**Importei a prévia da fatura e depois a fatura fechada. Vai duplicar?**
Não. As linhas que já vieram aparecem como "Já veio em uma importação anterior" e não são lançadas de novo. Confira as que sobrarem.

**Por que não consigo fechar o ciclo?**
Só o dono ou um administrador fecha (ou quem a casa liberou em Permissões). O fechamento também precisa de internet.

**Não consigo gerar convite.**
Só o dono ou um administrador gera. No Free, a casa tem até 4 moradores.

**Não consigo anexar comprovante.**
Anexar comprovante é recurso Premium. No Free, a IA ainda lê a foto, só não guarda o arquivo.

**A leitura por IA diz que acabou o limite.**
A cota é por casa e por dia (10 no Free, 100 no Premium). Lance à mão, espere o dia seguinte ou cadastre a sua chave do Google AI Studio em Ajustes › Aplicativo › Assistente IA.

**A nota fiscal não foi encontrada.**
A nota pode demorar alguns minutos para aparecer na Sefaz, e alguns estados não liberam a consulta. Nesse caso, o app pede uma foto do cupom.

**O app no Android está desatualizado.**
Baixe o APK novo no site e instale por cima. Ele não se atualiza sozinho.

**Não recebo notificações.**
Confira Ajustes › Aplicativo › Notificações › Ativar notificações e se o aparelho não bloqueou. No iPhone, o app precisa estar instalado na Tela de Início.

**Saí da casa sem querer.**
Peça um novo código de convite a um administrador da casa. Seu histórico continua lá.

**A casa sumiu da minha lista.**
Quem criou a casa pode tê-la arquivado. Arquivar vale para todos; só quem criou pode desarquivar.

**Como mudo o dia em que o ciclo começa?**
Ajustes › Casa › Ciclo Financeiro. Vale a partir do próximo ciclo.

**Meus dados estão seguros?**
Cada casa só vê os próprios dados. Dados sensíveis são mascarados antes de ir para a IA, e você pode baixar ou excluir os seus dados em Ajustes › Conta e segurança.
`;

/** Como o app funciona por dentro, só para a análise no /admin (Documentacao/ajuda/tecnico). */
export const SUPPORT_TECH_KNOWLEDGE = `
# Arquitetura (para analisar chamados)

- **App**: Flutter (Android em APK e web em omnilar.web.app, instalável no iPhone como PWA). Estado com Bloc/Cubit, rotas com go_router, injeção com get_it. Código por feature em \`lib/features/*\` (admin, assistant, auth, calendar, capture, finance, home, notifications, p2p, projects, reconciliation, reports, routine, settings, settlement, shopping, support).
- **Backend**: um projeto Supabase só (Postgres com RLS, Auth, Realtime, Storage e Edge Functions). Edge Functions: \`assistant\`, \`capture-read\` (foto/PDF por IA), \`nfce-read\` (consulta Sefaz), \`import-read\` (PDF/foto de fatura e sugestão de categoria), \`delete-account\`, \`notify\` (push FCM), \`support-ai\` (sugestão, resposta automática, pergunta da Central de ajuda e análise no admin) e \`support-purge\`. A Central de ajuda (\`/ajuda\`) lê os \`.md\` de \`Documentacao/ajuda/usuario/\` como assets do app; não depende de rede para mostrar os temas.
- **Lido no app, sem servidor**: boleto (linha digitável e código de barras), OFX e CSV.
- **IA**: Gemini, com a chave do app (cota por casa e por dia conforme o plano) ou a chave própria do usuário (BYOK, sem cota). Erros típicos: 429 (cota do dia), 503 (Gemini ocupado), modelo desativado pelo Google (404). Com a chave do app, o modelo é o escolhido no painel /admin › Configurações › Modelo da IA (padrão e, se quiser, um por uso), com a lista lida do Google. Se o modelo der 404, as funções trocam sozinhas por um parecido da lista atual e o painel mostra o aviso "O modelo X saiu do ar". Antes de chamar o Gemini, toda função confere \`ai_runtime_status()\` (migration 0134): interruptor geral, recursos desligados, teto de gasto do dia e do mês (horário de Brasília) e se quem tem chave própria continua. A cota da casa é reservada no banco antes da chamada (\`reserve_ai_usage\`, migration 0136) e devolvida se a leitura falhar. Cada chamada grava tokens de entrada, saída e cache e o custo estimado em US$ (\`ai_usage.cost_usd\`, \`support_ai_usage.cost_usd\`, tabela de preço em \`_shared/ai_pricing.ts\`); \`ai_usage.key_source\` separa a chave do app (\`app\`, entra no gasto) da chave própria (\`own\`). O app lê \`public_ai_status()\` para trocar os botões. Na Central (\`ask\`) e na resposta automática (\`answer\`), a IA recebe só os temas da base que têm a ver com a pergunta (visão geral + até 3 temas por palavras em comum; nenhuma em comum = perguntas frequentes), não a base inteira. Respostas seguras da Central ficam 7 dias em \`support_ai_answer_cache\` (só o hash da pergunta normalizada + versão da base); a repetição volta do cache com \`model = 'cache'\`, custo 0 e sem contar no limite diário.
- **Fechamento**: o cálculo roda no app (\`global_clearing_engine.dart\`) e o banco confere e grava tudo numa transação (\`confirm_cycle_settlement\`). Se os dados mudaram desde o cálculo (\`settlement_data_version\`), o banco recusa e pede revisão. Na releitura antes de gravar, o app não aceita a cópia local (\`OfflineSnapshot.requireServer\`). Ciclo fechado recusa despesa paga, aporte, exclusão e alteração de valor, data, situação, pagador, rateio ou forma de pagamento.
- **Notificações**: o banco grava (\`enqueue_notification\`, gatilhos e \`pg_cron\`); a função \`notify\` só envia o push. Push ainda não foi confirmado chegando num aparelho real.
- **Pagamentos e parcelas**: \`payments\`, \`payment_allocations\` e \`p2p_installments\` só são gravados pelas funções do banco (0136); gravação direta dá erro 42501.
- **Limpeza**: \`support-purge\` roda uma vez por dia e apaga prints vencidos do suporte e comprovantes de casas excluídas.
- **Realtime**: tarefas, compras, despesas, moradores, aportes, empréstimos e parcelas, caixinhas, eventos, notificações e status da conta.
- **Sem internet**: cópia local cifrada para abrir o app e fila offline (\`lib/core/network/\`) para lançamentos simples, marcar e excluir itens e tarefas. Edição, fechamento e importação precisam de rede.
- **Modo demo**: cada fonte de dados tem versão Supabase e versão de demonstração (\`Dynamic*DataSource\`). Na demo nada é salvo, a Sefaz não é consultada e o push não sai.
- **Acesso**: contas novas ficam pendentes até um administrador do app aprovar (\`/conta/em-analise\`). Papéis na casa: dono (\`houses.created_by\`), administrador e morador; permissões configuráveis em \`houses.permissions\`. Acima disso, administradores do app (\`platform_admins\`).
- **Versão**: o build vem de \`BUILD_SHA\` (commit da CI). O APK não se atualiza sozinho, então chamados de Android podem vir de builds antigos: compare o build do chamado com o da \`main\`.

# Regras financeiras por dentro

- **Valores em centavos** inteiros. Status de parcelas, contas e tarefas é derivado, não gravado à mão.
- **Competência das despesas**: compra no cartão conta pelo vencimento ou pagamento da fatura; despesa paga conta pela baixa; pendente atrasada é arrastada para os ciclos seguintes; despesa de projeto fica fora do Caixa e do fechamento da casa; ajuste de conciliação não entra no rateio.
- **Ciclo**: dia de início de 1 a 31 (29 a 31 caem no último dia do mês curto). A troca do dia vale a partir do próximo ciclo e pode criar um ciclo de transição (mínimo configurável de 15 a 30 dias).
- **Rateio**: percentual (cada despesa pelo rateio dela, sub-itens pelo rateio do item, opção por renda) ou aportes fixos (balde). Categoria com dono vai 100% para ele. No balde, o excedente é coberto pela sobra anterior, por caixinha ou por rateio (proporcional ao aporte ou igual); itens pessoais e despesas de responsável único são cobrados por cima do aporte.
- **Ex-morador no fechamento**: entra com percentual 0 se pagou do bolso e não foi reembolsado, se tem parcela cobrada no ciclo, aporte ou rateio que o cita em despesa até o dia da saída (\`departed_members.dart\`). Regra que só cita quem saiu volta ao rateio padrão. Valores fixos que não somam o total valem como proporção.
- **Pago do bolso**: despesa da casa paga com meio de um morador (\`paid_out_of_pocket\`) é reembolsada no fechamento e conta como aporte; não reembolsa de novo o que já entrou num fechamento anterior do mesmo ciclo. No Fôlego fica fora de "Despesas Pagas", na linha "Pago direto pelos moradores".
- **Saldo próprio** (VA marcado como saldo próprio): conta como despesa da casa, mas não entra em rateio, reembolso nem Caixa.
- **Fôlego**: aportes e entradas do ciclo menos despesas pagas e o que ainda vence no ciclo. Limites em \`houses.folego_params\`. Limite conhecido: se o morador aportar o valor cheio e for reembolsado no fechamento, no meio do ciclo o reembolso aparece como dinheiro livre.
- **Sobra**: caixinha, folga para o próximo ciclo ou devolução proporcional ao aporte. Devolução fica bloqueada com pagamento parcial ao Caixa.
- **Empréstimos**: parcelas que vencem no ciclo e as atrasadas entram no Super Pix, se o empréstimo foi aceito (quando a casa pede aceite) e aprovado (acima do limite de valor). Empréstimos com o Caixa só viram pagos ao confirmar o fechamento ou pela baixa do ciclo (\`settle_cycle_loans\`, 0127). "Antecipar ou abater" (\`pay_p2p_loan\`) registra dinheiro novo; usar para valor que já veio no aporte conta duas vezes. Estorno em \`reverse_p2p_payment\` (0128).
- **Acordo com o Lar**: dívida de um morador com o Caixa. Parcelas cobradas no fechamento entram no Caixa; reposição de caixinha volta para a caixinha de origem e não conta como sobra.
- **Pagamento parcial do Super Pix**: o restante é financiado (vira acordo), fica pendente, é perdoado ou coberto por caixinha.
- **Ciclo reaberto**: fechar de novo cobra só a diferença; o que o fechamento anterior já acertou não volta a ser contado.
- **Importação**: prévia e fatura fechada do mesmo cartão contam uma vez (linha "Já veio em uma importação anterior"). Duplicidade costuma vir de valores lidos diferentes por IA entre as duas, ou de parcela já prevista e confirmada de novo.
- **Repasses de terceiros**: entram numa caixinha e saem quando a fatura é paga; não viram aporte.

# Registros técnicos e erros comuns

## Formato dos registros
Cada linha é \`horário [NÍVEL] categoria: mensagem\`. Categorias:
- \`flutter\`: erro do framework (exceção de widget, layout). \`plataforma\`: erro não tratado da plataforma (assíncrono, rede).
- \`tela\`: caminho da tela aberta (ex.: \`/casa/fechamento\`, \`/casa/importar\`, \`/pessoal\`). Mostra o que a pessoa fazia antes do erro.
- \`app\`: ciclo de vida (resumed, paused, detached).
- \`bloc:<Cubit>\`: troca de estado de um cubit (ex.: \`bloc:FinanceCubit loaded → loading\`) e erros dos cubits.
- \`debug\`: \`debugPrint\` do app.
Os registros já chegam limpos: tokens, e-mails, CPF, cartão, telefone, boleto e valores em reais são trocados por marcadores. Ids e horários ficam. São no máximo os últimos 30 minutos (até 500 linhas).

## Pistas comuns
- **PostgrestException / código 42501 / "row-level security"**: a pessoa tentou algo que a RLS não deixa (não é admin, não é da casa, casa arquivada).
- **Mensagem sobre plano ("No plano Free...")**: limite de casas, moradores ou projetos do plano, vindo do banco.
- **"settlement_data_version" ou pedido de revisão no fechamento**: alguém lançou algo enquanto o fechamento estava aberto; recarregar e fechar de novo.
- **"Não foi possível abrir o Omni Lar agora"**: o Supabase não inicializou no aparelho. Antes o app abria com dados de demonstração nesse caso.
- **Ciclo fechado**: tentativa de lançar, editar ou importar em ciclo fechado. Resolver reabrindo o ciclo ou lançando ajuste no ciclo atual.
- **429 / "limite de leituras"**: cota diária de IA da casa. **503 / "ocupada"**: Gemini sobrecarregado, temporário. **404 do Gemini**: modelo desativado; a IA troca sozinha por outro e o aviso aparece em /admin › Configurações › Modelo da IA (escolher outro e salvar tira o aviso).
- **"Falha 0" ou "a conexão com o servidor caiu antes da resposta"**: o app perdeu a conexão antes de a função responder. Na IA do suporte isso acontecia quando o modelo escolhido (os maiores, que "pensam" antes de responder) levava mais de um minuto com o prompt da análise. Agora a IA do suporte pede raciocínio baixo, para cada chamada no tempo (análise 35 s) e, se o modelo escolhido estourar, refaz a análise com o modelo rápido padrão e avisa no topo da análise. Se o aviso aparecer sempre, escolha um modelo mais rápido em /admin › Configurações › Modelo da IA. A causa de cada falha fica em \`support_ai_usage.error\` (com modelo e tempo).
- **503 com \`code: ai_disabled\`** ("A IA do Omni Lar está pausada" ou "atingiu o limite de uso"): a IA foi desligada em /admin › Configurações › Uso e custo da IA (geral ou o recurso) ou o teto de gasto do dia/mês foi atingido (\`reason\`: \`off\`, \`feature_off\`, \`budget_day\`, \`budget_month\`). Não é falha do Gemini: religar ou subir o teto no painel resolve em até 30 s (cache das funções). Esse pedido não chega ao Gemini e não entra em \`ai_usage\`/\`support_ai_usage\`.
- **Sefaz**: nota ainda não disponível, estado sem consulta automática (SC) ou Sefaz fora do ar; o app pede foto.
- **SocketException / ClientException / timeout**: sem rede ou rede instável; a fila offline reenvia lançamentos simples.
- **Build antigo no Android**: o APK não se atualiza sozinho. Se o build do chamado é antigo e o problema já foi corrigido, a resposta é instalar o APK novo.
- **Push não chega**: permissão bloqueada no aparelho, iPhone sem o app na Tela de Início ou iOS abaixo de 16.4, modo demo.

## Ao responder
- Use os nomes das telas do app, não os da tabela ou do código.
- Não prometa prazo. Se faltar informação, peça: o que a pessoa tocou, o ciclo, o valor aproximado e um print.
`;
