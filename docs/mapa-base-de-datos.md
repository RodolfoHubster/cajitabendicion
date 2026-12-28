# Mapa de la base de datos

`supabase/schema.sql` pasa de 3900 líneas. Abrirlo completo llena el contexto
de una sesión de Claude Code con SQL que no hace falta, y deja menos espacio
para el trabajo real.

Este archivo es el índice. Ubica aquí lo que buscas y lee **solo ese rango**:

```bash
sed -n '186,254p' supabase/schema.sql
```

Números al día de `cb3051f`. Se mueven al editar el esquema; si algo no
cuadra, regenera:

```bash
grep -n "^create or replace function" supabase/schema.sql
```

---

## Las dos críticas

| Objeto | Líneas | Qué hace |
|---|---|---|
| `reservar_cita` | 186–254 | Aparta un lugar. `select ... for update` sobre la fila del bloque: 5 reservas simultáneas sobre 2 lugares dejan exactamente 2 citas, el resto recibe `BLOQUE_LLENO`. |
| `registrar_entrega` | 255–396 | Marca el QR como usado. Mismo bloqueo sobre la fila de la cita: dos voluntarios a la vez, uno `VALIDO` y el otro `YA_USADO`. Recibe **solo** `p_token`; el voluntario sale de `auth.uid()`. Desde los pases, también acepta un pase permanente: ahí lo que se quema es la fecha, no el código. |

Cualquier cambio a estas dos se revisa con el subagente `revisor-reglas` y se
vuelve a probar con `scripts/prueba-concurrencia.mjs` y
`scripts/prueba-escaneo.mjs`.

---

## Tablas

| Tabla | Líneas |
|---|---|
| `personas` | 23–68 |
| `bloques` | 69–86 |
| `citas` | 87–130 |
| `escaneos` | 131–147 |
| `entradas_sin_cita` | 148–164 |
| `excepciones` | 165–185 |
| `configuracion` | 564–605 |
| `autorizadores` | 1192–1201 |
| `intentos_autorizacion` | 1202–1225 |
| `personal` | 1448–1461 |
| `dias_entrega` | 1768–1804 |
| `personal_pendiente` | 2559–2574 |
| `codigos_postales` | 2929–2960 |
| `movimientos_cita` | 3138–3175 |
| `pases` | 3599–3623 |
| `entregas_pase` | 3624–3648 |

Todas tienen RLS activo y **cero policies**: todo entra por las funciones
`security definer`.

Vista: `resumen_dia` (397–501).

---

## Registro y reserva desde el público

| Función | Líneas |
|---|---|
| `consultar_disponibilidad` | 502–563 |
| `registrar_y_reservar` | 606–847 |
| `consultar_cita` | 848–892 |
| `cancelar_mi_cita` | 2169–2215 |
| `mover_mi_cita` | 3285–3340 |
| `cambios_restantes` | 3341–3379 |

`registrar_y_reservar` es la puerta del público: valida apertura, código de
suscriptor, tope por teléfono (por fecha de entrega), domicilio y
consentimiento, y de ahí llama a la reserva. `reservar_cita` ya no se puede
llamar desde el navegador.

## Escaneo

| Función | Líneas |
|---|---|
| `buscar_para_escaneo` | 1086–1139 |
| `registrar_entrega_por_codigo` | 1140–1191 |
| `definir_autorizador` | 1226–1269 |
| `registrar_entrega_autorizada` | 1270–1387 |
| `registrar_entrega_autorizada_por_codigo` | 1388–1447 |

Las "autorizadas" son la entrega de una cita de **otra fecha**: un voluntario
necesita el código de autorización de un admin; un admin no.

## Pases permanentes

| Función | Líneas |
|---|---|
| `crear_pase` | 3649–3709 |
| `renovar_pase` | 3710–3761 |
| `revocar_pase` | 3762–3803 |
| `listar_pases` | 3804–3853 |
| `entregas_pase_del_dia` | 3854–3891 |
| `pase_por_token` | 3892–3931 |

Una caja por pase por fecha, garantizada por `unique (pase_id, fecha)` en
`entregas_pase`. El pase no aparta lugar del cupo y su caja se cuenta aparte,
como "entró sin cita". Solo admin. Revocar no borra.

Los pases cambian también `registrar_entrega()`, `resumen_del_dia()` y
`reporte_por_dias()`.

## Panel: el día de la entrega

| Función | Líneas |
|---|---|
| `resumen_del_dia` | 893–967 |
| `citas_del_dia` | 968–1021 |
| `bloques_del_dia` | 1022–1085 |
| `registrar_desde_panel` | 1588–1746 |
| `cancelar_cita_panel` | 2216–2290 |
| `registrar_entrada_sin_cita` | 2291–2345 |
| `anular_entrada_sin_cita` | 2346–2391 |
| `entradas_sin_cita_del_dia` | 2392–2439 |
| `reservar_con_excepcion` | 2440–2558 |
| `mover_cita` | 3176–3284 |
| `mover_cita_panel` | 3380–3410 |
| `historial_de_cita` | 3411–3463 |
| `detalle_de_persona` | 3464–3541 |
| `citas_de_persona` | 3542–3598 |
| `reporte_por_dias` | 2795–2928 |

