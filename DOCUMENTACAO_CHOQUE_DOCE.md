# Documentação técnica — Choque Doce

## Situação da implementação

O sistema é uma aplicação web de arquivo único (`index.html`) integrada ao
Supabase. A estrutura base foi aplicada ao projeto Supabase `chokdoce` pela
migration `20261218012641_choque_doce_core_schema`. As seis unidades existentes
foram preservadas; a inclusão por código único não criou duplicatas.

As migrations de políticas e auditoria (`20261218013601`) e de alinhamento dos
papéis existentes (`20261218013616`) foram aplicadas após autorização. A
primeira define as permissões por perfil; a segunda ajusta os papéis sem mudar
os estados ativo/inativo. A Edge Function `admin-create-user` está ativa na
versão 2, com CORS limitado à origem oficial.

O site em `https://chokdoce.vercel.app` ainda serve uma versão anterior do
frontend. As alterações locais em `index.html` não foram publicadas no Vercel.

## Tecnologias e configuração

- HTML, CSS e JavaScript no `index.html`; não há etapa de build ou dependências
  locais de frontend.
- Supabase JavaScript v2 carregado por CDN.
- Supabase Auth para autenticação e persistência da sessão.
- PostgreSQL do Supabase para dados operacionais, perfis, auditoria e sessões.
- URL do projeto e chave publicável ficam no frontend. A chave publicável não é
  um segredo: o acesso a dados deve ser limitado por RLS.
- `SUPABASE_SERVICE_ROLE_KEY` é usada somente no ambiente da Edge Function; não
  deve ser incluída no HTML nem em arquivos versionados.
- Não há arquivo `.env` nem manifesto de build na raiz atual.

## Dados e relacionamentos

Tabelas públicas utilizadas:

| Tabela | Finalidade |
| --- | --- |
| `perfis_usuarios` | Perfil, papel e estado ativo associado a `auth.users.id`. |
| `lojas` | Cinco lojas e o Centro de Distribuição. |
| `produtos` | Catálogo de produtos. |
| `pedidos` | Pedidos associados opcionalmente a uma unidade. |
| `perdas` | Ocorrências por unidade, produto e pedido; inclui responsável e arquivamento lógico. |
| `tipos_avaria` | Tipos de ocorrência. |
| `estoque_movimentacoes` | Livro de entradas, saídas e ajustes por unidade e produto. |
| `pendencias_fornecedores` | Pendências e status de fornecedores. |
| `usuarios_autorizados` | Compatibilidade com autorização legada; `perfis_usuarios` é a fonte atual de papel. |
| `configuracoes` | Configurações do aplicativo. |
| `logs_atividades` | Eventos de auditoria. |
| `sessoes_usuarios` | Registros de login e encerramento de sessão. |

`estoque_atual` é uma view calculada a partir da soma de
`estoque_movimentacoes.quantidade_delta`, não uma tabela independente.
Relacionamentos principais: perfis e responsáveis referenciam `auth.users`;
perdas referenciam unidade, produto e pedido; movimentações referenciam unidade
e produto; pedidos referenciam opcionalmente uma unidade.

Contagens consultadas após as migrations: 1 produto, 3 pendências de
fornecedores, 5 perfis, 6 unidades, 0 perdas, 0 movimentações de estoque,
5 logs e 0 sessões. Os dois logs adicionais registram as correções de papéis.
A tabela de pedidos também estava vazia na auditoria anterior. Essas contagens
são um retrato da auditoria, não valores fixos.

## Autenticação e perfis existentes

O login usa Supabase Auth; a interface carrega `perfis_usuarios` para obter
papel e status. Os cinco usuários esperados existem e os e-mails/UUIDs
correspondem entre Auth e perfis. Na última leitura:

- A conta de atendente estava com papel `atendente`, inativa.
- A conta de gerente agora tem papel `gerente`, inativa.
- A conta de Andressa agora tem papel `administrador`, inativa.
- As outras duas contas esperadas como administradoras estavam com papel
  `administrador`, ativas.

Nenhuma conta ou credencial foi criada ou alterada. Os papéis foram ajustados
com autorização; os três perfis que estavam inativos continuam inativos. Não
ativá-los automaticamente.

## Funcionalidades da interface

