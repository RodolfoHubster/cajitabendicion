# Infraestructura

Estado del dominio, hosting y correo. Este documento describe configuración
que vive **fuera del repositorio**, en paneles web. Nada de lo que está aquí
se puede cambiar con código.

---

## Resumen rápido

| Pieza | Dónde vive | Estado |
|---|---|---|
| Dominio `casadealabanzasd.com` | GoDaddy | Propiedad de la iglesia. Activo. |
| Sitio público de la iglesia | GoDaddy Website Builder | Activo. **No se toca.** |
| Correo de la iglesia | Microsoft 365 | Activo. **No se toca.** |
| Sistema de citas | Cloudflare Pages | Proyecto `cajitabendicion` |
| URL temporal del sistema | `cajitabendicion.pages.dev` | Activa |
| URL final del sistema | `citas.casadealabanzasd.com` | **Activa**, con certificado |
| Base de datos | Supabase | Proyecto `cajitabendicion`, región `us-west-1`. Plan gratis, **sin respaldos** |

---

## Decisión de fondo: subdominio, no reemplazo

El Pastor David planteó cancelar GoDaddy y mover todo. Se descartó por dos
razones:

1. Él administra su sitio por bloques, sin código. Reemplazarlo significaría
   quitarle esa autonomía o reconstruir el sitio completo, y eso no cabe en
   el periodo del proyecto.
2. Cancelar un dominio es irreversible. Si alguien más lo registra, la iglesia
   pierde la dirección que ya está impresa en volantes y publicada en redes.

**La solución**: el sitio de la iglesia se queda intacto y el sistema vive en
un subdominio. En la página principal solo se agrega un botón "Hacer una cita"
que apunta a `citas.casadealabanzasd.com`.

El 27 de octubre de 2026 se volvió a plantear rehacer el sitio con nuestras
herramientas y se mantuvo la decisión. Lo que pidió el pastor (un video de
Cajita de Bendición que se abra en la página de la iglesia) se resolvió sin
tocar el dominio: una línea de código en el editor de GoDaddy que carga el
video desde el sistema. Pasos en [godaddy-video.md](godaddy-video.md).

---

## GoDaddy

Nameservers: `ns63.domaincontrol.com` / `ns64.domaincontrol.com`.
El DNS lo administra GoDaddy. **No cambiar los nameservers.**

### Registros existentes (18 en total)

Los relevantes:

| Tipo | Nombre | Apunta a | Función |
|---|---|---|---|
| A | `@` | WebsiteBuilder Site | El sitio de la iglesia |
| CNAME | `www` | `casadealabanzasd.com` | El sitio con www |
| MX | `@` | `casadealabanzasd-com.mail.protection.outlook.com` | **Correo de la iglesia** |
| TXT | `@` | `v=spf1 include:spf.protection.outlook.com -all` | **SPF del correo** |
| TXT | `@` | dos registros `NETORGFT*.onmicrosoft.com` | Verificación de Microsoft |
| CNAME | `autodiscover` | `autodiscover.outlook.com` | Outlook |
| CNAME | `msoid`, `sip`, `lyncdiscover` | Microsoft | Teams / Skype |
| SRV | `_sip._tls`, `_sipfederationtls._tcp` | Microsoft | Teams |

### Regla absoluta

**Solo se agregan registros. Nunca se editan ni se borran los existentes.**

- Tocar el `MX` o los `TXT` deja a la iglesia sin correo.
- Tocar el `A @` o el `CNAME www` tumba el sitio.
- El síntoma de romper el correo aparece días después y es difícil de
  diagnosticar, por eso la regla es tajante.

### Registro agregado (2026-09-08)

| Campo | Valor |
|---|---|
| Type | `CNAME` |
| Name | `citas` |
| Value | `cajitabendicion.pages.dev` |
| TTL | 1/2 Hour |

