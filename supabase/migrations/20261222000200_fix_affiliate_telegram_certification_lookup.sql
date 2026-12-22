-- Use the Admin-managed affiliate marketing certification as the source of truth
-- for access to the private Telegram group. The affiliates.verified column is
-- unrelated to the Admin certification control in the affiliate management UI.

CREATE OR REPLACE FUNCTION public.affiliate_get_private_group_link(p_token_hash text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'marketing_private'
AS $function$
DECLARE
  v_aff public.affiliates%rowtype;
  v_is_certified boolean := false;
  v_url text;
BEGIN
  IF p_token_hash !~ '^[a-f0-9]{64}$' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'session');
  END IF;

  SELECT a.*
  INTO v_aff
  FROM marketing_private.affiliate_auth_sessions s
  JOIN public.affiliates a ON a.id = s.affiliate_id
  WHERE s.token_hash = p_token_hash
    AND s.revoked_at IS NULL
    AND s.expires_at > now()
    AND coalesce(a.active, true) = true
  ORDER BY s.created_at DESC
  LIMIT 1;

  IF v_aff.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'session');
  END IF;

  SELECT coalesce(mp.is_certified, false)
  INTO v_is_certified
  FROM marketing_private.affiliate_marketing_profiles mp
  WHERE mp.affiliate_code = v_aff.code;

  IF coalesce(v_is_certified, false) IS NOT TRUE THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'certification');
  END IF;

  SELECT setting_value->>'affiliate_url'
  INTO v_url
  FROM marketing_private.marketing_settings
  WHERE setting_key = 'whatsapp_groups';

  IF coalesce(btrim(v_url), '') = '' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'link_unconfigured');
  END IF;

  RETURN jsonb_build_object('ok', true, 'url', v_url);
END;
$function$;