## Horarios y cupos

| Función | Líneas |
|---|---|
| `listar_dias_entrega` | 1833–1880 |
| `crear_dia_entrega` | 1881–1939 |
| `actualizar_dia_entrega` | 1940–1979 |
| `eliminar_dia_entrega` | 2010–2039 |
| `agregar_bloque` | 2068–2105 |
| `actualizar_bloque` | 2040–2067 |
| `eliminar_bloque` | 2106–2168 |
| `generar_codigo_anticipado` | 1747–1767 |
| `regenerar_codigo_anticipado` | 1980–2009 |
| `validar_codigo_anticipado` | 1805–1832 |

Toda fecha de entrega se crea desde el panel, no con SQL a mano. Antes de
`abre_en` la fecha está con candado; desde `abre_anticipado_en` reserva quien
trae el código de suscriptor de Facebook de esa fecha.

**Interruptor general (sección 60, al final del archivo):**
`acceso_suscriptores_activo()` y `cambiar_acceso_suscriptores(activo)`
(solo admin), guardado en `configuracion.acceso_suscriptores`. Apagado (así
quedó el 23 de noviembre de 2026), el disparador `dias_entrega_sin_anticipado`
deja vacía `abre_anticipado_en`: nadie entra antes de la apertura y la página
no enseña el botón de Facebook. Sin el renglón cuenta como apagado.

## Roles y equipo

| Función | Líneas |
|---|---|
| `exigir_rol` | 1462–1493 |
| `mi_rol` | 1494–1517 |
| `definir_personal` | 1518–1587 |
| `aplicar_personal_pendiente` | 2575–2635 |
| `listar_personal` | 2636–2680 |
| `guardar_personal` | 2681–2710 |
| `quitar_acceso_personal` | 2711–2756 |
| `definir_mi_codigo_autorizacion` | 2757–2794 |

`exigir_rol` es la que hace que los permisos se revisen **dentro** de la base y
no solo en pantalla. Toda función nueva del panel la llama.

## Domicilio

| Función | Líneas |
|---|---|
| `buscar_codigo_postal` | 2961–2987 |
| `validar_domicilio` | 2988–3137 |

Catálogo de códigos postales de California y Baja California (GeoNames,
CC BY 4.0). Sin API de mapas: las direcciones no salen de la base.

---

## Dos filas (sección 32)

| Objeto | Qué hace |
|---|---|
| `bloques.fila`, `personal.fila` | De qué fila es cada horario y en cuál escanea cada quien (`carro`, `a_pie`, `ambas`). |
| `puede_escanear_fila(fila)` | Si quien tiene la sesión entrega en esa fila. La usan las dos de escaneo para responder `OTRA_FILA`. |
| `fila_de_entrega()` | En qué fila se cuenta un pase o un "sin cita": la de quien lo registra. |
| `mi_fila()`, `guardar_fila_personal()` | La fila de la sesión; asignarla (solo admin). |

`resumen_del_dia` y `reporte_por_dias` aceptan `p_fila` (null = juntas).
`citas_del_dia`, `bloques_del_dia`, `entradas_sin_cita_del_dia`,
`listar_personal` y `consultar_cita` devuelven la fila.

## Errores de dedo y errores de gente (sección 33)

| Objeto | Qué hace |
|---|---|
| `normalizar_texto(t)` | Para COMPARAR nombres: sin acentos, minúsculas, sin puntos ni apóstrofos. |
| `normalizar_codigo_corto(t)` | "cb 4871", "4871", "CB487l" → `CB-4871`. La misma regla que `src/datos/codigoCorto.js`. |
| `codigos_parecidos(a, b)` | Un dígito distinto o dos vecinos al revés. |
| `cita_de_la_misma_persona(fecha, tel, nombre)` | Con candado. La usan los dos registros para no dar una segunda cita el mismo día. |
| `anular_entrega(codigo, motivo)` | Deshace una entrega de HOY (cita o pase). Palomita `anular_entregas`. Queda en `anulaciones_entrega`. |

`buscar_para_escaneo` ignora acentos y el orden de las palabras, y si el
código exacto no existe devuelve los de hoy que se le parecen
(`parecido = true`).

## Pases VIP (sección 40)

| Objeto | Qué hace |
|---|---|
| `pases.vip`, `vip_por`, `vip_desde` | Pase de suscriptor VIP: QR dorado y pasa directo, sin fila. |
| `marcar_pase_vip(codigo, vip)` | Lo pone o lo quita. Solo admin. `PASE_NO_EXISTE` si esa persona no tiene pase. |

