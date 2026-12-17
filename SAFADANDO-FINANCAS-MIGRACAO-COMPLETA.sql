-- SAFADANDO FINANCAS — MIGRACAO COMPLETA E NAO DESTRUTIVA
-- Execute no Supabase > SQL Editor > New query.
-- NAO apaga usuarios, senhas, perfis, administradores, compras ou historicos.
-- Pode ser executado novamente: tabelas/colunas/indices/politicas sao criados
-- de forma idempotente e os dados existentes sao preservados.

begin;

create extension if not exists pgcrypto;

-- 1. PERFIS: preserva role e dados atuais; perfis existentes ficam aprovados
-- caso a coluna ainda nao existisse. Novos cadastros entram pendentes via trigger.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique not null,
  color text not null default 'Azul',
  role text not null default 'user',
  limite numeric(12,2) default 500,
  blocked boolean not null default false,
  approved boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.profiles add column if not exists username text;
alter table public.profiles add column if not exists color text default 'Azul';
alter table public.profiles add column if not exists role text default 'user';
alter table public.profiles add column if not exists limite numeric(12,2) default 500;
alter table public.profiles add column if not exists blocked boolean default false;
alter table public.profiles add column if not exists approved boolean default true;
alter table public.profiles add column if not exists created_at timestamptz default now();

update public.profiles set approved = true where approved is null;
update public.profiles set color = 'Azul' where color is null or btrim(color) = '';
update public.profiles set role = 'user' where role is null or btrim(role) = '';
update public.profiles set created_at = now() where created_at is null;

-- 2. COMPRAS: adiciona os campos usados pelo aplicativo sem remover colunas.
create table if not exists public.entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  descricao text not null,
  valor numeric(12,2) not null check (valor > 0),
  vence date not null,
  pago boolean not null default false,
  pago_em timestamptz,
  criado_por uuid references public.profiles(id),
  estornado_em timestamptz,
  estorno_motivo text,
  created_at timestamptz not null default now()
);

alter table public.entries add column if not exists descricao text;
alter table public.entries add column if not exists valor numeric(12,2);
alter table public.entries add column if not exists vence date;
alter table public.entries add column if not exists pago boolean default false;
alter table public.entries add column if not exists pago_em timestamptz;
alter table public.entries add column if not exists criado_por uuid;
alter table public.entries add column if not exists estornado_em timestamptz;
alter table public.entries add column if not exists estorno_motivo text;
alter table public.entries add column if not exists created_at timestamptz default now();
alter table public.entries add column if not exists categoria text;
alter table public.entries add column if not exists data_compra date;
alter table public.entries add column if not exists estabelecimento text;
alter table public.entries add column if not exists forma_pagamento text;
alter table public.entries add column if not exists observacao text;
alter table public.entries add column if not exists estornado_por uuid;
alter table public.entries add column if not exists atualizado_por uuid;
alter table public.entries add column if not exists atualizado_em timestamptz;
alter table public.entries add column if not exists pago_por uuid;

update public.entries set created_at = now() where created_at is null;
update public.entries set pago = false where pago is null;

-- 3. CATEGORIAS.
create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  active boolean not null default true,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);
alter table public.categories add column if not exists active boolean default true;
alter table public.categories add column if not exists created_by uuid;
alter table public.categories add column if not exists created_at timestamptz default now();

insert into public.categories(name) values
 ('Alimentacao'), ('Mercado'), ('Transporte'), ('Saude'), ('Casa'),
 ('Lazer'), ('Educacao'), ('Vestuario'), ('Assinaturas'), ('Outros')
on conflict (name) do nothing;

-- 4. PAGAMENTOS PARCIAIS E TOTAIS.
create table if not exists public.entry_payments (
  id uuid primary key default gen_random_uuid(),
  entry_id uuid not null references public.entries(id),
  amount numeric(12,2) not null check (amount > 0),
  paid_at timestamptz not null default now(),
  recorded_by uuid references public.profiles(id)
);
alter table public.entry_payments add column if not exists paid_at timestamptz default now();
alter table public.entry_payments add column if not exists recorded_by uuid;

-- 5. NIVEIS, PONTUACAO E HISTORICO.
create table if not exists public.tier_config (
  tier_no integer primary key,
  name text not null,
  min_points numeric(12,2) not null default 0,
  message text not null default '',
  updated_at timestamptz,
  updated_by uuid
);
alter table public.tier_config add column if not exists name text;
alter table public.tier_config add column if not exists min_points numeric(12,2) default 0;
alter table public.tier_config add column if not exists message text default '';
alter table public.tier_config add column if not exists updated_at timestamptz;
alter table public.tier_config add column if not exists updated_by uuid;

