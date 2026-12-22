-- Separate Predictor customer Telegram invite from the certified affiliate Telegram invite.
create or replace function public.admin_get_whatsapp_group_settings()
returns jsonb language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $function$
declare v jsonb;
begin
  if lower(coalesce(auth.jwt()->>'email','')) <> 'hossamlykoboss@gmail.com' then raise exception 'Admin access required'; end if;
  select setting_value into v from marketing_private.marketing_settings where setting_key='whatsapp_groups';
  return coalesce(v,jsonb_build_object('customer_url','','customer_telegram_url','','affiliate_url',''));
end;
$function$;

drop function if exists public.admin_save_whatsapp_group_settings(text,text);
create or replace function public.admin_save_whatsapp_group_settings(p_customer_url text,p_affiliate_url text,p_customer_telegram_url text default '')
returns jsonb language plpgsql security definer
set search_path = pg_catalog, marketing_private
as $function$
declare v_customer text:=coalesce(p_customer_url,''); v_affiliate text:=coalesce(p_affiliate_url,''); v_customer_telegram text:=coalesce(p_customer_telegram_url,'');
begin
  if lower(coalesce(auth.jwt()->>'email','')) <> 'hossamlykoboss@gmail.com' then raise exception 'Admin access required'; end if;
  insert into marketing_private.marketing_settings(setting_key,setting_value,updated_by,updated_at)
  values('whatsapp_groups',jsonb_build_object('customer_url',v_customer,'customer_telegram_url',v_customer_telegram,'affiliate_url',v_affiliate),auth.uid(),now())
  on conflict(setting_key) do update set setting_value=excluded.setting_value,updated_by=excluded.updated_by,updated_at=now();
  return jsonb_build_object('ok',true);
end;
$function$;

revoke all on function public.admin_get_whatsapp_group_settings() from public;
grant execute on function public.admin_get_whatsapp_group_settings() to authenticated;
revoke all on function public.admin_save_whatsapp_group_settings(text,text,text) from public, anon;
grant execute on function public.admin_save_whatsapp_group_settings(text,text,text) to authenticated;

create or replace function public.get_predictor_customer_telegram_group_link()
returns jsonb language sql security definer
set search_path = pg_catalog, marketing_private
as $function$
  select jsonb_build_object('url',coalesce(setting_value->>'customer_telegram_url','')) from marketing_private.marketing_settings where setting_key='whatsapp_groups'
  union all select jsonb_build_object('url','') where not exists(select 1 from marketing_private.marketing_settings where setting_key='whatsapp_groups')
  limit 1;
$function$;
revoke all on function public.get_predictor_customer_telegram_group_link() from public;
grant execute on function public.get_predictor_customer_telegram_group_link() to anon, authenticated;
