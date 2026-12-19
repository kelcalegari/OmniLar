# Omni Lar

Aplicativo para quem mora junto organizar **o dinheiro e a rotina da casa num só lugar**: Caixa da Casa, rateio das despesas, fechamento do ciclo com um único Pix, empréstimos entre moradores, caixinhas, agenda, tarefas, lista de compras, importação de fatura e leitura de nota e boleto.

**Demo:** https://omnilar.web.app (sem cadastro: abre uma casa de exemplo e nada fica salvo; instalável no iPhone como PWA) · **Android:** [APK de release](https://omnilar.web.app/apk)

> **Sobre este projeto:** foi desenvolvido por mim, **com apoio intenso de IA (Claude)** na escrita do código. Eu defini o produto, as regras de negócio e a arquitetura, revisei as decisões e testo o app com sessão real. A documentação em [`Documentacao/`](Documentacao/) registra essas decisões.

## O que ele faz

- **Dinheiro da casa:** Caixa da Casa por ciclo, três modelos de rateio (porcentagem, aportes fixos e por categoria), despesas compostas, item pessoal dentro de uma compra da casa, contas recorrentes e cartão dentro da fatura.
- **Fôlego:** quanto a casa ainda tem para o resto do ciclo. Boleto da casa pago da conta de um morador conta como aporte dele e não sai do Caixa duas vezes.
- **Fechamento do ciclo (Super Pix):** um motor de compensação cruza o Caixa da Casa com as dívidas entre moradores e entrega um único fechamento por ciclo, com memória de cálculo.
- **Empréstimos e caixinhas:** parcelas, pagamento parcial, perdão, renegociação, aceite de quem deve, baixa das parcelas do ciclo (pelo Caixa ou pelo aporte acima da meta), estorno de pagamento lançado errado e caixinhas com meta e prazo.
- **Importação e conciliação:** fatura e extrato (OFX, CSV, PDF e foto), com regras aprendidas. A prévia da fatura e a fatura fechada contam uma vez só.
- **Captura:** QR Code de NFC-e, boleto e foto lida por IA, sempre com **revisão humana antes de gravar**.
- **Rotina:** agenda com RSVP e recorrência, tarefas e lista de compras em tempo real.
- **Conta e administração:** cadastro com código de confirmação, aprovação de contas, planos Free/Premium e painel admin.
- **Central de ajuda:** os temas da ajuda dentro do app e na web (`/ajuda`, sem login), com busca, perguntas frequentes e perguntas respondidas na hora pela IA, que cita o tema usado. Se ela não tiver certeza, a dúvida vira um chamado já escrito. É a mesma base (`Documentacao/ajuda/usuario/`) que a IA do suporte usa.
- **Ajuda e feedback:** chamado de suporte dentro do app, com conversa, prints de tela, registros técnicos recentes (limpos de dados pessoais) nos problemas e IA para sugerir, responder dúvidas e ajudar a analisar. A administração responde pelo painel.
- **Notificações:** sino em tempo real, lembretes agendados (`pg_cron`) e push via FCM.
- **Privacidade:** Termos de uso e Política de Privacidade com novo aceite a cada versão, aviso de armazenamento no navegador (a web só usa armazenamento necessário) e Sentry sem o conteúdo das telas.

## Arquitetura

```mermaid
flowchart LR
    APP[App Flutter] -->|Auth, REST, Realtime| SB[(Supabase)]
    SB --> PG[(Postgres + RLS)]
    SB --> EF[Edge Functions]
    EF --> IA[Gemini]
    EF --> PUSH[Push FCM]
    PG -->|gatilhos e cron| EF
```

| Camada | Tecnologia |
| --- | --- |
| App | Flutter, Dart (Android e web) |
| Estado | Bloc/Cubit (`flutter_bloc`), `get_it` para injeção de dependência |
| Navegação | `go_router` |
| Backend | Supabase: Postgres com RLS, Auth, Realtime, Storage e Edge Functions |
| Push e hospedagem | Firebase Cloud Messaging e Firebase Hosting |
| Erros | Sentry |
| CI | GitHub Actions: análise e testes em todo PR; a cada push na `main` publica a web, o APK e as migrations |

Algumas decisões que vale conhecer:

- **Organização por feature** (`lib/features/*`), cada uma com `data`, `domain` e `presentation`; o domínio é Dart puro e testável.
- **Modo demo:** cada fonte de dados tem a versão Supabase e a de demonstração, então a suíte de testes roda sem backend.
- **Sem internet:** o app mostra a última cópia salva no aparelho (cifrada, por usuário) e os lançamentos simples entram numa fila, reenviada quando a rede volta.
- **Segurança no banco:** isolamento por casa via RLS; o fechamento é gravado numa transação atômica.
- **128 migrations** versionadas em `supabase/migrations`.

## Testes

Mais de 190 arquivos de teste (domínio, cubits, serviços e widgets) rodam contra o modo demo.

```bash
flutter analyze
flutter test
```

## Como rodar

Pré-requisitos: Flutter. Para ter o seu próprio backend, um projeto Supabase e um projeto Firebase.

```bash
flutter pub get
flutter run -d chrome \
  --dart-define=SUPABASE_URL=https://SEU-PROJETO.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=SUA_CHAVE_PUBLICA
```

Aplique as migrations de `supabase/migrations` no seu projeto. Sem os `--dart-define`, o app aponta para o projeto de nuvem do autor (a chave embutida é a **publicável**, pensada para ficar no cliente; quem protege os dados é a RLS). Os testes automatizados não precisam de backend.

## Limitações conhecidas

- O push ainda não foi validado em um aparelho real.
- Sem rede, o app só lê a última cópia salva: editar, fechar o ciclo e importar precisam de conexão (só os lançamentos simples entram na fila).
- O cálculo do fechamento roda no app e o banco confere; mover tudo para o banco está planejado em [`fechamento_no_banco.md`](Documentacao/fechamento_no_banco.md).
- Uso real hoje: uma casa, duas contas. Não está na Google Play.
- Termos e Política ainda não passaram por revisão de advogado.

## Documentação

Comece por [`plano_diretor_unificado.md`](Documentacao/plano_diretor_unificado.md) (o que funciona e o que falta) e [`arquitetura_tecnica.md`](Documentacao/arquitetura_tecnica.md).

## Licença

[PolyForm Noncommercial 1.0.0](LICENSE): o código pode ser lido, estudado e usado para fins não comerciais. Uso comercial não está incluído.

## Autor

Kelvynn Bordin Calegari · [LinkedIn](https://www.linkedin.com/in/kelvynn-bordin-calegari)
