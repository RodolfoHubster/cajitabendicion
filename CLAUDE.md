# Cajita de Bendición — Sistema de Citas

Sistema de citas del banco de alimentos de la Iglesia Casa de Alabanza
(San Diego, CA). Sin fines de lucro. Reemplaza un Google Form que **avisa
"lleno" pero no bloquea el registro**: 477 registros más ~100 tarjetas
sueltas, sin control de cuántos son.

Si el corte de cupo no es confiable, el sistema no sirve. Todo lo demás es
secundario.

Proyecto PVVC (UABC) de Rodolfo Huitron Leyva, ~3 meses. Contacto en la
iglesia: Pastor David Villalobos.

---

## Reglas no negociables

| Regla | Detalle |
|---|---|
| Unidad de registro | La **persona** (18+), no la familia. Tres personas de una casa = tres registros, tres QR, tres cajas. |
| 1 QR = 1 caja | Una cita se entrega una sola vez. Los escaneos deben cuadrar con las cajas reportadas al banco de alimentos. Única excepción: el pase permanente, abajo. |
| Bloques de 15 min | ~2:45 PM – 6:30 PM. Capacidad por bloque configurable (hoy 15–28). **Un lugar es un carro**, no una persona (ver "Acompañantes"). |
| Corte real de cupo | Al llenarse un bloque se bloquea de verdad. Este es el bug que se está arreglando. |
| QR de un solo uso | La cita se invalida al escanearse. Sin datos personales dentro del código. |
| Código corto | ID estable tipo matrícula (`CB-4871`), respaldo cuando el QR no se deja leer. Buscar por nombre no basta: se repiten. Desde el 10 de octubre de 2026 los nuevos son de **5 números** (`CB-48213`, sección 45): con 4 solo cabían 10,000 y cada registro y turno gasta uno para siempre. Los de 4 siguen valiendo. |
| Entró sin cita | Solo panel, nunca público. Pide nombre y teléfono (opcional; decisión del pastor, 24 sep 2026), da comprobante `SC-1234`, guarda quién y a qué hora. Avisa si el nombre o el teléfono ya se anotaron hoy. Un error se **anula**, no se borra. |
| Donaciones | Enlaces opcionales (PayPal, GoFundMe, suscripción de Facebook). **Nunca condicionan la cita**: cada invitación dice primero que los alimentos son gratuitos. |
| Google Ads | Etiqueta `AW-18647690274` (Ad Grants, 28 dic 2026) **solo** en `/`, `/calendario`, `/fila` y `/preguntas`, y **en un marco aparte** (`public/medicion/`, `src/datos/anuncios.js`). Nunca en la página misma: el script de Google manda solo cada cambio de dirección, con el código de la cita o del pase, y no se puede apagar. Antes de tocarla: `node scripts/ver-que-sale-a-google.mjs`. |

### Lunes y jueves: se puede ir a los dos

El esquema tiene un índice `una_cita_activa_por_semana` sobre
`citas (persona_id, semana)`, pero **en la práctica no frena nada**: el
registro público no reconoce a la persona, así que cada registro es una
persona nueva. Está decidido que la gente pueda ir los dos días.

El único tope real es el del teléfono, y desde el 21 de septiembre de 2026
cuenta **por fecha de entrega, no por semana**: con el tope en 1, el mismo
celular aparta el lunes y también el jueves, pero no dos veces el mismo día.
Es un tope, no un muro: una ventana privada cuenta como dispositivo nuevo.

No "arregles" esto poniendo de vuelta la regla semanal. Volver a una cita por
semana se decide reconociendo a la persona, no apretando el teléfono.

### La misma persona, el mismo día (desde el 24 de septiembre de 2026)

Con mala señal la gente toca "confirmar" dos veces, o regresa y vuelve a
llenar el registro. Eso creaba una segunda persona y una segunda cita (una
segunda caja) o un error que la hacía creer que no tenía lugar.

Ahora `registrar_y_reservar()` reconoce a la misma persona **el mismo día**
(mismo teléfono y mismo nombre, sin fijarse en acentos ni mayúsculas) con
`cita_de_la_misma_persona()`, que va con candado:

- Si fue hace menos de media hora o desde el mismo teléfono: se le devuelve
  **su** cita (`ya_existia = true`).
- Si no: `YA_REGISTRADO_ESE_DIA`, sin revelar su código. Saber el nombre y el
  teléfono de alguien no debe bastar para sacar su QR.
- Otra persona de la familia con el mismo teléfono **sí** saca la suya. Quien
  canceló **sí** puede volver a sacar cita ese día. Lunes y jueves siguen
  siendo dos entregas distintas.

Desde el panel, `registrar_desde_panel()` siempre devuelve la que ya tenía.

### Pase permanente — la excepción a "1 QR = 1 caja"

Decisión del Pastor David, 21 de septiembre de 2026. Reemplaza las tarjetas de
papel: el pastor le da a ciertas personas un pase que no vence.

- **Su código no se quema.** Sirve los dos días de entrega, indefinidamente.
- **Una caja por pase por fecha.** Lo garantiza el índice
  `unique (pase_id, fecha)` de `entregas_pase`, no un "consulto y luego
  inserto". Una copia del código no consigue otra caja.
- **No aparta lugar del cupo.** Quien lo trae llega y pasa; su caja se cuenta
  aparte, igual que "entró sin cita", para que el total al banco cuadre.
- Solo un admin da y quita pases. Revocar **no borra**: queda quién lo quitó,
  cuándo y por qué. Deja de servir al momento.

**Pase VIP** (pedido del pastor, 28 de septiembre de 2026): los suscriptores
VIP de Facebook no hacen fila, pasan directo. Es un pase permanente marcado
VIP (`marcar_pase_vip`, solo admin, queda quién y desde cuándo): el QR sale
**dorado con corona** y el escáner dice "VIP · pasa directo". Todo lo demás es
igual que cualquier pase. Lo más fácil es **Personas**: se busca por nombre
(el pastor da nombres, no códigos) y se toca "Hacer VIP". También desde
**Pases → "Dar pase permanente"**, que pregunta "¿Ya tiene código CB?": si no,
se registra ahí mismo. Desde el 6 de octubre de 2026 **Registrar persona es
solo para citas**. Va en el pase y no en la
cita porque cada registro público crea un código CB nuevo.

**Personas** (desde el 30 de septiembre de 2026) busca en todos los registros
por nombre, teléfono o código CB (`buscar_personas`). Junta los registros con
el mismo nombre **y** el mismo teléfono; el mismo nombre con otro teléfono sale
aparte con un aviso, porque puede ser otra persona. Citas de hoy y Reportes
escogen el día de una lista de días de entrega (`fechas_de_entrega`), no de un
calendario.

### Tarjetas impresas con QR (desde el 23 de diciembre de 2026, sección 66)

Las tarjetitas enmicadas del pastor, ahora con QR. En **Tarjetas impresas**
(solo admin) se imprimen **en blanco**, 8 por hoja carta: **FASTPASS** (pasa
directo: su pase queda VIP) o **de cita** con una hora impresa que es **solo
de referencia** (hace fila igual; no aparta lugar). Llevan QR y código
`T-12345` (no CB: el CB se copia fácil) y **nunca el nombre**.

- **Solo un admin asigna** (`asignar_tarjeta`, candado sobre la fila de la
  tarjeta): la escanea en Escanear, o pone su T- en Tarjetas, y escribe solo
  el nombre (teléfono opcional), o el código CB / la tarjeta anterior de quien
  ya está registrado. La tarjeta **se vuelve su pase permanente**: el token
  impreso pasa a ser `pases.token`. Por eso `registrar_entrega()` **no
  cambió**: una caja por pase por fecha, como cualquier pase.
- **Cambiar de tarjeta** = asignar la nueva a la misma persona: la anterior
  deja de servir al momento. **Una tarjeta que ya no sirve nunca revive**
  (`estado_tarjeta`: `SIN_ASIGNAR`, `ASIGNADA`, `PASE_RETIRADO`,
  `YA_NO_SIRVE`). Anular (`anular_tarjeta`) pide motivo; si era de alguien,
  su pase sigue con otro código.