## Turno a pie sin datos (sección 42)

| Objeto | Qué hace |
|---|---|
| `sacar_turno_a_pie(dispositivo, cambiar_carro, codigo)` | El QR general (`/turno`), sin sesión. Responde NUEVO, YA_TENIA, TIENE_CITA_EN_CARRO, YA_RECIBIO_EN_CARRO, AUN_NO_ABRE, NO_HAY_FILA o CERRADA; con el código del día, también FALTA_CODIGO, CODIGO_INCORRECTO o DEMASIADOS_INTENTOS (con `espera`). Un turno vivo por teléfono por día. |
| `dar_turno_sin_telefono(sena)` | La voluntaria de a pie da turno a quien no tiene teléfono, con un nombre o seña opcional. No pide el código del día. |
| `crear_turno_anonimo(...)` | Interna: persona anónima + `reservar_cita()` (mismo candado). Nadie la llama desde fuera. |
| `personas.anonima`, `citas.se_cambio_a_pie` | El turno sin datos, y la cita de carro que se canceló al cambiarse a pie. |

Cambia `registrar_entrega()` (desde la sección 44, "no se presentó" ya no
pierde el turno), `saltar_turno()`, `fila_de_turnos()`
(`saltado_en`), `buscar_personas()` (sin anónimos por nombre) y
`reporte_por_dias()` (`cambios_a_pie`).

## Crear el mes y el calendario del equipo (sección 63)

| Objeto | Qué hace |
|---|---|
| `dias_sin_entrega` | Los días que no hay entrega (Nochebuena, Fin de año), con su motivo y quién lo puso. Sin horarios. Si luego se crea la fecha, la entrega manda. RLS sin políticas. |
| `crear_mes(dias, sin_entrega)` | Solo admin. Todas las fechas del mes en una llamada, todo o nada: cada una como «Nueva fecha» (`crear_dia_entrega`, `guardar_fila_a_pie`, `crear_dia_a_pie`, `codigo_turno_a_pie`, `codigo_turno_a_pie_hasta`), con el código a pie distinto a los demás del mes; y los días sin entrega. La fecha que falló va en el `hint`. `SIN_FECHAS`, `DEMASIADAS_FECHAS` (31), `FECHA_REPETIDA`, `MOTIVO_INVALIDO` (2–80), `DATOS_INVALIDOS`, `DIA_YA_EXISTE`, `FECHA_PASADA`. Formato en `docs/creacion-mensual.md`. |
| `dias_sin_entrega_publicos()` | Cualquiera. Fecha y motivo de los días sin entrega de los siguientes 7 días, para el aviso de Inicio y Calendario. |
| `calendario_del_mes(mes)` | Solo admin (junta los códigos a pie del mes). Un renglón por fecha: `entrega`, `sin_entrega` o `cancelada` (por «Hay un problema este día»), horario y cupos de carros sin los horarios cerrados, cuándo abren las citas, la fila a pie y su código. |

## El aviso de privacidad (sección 62)

| Objeto | Qué hace |
|---|---|
| `avisos` sección `privacidad` | Los párrafos de `/privacidad` (encabezado y texto, en es, en y vi), editables en Textos y reglas. La restricción `avisos_seccion_check` y `guardar_aviso()` la aceptan. La semilla, al final del archivo, solo entra si la sección está vacía. |

## El panel, más a la mano (sección 61)

| Objeto | Qué hace |
|---|---|
| `exigir_algun_permiso(claves)` | Como `exigir_permiso`, con cualquiera de varias palomitas. Solo la usan otras funciones. |
| `permisos` `dar_pase_preferente` | Palomita nueva, apagada de arranque: solo el pase preferente, sin retirar pases ni renovar códigos. `crear_pase_preferente()` acepta esta o `dar_pases`. |
| `pases_para_escaneo(texto)` | Admin o voluntario. Los pases vigentes que se parecen a lo escrito (código CB exacto primero, luego palabras del nombre), con su nota y si ya recibió hoy. Menos de 2 letras: nada. A lo mucho 10. |
| `registrar_entrega_pase_por_codigo(codigo)` | Busca el token del pase y llama a `registrar_entrega()`: mismo candado, una caja por pase por día. `NO_EXISTE` si no tiene pase. |
| `personas_recientes(limite)` | Palomita `ver_personas`. Los últimos registros (1–500, de arranque 200), sin anónimos: ciudad, su cita (la más reciente que no se canceló), `origen` (`sola`, `panel` o `pase`) y quién la registró. Índice `idx_personas_creado_en`. |
| `pases.oculto_en`, `.oculto_por` | Un pase retirado que se "borró de la lista" pero ya había recibido cajas. `listar_pases()` ya no lo enseña; `crear_pase()` lo vuelve a enseñar si se le devuelve. |
| `borrar_pase(codigo)` | Solo admin. Solo pases retirados: `BORRADO` si nunca recibió caja, `OCULTO` si sí. `PASE_NO_EXISTE`, `PASE_ACTIVO`. |
| `pases_con_mismo_nombre(nombre, codigo)` | Palomita `dar_pases` o `dar_pase_preferente`. Los pases vigentes de **otra** persona con el mismo nombre (sin acentos ni mayúsculas), para avisar antes de dar uno. Con el código CB toma el nombre de esa persona. |
| `plantillas_dia` | Las plantillas de Horarios: nombre (único sin importar mayúsculas), descripción y `datos` (lo de `plantillaDeDia()` en `src/datos/plantilla.js`). RLS sin políticas. |
| `listar_plantillas_dia()`, `guardar_plantilla_dia(nombre, datos, descripcion)`, `borrar_plantilla_dia(id)` | Solo admin. Guardar con un nombre que ya existe la reemplaza. `NOMBRE_INVALIDO` (2–60), `DESCRIPCION_MUY_LARGA` (300), `DATOS_INVALIDOS`, `DEMASIADAS_PLANTILLAS` (30), `PLANTILLA_NO_EXISTE`. |

