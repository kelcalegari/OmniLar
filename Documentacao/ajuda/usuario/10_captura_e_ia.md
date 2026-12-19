# Captura de notas e boletos, Assistente e IA

## Escanear
Botão + › Digitalizar com IA (Escanear Nota). O visor lê o QR Code da nota fiscal e o código de barras do boleto. Também aceita foto e PDF. **Sempre há uma tela de revisão antes de gravar.**
- **Nota fiscal (NFC-e)**: o app consulta a nota na Sefaz pelo QR Code. A nota pode levar alguns minutos para aparecer depois da compra. Em estados onde a Sefaz não libera a consulta automática (por exemplo SC) ou quando ela não responde, o app pede uma foto do cupom para a IA ler.
- **Boleto**: código de barras ou linha digitável, conferidos pelo dígito. Código que não confere pede para escanear ou digitar de novo. Código sem vencimento pede a data impressa. O boleto fica em "A Vencer" até ser pago.
- **Foto ou PDF**: lidos pela IA (Gemini). Se a leitura falhar, a foto fica guardada para preencher à mão.
- Itens da nota podem ser da casa ou pessoais (cobrados de quem ficou com eles).

## Assistente IA
- Botão + › Assistente IA. Responde perguntas sobre a casa ("Quanto sobrou no Caixa?", "Quem deve para quem?", "O que falta na lista de compras?") e propõe ações como lançar despesa ou adicionar item na lista. **A proposta só grava depois que você confirma.**
- Para ditar, use a tecla de microfone do teclado (Win + H no computador).

## Permissão e privacidade
- A leitura por IA precisa da permissão do usuário, pedida antes da primeira leitura. Ela pode ser retirada em Ajustes › Aplicativo › Assistente IA. Sem a permissão, nada é enviado à IA: o Assistente usa só o entendimento do próprio app e o resto é manual.
- Fotos e arquivos vão para a IA do Google (Gemini) e não ficam guardados por ela. CPF, cartão e conta são mascarados nos textos.

## Limites de uso
- Leituras de IA com a chave do app (escâner, importação por PDF ou foto e Assistente) têm cota diária **por casa**: 10 por dia no Free e 100 no Premium. Passou do limite, a mensagem "Limite de leituras de hoje" aparece: lance à mão ou espere o dia seguinte.
- **Chave própria (BYOK)**: em Ajustes › Aplicativo › Assistente IA › Chave de IA & Modelo, dá para cadastrar uma chave do Google AI Studio (gratuita em aistudio.google.com) e usar sem o limite do app. "Testar Conexão da Chave" confere. Remover a chave volta para a cota padrão. O modelo escolhido ali só vale com a chave própria: com a chave do app, quem decide o modelo é a administração do Omni Lar.
- "A IA está ocupada" é temporário: tente de novo em instantes.

## Quando a IA está pausada
A administração do Omni Lar pode pausar a IA, no geral ou só um recurso, e ela também para sozinha se o limite de gasto do app for atingido (volta no dia ou no mês seguinte). Nada se perde e cada tela mostra o caminho sem IA:
- **Escanear foto ou PDF**: aparece "Leitura por IA pausada" e a foto fica guardada para **Preencher à mão**. QR Code da nota e código de barras do boleto continuam funcionando, porque não usam IA (só a nota que a Sefaz não entrega depende dela).
- **Importar fatura ou extrato**: PDF e foto ficam indisponíveis; **OFX e CSV continuam**.
- **Assistente**: responde só com o entendimento do próprio app (perguntas e comandos básicos) e avisa que a IA está pausada.
- **Com chave própria (BYOK)**: escâner, importação, NFC-e e Assistente seguem funcionando, a menos que a administração tenha bloqueado também a chave própria. No limite de gasto, a chave própria sempre funciona.
