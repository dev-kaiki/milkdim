-- Teste da atualizacao automatica (app_versoes e bucket atualizacoes). Roda
-- dentro de begin ... rollback, montado por quem executa: este arquivo nao
-- abre nem fecha transacao. Cada bloco da raise exception quando falha.
--
-- Ordem:  begin; <20261216000001_atualizacoes.sql>; <este arquivo>; rollback;
-- Vendedores -930 (comum) e -931 (admin), criados aqui e desfeitos.

select set_config('request.jwt.claims', '', true);
do $$
declare
  v_uid uuid;
  v_sha text := repeat('a', 64);
  v_ok  boolean;
begin
  v_uid := public.app_criar_usuario_auth('teste_at_vend@milkdim.local',
    extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')),
    null, '{}'::jsonb, true);
  insert into public.vendedores (id, codigo, nome, is_admin, auth_user_id)
  values (-930, '-930', 'Teste atualizacao vendedor', false, v_uid);
  perform set_config('teste.at_vend', v_uid::text, true);

  v_uid := public.app_criar_usuario_auth('teste_at_adm@milkdim.local',
    extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')),
    null, '{}'::jsonb, true);
  insert into public.vendedores (id, codigo, nome, is_admin, auth_user_id)
  values (-931, '-931', 'Teste atualizacao admin', true, v_uid);
  perform set_config('teste.at_adm', v_uid::text, true);

  -- O que a service_role publica.
  set local role service_role;
  insert into public.app_versoes (app, plataforma, build, versao, arquivo, tamanho, sha256)
  values ('vendedor', 'android-arm64', 900001, '9.0.0', 'vendedor/t.apk', 10, v_sha),
         ('controle', 'windows',       900001, '9.0.0', 'controle/t.exe', 10, v_sha);
  insert into storage.objects (bucket_id, name)
  values ('atualizacoes', 'vendedor/t.apk'), ('atualizacoes', 'controle/t.exe');
  reset role;

  -- Regras da tabela.
  v_ok := false;
  begin
    insert into public.app_versoes (app, plataforma, build, versao, arquivo, tamanho, sha256)
    values ('controle', 'windows', 900002, '9.0.1', 'vendedor/t.exe', 10, v_sha);
  exception when check_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'FALHA: aceitou arquivo na pasta do outro app'; end if;
  v_ok := false;
  begin
    insert into public.app_versoes (app, plataforma, build, versao, arquivo, tamanho, sha256)
    values ('controle', 'windows', 900002, '9.0.1', 'controle/t.exe', 10, 'xyz');
  exception when check_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'FALHA: aceitou sha256 invalido'; end if;
  v_ok := false;
  begin
    insert into public.app_versoes (app, plataforma, build, versao, arquivo, tamanho, sha256)
    values ('controle', 'windows', 900001, '9.0.1', 'controle/t.exe', 10, v_sha);
  exception when unique_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'FALHA: aceitou o mesmo build duas vezes'; end if;

  if (select public from storage.buckets where id = 'atualizacoes') then
    raise exception 'FALHA: bucket publico';
  end if;
end $$;

-- Vendedor comum: so o que e do app do vendedor, e nao publica nada.
select set_config('request.jwt.claims',
  json_build_object('sub', current_setting('teste.at_vend'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare v_ok boolean;
begin
  if (select array_agg(distinct app) from public.app_versoes where build = 900001) is distinct from array['vendedor'] then
    raise exception 'FALHA: vendedor ve versao do Controle';
  end if;
  if (select array_agg(name) from storage.objects where bucket_id = 'atualizacoes' and name like '%/t.%')
     is distinct from array['vendedor/t.apk'] then
    raise exception 'FALHA: vendedor ve arquivo do Controle';
  end if;
  v_ok := false;
  begin
    insert into storage.objects (bucket_id, name) values ('atualizacoes', 'vendedor/x.apk');
  exception when insufficient_privilege then v_ok := true;
  end;
  if not v_ok then raise exception 'FALHA: vendedor conseguiu enviar arquivo'; end if;
end $$;
reset role;

-- Admin do Controle: ve tudo, mas tambem nao publica.
select set_config('request.jwt.claims',
  json_build_object('sub', current_setting('teste.at_adm'), 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare v_ok boolean; v_n int;
begin
  if (select count(*) from public.app_versoes where build = 900001) <> 2 then
    raise exception 'FALHA: admin nao ve as duas versoes';
  end if;
  if (select count(*) from storage.objects where bucket_id = 'atualizacoes' and name like '%/t.%') <> 2 then
    raise exception 'FALHA: admin nao ve os dois arquivos';
  end if;
  v_ok := false;
  begin
    insert into public.app_versoes (app, plataforma, build, versao, arquivo, tamanho, sha256)
    values ('controle', 'windows', 900003, '9.0.3', 'controle/t.exe', 10, repeat('a', 64));
  exception when insufficient_privilege then v_ok := true;
  end;
  if not v_ok then raise exception 'FALHA: admin conseguiu publicar'; end if;
  v_ok := false;
  begin
    update public.app_versoes set sha256 = repeat('b', 64) where build = 900001;
  exception when insufficient_privilege then v_ok := true;
  end;
  if not v_ok then raise exception 'FALHA: admin conseguiu alterar versao'; end if;
  v_ok := false;
  begin
    insert into storage.objects (bucket_id, name) values ('atualizacoes', 'controle/x.exe');
  exception when insufficient_privilege then v_ok := true;
  end;
  if not v_ok then raise exception 'FALHA: admin conseguiu enviar arquivo'; end if;
  -- Sem politica de update, trocar o arquivo nao atinge nenhuma linha.
  update storage.objects set name = 'controle/y.exe' where bucket_id = 'atualizacoes' and name = 'controle/t.exe';
  get diagnostics v_n = row_count;
  if v_n <> 0 then raise exception 'FALHA: admin conseguiu trocar arquivo'; end if;
end $$;
reset role;

-- anon: nada.
select set_config('request.jwt.claims', '{"role":"anon"}', true);
set local role anon;
do $$
declare v_ok boolean := false;
begin
  begin
    perform 1 from public.app_versoes;
  exception when insufficient_privilege then v_ok := true;
  end;
  if not v_ok then raise exception 'FALHA: anon le app_versoes'; end if;
  if exists (select 1 from storage.objects where bucket_id = 'atualizacoes') then
    raise exception 'FALHA: anon ve arquivos';
  end if;
end $$;
reset role;

select 'OK: atualizacoes' as resultado;