## Turno repetido y entrega de un pase a mano (sección 53)

| Objeto | Qué hace |
|---|---|
| `citas.turno_repetido_en`, `.turno_repetido_por`, `.turno_se_queda` | Un turno a pie cancelado porque la misma persona sacó otro: cuándo, quién y con cuál se queda (si se escribió). No es "anulado" (sección 46). |
| `cancelar_turno_repetido(turno, se_queda)` | Desde el detalle del turno en el escáner (fila a pie). Solo uno que espera o que llamaron y no estaba. `MISMO_TURNO`, `TURNO_QUE_QUEDA_NO_EXISTE`, `TURNO_NO_EXISTE`, `OTRA_FILA`. |
| `deshacer_turno_repetido(turno)` | Se canceló el equivocado: vuelve a la fila, esperando (el mismo día). |
| `turno_de_cita()` | Ahora también `repetido` y `se_queda`: su página le dice que ya tenía otro turno, y cuál. |
| `turnos_a_pie_de_hoy()` | Ahora también los repetidos, con `repetido_en` y `se_queda`. |
| `sacar_turno_a_pie()` | `TURNO_REPETIDO`: desde el teléfono del turno repetido ya no se saca otro ese día. |
| `entregas_pase.a_mano`, `.motivo` | La caja de un pase que se marcó a mano. |
| `marcar_entrega_pase(codigo, fecha, fila, motivo)` | Solo admin: la caja de un pase que no se escaneó, en un día de entrega (hoy o pasado). Mismo candado que el escáner, una caja por pase por día. `FECHA_FUTURA`, `FILA_INVALIDA`, `NO_ES_DIA_DE_ENTREGA`, `PASE_NO_EXISTE`, `PASE_REVOCADO`, `PASE_YA_ENTREGADO`. |

## Voluntarios: solo la entrada, pasar lista y nota (sección 52)

| Objeto | Qué hace |
|---|---|
| `configuracion`: `voluntarios_modo`, `voluntarios_hora_salida` | Cómo se anota la asistencia. `solo_entrada` (el de arranque): se escanea al llegar y la salida se pone sola a la hora de salida (18:30 de arranque). `entrada_salida`: como en la sección 48. |
| `ajustes_voluntarios()`, `guardar_ajustes_voluntarios(modo, hora)` | Leerlos (quien atiende voluntarios) y cambiarlos (solo admin). `MODO_INVALIDO`, `HORA_INVALIDA`. |
| `poner_salidas_automaticas()` (interna), `voluntarios_al_dia()` | En modo solo la entrada: a quien sigue adentro de un día cuya hora de salida ya pasó, esa hora (`salida_automatica`). Quien entró después de esa hora: hoy sigue adentro; de otro día, `sin_salida`. Corre al abrir Voluntarios, al escanear y al pasar lista. |
| `marcar_asistencia()` | En modo solo la entrada: si ya está adentro, `YA_ENTRO` siempre (nunca saca); si ya vino hoy y tiene salida, `YA_SALIO` (no abre otra entrada). Guarda `origen` (`qr` o `nombre`). |
| `salida_temprana_voluntario(asistencia, hora)` | "Se fue temprano": su salida de hoy a esa hora (o ahora). `SIN_ENTRADA_ABIERTA`, `HORA_FUTURA`, `HORAS_INVALIDAS`. |
| `pasar_lista_voluntarios(voluntarios[], hora)` | La entrada de hoy de varios a la vez (`origen` = `lista`). Por cada uno: `ENTRADA`, `YA_ENTRO`, `YA_VINO`, `INACTIVO`, `NO_EXISTE`. Bloquea a cada voluntario como al escanear. Hasta 300 (`LISTA_INVALIDA`). |
| `anotar_dia_voluntarios(voluntarios[], fecha, entrada, salida, motivo)` | Solo admin: un día que no se escaneó, completo, a varios. `ANOTADA` o `YA_VINO` (se enciman). Con quién, cuándo y por qué (`origen` = `dia_pasado`). |
| `voluntarios.nota` | Una nota interna. En `registrar_voluntario` y `editar_voluntario` (nula se queda; en blanco se quita). `NOTA_MUY_LARGA` (300). |
| `asistencias_voluntarios.origen`, `.salida_automatica` | Cómo se anotó (`qr`, `nombre`, `lista`, `agregada`, `dia_pasado`) y si la salida se puso sola. Salen en `asistencias_del_dia()` y `asistencias_de_voluntario()`. |
| `listar_voluntarios()` | Ahora también `nota`, `visitas` (días que vino) y `visitas_30` (en los últimos 30). |
| `credencial_voluntario()` | Ahora también `solo_entrada`: su página no le pide escanear al irse. |