En Cloudflare se eligió **"My DNS provider" → Begin CNAME setup**, no
"Cloudflare DNS". La primera opción habría transferido el DNS completo del
dominio fuera de GoDaddy, arrastrando el MX y el SPF del correo de la iglesia.
El certificado se emitió solo, en unos dos minutos.

Comprobado después del cambio: el MX, el SPF y el `autodiscover` del dominio
principal siguen intactos, y el sitio de la iglesia responde con normalidad.

### Registro agregado (2026-12-07)

| Campo | Valor |
|---|---|
| Type | `TXT` |
| Name | `@` |
| Value | `google-site-verification=…` (el que dio Search Console) |
| TTL | 1 Hour |

Para comprobar en Google Search Console que el dominio es de la iglesia
(propiedad tipo **Dominio**), lo que pide Google para verificar la marca del
acceso con Google (ver "Acceso del personal con Google"). Se agregó a mano,
sin "Iniciar verificación" de GoDaddy. Si se borra, Search Console deja de
reconocer el dominio; no afecta el correo ni el sitio.

Comprobado después del cambio: los dos TXT `NETORGFT…onmicrosoft.com`, el
SPF (`v=spf1 include:secureserver.net -all`) y el MX de Outlook siguen
igual; el sitio de la iglesia y `citas.` responden con normalidad.

Dos errores comunes al capturarlo:

- En **Name** va solo la palabra `citas`. GoDaddy le agrega el dominio solo.
  Si escribes el dominio completo queda `citas.casadealabanzasd.com.casadealabanzasd.com`.
- En **Value** va el host pelón, sin `https://` y sin diagonal al final.

### Acceso

El Pastor David compartió las credenciales. Lo correcto es migrar a
**Delegate Access** de GoDaddy: le permite dar acceso a otra cuenta sin
compartir su contraseña, y revocarlo al terminar el proyecto. El dominio le
pertenece a la iglesia.

---

## Cloudflare Pages

- Proyecto: `cajitabendicion`
- Repositorio conectado: `RodolfoHubster/cajitabendicion`, rama `main`
- Despliegue automático en cada push a `main`

### Configuración de build

| Campo | Valor |
|---|---|
| Framework preset | Vite |
| Build command | `npm run build` |
| Build output directory | `dist` |

Nota: en el selector de presets, **Vite** y **VitePress** son cosas distintas.
VitePress es un generador de documentación y su configuración de build no
sirve aquí.

### Variables de entorno

Se configuran en el panel de Cloudflare, no en el repo:

```
VITE_SUPABASE_URL
VITE_SUPABASE_ANON_KEY
```

Vite congela las variables al momento de compilar. Si se cambian, hay que
volver a desplegar para que surtan efecto.

### `public/_redirects`

```
/*    /index.html   200
```

Sin esta línea, React Router funciona al navegar dentro de la app, pero da 404
al recargar la página o al abrir un enlace directo. Y eso va a pasar, porque
la gente comparte enlaces y recarga.

### Dominio personalizado

En el proyecto, pestaña **Custom domains**, agregar
`citas.casadealabanzasd.com`. Cloudflare verifica el CNAME y emite solo el
certificado de seguridad. Si queda en pendiente más de quince minutos, casi
siempre es el error de nombre duplicado descrito arriba.

---

## Supabase

- Proyecto: `cajitabendicion`, organización `cajitadebendicion`
- Región: **West US (North California)**, `us-west-1`, instancia `t3a.nano`
- Plan: **gratis**

### Zona horaria

La base se dejó en `America/Los_Angeles`, no en el UTC que Supabase pone por
omisión. Con entregas de 2:45 a 6:30 PM, en UTC todo lo posterior a las 5 PM
cae en el día siguiente: el escáner habría rechazado citas válidas con
`OTRA_FECHA` y las reservas habrían fallado con `FECHA_PASADA`, justo en la
hora de mayor carga.

Se usa el nombre de la zona y no un desfase fijo, para que el horario de verano
se ajuste solo.

### Seguridad

