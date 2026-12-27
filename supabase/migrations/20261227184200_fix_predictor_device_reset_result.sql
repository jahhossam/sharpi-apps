create or replace function public.admin_reset_predictor_device(p_user_id text)
returns boolean
language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $$
declare
  v_changed boolean := false;
begin
  update marketing_private.predictor_device_credentials
     set revoked_at=now()
   where user_id=btrim(p_user_id) and revoked_at is null;
  v_changed := found;
  update marketing_private.predictor_device_sessions
     set revoked_at=now()
   where user_id=btrim(p_user_id) and revoked_at is null;
  v_changed := v_changed or found;
  return v_changed;
end;
$$;
revoke all on function public.admin_reset_predictor_device(text) from public, anon, authenticated;
grant execute on function public.admin_reset_predictor_device(text) to service_role;