insert into public.tier_config(tier_no,name,min_points,message) values
 (1,'Ferro',0,'Toda jornada comeca com o primeiro passo.'),
 (2,'Cobre',100,'Voce esta criando consistencia.'),
 (3,'Bronze',250,'Seu progresso esta ganhando forma.'),
 (4,'Prata',500,'Disciplina e constancia fazem diferenca.'),
 (5,'Ouro',1000,'Voce alcancou um marco importante.'),
 (6,'Platina',1750,'Seu compromisso esta se destacando.'),
 (7,'Esmeralda',2750,'Voce esta avancando com firmeza.'),
 (8,'Rubi',4000,'Sua evolucao merece reconhecimento.'),
 (9,'Safira',5750,'Voce esta entre os grandes avancos.'),
 (10,'Diamante',8000,'Nivel maximo: uma conquista construida passo a passo.')
on conflict (tier_no) do nothing;

create table if not exists public.tier_progress (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  points numeric(12,2) not null default 0,
  current_tier integer not null default 1,
  manual_tier integer,
  updated_at timestamptz not null default now()
);
alter table public.tier_progress add column if not exists points numeric(12,2) default 0;
alter table public.tier_progress add column if not exists current_tier integer default 1;
alter table public.tier_progress add column if not exists manual_tier integer;
alter table public.tier_progress add column if not exists updated_at timestamptz default now();

create table if not exists public.tier_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  event_type text not null default 'pagamento',
  new_tier integer not null default 1,
  previous_tier integer not null default 1,
  points_delta numeric(12,2) not null default 0,
  created_at timestamptz not null default now()
);
alter table public.tier_history add column if not exists event_type text default 'pagamento';
alter table public.tier_history add column if not exists new_tier integer default 1;
alter table public.tier_history add column if not exists previous_tier integer default 1;
alter table public.tier_history add column if not exists points_delta numeric(12,2) default 0;
alter table public.tier_history add column if not exists created_at timestamptz default now();

create table if not exists public.tier_settings (
  id integer primary key,
  max_points numeric(12,2) not null default 10000,
  points_per_100 numeric(12,2) not null default 10,
  updated_at timestamptz,
  updated_by uuid
);
alter table public.tier_settings add column if not exists max_points numeric(12,2) default 10000;
alter table public.tier_settings add column if not exists points_per_100 numeric(12,2) default 10;
alter table public.tier_settings add column if not exists updated_at timestamptz;
alter table public.tier_settings add column if not exists updated_by uuid;

insert into public.tier_settings(id,max_points,points_per_100)
values (1,10000,10)
on conflict (id) do nothing;

insert into public.tier_progress(user_id,points,current_tier)
select p.id,0,1 from public.profiles p
on conflict (user_id) do nothing;

-- 6. OUVIDORIA.
create table if not exists public.ouvidoria (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  subject text not null,
  message text not null,
  status text not null default 'Recebida',
  response text,
  responded_at timestamptz,
  responded_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);
alter table public.ouvidoria add column if not exists subject text;
alter table public.ouvidoria add column if not exists message text;
alter table public.ouvidoria add column if not exists status text default 'Recebida';
alter table public.ouvidoria add column if not exists response text;
alter table public.ouvidoria add column if not exists responded_at timestamptz;
alter table public.ouvidoria add column if not exists responded_by uuid;
alter table public.ouvidoria add column if not exists created_at timestamptz default now();

-- 7. INDICES.
create index if not exists entries_created_at_idx on public.entries(created_at desc);
create index if not exists entries_user_id_idx on public.entries(user_id);
create index if not exists entry_payments_entry_id_idx on public.entry_payments(entry_id);
create index if not exists entry_payments_paid_at_idx on public.entry_payments(paid_at desc);
create index if not exists tier_history_created_at_idx on public.tier_history(created_at desc);
create index if not exists ouvidoria_created_at_idx on public.ouvidoria(created_at desc);

-- 8. FUNCAO DE ADMINISTRADOR (evita recursao das politicas RLS).
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role = 'admin'
  );
$$;
revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to authenticated;

-- 9. NOVOS CADASTROS: cria somente o perfil do novo usuario.
-- ON CONFLICT(id) DO NOTHING protege perfis e administradores existentes.
create or replace function public.safadando_criar_perfil_novo_usuario()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_nome text;
  v_cor text;
