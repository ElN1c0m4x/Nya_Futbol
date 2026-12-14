# Cargar productos con Supabase

La web lee las camisetas de Supabase (base de datos gratis). El dueño las carga desde `admin.html`, también desde el celular.
Mientras `config.js` esté vacío, la web muestra la lista local de `index.html`.

## 1. Crear el proyecto (una sola vez)
1. Entrar a https://supabase.com y crear una cuenta (plan Free).
2. **New project**. Región: *South America (São Paulo)*. Guardar la contraseña de la base en un lugar seguro (no va en el código).

## 2. Crear las tablas
1. En el proyecto: **SQL Editor** → **New query**.
2. Pegar todo `supabase/esquema.sql` → **Run**.
3. Nueva query: pegar `supabase/productos-iniciales.sql` → **Run** (carga las 24 camisetas actuales; correrlo una sola vez).

## 3. Crear el usuario del dueño
1. **Authentication → Users → Add user → Create new user**: correo y contraseña del dueño, marcar *Auto Confirm User*.
2. **Authentication → Sign In / Providers**: desactivar *Allow new users to sign up* (así nadie más puede crear cuentas).
3. En **SQL Editor**, darle permiso de administrador (cambiar el correo):
   ```sql
   insert into public.admins (user_id)
   select id from auth.users where email = 'correo-del-dueno@ejemplo.com';
   ```

## 4. Conectar la web
1. **Project Settings → API Keys** (o *Data API*): copiar la **Project URL** y la clave **anon / publishable**.
2. Pegarlas en `config.js`:
   ```js
   window.NYA_CONFIG = {
     supabaseUrl: "https://xxxx.supabase.co",
     supabaseAnonKey: "eyJ... o sb_publishable_...",
   };
   ```
   Esa clave es pública: está hecha para ir en la web, y los permisos los controla la base.
   **Nunca** pegar la clave *service_role* / *secret*.
3. Subir el cambio a GitHub. Listo: el panel queda en `https://eln1c0m4x.github.io/Nya_Futbol/admin.html`.

## Uso del panel
- **+ Nuevo producto**: foto (se achica sola), nombre, detalle, marca, precio, categoría, línea y stock por talle.
- Precio vacío → la web muestra "Precio a confirmar". Stock vacío → "Talles a confirmar"; en 0 el talle aparece tachado.
- **Ocultar** saca el producto de la web sin borrarlo. **Orden**: número menor aparece primero.
- Los cambios se ven en la web al recargarla.