## La fila a pie en vivo (sección 51)

| Objeto | Qué hace |
|---|---|
| `fila_a_pie_en_vivo()` | Pública, sin cuenta (página `/fila`): el turno que va, el último que recibió, cuántos esperan, cuántos recibieron y cuántos turnos se dieron hoy, y si ya abrió, cerró o terminó. Solo números: nunca nombres, códigos ni señas. |

## Pases preferentes (sección 50)

| Objeto | Qué hace |
|---|---|
| `pases.preferente`, `pases.nota` | Tercera edad o movilidad reducida: pasa sin fila. La nota sirve para reconocerla al escanear ("andadera azul, viene con su nieto"). |
| `crear_pase_preferente(nombre, telefono, nota)` | Con solo el nombre (teléfono con lada y nota, opcionales): crea la persona sin domicilio, con su código CB, y su pase preferente. Palomita `dar_pases`. `NOMBRE_INVALIDO`, `TELEFONO_INVALIDO`, `NOTA_MUY_LARGA`. |
| `marcar_pase_preferente(codigo, preferente, nota)` | Vuelve preferente (o ya no) un pase que ya existe. Nota nula: se queda; vacía: se quita. |
| `pase_por_token()` | Ahora trae `preferente` y `nota`; la nota solo si quien pregunta es del equipo. |
| `reporte_por_dias()` | `con_pase_preferente`: de las cajas con pase, las de pases preferentes. |

Al escanear un pase preferente la pantalla no entrega sola: enseña su nombre y su
nota, y quien escanea toca "Sí es la persona, entregar". La base entrega igual que
cualquier pase (`registrar_entrega()` no cambió).

## Voluntarios: teléfono y correo, envío y quien los atiende (sección 49)

| Objeto | Qué hace |
|---|---|
| `voluntarios.telefono`, `voluntarios.correo` | Por separado. El teléfono con lada (`+16195550101`), listo para WhatsApp. `contacto` queda de antes; lo que no se pudo separar sale en `listar_voluntarios()` como `contacto_viejo`. |
| `contacto_de_voluntario(contacto, telefono, correo)` | Interna: revisa y separa (`TELEFONO_INVALIDO`, `CORREO_INVALIDO`). Todo junto, 10 dígitos son +1 salvo 664 y 665 (Tijuana y Tecate), que son +52. |
| `credenciales_enviadas`, `marcar_credencial_enviada(voluntario, medio)` | Por dónde (`whatsapp`, `correo`, `impresa`), cuándo y quién le mandó su credencial. Se anota al confirmar; nada se manda solo. Al cambiarle el QR (`credencial_desde`), lo de antes ya no cuenta. |
| `personal.atiende_voluntarios`, `guardar_atiende_voluntarios(correo, activo)` | Por persona (Equipo y accesos, solo admin): escanea, registra, corrige y manda credenciales sin ser administrador. `mis_permisos()` lo manda como `atender_voluntarios`. |
| `exigir_atender_voluntarios()` | Interna: admin, o voluntario con "atiende voluntarios". La usan registrar, editar, listar, marcar, deshacer, la lista del día, el envío y cerrar el día. Baja, QR nuevo, horas y correcciones siguen con `exigir_rol(admin)`. |
| `cerrar_dia_voluntarios(hora)` | La salida, a esa hora (o ahora), de quienes entraron hoy antes y siguen adentro. `HORA_FUTURA`. |
| `historial_de_credencial(token)` | Público, con su enlace: sus últimas 30 visitas completas. `credencial_voluntario()` ahora también trae `dias` y `minutos`. |

## Voluntarios: credencial, entrada y salida (sección 48)