RLS activo en las seis tablas, **sin políticas**. Nadie puede leer ni escribir
las tablas directamente, ni siquiera con la anon key. El único acceso es a
través de `reservar_cita()` y `registrar_entrega()`, que son `security definer`
con `search_path` fijo.

Consecuencia práctica: cuando haga falta que el público vea la disponibilidad
de bloques, hay que escribir políticas de lectura o funciones nuevas. No basta
con consultar la tabla.

### Cuándo pasar a Pro

**Antes del primer día de entrega con datos reales.** El disparador no es la
capacidad —el plan gratis alcanza para unos veinte años con los volúmenes
esperados— sino que **no incluye respaldos de ningún tipo**.

Esta base guarda el padrón de familias y el historial de entregas. Sin
respaldos no hay forma de recuperarla si se pierde. Pro incluye siete días de
respaldos diarios. El PITR de $100 mensuales no hace falta.

El plan gratis además pausa el proyecto tras una semana sin actividad: con
entregas dos días por semana no molesta, pero unas vacaciones de Navidad sí lo
dormirían, y despertarlo requiere entrar al panel.

### Medición de carga

Las 50 reservas simultáneas de la prueba de concurrencia tardaron 1.1 segundos
en la instancia `t3a.nano` del plan gratis, sin errores de conexión. El cuello
de botella que se temía no apareció.

---

## Acceso del personal con Google

El pastor y los voluntarios pueden entrar al panel con su cuenta de Google.
Google solo confirma quién es; el permiso lo da la tabla `personal`.

- **Google Cloud**, proyecto `cajitabendicion`, en *Google Auth Platform*:
  - Público externo, **publicada el 7 de diciembre de 2026** (*En
    producción*). Ya no hay *Usuarios de prueba* que llenar.
  - Cliente web con orígenes `https://citas.casadealabanzasd.com` y
    `http://localhost:5173`, y como redirección la *Callback URL* que muestra
    Supabase.
  - **Publicarla quita el paso de Google** (*Público → Publicar app*). La
    app solo pide nombre y correo (`openid`, `email`, `profile`) y, según
    la documentación de Google, con eso no hace falta revisión. Publicada,
    cualquier cuenta de Google puede *intentar* entrar, pero el permiso lo
    sigue dando la tabla `personal`: quien no está ahí ve "sin acceso".
  - **Marca verificada el 7 de diciembre de 2026**: la pantalla de Google
    dice "Cajita de Bendición", con el logo. Antes la negó por el aviso de
    privacidad vacío en la base real y por el dominio sin comprobar. El
    dominio principal `casadealabanzasd.com` se comprobó en Search Console
    (propiedad tipo Dominio, con la cuenta dueña del proyecto) con un TXT
    nuevo en GoDaddy (ver "Registro agregado (2026-12-07)").
  - **Cambiar el nombre, el logo, el correo de asistencia, la página
    principal, el aviso de privacidad o los dominios autorizados** deja el
    cambio como borrador hasta volver a verificar y publicar la marca. Sin
    borrar el TXT del dominio ni dejar vacío `/privacidad`, la verificación
    vuelve a pasar.
  - **No quitar** el dominio de Supabase de "Dominios autorizados": sin él
    se rompe el inicio de sesión.
- **Supabase → Authentication → Sign In / Providers → Google**: activado con
  el ID y el secreto del cliente. El secreto vive solo ahí, nunca en el repo.
- **Supabase → Authentication → URL Configuration**: Site URL
  `https://citas.casadealabanzasd.com`; Redirect URLs
  `https://citas.casadealabanzasd.com/**` y `http://localhost:5173/**`.

Para dar acceso a alguien nuevo:

1. En el panel, **Equipo y accesos → Dar acceso**, con su Gmail y su rol.
   Funciona aunque todavía no haya entrado: el rol se aplica solo la primera
   vez que entre con Google. **No hace falta nada en Supabase ni en Google.**

