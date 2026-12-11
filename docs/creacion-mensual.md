# Crear el mes de una vez

Pedido del pastor, diciembre de 2026. Rodolfo dio luz verde el 10 de
diciembre de 2026. Este archivo guarda lo acordado y cómo quedó.

## El problema

Hoy cada fecha de entrega se crea aparte (Horarios y cupos → «Nueva fecha»),
aunque sea con plantilla. Cada mes hay que ir día por día. Además, el pastor
le manda al equipo un **calendario del mes** («Uso interno · Equipo») hecho a
mano: días de entrega, días cerrados con su motivo, horario y cupos de
carros, cuándo abren las citas de cada fecha y el código a pie de cada día.

Su calendario de diciembre de 2026 traía: jueves 17, lunes 21 y lunes 28 con
código a pie (8481, 9111, 4666); jueves 24 «Cerrado · Nochebuena» y jueves 31
«Cerrado · Fin de año»; «Citas en auto · días 17, 21 y 28: 2:30–6:30 p.m. ·
cada 15 min · 25 cupos por horario · 17 horarios · 425 cupos por día»; y la
apertura de citas al público: jueves 17 → martes 15 a las 2:30 p.m.; lunes
21 → sábado 19 a las 5:00 a.m.; lunes 28 → sábado 26 a las 5:00 a.m. Le
faltaron el 10 y el 14 por error (lo confirmó Rodolfo): el calendario del
sistema enseña **todas** las fechas del mes.

## Lo acordado

1. **«Crear el mes»** en Horarios y cupos: se escoge el mes y salen todos
   sus **lunes y jueves** que todavía vienen, **palomeados**.
2. **Una plantilla para los lunes y otra para los jueves** (las de «Nueva
   fecha»). La apertura no es igual: el lunes abre el sábado a las 5:00 a.m.
   y el jueves abre el martes a las 2:30 p.m. Las plantillas ya guardan
   horarios, cupos, cuántos días antes y a qué hora abren las citas, la fila
   a pie, si pide el código del día y hasta qué hora. Por eso no hace falta
   preguntar la hora del código: va en la plantilla.
3. **Sin ajuste de «días de la semana».** Sería de más. Una fecha suelta en
   otro día se sigue creando con «Nueva fecha».
4. **Revisión antes de crear.** Cada renglón dice su plantilla y cuándo abre.
   **Despalomear = día sin entrega**, con **motivo obligatorio** (Nochebuena,
   Fin de año…), que lo ve la gente. Las fechas que ya existen salen como «ya
   creada» y no se tocan. Si la apertura ya pasó, el renglón avisa que abre en
   cuanto se cree.
5. **Todo o nada**: todo el mes en una sola llamada a la base. Si una fecha
   falla no se crea ninguna, y el error dice cuál.
6. **Código a pie: uno por día, distinto a los demás del mes.** Se renueva en
   Horarios como hoy (por ejemplo, si se filtró).
7. **Día sin entrega ≠ «Hay un problema este día».** Ese cancela un día que
   ya tiene citas y avisa a cada quien. El día sin entrega se guarda aparte,
   sin horarios. Si luego se crea la fecha (con «Nueva fecha» o
   palomeándolo), **la entrega manda** y deja de contar como sin entrega.
8. **Aviso al público**: «No hay entrega el jueves 24 de diciembre» y abajo el
   motivo, en Inicio y Calendario (donde va `AvisoIncidencias`). Solo los de
   los **siguientes 7 días**.
9. **Calendario del mes para el equipo**: una **imagen** (PNG, para
   WhatsApp; sin PDF) como la del pastor, armada con lo que **está guardado**,
   no con lo que se escribió al crear: si después se cambia un cupo o se
   renueva un código, sale al día. **Solo administradores**, con «Uso interno ·
   No publiques esta imagen», porque junta los códigos a pie del mes. Sin
   versión sin códigos hasta que la pidan.
   - Encabezado: «Cajita de Bendición», el mes, «Calendario de distribución».
   - Cuadrícula de lunes a domingo: entrega con código a pie (verde, con el
     código), entrega sin código, cerrado con motivo (rojo; también las
     canceladas o movidas con «Hay un problema este día»).
   - «Citas en auto»: los días que tienen el mismo horario, juntos (2:30–6:30
     p.m. · cada 15 min · 25 cupos por horario · 17 horarios · 425 cupos por
     día). De hoy en adelante.
   - «Apertura de citas al público»: cada fecha y cuándo abre. De hoy en
     adelante.
   - Pie: «Hora de San Diego. Los códigos son para la fila a pie.» y «No
     publiques esta imagen. Muestra cada código solo en la entrada el día
     correspondiente.»

