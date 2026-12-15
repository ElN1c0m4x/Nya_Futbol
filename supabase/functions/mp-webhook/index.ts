// Recibe el aviso de Mercado Pago cuando cambia un pago.
// No confía en lo que llega: verifica la firma y vuelve a consultar el pago a la API de Mercado Pago.
// Secretos (los carga el dueño en Supabase):
//   MP_ACCESS_TOKEN    → el mismo Access Token que usa mp-crear-pago
//   MP_WEBHOOK_SECRET  → "Clave secreta" de Webhooks en el panel de Mercado Pago
import { createClient } from "npm:@supabase/supabase-js@2.120.0";

// Clave de servidor que Supabase inyecta en la función (formato viejo o nuevo de claves)
function claveServidor(): string {
  const vieja = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (vieja) return vieja;
  try {
    const o = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
    return o.default ?? Object.values(o)[0] ?? "";
  } catch { return ""; }
}

const ok = (t = "ok") => new Response(t, { status: 200 });

async function hmacHex(clave: string, texto: string) {
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode(clave), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const firma = await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(texto));
  return [...new Uint8Array(firma)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("Método no permitido", { status: 405 });
  const token = Deno.env.get("MP_ACCESS_TOKEN"), secreto = Deno.env.get("MP_WEBHOOK_SECRET");
  if (!token || !secreto) return new Response("No configurado", { status: 503 });

  const url = new URL(req.url);
  let cuerpo: { type?: string; data?: { id?: string | number } } = {};
  try { cuerpo = await req.json(); } catch { /* algunos avisos vienen solo por query */ }
  const tipo = cuerpo.type ?? url.searchParams.get("type") ?? url.searchParams.get("topic");
  const pagoId = String(cuerpo.data?.id ?? url.searchParams.get("data.id") ?? url.searchParams.get("id") ?? "");
  if (tipo !== "payment" || !/^\d+$/.test(pagoId)) return ok("ignorado");

  // Firma: x-signature = "ts=...,v1=..." sobre "id:<data.id>;request-id:<x-request-id>;ts:<ts>;"
  const partes = Object.fromEntries((req.headers.get("x-signature") ?? "").split(",").map((p) => p.trim().split("=")));
  const manifiesto = `id:${url.searchParams.get("data.id") ?? pagoId};request-id:${req.headers.get("x-request-id") ?? ""};ts:${partes.ts ?? ""};`;
  if (!partes.v1 || (await hmacHex(secreto, manifiesto)) !== partes.v1) return new Response("Firma inválida", { status: 401 });

  // El dato que vale es el que devuelve la API de Mercado Pago
  const r = await fetch(`https://api.mercadopago.com/v1/payments/${pagoId}`, { headers: { Authorization: `Bearer ${token}` } });
  if (!r.ok) { console.error("MP pago", pagoId, r.status); return new Response("Reintentar", { status: 502 }); }
  const pago = await r.json();
  const codigo = String(pago.external_reference ?? "");
  if (!/^NYA-[A-Z0-9]{5}$/.test(codigo) || pago.currency_id !== "ARS") return ok("sin pedido");

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, claveServidor(), { auth: { persistSession: false } });
  const { data, error } = await sb.rpc("pedido_pago_mp", { p_codigo: codigo, p_pago_id: pagoId, p_estado_mp: String(pago.status), p_monto: Number(pago.transaction_amount) || 0 });
  if (error) { console.error("pedido_pago_mp", error.message); return new Response("Reintentar", { status: 500 }); }
  console.log("MP", codigo, pago.status, data);
  return ok();
});
