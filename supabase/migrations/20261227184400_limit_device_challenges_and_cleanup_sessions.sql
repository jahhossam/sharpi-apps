create or replace function public.predictor_device_create_challenge(p_user_id text,p_challenge_hash text)
returns boolean
language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $$
declare v_active_count integer;
begin
  if not exists(select 1 from marketing_private.predictor_device_credentials
                where user_id=btrim(p_user_id) and revoked_at is null) then return false; end if;
  select count(*) into v_active_count
    from marketing_private.predictor_device_challenges
   where user_id=btrim(p_user_id)
     and created_at>now()-interval '2 minutes'
     and consumed_at is null and expires_at>now();
  if v_active_count>=10 then return false; end if;
  delete from marketing_private.predictor_device_challenges
   where user_id=btrim(p_user_id) and (expires_at<now() or consumed_at is not null);
  insert into marketing_private.predictor_device_challenges(user_id,challenge_hash,expires_at)
  values (btrim(p_user_id),p_challenge_hash,now()+interval '2 minutes');
  return true;
end;
$$;

create or replace function public.predictor_device_create_session(
  p_user_id text,p_token_hash text,p_expires_at timestamptz
) returns boolean
language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $$
begin
  if not exists(select 1 from marketing_private.predictor_device_credentials
                where user_id=btrim(p_user_id) and revoked_at is null) then return false; end if;
  delete from marketing_private.predictor_device_sessions
   where user_id=btrim(p_user_id) and expires_at<now()-interval '30 days';
  insert into marketing_private.predictor_device_sessions(user_id,token_hash,expires_at)
  values (btrim(p_user_id),p_token_hash,p_expires_at);
  update marketing_private.predictor_device_credentials set last_seen_at=now()
   where user_id=btrim(p_user_id);
  return true;
end;
$$;

revoke all on function public.predictor_device_create_challenge(text,text) from public,anon,authenticated;
revoke all on function public.predictor_device_create_session(text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.predictor_device_create_challenge(text,text) to service_role;
grant execute on function public.predictor_device_create_session(text,text,timestamptz) to service_role;