El SQL Editor (`select definir_personal('correo@gmail.com', 'admin');`) es
solo para emergencias: si nadie puede entrar al panel.

Los voluntarios que solo vienen a servir **no necesitan cuenta**: su entrada y
salida van con su credencial (panel → Voluntarios, sección 48). La cuenta es
para quien usa el panel o el escáner.

## Catálogo de códigos postales

El registro pide domicilio en México o Estados Unidos y lo revisa contra la
tabla `codigos_postales` (California y Baja California). No se usa ninguna API
de mapas: las direcciones de la comunidad no salen de la base de datos.

- **Fuente:** [GeoNames](https://www.geonames.org/), archivos `US.zip` y
  `MX.zip` de https://download.geonames.org/export/zip/. Licencia
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/): hay que dar
  crédito a GeoNames.
- **Carga:** `supabase/migraciones/2026-09-15-codigos-postales-datos.sql`
  (se puede repetir: borra el catálogo y lo vuelve a cargar).
- **Actualizar:** descargar y descomprimir los dos archivos y correr
  `node scripts/generar-codigos-postales.mjs US.txt MX.txt supabase/migraciones/AAAA-MM-DD-codigos-postales-datos.sql`;
  luego pegar el archivo nuevo en el SQL Editor.
- **Qué revisa:** que el código postal exista, que la colonia sea de ese código
  y que calle y número tengan forma real. No comprueba que la casa exista.

## Correo transaccional

El sistema manda la confirmación de la cita con el código QR y el aviso si se
cancela o se mueve una entrega. Proveedor elegido: **Amazon SES**, por costo:
alrededor de 8,000 correos al mes salen en menos de un dólar, contra unos
veinte dólares en otros servicios. El código está listo (28 de octubre de
2026); los pasos para ponerlo en marcha, con los registros de GoDaddy, están
en `docs/correos.md`.

### Advertencia importante sobre el SPF

El registro SPF del dominio termina en `-all`, que significa "rechaza
cualquier correo que no venga de Outlook". Si el sistema manda correos como
`@casadealabanzasd.com` desde SES, **van a rebotar o caer en spam**.

**No modificar ese SPF.** La solución es mandar desde un subdominio propio.

Pero **no puede ser `citas.casadealabanzasd.com`**, como se pensó al principio.
Ese nombre ya tiene un CNAME apuntando al hosting, y por regla de DNS
(RFC 1034) un nombre con CNAME no admite ningún otro tipo de registro. Ahí no
cabe el TXT del SPF. GoDaddy simplemente no dejará crearlo.

La salida es un subdominio hermano, no el mismo que sirve la web:

- Remitente: `citas@envios.casadealabanzasd.com`
- El SPF y el DKIM de SES se configuran bajo `envios.casadealabanzasd.com`,
  que sí está libre
- El correo de la iglesia queda intacto

Alternativa si se quiere conservar la dirección `citas@citas...`: configurar en
SES un *custom MAIL FROM* en `bounce.citas.casadealabanzasd.com`. El SPF se
valida contra ese nombre, que sí acepta registros, y DMARC pasa por alineación
de DKIM. Funciona, pero son más piezas que mantener y más difícil de explicarle
a quien herede el sistema.

Beneficio adicional: si los correos del sistema llegaran a tener problemas de
reputación por volumen, no arrastran al correo del pastor.

---

## Costos

| Concepto | Mensual |
|---|---|
| Dominio | Ya lo paga la iglesia, sin costo adicional |
| Cloudflare Pages | $0 |
| Supabase | $0 en plan gratis, $25 en Pro |
| Amazon SES | Menos de $1 |
| **Total** | **$0 a $26 USD** |

Al Pastor David se le presentó un estimado de alrededor de $20 mensuales.

---

## Propiedad

Pendiente de dejar por escrito: el dominio, la base de datos, la información
de las familias y el código son propiedad de la organización. También falta
definir quién dará soporte al terminar el periodo del proyecto.