- Un voluntario que escanea una en blanco ve "Tarjeta sin asignar" y no
  entrega caja.

 (`?demo=1`, desde el 3 de octubre de 2026)

Para grabar el video de cómo hacer la cita en la página oficial sin que nada
se guarde: `citas.casadealabanzasd.com/?demo=1` lo prende en esa pestaña y
`?demo=0` lo apaga (`src/datos/demo.js`). La parte pública no escribe nada:
solo pasan a la base `avisos_publicos` y `buscar_codigo_postal`; lo demás lo
contesta la página con fechas, horarios, fila a pie y una cita de ejemplo
(`CB-1234`). Lo que no conoce responde con error y **nunca sale**. El panel y
el escáner no se enteran. Sale una franja que lo dice.

**Si una pantalla pública empieza a llamar a una función nueva**, agrégale su
respuesta en `respuestaDemo()`: si no, en el modo de ejemplo esa parte falla
(a propósito: es lo seguro).

### Acompañantes: un lugar es un carro (desde el 28 de septiembre de 2026)

El cupo de cada horario es de **carros**, no de personas. Quien trae su carro
aparta un lugar. Quien viene en el carro de alguien que ya tiene cita escoge
"Vengo en el carro de alguien" y pone el **código CB de quien maneja**: tiene
su propio QR y su propia caja (1 QR = 1 caja sigue igual), pero no ocupa otro
lugar. Lo mismo desde el panel, en "Registrar persona".

- Lo cuida `reservar_cita()` con el **mismo candado** sobre el bloque:
  cuenta solo citas con `acompana_a is null` y, para acompañantes, el tope
  por carro (`configuracion.acompanantes_por_carro`, 3). Sin tope,
  cualquiera se diría acompañante y el cupo dejaría de existir: el bug del
  Google Form otra vez.
- El acompañante va a la hora de quien maneja; no cambia de horario por su
  cuenta (`ACOMPANANTE_SIN_CAMBIO`). Si quien maneja cambia el suyo, se
  mueven juntos. Un acompañante no lleva acompañantes.
- Está exento del tope por teléfono: la familia se registra desde el celular
  de quien maneja.
- Consecuencia a tener presente: **llega más gente que lugares**. El día de
  la entrega, el conteo de carros y el de cajas ya no son el mismo número.

### La guía del panel (desde el 27 de septiembre de 2026)

La primera vez que alguien del equipo entra al panel se le abre una guía paso
a paso con una escena animada por paso (`src/componentes/guia/`). Cada quien
ve solo los pasos de lo que puede usar, se guarda **por cuenta** (un teléfono
compartido no se la esconde al segundo voluntario) y se vuelve a abrir desde
el menú, en "Guía de uso".

**Cuando cambie cómo se trabaja** (como el 24 de septiembre, cuando escanear
pasó a entregar de una vez), no basta con cambiar la pantalla: se agrega o se
cambia el paso en `PASOS_GUIA` (`src/datos/guia.js`) con `desde` = la versión
siguiente, su texto en los tres idiomas y su escena. A quien ya la vio le salen
solo esas novedades. Las pruebas fallan si a un paso le falta texto o escena.

### Incidencias del día (propuesta del 25 de septiembre de 2026)

El camión llega tarde, llueve, día festivo. En cada fecha de Horarios, "Hay
un problema este día" (solo admin) con tres salidas: **retraso** (nadie se
mueve; cada quien ve su hora nueva en el mismo orden, y el QR se revisa por
fecha, no por hora), **mover la entrega** a una fecha que no tenga entrega
(cada cita con su mismo QR y hora) o **cancelarla**. **No se recorren las
demás fechas.** Queda quién, cuándo y a cuántas (`incidencias`). Mientras se
decide el envío automático, se avisa con un botón de WhatsApp por persona.
Falta el visto bueno del pastor: si pide cambios, se cambia aquí primero.