| Objeto | Qué hace |
|---|---|
| `voluntarios` | Nombre, contacto opcional (teléfono o correo), `token` de su credencial (`vol` + 48 letras o números) y si está activo. No es una cuenta del panel. |
| `asistencias_voluntarios` | Cada vez que vino: entrada, salida y estado (`dentro`, `salio`, `sin_salida`, `anulada`), quién la marcó y, si se corrigió, quién, cuándo y por qué. Índice único parcial: una sola entrada abierta por voluntario. |
| `registrar_voluntario`, `editar_voluntario`, `activar_voluntario`, `nuevo_qr_voluntario`, `listar_voluntarios` | Registrarlo, cambiarlo, darlo de baja o de alta y cambiarle la credencial. |
| `marcar_asistencia(token, voluntario)` | Escanear su credencial (o escogerlo de la lista): `ENTRADA` o `SALIDA` con sus minutos; `YA_ENTRO`/`YA_SALIO` si se leyó dos veces en 2 minutos; `INACTIVO`; `NO_EXISTE`. Bloquea al voluntario mientras decide. Una entrada de otro día queda `sin_salida` (`olvido`). |
| `deshacer_asistencia` | Los primeros 2 minutos: quita la entrada o reabre la salida. Después, `FUERA_DE_PLAZO`. |
| `corregir_asistencia`, `agregar_asistencia`, `anular_asistencia` | Con motivo (`MOTIVO_REQUERIDO`). Las horas se revisan: `HORAS_INVALIDAS` (al revés o más de 16 h), `HORA_FUTURA`, `TRASLAPE`. |
| `asistencias_del_dia`, `horas_de_voluntarios(desde, hasta)`, `asistencias_de_voluntario` | Quién vino hoy, las horas por voluntario (solo las completas) y cada asistencia de uno. |
| `credencial_voluntario(token)` | Lo único público: nombre y si está activa, para la página `/voluntario/:token`. |

Todo lo demás es **solo de administradores**. No toca citas, cupos ni
`registrar_entrega()`.

## El código del día hasta cierta hora (sección 47)

| Objeto | Qué hace |
|---|---|
| `dias_entrega.a_pie_codigo_hasta` | Hasta qué hora se pide el código del día. Nula: todo el día. |
| `codigo_del_dia_vigente(fecha)` | Interna: el código que se pide ahora (nulo si ya pasó la hora). |
| `codigo_turno_a_pie_hasta(fecha, cambiar, hasta)` | Leer o guardar la hora. Solo admin. |

La respetan `sacar_turno_a_pie()`, `fila_a_pie_hoy()` (`pide_codigo`,
`codigo_hasta`) y `fila_de_turnos()` (`codigo_dia`, `codigo_hasta`).

## Turnos anulados y todo desde el escáner (sección 46)

| Objeto | Qué hace |
|---|---|
| `citas.turno_anulado_en`, `citas.turno_anulado_por` | Cuándo y quién anuló un turno a pie (llegó tarde). |
| `anular_turno(turno)` | Anula el turno N a pie de hoy: queda cancelado y marcado; su QR ya no entrega (`CANCELADA`) y por número dice `TURNO_ANULADO`. Solo los que esperan (`TURNO_NO_EXISTE` si ya recibió). Voluntaria de a pie o admin. |
| `turnos_a_pie_de_hoy()` | Los turnos a pie de hoy, para buscar en el escáner: turno, código, seña, estado, sus horas (lo sacó, lo llamaron, recibió, se anuló) y quién se lo dio. Con los anulados. Voluntaria de a pie o admin. |
| `qr_de_turno(turno)` | El QR de un turno de hoy, para su detalle en el escáner. |

Cambia `consultar_cita()` (`saltado_en`, `anulado`: el escáner pregunta antes de
entregarle a quien llegó tarde), `turno_de_cita()` (`anulado`), `entregar_turno()`
(`TURNO_ANULADO`), `sacar_turno_a_pie()` (`p_codigo_carro`: cambiarse a pie con su
código CB, `CODIGO_CARRO_NO_EXISTE`; `TURNOS_ANULADOS` con dos anulados el mismo
día) y `reporte_por_dias()` (`turnos_anulados`).

## La fila a pie, más ágil (sección 44)

| Objeto | Qué hace |
|---|---|
| `entregar_turno(turno)` | "Entregar sin QR": entrega el turno N a pie de hoy llamando a `registrar_entrega()` (mismo candado). VALIDO, YA_USADO, CANCELADA o TURNO_NO_EXISTE. Voluntaria de a pie o admin. |

Cambia `registrar_entrega()` ("no se presentó" ya no pierde el turno),
`saltar_turno()` (regresar a la fila cuando sea), `sacar_turno_a_pie()` (si
lo saltaron y vuelve a escanear, le sale el suyo) y `buscar_para_escaneo()`
(devuelve `fila` y `turno`).

## Código del día, lista del escáner y terminar la fila (sección 43)

