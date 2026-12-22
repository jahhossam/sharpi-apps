-- Free-trial sharing campaign settings, tracked campaign link, and admin-only image uploads.
create or replace function public.admin_get_free_trial_share_campaign()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, marketing_private
as $$
declare v jsonb;
begin
  if lower(coalesce(auth.jwt()->>'email','')) <> 'hossamlykoboss@gmail.com' then
    raise exception 'Admin access required';
  end if;
  select setting_value into v
  from marketing_private.marketing_settings
  where setting_key='free_trial_share_campaign';
  return coalesce(v, jsonb_build_object('is_active',false,'message','','photo_url','','public_code',''));
end;
$$;

create or replace function public.admin_save_free_trial_share_campaign(
  p_is_active boolean,
  p_message text,
  p_photo_url text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, marketing_private
as $$
declare
  v_message text := coalesce(p_message,'');
  v_photo text := coalesce(p_photo_url,'');
  v_code text;
begin
  if lower(coalesce(auth.jwt()->>'email','')) <> 'hossamlykoboss@gmail.com' then
    raise exception 'Admin access required';
  end if;
  if length(v_message) > 1200 then raise exception 'Campaign message is too long'; end if;
  if p_is_active and (length(trim(v_message)) = 0 or v_photo = '') then
    raise exception 'Add a campaign message and photo before activating the sharing gate';
  end if;
  if v_photo <> '' and v_photo !~ '^https://wkdewqwqhopbwygsfdav\.supabase\.co/storage/v1/object/public/avatars/free-trial-campaign/' then
    raise exception 'Campaign photo must be uploaded to the approved campaign storage path';
  end if;

  select setting_value->>'public_code' into v_code
  from marketing_private.marketing_settings
  where setting_key='free_trial_share_campaign';

  if v_code is null or v_code !~ '^[a-f0-9]{16}$' then
    select public_code into v_code
    from marketing_private.marketing_links
    where created_by='free_trial_share_campaign'
    order by created_at desc limit 1;
  end if;

  if v_code is null then
    v_code := encode(extensions.gen_random_bytes(8),'hex');
    insert into marketing_private.marketing_links
      (public_code, affiliate_code, campaign_id, batch_request_id, link_type, destination_url, is_active, created_by)
    values
      (v_code, null, null, null, 'campaign',
       'https://jahhossam.github.io/sharpi-apps/predictor/index.html',
       coalesce(p_is_active,false), 'free_trial_share_campaign');
  else
    update marketing_private.marketing_links
    set is_active=coalesce(p_is_active,false), updated_at=now()
    where public_code=v_code and created_by='free_trial_share_campaign';
  end if;

  insert into marketing_private.marketing_settings(setting_key,setting_value,updated_by,updated_at)
  values (
    'free_trial_share_campaign',
    jsonb_build_object(
      'is_active',coalesce(p_is_active,false),
      'message',v_message,
      'photo_url',v_photo,
      'public_code',v_code
    ),
    auth.uid(),now()
  )
  on conflict(setting_key) do update
    set setting_value=excluded.setting_value,updated_by=excluded.updated_by,updated_at=now();

  return jsonb_build_object('ok',true,'public_code',v_code);
end;
$$;

create or replace function public.predictor_get_free_trial_share_campaign()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, marketing_private
as $$
declare v jsonb;
begin
  select setting_value into v
  from marketing_private.marketing_settings
  where setting_key='free_trial_share_campaign';
  if v is null then
    return jsonb_build_object('is_active',false,'message','','photo_url','','public_code','');
  end if;
  return jsonb_build_object(
    'is_active',coalesce((v->>'is_active')::boolean,false),
    'message',coalesce(v->>'message',''),
    'photo_url',coalesce(v->>'photo_url',''),
    'public_code',coalesce(v->>'public_code','')
  );
end;
$$;

revoke all on function public.admin_get_free_trial_share_campaign() from public, anon, authenticated;
revoke all on function public.admin_save_free_trial_share_campaign(boolean,text,text) from public, anon, authenticated;
grant execute on function public.admin_get_free_trial_share_campaign() to authenticated;
grant execute on function public.admin_save_free_trial_share_campaign(boolean,text,text) to authenticated;
revoke all on function public.predictor_get_free_trial_share_campaign() from public;
grant execute on function public.predictor_get_free_trial_share_campaign() to anon, authenticated;

drop policy if exists "Admin uploads free trial campaign images" on storage.objects;
create policy "Admin uploads free trial campaign images"
on storage.objects for insert to authenticated
with check (
  bucket_id='avatars'
  and name like 'free-trial-campaign/%'
  and lower(coalesce(auth.jwt()->>'email',''))='hossamlykoboss@gmail.com'
);