begin
  v_nome := coalesce(
    nullif(btrim(new.raw_user_meta_data ->> 'username'), ''),
    nullif(btrim(split_part(coalesce(new.email,''),'@',1)), ''),
    'Familiar-' || left(new.id::text,8)
  );
  v_cor := coalesce(nullif(btrim(new.raw_user_meta_data ->> 'color'), ''), 'Azul');

  begin
    insert into public.profiles(id,username,color,role,limite,blocked,approved)
    values(new.id,v_nome,v_cor,'user',500,false,false)
    on conflict (id) do nothing;
  exception when unique_violation then
    insert into public.profiles(id,username,color,role,limite,blocked,approved)
    values(new.id,left(v_nome,45)||'-'||left(new.id::text,8),v_cor,'user',500,false,false)
    on conflict (id) do nothing;
  end;

  insert into public.tier_progress(user_id,points,current_tier)
  values(new.id,0,1)
  on conflict (user_id) do nothing;

  return new;
end;
$$;
revoke all on function public.safadando_criar_perfil_novo_usuario() from public;
drop trigger if exists safadando_auth_user_profile on auth.users;
create trigger safadando_auth_user_profile
after insert on auth.users
for each row execute function public.safadando_criar_perfil_novo_usuario();

-- 10. PONTOS: cada pagamento concede pontos proporcionais.
-- Pontos acumulados NUNCA diminuem, inclusive em caso de estorno da compra.
create or replace function public.safadando_processar_pagamento()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid;
  v_valor_compra numeric(12,2);
  v_total_pago numeric(12,2);
  v_rate numeric(12,2) := 10;
  v_max numeric(12,2) := 10000;
  v_award numeric(12,2);
  v_old_points numeric(12,2) := 0;
  v_new_points numeric(12,2) := 0;
  v_old_tier integer := 1;
  v_calc_tier integer := 1;
  v_new_tier integer := 1;
begin
  select e.user_id,e.valor into v_user_id,v_valor_compra
  from public.entries e where e.id = new.entry_id;

  if v_user_id is null then
    raise exception 'Compra vinculada ao pagamento nao encontrada.';
  end if;

  select coalesce(s.points_per_100,10),coalesce(s.max_points,10000)
  into v_rate,v_max from public.tier_settings s where s.id=1;
  v_rate := coalesce(v_rate,10);
  v_max := coalesce(v_max,10000);

  v_award := round((new.amount * v_rate / 100.0)::numeric,2);

  insert into public.tier_progress(user_id,points,current_tier)
  values(v_user_id,0,1)
  on conflict(user_id) do nothing;

  select coalesce(tp.points,0),coalesce(tp.current_tier,1)
  into v_old_points,v_old_tier
  from public.tier_progress tp where tp.user_id=v_user_id
  for update;

  v_new_points := least(v_max,v_old_points+v_award);

  select coalesce(max(tc.tier_no),1) into v_calc_tier
  from public.tier_config tc where tc.min_points <= v_new_points;

  -- Mantem o nivel atual ou sobe; nunca reduz nivel automaticamente.
  v_new_tier := greatest(v_old_tier,v_calc_tier);

  update public.tier_progress
  set points=v_new_points,current_tier=v_new_tier,updated_at=now()
  where user_id=v_user_id;

  if v_new_points > v_old_points then
    insert into public.tier_history(user_id,event_type,new_tier,previous_tier,points_delta,created_at)
    values(v_user_id,'pagamento',v_new_tier,v_old_tier,v_new_points-v_old_points,now());
  end if;

  select coalesce(sum(ep.amount),0) into v_total_pago
  from public.entry_payments ep where ep.entry_id=new.entry_id;

  update public.entries e
  set pago = (coalesce(e.pago,false) or v_total_pago >= v_valor_compra),
      pago_em = case
        when coalesce(e.pago,false) then e.pago_em
        when v_total_pago >= v_valor_compra then coalesce(e.pago_em,now())
        else e.pago_em
      end
  where e.id=new.entry_id;

  return new;
end;
$$;

drop trigger if exists safadando_after_entry_payment on public.entry_payments;
create trigger safadando_after_entry_payment
after insert on public.entry_payments
for each row execute function public.safadando_processar_pagamento();

-- 11. RLS: todos os familiares autenticados consultam os dados compartilhados.
-- Somente administradores fazem alteracoes financeiras e administrativas.
-- Remove politicas antigas dessas tabelas para evitar permissoes conflitantes.
do $$
declare
  pol record;
begin
  for pol in
    select schemaname, tablename, policyname
    from pg_policies
    where schemaname = 'public'
      and tablename = any (array['profiles','entries','categories','entry_payments','tier_config','tier_progress','tier_history','tier_settings','ouvidoria'])
  loop
    execute format('drop policy if exists %I on %I.%I', pol.policyname, pol.schemaname, pol.tablename);
  end loop;
end $$;

