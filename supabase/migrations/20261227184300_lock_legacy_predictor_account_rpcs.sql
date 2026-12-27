-- Apply only after the Predictor frontend that uses predictor-device-auth is deployed.
-- The Edge Function invokes these routines with the service_role key.
revoke execute on function public.predictor_register_account(text,text,text,text) from public, anon, authenticated;
revoke execute on function public.predictor_register_account_with_attribution(text,text,text,text,text,text) from public, anon, authenticated;
revoke execute on function public.predictor_get_account_access_status(text,text) from public, anon, authenticated;
revoke execute on function public.predictor_user_access_check(text,text) from public, anon, authenticated;
revoke execute on function public.predictor_redeem_access_code(text,text,text) from public, anon, authenticated;

grant execute on function public.predictor_register_account(text,text,text,text) to service_role;
grant execute on function public.predictor_register_account_with_attribution(text,text,text,text,text,text) to service_role;
grant execute on function public.predictor_get_account_access_status(text,text) to service_role;
grant execute on function public.predictor_user_access_check(text,text) to service_role;
grant execute on function public.predictor_redeem_access_code(text,text,text) to service_role;