### Escanear es entregar (desde el 25 de septiembre de 2026)

El 24 de septiembre los voluntarios escaneaban y no tocaban "Registrar
entrega": horas de cajas sin contar y QR que seguían sirviendo. Decisión del
pastor: con el QR, el caso de todos los días (cita de hoy, de su fila, o
pase vigente) **se entrega al escanear** y la cámara queda lista para el
siguiente (`entregaDirecta` en `src/datos/escaneo.js`). Otra fecha, otra
fila, código que no existe y la **búsqueda a mano** siguen pidiendo
confirmar. No regreses el paso de confirmar.

- Quien escaneó deshace **su** entrega durante el primer minuto sin la
  palomita (`FUERA_DE_PLAZO` después). Con la palomita, cualquiera de hoy.
- Lo que se entregó sin quedar registrado lo marca el admin en Citas de hoy
  ("Marcar entregada", `marcar_entregada_panel`): cuenta el día de su cita
  y queda quién, cuándo y por qué.

### Permisos del voluntario

Decisión del Pastor David, 23 de septiembre de 2026. El rol decidía todo y el
voluntario solo escaneaba; abrirle una pantalla era programar. Ahora es una
palomita que el admin prende en **Permisos**: ver las citas del día, anotar sin
cita, registrar, mover, cancelar, ver personas, ver reportes, dar pases, editar
textos. **Arrancan todas apagadas.**

- El candado es `exigir_permiso(clave)` en la base, no el menú. Esconder un
  botón no le impide a nadie escribir la dirección a mano.
- **Tres cosas no se pueden dar nunca, ni con todas las palomitas prendidas**:
  Equipo y accesos (ahí se reparten los roles: un voluntario que entre se hace
  admin solo y la lista deja de valer), Horarios y cupos (mueve el cupo de toda
  la comunidad) y autorizar una segunda caja (la excepción la da el pastor;
  sigue en la base, `reservar_con_excepcion`, pero desde el 6 de octubre de
  2026 no tiene pantalla).
  Esas se quedan con `exigir_rol(array['admin'])` a secas.
- Una palomita nueva se agrega en `permisos`, en `CLAVES_PERMISOS` y con sus
  textos en los tres idiomas; una prueba lo vigila.

### Dos filas: carro y a pie

La fila vive en el **horario** (`bloques.fila`), no en la cita: así el candado
de `reservar_cita()` sigue decidiendo el cupo igual en las dos. Un código de
la otra fila responde `OTRA_FILA` y **no se quema**. En las cuentas, **juntas
= carro + a pie**, siempre: es el número que se reporta al banco.

**A pie no hay horarios: hay turnos** (desde el 28 de septiembre de 2026).
Cada día tiene a lo más una fila a pie (un solo bloque `a_pie`), con su cupo
o sin límite y su hora de apertura (`dias_entrega.a_pie_abre_en`). Sin esa
hora, nadie saca turno (`A_PIE_CERRADO`). El turno lo pone el disparador
`dar_turno` bajo el mismo candado del bloque. Cada quien del equipo escoge
**al abrir el escáner** en qué fila está hoy (`elegir_fila`), y eso manda
sobre la fila de Equipo. El interruptor `a_pie_abierto` ya no existe.
Detalle en `docs/fila-a-pie.md`.

**Turno a pie sin datos** (desde el 6 de octubre de 2026): la gente a pie no
quiere dar ni su nombre. Un QR general impreso lleva a `/turno` y con un botón
se saca el turno sin dar nada (`sacar_turno_a_pie`): un turno vivo por
teléfono por día; la persona es anónima ("Turno 23", `personas.anonima`).
**"No se presentó" ya NO pierde el turno** (desde el 9 de octubre de 2026,
sección 44): la fila avanza, pero si llega después su QR entrega igual, se le
regresa a la fila cuando sea, y si vuelve a escanear el QR general le sale su
mismo turno. Quien perdió su página pero sabe su número recibe con **"Entregar
sin QR"** (`entregar_turno`, el mismo candado de `registrar_entrega`). Quien
no tiene teléfono recibe "Turno nuevo" de la voluntaria (`dar_turno_sin_telefono`).
En la fila a pie el escáner no muestra "Entró sin cita": ahí se da turno nuevo. Si el teléfono tiene cita de carro
hoy y se cambia a pie, la de carro se cancela (`se_cambio_a_pie`, en Reportes);
si es el **dueño del carro**, también las de sus acompañantes (se le avisa
antes y cada uno saca su propio turno). Un acompañante que se cambia solo no
afecta al dueño.
Los datos se irán pidiendo poco a poco: **no pidas datos en `/turno`** sin que
el pastor lo decida.

