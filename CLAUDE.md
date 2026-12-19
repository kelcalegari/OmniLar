# Omni Lar: regras para quem mexe no código

- Comece por `Documentacao/plano_diretor_unificado.md` e `Documentacao/pendencias_proxima_sessao.md`. As skills do projeto ficam em `.agents/skills/`.
- Textos, documentação e mensagens de commit em português do Brasil.

## Base de ajuda da IA do suporte

A IA que responde dúvidas no Ajuda e feedback (Edge Function `support-ai`) só sabe o que está em `Documentacao/ajuda/`.

- **Todo PR que cria, muda ou remove uma tela, um caminho de menu, uma regra de negócio ou um limite visível ao usuário atualiza o tema correspondente em `Documentacao/ajuda/usuario/`** (e em `tecnico/`, se mudar algo que ajude a diagnosticar problemas).
- Depois de editar, rode `dart run scripts/gerar_base_ajuda.dart` e faça commit do `supabase/functions/support-ai/knowledge.ts` gerado junto com os `.md`. Nunca edite o `knowledge.ts` à mão.
- `test/support_ai/support_knowledge_test.dart` falha na CI se o `knowledge.ts` estiver defasado ou se faltar um tema obrigatório (lista `requiredTopics` no script).
- Como escrever: `Documentacao/ajuda/README.md`.
