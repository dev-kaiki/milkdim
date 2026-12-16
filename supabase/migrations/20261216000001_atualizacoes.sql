-- MilkDim: atualizacao automatica do Controle e do app do vendedor.
--
-- Roda depois de 20261126000001_etiqueta_caixas.sql.
--
-- Tabela nova:
--   app_versoes   uma linha por arquivo publicado (o Controle tem um arquivo
--                 para Windows e um para cada tipo de celular). O programa
--                 compara o proprio numero (build) com o maior daqui.
--                   app         'controle' ou 'vendedor'
--                   plataforma  'windows', 'android-arm64' ou 'android-arm'
--                   build       numero que so cresce
--                   versao      o que a pessoa ve, como 1.2.0
--                   notas       o que mudou, em texto simples
--                   obrigatoria a pessoa precisa atualizar para continuar
--                   arquivo     caminho no bucket "atualizacoes"
--                   tamanho     em bytes, para a barra de progresso
--                   sha256      o programa so instala se o arquivo baixado
--                               tiver exatamente esta impressao digital
--
-- Bucket novo: "atualizacoes", privado, ate 50 MB por arquivo. A primeira
-- pasta do caminho e o app: "vendedor/..." ou "controle/...".
--
-- Permissoes:
--   Ler (tabela e arquivos): quem tem login le o que e do app do vendedor;
--   so admin (public.app_is_admin()) le o que e do Controle.
--   Publicar: ninguem pelo aplicativo, nem admin. So a chave secreta do
--   projeto (service_role), que fica no computador de quem publica. Quem
--   conseguisse publicar poderia instalar um programa em todos os aparelhos.
--   anon nao tem acesso nenhum.
--
-- Pode rodar de novo sem efeito. Nao altera nenhum pedido, cliente ou produto.

create table if not exists public.app_versoes (
  id           bigint generated always as identity primary key,
  app          text        not null check (app in ('controle', 'vendedor')),
  plataforma   text        not null
               check (plataforma in ('windows', 'android-arm64', 'android-arm')),
  build        integer     not null check (build > 0),
  versao       text        not null check (btrim(versao) <> ''),
  notas        text        not null default '',
  obrigatoria  boolean     not null default false,
  arquivo      text        not null,
  tamanho      bigint      not null check (tamanho > 0),
  sha256       text        not null check (sha256 ~ '^[0-9a-f]{64}$'),
  publicado_em timestamptz not null default now(),
  unique (app, plataforma, build),
  -- O caminho tem que ser da pasta do proprio app: e por ela que o bucket
  -- decide quem pode baixar.
  check (arquivo like app || '/%')
);

alter table public.app_versoes enable row level security;

drop policy if exists app_versoes_ler on public.app_versoes;
create policy app_versoes_ler on public.app_versoes
  for select to authenticated
  using (app = 'vendedor' or public.app_is_admin());

revoke all on public.app_versoes from anon, authenticated;
grant select on public.app_versoes to authenticated;
grant select, insert, update, delete on public.app_versoes to service_role;

insert into storage.buckets (id, name, public, file_size_limit)
values ('atualizacoes', 'atualizacoes', false, 52428800)
on conflict (id) do update
  set public = false, file_size_limit = excluded.file_size_limit;

-- So leitura: sem politica de insert/update/delete, o bucket recusa a escrita
-- de qualquer login. A service_role nao passa por RLS.
drop policy if exists atualizacoes_baixar on storage.objects;
create policy atualizacoes_baixar on storage.objects
  for select to authenticated
  using (
    bucket_id = 'atualizacoes'
    and (
      (storage.foldername(name))[1] = 'vendedor'
      or ((storage.foldername(name))[1] = 'controle' and public.app_is_admin())
    )
  );
