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
