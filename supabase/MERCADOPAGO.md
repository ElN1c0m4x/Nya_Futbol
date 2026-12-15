# Cobrar con Mercado Pago en el carrito

Todo el código ya está hecho. Falta lo que **solo puede hacer el dueño de la cuenta**: crear las credenciales en Mercado Pago y cargarlas en Supabase. Nunca pegues las credenciales en el código, en un chat ni en un archivo del repositorio.

## Cómo funciona

1. El cliente arma el carrito, elige **Mercado Pago** y toca **Pagar con Mercado Pago**.
2. La web guarda el pedido (código `NYA-XXXXX`) y llama a la función `mp-crear-pago`.
3. La función toma los **precios y el stock de la base**, no del navegador, y crea el pago en Mercado Pago.
4. El cliente paga en Mercado Pago y vuelve a la web.
5. Mercado Pago avisa a la función `mp-webhook`, que verifica la firma, consulta el pago y, si está aprobado, marca el pedido como **Pagado** y **descuenta el stock**.
6. En el panel, el pedido aparece en **Pedidos** con "Mercado Pago (pago MP #…)".

> Los productos tienen que tener **precio cargado**. Si alguno no tiene, el carrito no deja pagar con Mercado Pago y ofrece WhatsApp.

## Paso 1: Credenciales en Mercado Pago

1. Entrá a <https://www.mercadopago.com.ar/developers/panel/app> con la cuenta que va a cobrar.
2. **Crear aplicación** → tipo de pago online → **Checkout Pro**.
3. Para probar, usá las **credenciales de prueba** y copiá el **Access Token** (empieza con `APP_USR-` o `TEST-`).
4. Cuando todo ande, repetí con las **credenciales de producción**.

## Paso 2: Cargar los secretos en Supabase

Supabase → proyecto **nya-futbol** → **Edge Functions** → **Secrets** → **Add new secret**:

| Nombre | Valor |
|---|---|
| `MP_ACCESS_TOKEN` | El Access Token del paso 1 |
| `SITIO_URL` | `https://eln1c0m4x.github.io/Nya_Futbol/` |
| `MP_WEBHOOK_SECRET` | La clave secreta del paso 3 (la cargás después) |

## Paso 3: Avisos de pago (Webhooks)

1. En tu aplicación de Mercado Pago → **Webhooks** → **Configurar notificaciones**.
2. URL (modo de prueba y producción): `https://yjrppaeoyirdtafilcdw.supabase.co/functions/v1/mp-webhook`
3. Evento: **Pagos**. Guardá.
4. Copiá la **clave secreta** que muestra y cargala en Supabase como `MP_WEBHOOK_SECRET` (paso 2).

## Paso 4: Las funciones en Supabase (ya hecho)

`mp-crear-pago` y `mp-webhook` ya están subidas en Supabase → **Edge Functions**, con **Verify JWT apagado**. Tiene que estar apagado porque la web y Mercado Pago no mandan sesión de usuario; cada función hace sus propios controles (firma, precios de la base, estado del pedido). Sin los secretos del paso 2 responden "no configurado" y no hacen nada.

Si algún día cambia el código (`supabase/functions/...`), se vuelven a subir desde el mismo editor de Supabase o con la CLI:

```
npx supabase functions deploy mp-crear-pago --no-verify-jwt --project-ref yjrppaeoyirdtafilcdw
npx supabase functions deploy mp-webhook --no-verify-jwt --project-ref yjrppaeoyirdtafilcdw
```

## Paso 5: Activarlo

Panel → **Productos** → **Datos de pago** → tildá **Cobrar con Mercado Pago en el carrito** → Guardar.

## Paso 6: Probar

Con las credenciales de prueba, hacé una compra desde la web usando las [tarjetas de prueba](https://www.mercadopago.com.ar/developers/es/docs/checkout-pro/additional-content/your-integrations/test/cards) (titular `APRO` = aprobado). Revisá que el pedido pase a **Pagado** y que baje el stock. Después cambiá a las credenciales de producción.

## Si algo falla

- **"Mercado Pago todavía no está configurado"**: falta `MP_ACCESS_TOKEN`.
- **El pedido queda en "Esperando pago" aunque se pagó**: revisá la URL del webhook y `MP_WEBHOOK_SECRET`. En Supabase → Edge Functions → `mp-webhook` → **Logs**.
- **Nota "[Pagado por MP pero no se pudo descontar stock…]"**: otra venta se llevó la última unidad. Coordiná con el cliente: cambio de talle o devolución desde Mercado Pago.
- Para apagarlo, destildá la opción del paso 5. Los pedidos ya creados no se tocan.
