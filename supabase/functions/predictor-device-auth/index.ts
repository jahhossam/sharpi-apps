import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function response(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
function toBase64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}
function fromBase64Url(value: string): Uint8Array {
  const normalized = value.replace(/-/g, "+").replace(/_/g, "/");
  const binary = atob(normalized + "=".repeat((4 - normalized.length % 4) % 4));
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}
async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}
function validPublicJwk(jwk: any): boolean {
  return !!jwk && jwk.kty === "EC" && jwk.crv === "P-256" &&
    typeof jwk.x === "string" && typeof jwk.y === "string" && !("d" in jwk);
}
async function keyThumbprint(jwk: any): Promise<string> {
  return await sha256(JSON.stringify({ crv: jwk.crv, kty: jwk.kty, x: jwk.x, y: jwk.y }));
}
async function createSession(userId: string) {
  const token = toBase64Url(crypto.getRandomValues(new Uint8Array(32)));
  const expiresAt = new Date(Date.now() + 12 * 60 * 60 * 1000).toISOString();
  const { data, error } = await admin.rpc("predictor_device_create_session", {
    p_user_id: userId, p_token_hash: await sha256(token), p_expires_at: expiresAt,
  });
  if (error) throw error;
  if (data !== true) throw new Error("Could not establish a trusted device session.");
  return { sessionToken: token, expiresAt };
}
async function requireSession(userId: string, token: string) {
  if (!userId || !token || token.length < 30) throw new Error("Device session is missing. Reopen Predictor on your trusted device.");
  const { data, error } = await admin.rpc("predictor_device_validate_session", {
    p_user_id: userId, p_token_hash: await sha256(token),
  });
  if (error) throw error;
  if (data !== true) throw new Error("This device session is no longer valid. Reconnect your trusted device or contact support.");
}
async function beginAuthentication(userId: string) {
  const { data: keyData, error: keyError } = await admin.rpc("predictor_device_get_key", { p_user_id: userId });
  if (keyError) throw keyError;
  if (!keyData?.public_key_jwk) throw new Error("No trusted device is registered for this account.");
  const challenge = toBase64Url(crypto.getRandomValues(new Uint8Array(32)));
  const { data, error } = await admin.rpc("predictor_device_create_challenge", {
    p_user_id: userId, p_challenge_hash: await sha256(challenge),
  });
  if (error) throw error;
  if (data !== true) throw new Error("Could not start device verification.");
  return { challenge };
}
async function verifyAuthentication(userId: string, challenge: string, signature: string) {
  if (!challenge || !signature) throw new Error("Device proof is incomplete.");
  const { data: keyData, error: keyError } = await admin.rpc("predictor_device_get_key", { p_user_id: userId });
  if (keyError) throw keyError;
  const jwk = keyData?.public_key_jwk;
  if (!validPublicJwk(jwk)) throw new Error("Trusted device key is unavailable.");
  const publicKey = await crypto.subtle.importKey("jwk", jwk, { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]);
  const verified = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" }, publicKey, fromBase64Url(signature), new TextEncoder().encode(challenge),
  );
  if (!verified) throw new Error("This device could not prove it is trusted.");
  const { data: consumed, error: consumeError } = await admin.rpc("predictor_device_consume_challenge", {
    p_user_id: userId, p_challenge_hash: await sha256(challenge),
  });
  if (consumeError) throw consumeError;
  if (consumed !== true) throw new Error("Device verification expired. Please try again.");
  return await createSession(userId);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return response({ ok: false, message: "Method not allowed." }, 405);
  try {
    const body = await req.json();
    const action = String(body?.action || "");
    const userId = String(body?.userId || "").trim();

    if (action === "register") {
      const account = body?.account || {};
      const publicJwk = body?.publicKeyJwk;
      if (!userId || !validPublicJwk(publicJwk)) return response({ ok: false, message: "Account or device details are invalid." }, 400);
      const thumbprint = await keyThumbprint(publicJwk);
      const { data: existingKey, error: existingError } = await admin.rpc("predictor_device_get_key", { p_user_id: userId });
      if (existingError) throw existingError;
      if (existingKey?.public_key_jwk) {
        if (existingKey.key_thumbprint !== thumbprint) {
          return response({ ok: false, code: "DEVICE_ALREADY_BOUND", message: "This Predictor account is already trusted on another device. Contact support if you have replaced or lost that device." }, 409);
        }
        return response({ ok: true, needsAuthentication: true });
      }
      const { error: accountError } = await admin.rpc("predictor_register_account_with_attribution", {
        p_user_id: userId,
        p_user_name: String(account.name || "Predictor customer"),
        p_user_email: String(account.email || ""),
        p_user_whatsapp: String(account.whatsapp || ""),
        p_marketing_link_code: String(body.marketingLinkCode || ""),
        p_affiliate_code: String(body.affiliateCode || ""),
      });
      if (accountError) throw accountError;
      const { data: bindResult, error: bindError } = await admin.rpc("predictor_device_bind", {
        p_user_id: userId, p_public_key_jwk: publicJwk, p_key_thumbprint: thumbprint,
      });
      if (bindError) throw bindError;
      if (bindResult === "device_already_bound") {
        return response({ ok: false, code: "DEVICE_ALREADY_BOUND", message: "This Predictor account was registered from another device first. Contact support if you need a device reset." }, 409);
      }
      if (bindResult === "same_device") return response({ ok: true, needsAuthentication: true });
      return response({ ok: true, bound: true, ...(await createSession(userId)) });
    }

    if (action === "begin_auth") {
      if (!userId) return response({ ok: false, message: "Account ID is required." }, 400);
      return response({ ok: true, ...(await beginAuthentication(userId)) });
    }
    if (action === "verify_auth") {
      if (!userId) return response({ ok: false, message: "Account ID is required." }, 400);
      return response({ ok: true, ...(await verifyAuthentication(userId, String(body.challenge || ""), String(body.signature || ""))) });
    }

    if (action === "admin_reset_device") {
      const authorization = req.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer\s+(.+)$/i);
      if (!match) return response({ ok: false, message: "Admin authentication is required." }, 401);
      const { data: authData, error: authError } = await admin.auth.getUser(match[1]);
      const adminUser = authData?.user;
      if (authError || !adminUser || String(adminUser.email || "").toLowerCase() !== "hossamlykoboss@gmail.com" || !adminUser.email_confirmed_at) {
        return response({ ok: false, message: "You are not authorized to reset Predictor devices." }, 403);
      }
      if (!userId || userId.length > 200) return response({ ok: false, message: "A valid Predictor account ID is required." }, 400);
      const { data: reset, error: resetError } = await admin.rpc("admin_reset_predictor_device", { p_user_id: userId });
      if (resetError) throw resetError;
      return response({ ok: true, reset: reset === true });
    }

    await requireSession(userId, String(body.sessionToken || ""));

    if (action === "sync_account") {
      const { error } = await admin.rpc("predictor_register_account_with_attribution", {
        p_user_id: userId,
        p_user_name: String(body.name || "Predictor customer"),
        p_user_email: String(body.email || ""),
        p_user_whatsapp: String(body.whatsapp || ""),
        p_marketing_link_code: String(body.marketingLinkCode || ""),
        p_affiliate_code: String(body.affiliateCode || ""),
      });
      if (error) throw error;
      return response({ ok: true });
    }
    if (action === "account_status") {
      const { data, error } = await admin.rpc("predictor_get_account_access_status", {
        p_user_id: userId, p_user_whatsapp: String(body.whatsapp || ""),
      });
      if (error) throw error;
      return response({ ok: true, data });
    }
    if (action === "access_check") {
      const { data, error } = await admin.rpc("predictor_user_access_check", {
        p_user_id: userId, p_user_whatsapp: String(body.whatsapp || ""),
      });
      if (error) throw error;
      return response({ ok: true, data });
    }
    if (action === "redeem_access_code") {
      const { data, error } = await admin.rpc("predictor_redeem_access_code", {
        p_user_id: userId, p_user_whatsapp: String(body.whatsapp || ""), p_code: String(body.code || ""),
      });
      if (error) throw error;
      return response({ ok: true, data });
    }
    return response({ ok: false, message: "Unknown device-auth action." }, 400);
  } catch (error) {
    const message = error instanceof Error ? error.message : "Device authentication failed.";
    return response({ ok: false, message }, 400);
  }
});
