# Base de ajuda do Omni Lar

É daqui que a IA do suporte (Edge Function `support-ai`) tira o que sabe sobre o app. Nada fora desta pasta chega a ela.

| Pasta | Quem lê | Para quê |
|---|---|---|
| `usuario/` | Resposta automática a dúvidas e análise de chamados no `/admin` | O que o app faz, onde fica cada coisa e as regras, em linguagem de usuário |
| `tecnico/` | Só a análise de chamados no `/admin` | Como o app funciona por dentro, para achar a causa provável de um problema |

## Como atualizar

1. Edite ou crie o `.md` do tema em `usuario/` (ou `tecnico/`). Os arquivos entram na ordem do nome, por isso o prefixo numérico.
2. Gere o arquivo que a função usa:
   ```bash
   dart run scripts/gerar_base_ajuda.dart
   ```
   Ele reescreve `supabase/functions/support-ai/knowledge.ts`. Não edite esse arquivo à mão.
3. Faça commit dos `.md` e do `knowledge.ts` juntos. O teste `test/support_knowledge_test.dart` falha na CI se os dois estiverem fora de sincronia ou se faltar um tema obrigatório.
4. A função só passa a usar o texto novo depois de publicada (a CI publica a `support-ai` a cada push na `main`).

**Regra:** todo PR que cria, muda ou remove uma tela, um caminho de menu, uma regra de negócio ou um limite visível ao usuário atualiza o tema correspondente aqui no mesmo PR.

## Como escrever

- Português do Brasil, frases curtas, como se respondesse a um morador.
- Diga o caminho nas telas com `›` (ex.: Ajustes › Casa) usando os nomes que aparecem no app.
- Escreva o que o app faz hoje. Ideia, plano ou coisa ainda não publicada não entra.
- Sem dados pessoais, nomes de moradores reais, chaves ou endereços internos.
- Cada arquivo começa com um título `# ` e fica abaixo de uns 6 KB. A base inteira (`usuario/` + `tecnico/`) tem que ficar abaixo de 120 KB, conferido no teste.
- Um tema novo que deva ser sempre coberto entra também na lista `requiredTopics` de `scripts/gerar_base_ajuda.dart`.
