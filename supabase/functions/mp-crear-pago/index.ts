// Crea el pago de Mercado Pago (Checkout Pro) para un pedido de la web.
// La web solo manda el código del pedido: los precios salen de la base, nunca del navegador.
// Secretos (los carga el dueño en Supabase, nunca van en el código):
//   MP_ACCESS_TOKEN  → Access Token de producción (o de prueba) de Mercado Pago
//   SITIO_URL        → https://eln1c0m4x.github.io/Nya_Futbol/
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

const SITIO = Deno.env.get("SITIO_URL") ?? "https://eln1c0m4x.github.io/Nya_Futbol/";
const ORIGEN = new URL(SITIO).origin;
const cors = {
  "Access-Control-Allow-Origin": ORIGEN,
  "Access-Control-Allow-Headers": "content-type, apikey, authorization, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Método no permitido" }, 405);

  const token = Deno.env.get("MP_ACCESS_TOKEN");
  if (!token) return json({ error: "Mercado Pago todavía no está configurado." }, 503);

  let codigo = "";
  try { codigo = String((await req.json()).codigo || ""); } catch { /* cuerpo inválido */ }
  if (!/^NYA-[A-Z0-9]{5}$/.test(codigo)) return json({ error: "Pedido inválido." }, 400);

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, claveServidor(), { auth: { persistSession: false } });
  const { data: ped } = await sb.from("pedidos").select("*").eq("codigo", codigo).maybeSingle();
  if (!ped) return json({ error: "No encontramos el pedido." }, 404);
  if (ped.canal !== "web" || !["nuevo", "pendiente_pago"].includes(ped.estado)) return json({ error: "Este pedido ya no se puede pagar online." }, 409);
  if (Date.now() - new Date(ped.creado).getTime() > 2 * 60 * 60 * 1000) return json({ error: "El pedido venció. Armalo de nuevo desde el carrito." }, 409);

  // Precios y stock reales desde la base
  const ids = [...new Set((ped.items as { id: string }[]).map((i) => i.id))];
  const { data: prods } = await sb.from("productos").select("id,nombre,precio,talles,activo").in("id", ids);
  const porId = Object.fromEntries((prods ?? []).map((p) => [p.id, p]));
  const items = [];
  let total = 0;
  for (const i of ped.items as { id: string; talle: string; q: number }[]) {
    const p = porId[i.id];
    const q = Math.max(1, Math.min(20, Number(i.q) || 1));
    if (!p || !p.activo) return json({ error: "Un producto del pedido ya no está disponible." }, 409);
    if (typeof p.precio !== "number" || p.precio <= 0) return json({ error: `“${p.nombre}” no tiene precio cargado: consultá por WhatsApp.` }, 409);
    const st = p.talles && Object.keys(p.talles).length ? p.talles : null;
    if (st && (Number(st[i.talle]) || 0) < q) return json({ error: `No hay stock suficiente de “${p.nombre}” talle ${i.talle}.` }, 409);
    items.push({ id: p.id, title: `${p.nombre} · Talle ${i.talle}`.slice(0, 250), quantity: q, unit_price: p.precio, currency_id: "ARS" });
    total += p.precio * q;
  }

  const volver = (r: string) => `${SITIO}?pago=${r}&pedido=${codigo}`;
  const pref = await fetch("https://api.mercadopago.com/checkout/preferences", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json", "X-Idempotency-Key": crypto.randomUUID() },
    body: JSON.stringify({
      items,
      external_reference: codigo,
      back_urls: { success: volver("ok"), pending: volver("pendiente"), failure: volver("error") },
      auto_return: "approved",
      notification_url: `${Deno.env.get("SUPABASE_URL")}/functions/v1/mp-webhook`,
      statement_descriptor: "NYA FUTBOL",
      expires: true,
      expiration_date_to: new Date(Date.now() + 2 * 60 * 60 * 1000).toISOString(),
    }),
  });
  if (!pref.ok) {
    console.error("MP preferencia", pref.status, await pref.text());
    return json({ error: "Mercado Pago no respondió. Probá de nuevo o pagá por transferencia." }, 502);
  }
  const p = await pref.json();
  await sb.from("pedidos").update({ pago: "mercadopago", estado: "pendiente_pago", total, mp_preferencia: p.id, actualizado: new Date().toISOString() }).eq("id", ped.id);
  return json({ url: p.init_point });
});