- Painel e relatórios de perdas, com filtros e resumo/detalhes por unidade.
- Consulta, cadastro e edição de produtos.
- Registro e consulta de ocorrências.
- Consulta e gerenciamento de pendências de fornecedores.
- Consulta de pedidos e tipos de avaria.
- Consulta de saldo e histórico de movimentações de estoque.
- Cadastro/edição de perfis por administrador.
- Auditoria de atividades e sessões para administradores.
- Configurações, backup e restauração.

A interface foi ajustada localmente para refletir os papéis solicitados:

| Papel | Operações previstas |
| --- | --- |
| Atendente | Consultar painel, produtos, estoque, perdas, fornecedores e pedidos; registrar saídas de estoque. |
| Gerente | Operações de consulta; cadastrar/editar produtos e ocorrências; sem exclusão. |
| Administrador | Gerenciar usuários e permissões, auditoria e operações administrativas; arquivar ocorrências com justificativa. |

Essa matriz é aplicada pelas políticas RLS da migration
`20261218013601_choque_doce_rls_audit`; a interface não é uma barreira de
segurança substituta de RLS.

## Persistência no navegador

Os registros operacionais atuais são carregados e gravados no Supabase. O
`localStorage` ainda é usado para identificar e importar dados antigos
(`chokProducts`, `chokAvarias`, `chokOrders`, `chokTypes`,
`chokStoreLosses` e `chokSupplierDebts`) e para guardar marcadores/IDs de
migração. As cópias antigas são preservadas após a importação, exceto o catálogo
legado `chokProducts`, removido somente depois de importação e verificação
bem-sucedidas. O SDK do Supabase persiste a sessão no navegador. A chave antiga
`chokLogged` de `sessionStorage` é removida na inicialização.

## Segurança e migrations

- A migration base preserva linhas existentes, inclui colunas/índices,
  relacionamentos, timestamps, RLS e a view de estoque com acesso do invocador.
- A migration de políticas cria funções `SECURITY DEFINER` com `search_path`
  vazio e restringe `EXECUTE`; as verificações de identidade usam
  `auth.uid()`. A auditoria não deve confiar em nomes de ator definidos por
  variáveis de sessão fornecidas pelo cliente.
- As funções auxiliares expostas a `authenticated` são usadas pelas políticas
  RLS e retornam apenas o papel/estado do próprio usuário; as RPCs de sessão
  validam usuário ativo e encerram somente a sessão do chamador.
- O estoque deve rejeitar movimentos que deixem saldo negativo, inclusive em
  operações concorrentes.
- Exclusões de perdas e perfis não são expostas por políticas autenticadas na
  migration proposta: perdas são arquivadas com justificativa e perfis devem
  ser desativados, não removidos.
- A migration de papéis verifica as cinco contas existentes e não altera
  `ativo`; sua aplicação pode elevar papéis e requer autorização.
- Os scripts SQL legados na pasta `supabase` não devem ser executados sem
  revisão, pois podem duplicar ou conflitar com as migrations versionadas.
- O advisor do Supabase reportou a proteção contra senhas comprometidas
  desativada; habilitá-la nas configurações de Auth.

## Validação realizada e pendências

- Sintaxe do JavaScript inline validada com `node --check`.
- `git diff --check` passou.
- A tela de login foi aberta no navegador; a largura de documento em viewport
  de 390 px não excedeu a viewport.
- A migration base consta no histórico remoto como
  `20261218012641_choque_doce_core_schema`; coluna de responsável, view e seis
  unidades foram conferidas após a aplicação.
- Não foi feito login real no navegador nem teste de operações com contas
  ativas.
- As três migrations aplicadas constam no histórico remoto; as contagens
  confirmam que os registros operacionais existentes foram preservados.
- O preflight CORS da Edge Function respondeu HTTP 200 para a origem aprovada.
- O site publicado ainda mostra o frontend anterior. Publicar `index.html` no
  Vercel é uma etapa separada; o login real e os fluxos protegidos ainda
  precisam ser testados após a publicação.
- Testar cada perfil ativo, cadastro de usuário, baixa de estoque,
  arquivamento, auditoria e sessões após publicar o frontend.
- Não reativar os três perfis inativos sem autorização explícita.