**Código del día, lista del escáner y terminar la fila** (6 de octubre de 2026,
sección 43):
- **Código del día**: casilla "Pedir código del día" en la Fila a pie de cada
  fecha (`codigo_turno_a_pie`, solo admin): 4 números al azar que se ponen en
  la entrada (pizarrón o los dice la voluntaria). Sin él, `/turno` no da turno;
  5 intentos mal frenan ese teléfono 5 minutos (`intentos_turno`). Los turnos
  que da la voluntaria no lo piden. Ahí mismo se descarga el cartel del QR de
  `/turno` con un recuadro para escribir el código.
- **El código es la prueba del turno sin datos**: el panel de la voluntaria no
  lo muestra (`fila_de_turnos` lo manda nulo) y `buscar_para_escaneo` solo
  encuentra un turno sin datos con su código exacto. Si dos dicen "yo soy el
  50", gana quien sabe el código ("Comprobar el código de un turno").
- **"Terminar la fila de hoy"** (`terminar_fila_a_pie`, `bloques.terminada_en`):
  quien todavía espera ve "La fila de hoy ya terminó". **No es "Cerrar los
  turnos"** de Horarios, que solo deja de dar turnos nuevos: ahí quien ya tiene
  turno lo conserva y sigue esperando. Se puede deshacer.
- **La lista del escáner de carros** (`lista_para_escaneo`): la gente de hoy
  ahí mismo, con nombre, código, hora y si ya recibió; sin teléfono ni
  dirección. Se busca "como suena" (`src/datos/buscarParecido.js`: Javier
  encuentra a Xavier). En la fila a pie no hay lista: se busca por código.

### Alcance

**Fase 1: fila de carros** (en uso). **Fase 2: fila a pie por turnos**, sin
datos y con el QR general (`/turno`), desde el 6 de octubre de 2026. Pendiente:
avisar con el teléfono bloqueado (notificaciones) y los pases permanentes a
pie; ver `docs/fila-a-pie.md`. Fase 3: check-in/out de voluntarios.

**Fuera de la V1**: login de Google para el público (V2; el personal ya entra
con Google), modo sin conexión (el personal usa datos móviles).

**En evaluación, ya no descartado**: avisos por SMS (se están cotizando) y el
envío automático por WhatsApp (la API de WhatsApp Business, con costo). Falta
que el pastor diga el canal y quién paga.

**Invitar a sacar cita a quien entró sin cita: aprobado** por el pastor el 4
de octubre de 2026. Se invita **en el momento** (el comprobante de "Entró sin cita"
ofrece mandarla: se le pregunta en persona), desde cada renglón de la lista, o a
todos con "Invitar a sacar cita". **Por mensaje de texto o por WhatsApp** (27 de
diciembre: mucha gente, sobre todo mayor, no tiene WhatsApp). Queda marcado
"Invitado" para no mandarlo dos veces (en ese teléfono), y nunca es un callejón:
se puede abrir otra vez, corregir el teléfono (sección 67) o deshacer la marca.
Se manda **uno por uno** desde el teléfono de quien lo hace (la página abre los
mensajes o WhatsApp con el texto listo y la persona toca
Enviar), en español e inglés, con su nombre y cómo dejar de recibirlos. **No**
se manda en automático ni "despacio para que no lo detecten": desde un número
personal va contra las reglas de WhatsApp y bloquean el número. El envío
automático de verdad sería la API de WhatsApp Business (con costo), y eso
sigue en evaluación (`src/datos/invitarSinCita.js`).

