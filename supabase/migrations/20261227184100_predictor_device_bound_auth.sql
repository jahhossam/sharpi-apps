create table if not exists marketing_private.predictor_device_credentials (
  user_id text primary key,
  public_key_jwk jsonb not null,
  key_thumbprint text not null,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz,
  revoked_at timestamptz
);

create table if not exists marketing_private.predictor_device_challenges (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  challenge_hash text not null unique,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  consumed_at timestamptz
);
create index if not exists predictor_device_challenges_user_created_idx
  on marketing_private.predictor_device_challenges(user_id, created_at desc);

create table if not exists marketing_private.predictor_device_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  token_hash text not null unique,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  revoked_at timestamptz,
  last_seen_at timestamptz
);
create index if not exists predictor_device_sessions_user_idx
  on marketing_private.predictor_device_sessions(user_id, expires_at desc);

alter table marketing_private.predictor_device_credentials enable row level security;
alter table marketing_private.predictor_device_challenges enable row level security;
alter table marketing_private.predictor_device_sessions enable row level security;

revoke all on marketing_private.predictor_device_credentials from public, anon, authenticated;
revoke all on marketing_private.predictor_device_challenges from public, anon, authenticated;
revoke all on marketing_private.predictor_device_sessions from public, anon, authenticated;
grant usage on schema marketing_private to service_role;
grant all on marketing_private.predictor_device_credentials to service_role;
grant all on marketing_private.predictor_device_challenges to service_role;
grant all on marketing_private.predictor_device_sessions to service_role;

create or replace function public.predictor_device_bind(
  p_user_id text, p_public_key_jwk jsonb, p_key_thumbprint text
) returns text
language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $$
declare v_existing marketing_private.predictor_device_credentials%rowtype;
begin
  if nullif(btrim(coalesce(p_user_id,'')),'') is null
     or p_public_key_jwk is null
     or nullif(btrim(coalesce(p_key_thumbprint,'')),'') is null then
    raise exception 'Device registration details are incomplete.';
  end if;
  if not exists(select 1 from marketing_private.predictor_accounts where user_id=btrim(p_user_id)) then
    raise exception 'Predictor account was not found.';
  end if;
  insert into marketing_private.predictor_device_credentials(user_id,public_key_jwk,key_thumbprint)
  values (btrim(p_user_id),p_public_key_jwk,p_key_thumbprint)
  on conflict(user_id) do nothing;
  select * into v_existing
  from marketing_private.predictor_device_credentials
  where user_id=btrim(p_user_id);
  if v_existing.revoked_at is not null then
    update marketing_private.predictor_device_credentials
       set public_key_jwk=p_public_key_jwk,key_thumbprint=p_key_thumbprint,
           created_at=now(),last_seen_at=null,revoked_at=null
     where user_id=btrim(p_user_id);
    return 'bound';
  end if;
  if v_existing.key_thumbprint=p_key_thumbprint then return 'same_device'; end if;
  return 'device_already_bound';
end;
$$;

create or replace function public.predictor_device_get_key(p_user_id text)
returns jsonb language sql security definer
set search_path = pg_catalog, marketing_private
as $$
  select jsonb_build_object('public_key_jwk',public_key_jwk,'key_thumbprint',key_thumbprint)
  from marketing_private.predictor_device_credentials
  where user_id=btrim(p_user_id) and revoked_at is null limit 1;
$$;

create or replace function public.predictor_device_create_challenge(p_user_id text,p_challenge_hash text)
returns boolean language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $$
begin
  if not exists(select 1 from marketing_private.predictor_device_credentials
                where user_id=btrim(p_user_id) and revoked_at is null) then return false; end if;
  delete from marketing_private.predictor_device_challenges
   where user_id=btrim(p_user_id) and (expires_at<now() or consumed_at is not null);
  insert into marketing_private.predictor_device_challenges(user_id,challenge_hash,expires_at)
  values (btrim(p_user_id),p_challenge_hash,now()+interval '2 minutes');
  return true;
end;
$$;

create or replace function public.predictor_device_consume_challenge(p_user_id text,p_challenge_hash text)
returns boolean language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $$
declare v_id uuid;
begin
  update marketing_private.predictor_device_challenges set consumed_at=now()
   where user_id=btrim(p_user_id) and challenge_hash=p_challenge_hash
     and consumed_at is null and expires_at>now()
  returning id into v_id;
  return v_id is not null;
end;
$$;

create or replace function public.predictor_device_create_session(
  p_user_id text,p_token_hash text,p_expires_at timestamptz
) returns boolean language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $$
begin
  if not exists(select 1 from marketing_private.predictor_device_credentials
                where user_id=btrim(p_user_id) and revoked_at is null) then return false; end if;
  insert into marketing_private.predictor_device_sessions(user_id,token_hash,expires_at)
  values (btrim(p_user_id),p_token_hash,p_expires_at);
  update marketing_private.predictor_device_credentials set last_seen_at=now()
   where user_id=btrim(p_user_id);
  return true;
end;
$$;

create or replace function public.predictor_device_validate_session(p_user_id text,p_token_hash text)
returns boolean language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $$
declare v_id uuid;
begin
  update marketing_private.predictor_device_sessions s set last_seen_at=now()
   where s.user_id=btrim(p_user_id) and s.token_hash=p_token_hash
     and s.revoked_at is null and s.expires_at>now()
     and exists(select 1 from marketing_private.predictor_device_credentials c
                where c.user_id=s.user_id and c.revoked_at is null)
  returning s.id into v_id;
  return v_id is not null;
end;
$$;

create or replace function public.admin_reset_predictor_device(p_user_id text)
returns boolean language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $$
declare v_changed boolean := false;
begin
  update marketing_private.predictor_device_credentials set revoked_at=now()
   where user_id=btrim(p_user_id) and revoked_at is null;
  v_changed := found;
  update marketing_private.predictor_device_sessions set revoked_at=now()
   where user_id=btrim(p_user_id) and revoked_at is null;
  v_changed := v_changed or found;
  return v_changed;
end;
$$;

revoke all on function public.predictor_device_bind(text,jsonb,text) from public,anon,authenticated;
revoke all on function public.predictor_device_get_key(text) from public,anon,authenticated;
revoke all on function public.predictor_device_create_challenge(text,text) from public,anon,authenticated;
revoke all on function public.predictor_device_consume_challenge(text,text) from public,anon,authenticated;
revoke all on function public.predictor_device_create_session(text,text,timestamptz) from public,anon,authenticated;
revoke all on function public.predictor_device_validate_session(text,text) from public,anon,authenticated;
revoke all on function public.admin_reset_predictor_device(text) from public,anon,authenticated;
grant execute on function public.predictor_device_bind(text,jsonb,text) to service_role;
grant execute on function public.predictor_device_get_key(text) to service_role;
grant execute on function public.predictor_device_create_challenge(text,text) to service_role;
grant execute on function public.predictor_device_consume_challenge(text,text) to service_role;
grant execute on function public.predictor_device_create_session(text,text,timestamptz) to service_role;
grant execute on function public.predictor_device_validate_session(text,text) to service_role;
grant execute on function public.admin_reset_predictor_device(text) to service_role;