## Cómo quedó (11 de diciembre de 2026)

**La base**, en `supabase/schema.sql` (sección 63) y en
`supabase/migraciones/2026-12-10-crear-el-mes.sql`. Solo agrega; no cambia
ninguna función que ya exista ni toca `reservar_cita()`,
`registrar_entrega()` o los cupos.

- Tabla `dias_sin_entrega (fecha, motivo, creado_por, creado_en)`, con RLS y
  sin policies.
- `crear_mes(p_dias jsonb, p_sin_entrega jsonb)`, solo admin. Devuelve
  `{"creadas": n, "sin_entrega": m}`.
  - `p_dias`: `[{fecha, filas ('carro' | 'a_pie' | 'ambas'), hora_inicio,
    hora_fin, capacidad, abre_en ('2026-12-19T05:00', hora de San Diego),
    a_pie: {hora, cupo (null = sin límite), abre_en (null = una hora antes),
    codigo (bool), hasta (null = todo el día)}}]`. Cada fecha se crea con
    las funciones de «Nueva fecha» (`crear_dia_entrega`,
    `guardar_fila_a_pie`, `crear_dia_a_pie`, `codigo_turno_a_pie`,
    `codigo_turno_a_pie_hasta`).
  - `p_sin_entrega`: `[{fecha, motivo}]`. Motivo de 2 a 80 letras. Una fecha
    que ya tiene entrega da `DIA_YA_EXISTE`.
  - Errores nuevos: `SIN_FECHAS`, `DEMASIADAS_FECHAS` (más de 31),
    `FECHA_REPETIDA`, `MOTIVO_INVALIDO`, `DATOS_INVALIDOS`. La fecha que
    falló va en el `hint` del error.
- `dias_sin_entrega_publicos()`, para cualquiera: `fecha, motivo` de los
  siguientes 7 días, sin las que ya tienen entrega.
- `calendario_del_mes(p_mes date)`, solo admin. Un renglón por fecha del
  mes: `tipo` ('entrega' | 'sin_entrega' | 'cancelada'), `motivo`,
  `carros_desde`, `carros_hasta`, `carros_horarios`, `carros_por_horario`
  (el más común), `carros_cupos` (sin los horarios cerrados), `abre_en`
  (hora de San Diego; null si no hay carros), `con_a_pie`, `a_pie_hora`,
  `codigo_del_dia`, `codigo_hasta`. Ojo: `dias_entrega.cerrado` es
  «registros cerrados», no «no hay entrega»; lo cancelado sale de
  `incidencias`.

**Pruebas de la base**: bloque 63 de `supabase/pruebas/reglas.sql` (31
pruebas): crear con sus horarios, apertura, fila a pie y código; todo o
nada, con la fecha que falló; los errores; el calendario (sin horarios
cerrados, cancelada, sin entrega, «la entrega manda»); el código que no se
repite en el mes; el aviso de 7 días; solo admin; RLS.

**La app**:

- `src/datos/mesDeEntregas.js` (con sus pruebas): los lunes y jueves que
  vienen de un mes, la plantilla propuesta por su nombre («Lunes…»,
  «Jueves…»), cada fecha armada con `aplicarPlantilla()` al formato de
  `crear_mes`, `crearMes` (el error trae `fecha` del `hint`),
  `calendarioDelMes`, y la imagen del calendario (semanas de lunes a
  domingo, «Citas en auto» juntando los días con el mismo horario y los
  mismos cupos, aperturas; solo de hoy en adelante, la cuadrícula completa).
- `diasSinEntregaPublicos()` vive en `src/datos/incidencias.js`, para no
  cargar lo del panel en la portada. `AvisoIncidencias` los enseña con su
  motivo (`incidencias.publico.sinEntrega`, en los 10 idiomas).
  `respuestaDemo()` devuelve `[]`.
- `src/componentes/CrearMes.jsx` y `src/componentes/CalendarioDelMes.jsx`,
  abiertos desde dos botones junto a «Nueva fecha» en `Horarios.jsx`.
- Guía del panel: el paso `horarios` cambió (`desde: 12`).

## Para usarlo

La migración `2026-12-10-crear-el-mes.sql` va antes de subir el panel:
primero en la base de pruebas, luego en la real. Sin ella, los dos botones
dicen que la opción todavía no está activada.