alter table public.profiles enable row level security;
alter table public.entries enable row level security;
alter table public.categories enable row level security;
alter table public.entry_payments enable row level security;
alter table public.tier_config enable row level security;
alter table public.tier_progress enable row level security;
alter table public.tier_history enable row level security;
alter table public.tier_settings enable row level security;
alter table public.ouvidoria enable row level security;

-- Perfis.
drop policy if exists profiles_read_self_or_admin on public.profiles;
drop policy if exists profiles_read_authenticated_all on public.profiles;
drop policy if exists profiles_update_admin on public.profiles;
create policy profiles_read_authenticated_all on public.profiles
for select to authenticated using (true);
create policy profiles_update_admin on public.profiles
for update to authenticated using ((select public.is_admin()))
with check ((select public.is_admin()));

-- Compras.
drop policy if exists entries_read_self_or_admin on public.entries;
drop policy if exists entries_read_authenticated_all on public.entries;
drop policy if exists entries_insert_admin on public.entries;
drop policy if exists entries_update_admin on public.entries;
create policy entries_read_authenticated_all on public.entries
for select to authenticated using (true);
create policy entries_insert_admin on public.entries
for insert to authenticated with check ((select public.is_admin()));
create policy entries_update_admin on public.entries
for update to authenticated using ((select public.is_admin()))
with check ((select public.is_admin()));

-- Categorias.
drop policy if exists categories_read_authenticated on public.categories;
drop policy if exists categories_admin_all on public.categories;
create policy categories_read_authenticated on public.categories
for select to authenticated using (true);
create policy categories_admin_all on public.categories
for all to authenticated using ((select public.is_admin()))
with check ((select public.is_admin()));

-- Pagamentos: leitura para todos, registro somente por administrador.
drop policy if exists entry_payments_read_authenticated on public.entry_payments;
drop policy if exists entry_payments_insert_admin on public.entry_payments;
create policy entry_payments_read_authenticated on public.entry_payments
for select to authenticated using (true);
create policy entry_payments_insert_admin on public.entry_payments
for insert to authenticated with check ((select public.is_admin()));

-- Niveis e configuracoes.
drop policy if exists tier_config_read_authenticated on public.tier_config;
drop policy if exists tier_config_update_admin on public.tier_config;
create policy tier_config_read_authenticated on public.tier_config
for select to authenticated using (true);
create policy tier_config_update_admin on public.tier_config
for update to authenticated using ((select public.is_admin()))
with check ((select public.is_admin()));

drop policy if exists tier_progress_read_authenticated on public.tier_progress;
drop policy if exists tier_progress_update_admin on public.tier_progress;
create policy tier_progress_read_authenticated on public.tier_progress
for select to authenticated using (true);
create policy tier_progress_update_admin on public.tier_progress
for update to authenticated using ((select public.is_admin()))
with check ((select public.is_admin()));

drop policy if exists tier_history_read_authenticated on public.tier_history;
create policy tier_history_read_authenticated on public.tier_history
for select to authenticated using (true);

drop policy if exists tier_settings_read_authenticated on public.tier_settings;
drop policy if exists tier_settings_update_admin on public.tier_settings;
create policy tier_settings_read_authenticated on public.tier_settings
for select to authenticated using (true);
create policy tier_settings_update_admin on public.tier_settings
for update to authenticated using ((select public.is_admin()))
with check ((select public.is_admin()));

-- Ouvidoria: cada familiar ve a propria; administradores veem todas.
drop policy if exists ouvidoria_read_owner_or_admin on public.ouvidoria;
drop policy if exists ouvidoria_insert_owner on public.ouvidoria;
drop policy if exists ouvidoria_update_admin on public.ouvidoria;
create policy ouvidoria_read_owner_or_admin on public.ouvidoria
for select to authenticated
using (user_id=(select auth.uid()) or (select public.is_admin()));
create policy ouvidoria_insert_owner on public.ouvidoria
for insert to authenticated with check (user_id=(select auth.uid()));
create policy ouvidoria_update_admin on public.ouvidoria
for update to authenticated using ((select public.is_admin()))
with check ((select public.is_admin()));

-- Permissoes de tabela para o papel autenticado.
grant usage on schema public to authenticated;
grant select,update on public.profiles to authenticated;
grant select,insert,update on public.entries to authenticated;
grant select,insert,update,delete on public.categories to authenticated;
grant select,insert on public.entry_payments to authenticated;
grant select,update on public.tier_config to authenticated;
grant select,update on public.tier_progress to authenticated;
grant select on public.tier_history to authenticated;
grant select,update on public.tier_settings to authenticated;
grant select,insert,update on public.ouvidoria to authenticated;

commit;

-- CONFERENCIA FINAL: deve mostrar os dois administradores como role=admin.
select id,username,role,approved from public.profiles order by username;