---

## Las dos funciones que sostienen todo

En `supabase/schema.sql`. **No reescribirlas sin entender por qué están así:**

- `reservar_cita()` — `SELECT ... FOR UPDATE` sobre la fila del bloque para
  serializar las reservas. Cinco reservas simultáneas sobre dos lugares: entran
  dos, las demás reciben `BLOQUE_LLENO`.
- `registrar_entrega(p_token)` — mismo bloqueo sobre la fila de la cita. Dos
  voluntarios escaneando el mismo QR: uno `VALIDO`, el otro `YA_USADO`. El
  voluntario sale de `auth.uid()`, nunca de un parámetro, para que la bitácora
  no se pueda falsificar. También reconoce los pases permanentes, donde lo que
  se quema es la fecha y no el código.

El patrón "consulto cuántos hay, si hay lugar inserto" **reproduce exactamente
el bug del Google Form**. No usarlo.

Ambas son `security definer` con `search_path` fijo: son la única puerta a unas
tablas cerradas con RLS (15 tablas con RLS activo, **cero policies**).

---

## Stack y comandos

Vite + React 19 (JavaScript, no TypeScript) · Tailwind · React Router ·
react-i18next (es/en/vi) · Supabase (PostgreSQL, `us-west-1`,
`America/Los_Angeles`) · Cloudflare Pages desde `main` · Amazon SES (pendiente).

```bash
npm run dev     # Vite
npm test        # Vitest, sin tocar la base real
npm run test:base   # reglas.sql en un Postgres local (PGlite), sin ninguna base
npm run dev:pruebas # la app contra la BASE DE PRUEBAS (franja amarilla)
npm run lint    # oxlint
npm run build   # producción
```

**Postgres y no Firestore ni MySQL**: "una cita activa por semana" necesita un
índice único parcial (único solo cuando el estado es activo, ignorando las
canceladas). Sin eso, quien cancela queda bloqueado para reagendar esa semana.
MySQL no los soporta; Firestore no tiene el concepto. Las reglas viven en la
base porque el sistema sigue operando después de que termine el proyecto.

---

## Mapa del repositorio

```
src/paginas/publico/   Inicio, Calendario, Horarios, APie, Registro, Confirmacion, CambiarHorario, Pase, Preguntas, QuienesSomos
src/paginas/admin/     CitasDeHoy, Personas, Horarios, Pases, Tarjetas, Reportes, Equipo, Permisos, Avisos, CodigosQr, RegistrarPersona, Login
src/paginas/escaneo/   Escanear
src/componentes/       UI compartida (Boton, Campo, LectorQR, ListaCitas, ...)
src/datos/             capa de datos: una función por RPC de Supabase, con su .test.js al lado
src/i18n/              config.js + es.json / en.json / vi.json
src/rutas/             AppRouter, RutasPublicas, RutasAdmin, RutaProtegida, SoloRol
supabase/schema.sql    receta completa (6000+ líneas) — ver docs/mapa-base-de-datos.md
supabase/migraciones/  cambios sobre la base que ya existe — ver su LEEME.md
supabase/pruebas/      reglas.sql, se pega completo en el SQL Editor
scripts/               prueba-concurrencia, prueba-escaneo, prueba-turnos, prueba-general (.mjs;
                       base de pruebas con --pruebas, ver scripts/entorno.mjs)
```

Rutas públicas: `/` · `/calendario` · `/a-pie` · `/horarios/:fecha` ·
`/registro` · `/confirmacion/:id` · `/cambiar/:id` · `/pase/:id` ·
`/preguntas` · `/quienes-somos`.
Personal: `/escanear` · `/admin/*` (citas-hoy, registrar, horarios, pases,
personas, reportes, avisos, equipo, permisos, qr, tarjetas). Requieren sesión.

---

## Lo que nunca se hace

- Subir la `service_role key` al repo o al navegador: se salta todas las reglas
  de seguridad. La `anon key` sí es pública por diseño. Operación privilegiada
  → Edge Function.
