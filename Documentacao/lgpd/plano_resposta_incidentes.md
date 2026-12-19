# Plano de resposta a incidentes de segurança (LGPD, art. 48)

Versão de 19/12/2026. Segue a Resolução CD/ANPD 15/2024 (Regulamento de Comunicação de Incidente de Segurança). Isto é um guia interno, não aconselhamento jurídico: em incidente real com risco aos titulares, falar com um advogado logo no passo 3.

**Responsável:** Kelvynn Bordin Calegari (controlador). Contato do titular e da ANPD: omnilarapp@gmail.com.

## 1. O que é incidente

Qualquer acesso, vazamento, perda, alteração ou destruição de dados pessoais que não deveria ter acontecido. Exemplos no Omni Lar:

- alguém vê dados de uma casa da qual não é morador (falha de RLS, link de storage exposto);
- chave secreta vazada (service role do Supabase, `GEMINI_API_KEY`, conta de serviço do FCM, keystore de release, token do GitHub);
- APK ou site trocado por outro (bucket `releases`, Firebase Hosting);
- perda de dados no banco sem cópia;
- relatório de erro, registro técnico ou print de suporte com dado pessoal que não devia estar lá;
- conta de administrador do app ou do GitHub/Supabase/Google invadida.

## 2. Onde o incidente aparece

| Fonte | O que olhar |
| --- | --- |
| Supabase | Advisor de segurança, logs de API e de Auth, logins estranhos, picos de leitura |
| Sentry | Erros novos de permissão (`42501`, RLS) ou volume fora do normal |
| Chamados de suporte | Usuário relatando dado que não é dele |
| Painel de IA (PR #75) | Gasto ou volume de chamadas fora do normal |
| GitHub | Alertas de secret scanning e Dependabot, pushes que você não fez |
| Google Cloud / Firebase | Alertas de faturamento e de uso da chave |

## 3. Passo a passo

Anote a hora de cada passo na ficha (seção 5): o prazo da ANPD conta a partir de quando você **soube** do incidente.

1. **Conter (na primeira hora).** Escolha o que se aplica:
   - Trocar a chave vazada: Supabase (Settings › API › gerar nova service role / JWT secret), `GEMINI_API_KEY` no Google AI Studio, conta de serviço do FCM, secrets do GitHub Actions. Depois atualizar os secrets das Edge Functions e da CI.
   - Desligar a IA pelo interruptor do painel do admin.
   - Encerrar sessões: Supabase Auth › usuários › sign out, ou trocar o JWT secret (desconecta todos).
   - Tirar um arquivo do ar: apagar do bucket ou revogar a política.
   - Site ou APK trocado: `firebase hosting:disable` e apagar o APK do bucket `releases` até republicar pela CI.
   - Falha de RLS: migration que fecha a política, aplicada na hora.
2. **Entender (até 24 h).** Quais dados, de quantas pessoas e casas, desde quando, quem acessou. Guardar os logs (exportar do Supabase e do Sentry, que apagam depois de um tempo).
3. **Avaliar o risco.** O incidente precisa ser comunicado quando **pode causar risco ou dano relevante** aos titulares. Pela Res. 15/2024, isso acontece quando ele pode afetar significativamente interesses e direitos **e** envolve pelo menos um destes: dado sensível, dado de criança ou adolescente, **dado financeiro**, dado de autenticação (senha, token), dado protegido por sigilo, ou dado em larga escala. Como o Omni Lar guarda dados financeiros da casa, quase todo vazamento de dados de casas para fora delas entra nessa regra.
4. **Comunicar (até 3 dias úteis de quando soube).**
   - **ANPD:** formulário de comunicação de incidente no site da ANPD (gov.br/anpd). Se ainda faltar informação, comunicar o que tiver e complementar em até 20 dias úteis.
   - Agente de pequeno porte tem prazo em dobro (Res. CD/ANPD 2/2022, art. 14), salvo risco à integridade física ou moral dos titulares. Use os 3 dias úteis como meta e o prazo em dobro só como margem, confirmando com o advogado.
   - **Titulares afetados:** pelo app (aviso no sino e push) e por e-mail, em linguagem simples, com o modelo da seção 4.
5. **Corrigir e prevenir.** Teste ou verificação que teria pegado o problema, ajuste na CI, migration, etc.
6. **Registrar.** Preencher a ficha da seção 5 para **todo** incidente, comunicado ou não, e guardar por no mínimo 5 anos (Res. 15/2024, art. 10). Guardar em `Documentacao/lgpd/incidentes/AAAA-MM-DD-resumo.md` só se não tiver dado pessoal; senão, fora do repositório.

## 4. Modelo de aviso aos titulares

> **Aviso de segurança do Omni Lar**
>
> Em [data], descobrimos que [o que aconteceu, em uma frase]. Os dados envolvidos foram [quais]. [Não] há sinal de que tenham sido usados.
>
> O que já fizemos: [contenção]. O que você pode fazer: [trocar a senha / ficar atento a cobranças / nada].
>
> Dúvidas: omnilarapp@gmail.com. Responsável: Kelvynn Bordin Calegari.

A comunicação ao titular precisa ter (Res. 15/2024, art. 9): descrição do incidente e dos dados, riscos, medidas tomadas e recomendadas, e o contato do controlador.

## 5. Ficha do incidente

| Campo | Preencher |
| --- | --- |
| Data e hora em que soube | |
| Data e hora estimada do início | |
| Como descobriu | |
| Descrição | |
| Dados pessoais afetados | |
| Quantas pessoas / casas | |
| Risco relevante? Por quê | |
| Contenção feita (com horários) | |
| Comunicado à ANPD? Data e protocolo | |
| Comunicado aos titulares? Data e meio | |
| Causa | |
| Correção e prevenção | |

## 6. Treino

Uma vez por ano, simular um caso (por exemplo, "a service role vazou num print") e conferir se os passos de troca de chave ainda batem com os painéis. Atualizar este plano se algo mudou.