| Objeto | Qué hace |
|---|---|
| `dias_entrega.a_pie_codigo` | El código del día de esa fecha (4 números), o nulo si no se pide. |
| `intentos_turno` | Los códigos mal por teléfono: 5 en 5 minutos frenan ese teléfono. |
| `codigo_turno_a_pie(fecha, activo, nuevo)` | Lee, prende, apaga o cambia el código del día. Solo admin. |
| `fila_a_pie_hoy()` | Pública: si hoy hay fila a pie, si abrió, si se cerraron los turnos (`cerrada`), si terminó (`terminada`) y si pide código (nunca cuál). |
| `bloques.terminada_en`, `terminar_fila_a_pie(terminada)` | "Terminar la fila de hoy": quien todavía espera lo ve (`turno_de_cita.cerrada`). Voluntaria de a pie o admin; se deshace con `false`. No es "Cerrar los turnos" (`bloques.cerrado`). |
| `lista_para_escaneo()` | La gente de hoy de la fila de carros para el escáner: nombre, código, hora, estado y con quién va. Sin teléfono ni dirección. `OTRA_FILA` desde a pie. |

Cambia `turno_de_cita()` (`cerrada` solo si se terminó la fila o se canceló
el día), `fila_de_turnos()` (`codigo_dia`, `terminada`, y sin los códigos de
los turnos sin datos) y `buscar_para_escaneo()` (los turnos sin datos, solo
con el código exacto).

## Buscar personas y días de entrega (sección 41)

| Función | Qué hace |
|---|---|
| `buscar_personas(texto)` | "Personas" en el panel: por nombre (sin acentos, en cualquier orden), teléfono (4 dígitos o más) o código CB, en todos los registros. `grupo` junta los de mismo nombre y mismo teléfono. Del teléfono solo devuelve los últimos 4 dígitos. Permiso `ver_personas`. |
| `fechas_de_entrega()` | Los días que hubo o habrá entrega, del más reciente para atrás, para escoger el día sin calendario en Citas de hoy y Reportes. Admin y voluntario. |

## La fila a pie por turnos (sección 38)

| Objeto | Qué hace |
|---|---|
| `citas.turno`, `citas.turno_saltado_en` | Su número en la fila a pie del día y si lo llamaron y no estaba. Nulo en carro. |
| `dias_entrega.a_pie_abre_en` | A qué hora abre el registro a pie. Nulo: ese día no hay fila a pie (`A_PIE_CERRADO`). |
| `personal.fila_hoy`, `fila_hoy_fecha` | En qué fila está hoy cada quien. Manda sobre `personal.fila`. |
| `una_fila_a_pie_por_dia` | Un solo horario a pie por fecha. |
| `un_turno_por_fila` | Nunca dos citas con el mismo turno en la misma fila. |
| `dar_turno()` (disparador) | Pone el turno que sigue al guardar la cita. Lo ordena el candado de `reservar_cita()`. |
| `cupo_sin_limite()` | 10000: el cupo que se guarda con "sin límite". No se suma en reportes ni en la lista de fechas. |
| `guardar_fila_a_pie(fecha, hora, cupo, abre_en)` | Crea o cambia la fila a pie del día. Sin `abre_en`, una hora antes de empezar. Solo admin. |
| `crear_dia_a_pie(fecha, hora, cupo, abre_en)` | Una fecha solo a pie (sin horarios de carro), con su fila ya armada. Todo o nada. Solo admin. |
| `quitar_fila_a_pie(fecha)` | La quita si nadie ha sacado turno (`BLOQUE_CON_CITAS` si sí: se cierra con `actualizar_bloque`). |
| `turno_de_cita(token)` | Público: su turno, el que va, cuántos tiene antes. Solo números. |
| `fila_de_turnos(fecha)` | La voluntaria: el que va, los siguientes, los que no se presentaron y las cuentas. Voluntario: solo hoy y solo en a pie. |
| `saltar_turno(turno, saltado)` | "No se presentó" (o regresarlo a la fila). Solo hoy. |
| `elegir_fila(fila)`, `mi_fila_de_hoy()` | La fila que cada quien elige en el escáner. |

## La guía del panel (sección 37)

| Objeto | Qué hace |
|---|---|
| `guias_vistas` | Quién vio qué guía (`admin` o `voluntario`) y hasta qué versión. |
| `mis_guias_vistas()` | Las de quien pregunta, nadie más. |
| `marcar_guia_vista(guia, version)` | Ya la vio. Nunca baja de versión. |

## Incidencias del día (sección 36)

| Objeto | Qué hace |
|---|---|
| `anunciar_retraso(fecha, minutos, mensaje)` | Solo admin. Reemplaza el aviso anterior; 0 lo quita. Nadie se mueve. |
| `mover_entrega(fecha, fecha_nueva, mensaje)` | Solo admin. Crea la fecha nueva, copia los horarios y mueve cada cita con su QR y hora (`movimientos_cita.origen = 'incidencia'`). La original se cierra. Devuelve `movidas`, `sin_mover` (las que chocan con la regla de una por semana). |
| `cancelar_entrega(fecha, mensaje)` | Solo admin. Cancela las pendientes con el motivo y cierra el día. |
| `incidencias_publicas()` | Público. Lo vigente de hoy en adelante, sin datos de nadie. |
| `incidencia_de_cita(token)` | Público. El retraso, la cancelación o de dónde se movió SU cita. |
| `incidencias_de_fecha(fecha)`, `personas_a_avisar(fecha)` | Solo admin. Historial y lista con teléfono y token para avisar. |