- Tocar el SPF, el MX o los TXT de `casadealabanzasd.com`: el correo de la
  iglesia corre por Microsoft 365 con `-all`. Ver `docs/infraestructura.md`.
- Commitear o hacer push sin que Rodolfo lo pida. El repo es suyo y él decide
  qué entra; `.claude/settings.json` deja ambos en `ask`, así que cada uno se
  aprueba a mano.
- Validar una regla de negocio solo en pantalla: se revisa dentro de la función
  de la base.
- Abrirle a un voluntario Equipo y accesos, Horarios y cupos o las excepciones,
  por palomita o por lo que sea. Ver "Permisos del voluntario".
- Probar a mano, o correr los scripts de concurrencia, en la base REAL. Lo
  que se registra o se escanea ahí cuenta en los reportes al banco de
  alimentos. Se usa la base de pruebas: `docs/base-de-pruebas.md`.
- Decir "código no reconocido" cuando lo que pasó es que no hubo señal. El
  código puede estar bien, y así se rechaza a alguien con cita.
- Recopilar datos de más. Parte de la comunidad tiene estatus migratorio
  delicado; el aviso de privacidad dice que la información no se comparte con
  autoridades.

---

## Al cambiar una regla, se actualizan los cuatro lugares

1. La función en `supabase/schema.sql`
2. Una migración nueva en `supabase/migraciones/` (fecha por delante) y su fila
   en el `LEEME.md`
3. La validación en pantalla y en `src/datos/`
4. Las pruebas: `src/**/*.test.js` y, si toca reglas de base,
   `supabase/pruebas/reglas.sql`

Atajo: `/regla`.

---

## Nada se da por terminado sin sus pruebas

Esto **no depende** de si el cambio es "una regla" o "nada más una pantalla".
Cada cambio lleva sus pruebas en la misma tanda:

| Lo que se tocó | Dónde va su prueba |
|---|---|
| Una función de Postgres | `supabase/pruebas/reglas.sql`, incluidas las de permisos (`SIN_PERMISO`, `SIN_SESION`) |
| Algo de `src/datos/` | su `.test.js` al lado |
| Textos o traducciones | `src/i18n/i18n.test.js` |
| Una pantalla | se comprueba en el navegador y se dice qué se vio |

Y al terminar **se reporta**: cuántas pruebas corren, cuáles se agregaron y qué
se comprobó en el navegador. Un cambio sin eso está a medias, aunque funcione.

**Una prueba que no falla cuando se rompe lo que vigila no sirve.** Si el
arreglo nace de un error real, primero se comprueba que la prueba nueva falla
con el error puesto, y luego que pasa con el arreglo.

Por qué está escrito esto: las pruebas de traducción comparaban los tres
idiomas entre sí, así que una clave rota **en los tres** pasaba limpia. Se
coló una y tumbó el título de una pantalla del panel. Hoy hay una prueba que
revisa el código contra los textos.

---

## Más contexto, solo cuando haga falta

Estos archivos **no** se cargan solos. Ábrelos cuando el trabajo los toque:

- `docs/mapa-base-de-datos.md` — qué hace cada función y en qué línea está,
  para no leer `schema.sql` entero
- `docs/estado.md` — qué está hecho y qué falta
- `docs/fila-a-pie.md` — la fila a pie por turnos: cómo funciona, cómo se abre y qué decide el pastor
- `docs/base-de-pruebas.md` — la base de pruebas: cómo se arma y qué se prueba dónde
- `docs/infraestructura.md` — dominio, DNS, hosting, correo
- `docs/logos.md` — archivos de marca
- `docs/creacion-mensual.md` — «Crear el mes» (todos los lunes y jueves de
  una vez, con su plantilla), días sin entrega con motivo y el calendario del
  mes para el equipo. Qué se acordó y cómo quedó
- `docs/claude-code.md` — cómo está armado este andamiaje

Las convenciones de UI, i18n, SQL, capa de datos y pruebas viven en
`.claude/rules/` y se cargan solas al abrir un archivo de esa área.