## Entregas a mano (sección 35)

| Objeto | Qué hace |
|---|---|
| `marcar_entregada_panel(codigo, fecha, hora, motivo)` | Solo admin. Marca entregada una cita de hoy o pasada que no se escaneó. `usado_en` = la hora de su cita, para que cuente ese día. |
| `entregas_marcadas` | Quién la marcó, cuándo y por qué. |
| `anular_entrega` | Sin la palomita, quien escaneó deshace SU entrega el primer minuto; si no, `FUERA_DE_PLAZO`. |

`citas_del_dia` devuelve `marcada_por`.

## "Entró sin cita" con teléfono

`registrar_entrada_sin_cita(nombre, fila, confirmar_repetido, telefono)`:
el teléfono es opcional (+lada y número). Avisa `NOMBRE_YA_ANOTADO_HOY:SC-…`
o `TELEFONO_YA_ANOTADO_HOY:SC-…`; con `confirmar_repetido` pasa.
`entradas_sin_cita_del_dia` devuelve el teléfono.
`corregir_telefono_sin_cita(codigo, telefono, fecha)` (sección 67) lo corrige
sin anular la entrada: mismo comprobante, misma cuenta.

## Ver el QR desde el panel (sección 34)

| Objeto | Qué hace |
|---|---|
| `qr_de_cita(codigo, fecha, hora)` | El token de una cita no cancelada. **Solo admin**, ninguna palomita lo abre. Anota en `qr_vistos`. |
| `qr_vistos` | Quién vio qué QR y cuándo. RLS sin políticas. |

`citas_del_dia` sigue sin traer tokens: se piden de uno en uno, al tocar.

## Tarjetas impresas con QR (sección 66)

Migración `2026-12-23-tarjetas.sql`. Una tarjeta asignada **es** un pase: su
token pasa a ser `pases.token`, así que `registrar_entrega()` no cambió.

| Objeto | Líneas | Qué hace |
|---|---|---|
| `tarjetas` | 12040– | Código `T-12345`, token del QR, tipo (`fastpass` o `cita` con su `hora` impresa), lote, a qué pase se asignó y quién/cuándo, anulada (quién, cuándo, motivo). RLS sin políticas. |
| `normalizar_codigo_tarjeta(texto)` | 12075– | `t 4821 9` → `T-48219`; lo demás, null. Sin permisos de nadie. |
| `estado_tarjeta(tarjeta)` | 12099– | `SIN_ASIGNAR`, `ASIGNADA`, `PASE_RETIRADO` o `YA_NO_SIRVE` (anulada, cambiada, pase renovado o borrado). Nunca revive. |
| `crear_tarjetas(tipo, hora, cantidad)` | 12122– | Solo admin. 1 a 80 en blanco; la de cita pide hora. `TIPO_INVALIDO`, `HORA_REQUERIDA`, `CANTIDAD_INVALIDA`. |
| `buscar_tarjeta(texto)` | 12182– | Admin o voluntario. Por token o T-. El nombre solo si de verdad es suya todavía. |
| `asignar_tarjeta(tarjeta, nombre, telefono, codigo_persona)` | 12242– | **Solo admin.** `FOR UPDATE` sobre la tarjeta. Nombre → persona nueva sin domicilio con su CB; código CB o T- anterior → esa persona, y sus tarjetas anteriores quedan anuladas. FASTPASS la hace VIP. `TARJETA_NO_EXISTE`, `TARJETA_YA_ASIGNADA`, `TARJETA_ANULADA`, `PERSONA_NO_EXISTE`, `NOMBRE_INVALIDO`, `TELEFONO_INVALIDO`. |
| `anular_tarjeta(tarjeta, motivo)` | 12387– | Solo admin, con motivo. Si era el pase vigente de alguien, el pase sigue con otro token. |
| `listar_tarjetas()` | 12439– | Solo admin. El token solo de las que siguen en blanco (para reimprimir). |
| `pases_para_escaneo(texto)` | 12486– | Ahora también encuentra el pase por el T- de su tarjeta vigente. |



Los que la app traduce a mensaje en `src/datos/errores.js` y en las
traducciones: `VALIDO`, `YA_USADO`, `BLOQUE_LLENO`, `OTRA_FECHA`,
`SIN_PERMISO`, `FUNCION_NO_INSTALADA`, `SIN_CONEXION`.

Una función nueva devuelve un código de texto estable, nunca un mensaje ya
redactado: el mensaje se arma en la app, en el idioma de quien lee.
