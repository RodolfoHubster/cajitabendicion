-- ============================================================
--  Cajita de Bendición — Esquema base (PostgreSQL / Supabase)
--  Versión 1: fila de carros
-- ============================================================
--  Este archivo crea las tablas, las reglas de integridad y las
--  dos transacciones que sostienen todo el sistema:
--    · reservar_cita()      — impide sobrecupo y doble cita semanal
--    · registrar_entrega()  — impide que un QR se use dos veces
--
--  La idea de fondo: las reglas viven en la base de datos, no en
--  el código de la aplicación. Así no se pueden romper por un
--  descuido al programar la pantalla.
-- ============================================================


-- ============================================================
--  1. PERSONAS
-- ============================================================
--  Una fila por persona mayor de 18 años. No existe el concepto
--  de "familia": si tres personas de una casa quieren tres cajas,
--  son tres filas aquí, tal como lo definió el Pastor David.

create table personas (
  id             uuid primary key default gen_random_uuid(),

  -- Identificador tipo matrícula. Es lo que el voluntario teclea
  -- cuando el QR no se deja leer. Estable de por vida.
  codigo_corto   text unique not null,

  -- Nombre completo, tal como se muestra al escanear y en la confirmacion.
  nombre         text not null,
  -- Separados para ordenar las listas por apellido: la gente escribe
  -- primero uno u otro.
  nombres        text,
  apellidos      text,
  telefono       text,
  email          text,
  direccion      text,
  ciudad         text,
  codigo_postal  text,

  idioma         text not null default 'es'
                 check (idioma in ('es','en')),

  -- Pases especiales que hoy se manejan con tarjeta física.
  --   normal       → reserva como todos
  --   horario_fijo → siempre el mismo bloque, sin reservar cada semana
  --   preferente   → entra sin fila (casos médicos)
  tipo_pase      text not null default 'normal'
                 check (tipo_pase in ('normal','horario_fijo','preferente')),

  activo         boolean not null default true,
  creado_en      timestamptz not null default now()
);

create index idx_personas_nombre on personas using gin (to_tsvector('spanish', nombre));
create index idx_personas_telefono on personas (telefono);
create index idx_personas_apellidos on personas (apellidos, nombres);


-- ============================================================
--  2. BLOQUES DE HORARIO
-- ============================================================
--  Un bloque = una fecha + una hora de 15 minutos + su cupo.
--  El administrador los crea; por eso NO se restringe aquí que
--  sean solo lunes y jueves. Si algún día hacen una entrega
--  especial en miércoles, el sistema no debe estorbarles.

create table bloques (
  id         uuid primary key default gen_random_uuid(),
  fecha      date not null,
  hora       time not null,
  capacidad  int  not null check (capacidad >= 0),
  cerrado    boolean not null default false,
  --  Carro o a pie (seccion 32). A la misma hora caben un horario de
  --  cada fila, cada uno con su cupo. Va aqui y no solo en la seccion 32
  --  porque consultar_cita() es SQL y lee esta columna al crearse.
  fila       text not null default 'carro'
             constraint bloques_fila_valida check (fila in ('carro', 'a_pie')),
  creado_en  timestamptz not null default now(),

  constraint bloques_fecha_hora_fila_key unique (fecha, hora, fila)
);

create index idx_bloques_fecha on bloques (fecha);


-- ============================================================
--  3. CITAS
-- ============================================================

create table citas (
  id           uuid primary key default gen_random_uuid(),
  persona_id   uuid not null references personas(id) on delete restrict,
  bloque_id    uuid not null references bloques(id)  on delete restrict,

  -- Lunes de la semana a la que pertenece la cita. Se calcula
  -- solo, dentro de reservar_cita(); no lo manda la aplicación.
  semana       date not null,

  estado       text not null default 'reservada'
               check (estado in ('reservada','llego','entregada','cancelada','no_asistio')),

  -- Contenido del QR. Aleatorio y sin datos personales adentro,
  -- para que una foto del código no revele nada de la persona.
  token_qr     text unique not null,

  usado_en     timestamptz,

  --  Fila a pie (seccion 38): su numero en la fila del dia y si lo llamaron
  --  y no estaba. Van aqui porque consultar_cita() es SQL y los lee al crearse.
  turno            int,
  turno_saltado_en timestamptz,
  --  La voluntaria anulo su turno (llego tarde) y quien (seccion 46).
  turno_anulado_en  timestamptz,
  turno_anulado_por uuid,

  creada_en    timestamptz not null default now()
);

-- ------------------------------------------------------------
--  LA REGLA CENTRAL: una cita activa por persona por semana.
--
--  Es un índice único PARCIAL: solo aplica a los estados activos.
--  Esto es lo que permite que alguien cancele y vuelva a
--  reservar en la misma semana sin quedar bloqueado.
--
--  MySQL no soporta esto y Firestore tampoco. Es la razón
--  principal para usar PostgreSQL en este proyecto.
-- ------------------------------------------------------------
create unique index una_cita_activa_por_semana
  on citas (persona_id, semana)
  where estado in ('reservada','llego','entregada');

create index idx_citas_bloque on citas (bloque_id) where estado <> 'cancelada';
create index idx_citas_token  on citas (token_qr);


-- ============================================================
--  4. ESCANEOS
-- ============================================================
--  Bitácora de quién escaneó qué y cuándo. Sirve para auditoría
--  y para responder "¿a qué hora se le entregó a esta persona?".

create table escaneos (
  id           uuid primary key default gen_random_uuid(),
  cita_id      uuid not null references citas(id),
  usuario_id   uuid not null,              -- auth.users de Supabase
  resultado    text not null,
  escaneado_en timestamptz not null default now()
);


-- ============================================================
--  5. ENTRADAS SIN CITA
-- ============================================================
--  El botón que pidió el Pastor David: una fila por cada persona
--  que se dejó pasar sin cita. Solo se guarda el nombre (sin
--  teléfono) y un código de comprobante (sección 22), quién lo anotó y a qué hora para
--  poder revisarlo después.

create table entradas_sin_cita (
  id              uuid primary key default gen_random_uuid(),
  fecha           date not null default (now() at time zone 'America/Los_Angeles')::date,
  registrado_por  uuid not null,
  registrado_en   timestamptz not null default now()
);

create index idx_sin_cita_fecha on entradas_sin_cita (fecha);


-- ============================================================
--  6. EXCEPCIONES AUTORIZADAS
-- ============================================================
--  Cuando el administrador permite una segunda entrega en la
--  misma semana (enfermedad, situación especial). Queda
--  registrado el motivo y quién la autorizó.

create table excepciones (
  id              uuid primary key default gen_random_uuid(),
  persona_id      uuid not null references personas(id),
  semana          date not null,
  motivo          text not null,
  autorizado_por  uuid not null,
  creada_en       timestamptz not null default now()
);


-- ============================================================
--  7. RESERVAR UNA CITA
-- ============================================================
--  Esta función es el corazón del sistema y resuelve el problema
--  que hoy tiene el formulario de Google.
--
--  El "for update" bloquea la fila del bloque mientras se cuenta
--  y se inserta. Si cinco personas pican "reservar" en el mismo
--  segundo sobre un bloque con dos lugares, entran dos y las
--  otras tres reciben BLOQUE_LLENO. Nunca se sobrepasa el cupo.

--  Le crecio un parametro (p_acompana_a, seccion 39) y Postgres no deja
--  cambiar los parametros con "create or replace": se borra la de dos.
drop function if exists reservar_cita(uuid, uuid);

create or replace function reservar_cita(
  p_persona_id uuid,
  p_bloque_id  uuid,
  --  La cita de quien maneja, si esta persona viene en su carro (seccion
  --  39). Nulo: trae su propio carro y ocupa un lugar.
  p_acompana_a uuid default null
)
returns citas
language plpgsql
as $$
declare
  v_bloque   bloques;
  v_ocupados int;
  v_semana   date;
  v_cita     citas;
  v_duenio   citas;
  v_limite   int;
begin
  -- Las demás peticiones sobre este mismo bloque esperan aquí.
  select * into v_bloque
    from bloques
   where id = p_bloque_id
     for update;

  if not found then
    raise exception 'BLOQUE_NO_EXISTE';
  end if;

  if v_bloque.cerrado then
    raise exception 'BLOQUE_CERRADO';
  end if;

  if v_bloque.fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  if p_acompana_a is null then
    --  Un lugar es un CARRO (seccion 39): solo cuentan las citas de carro
    --  propio. Quien viene de acompanante no ocupa otro lugar.
    select count(*) into v_ocupados
      from citas
     where bloque_id = p_bloque_id
       and estado <> 'cancelada'
       and acompana_a is null;

    if v_ocupados >= v_bloque.capacidad then
      raise exception 'BLOQUE_LLENO';
    end if;
  else
    --  Viene en el carro de otra cita: la de quien maneja, en este mismo
    --  horario, sin recibir todavia y con carro propio. Con el candado del
    --  bloque de arriba, dos acompanantes al mismo tiempo no pasan del tope.
    select * into v_duenio from citas where id = p_acompana_a;

    if not found
       or v_duenio.bloque_id <> p_bloque_id
       or v_duenio.acompana_a is not null
       or v_duenio.estado not in ('reservada', 'llego') then
      raise exception 'ACOMPANANTE_SIN_CITA';
    end if;

    select case when trim(valor) ~ '^[0-9]+$' then trim(valor)::int end into v_limite
      from configuracion
     where clave = 'acompanantes_por_carro';

    v_limite := coalesce(v_limite, 3);

    select count(*) into v_ocupados
      from citas
     where acompana_a = p_acompana_a
       and estado <> 'cancelada';

    if v_ocupados >= v_limite then
      raise exception 'CARRO_LLENO';
    end if;
  end if;

  -- El lunes de esa semana, en formato fecha.
  v_semana := date_trunc('week', v_bloque.fecha)::date;

  insert into citas (persona_id, bloque_id, semana, token_qr, acompana_a)
  values (
    p_persona_id,
    p_bloque_id,
    v_semana,
    encode(gen_random_bytes(24), 'hex'),
    p_acompana_a
  )
  returning * into v_cita;

  return v_cita;

exception
  -- Lo lanza el índice único parcial de arriba.
  when unique_violation then
    raise exception 'YA_TIENE_CITA_ESTA_SEMANA';
end;
$$;


-- ============================================================
--  8. REGISTRAR LA ENTREGA (ESCANEO)
-- ============================================================
--  Mismo principio: el "for update" sobre la cita evita que dos
--  voluntarios escaneando el mismo QR al mismo tiempo registren
--  dos entregas. El segundo recibe YA_USADO.

create or replace function registrar_entrega(p_token text)
returns table (
  resultado    text,
  nombre       text,
  codigo_corto text,
  hora         time
)
language plpgsql
-- Los atributos van aqui explicitos: "create or replace" sin ellos
-- regresaria la funcion a security invoker y a la zona UTC.
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_cita    citas;
  v_persona personas;
  v_bloque  bloques;
  -- El voluntario sale de la sesion, no de un parametro. Si viniera
  -- como argumento, cualquiera podria firmar un escaneo con el id de
  -- otro y la bitacora de auditoria dejaria de servir para responder
  -- "quien entrego esta caja".
  v_usuario uuid := auth.uid();

  --  Los datos del pase se guardan sueltos y no como fila de "pases" a
  --  proposito: asi esta funcion se puede crear aunque esa tabla llegue
  --  mas abajo en el archivo. Las consultas se resuelven al ejecutarse.
  v_pase_id      uuid;
  v_pase_activo  boolean;
  v_pase_persona uuid;
begin
  if v_usuario is null then
    raise exception 'SIN_SESION';
  end if;

  -- Escanean voluntarios y administradores. Una cuenta sin rol no entrega.
  perform exigir_rol(array['admin', 'voluntario']);

  -- ----------------------------------------------------------
  --  Pase permanente (seccion 29)
  -- ----------------------------------------------------------
  --  El codigo de un pase no es de una cita sino de la persona, y no se
  --  quema: vale todos los dias de entrega hasta que se revoque. Lo que
  --  se quema es el dia: una caja por pase por fecha. Si alguien le saca
  --  copia al codigo, la copia no consigue una segunda caja.
  --
  --  El candado sobre la fila serializa dos escaneos del mismo pase, y
  --  el indice unico de entregas_pase es la red por debajo.
  select pa.id, pa.activo, pa.persona_id
    into v_pase_id, v_pase_activo, v_pase_persona
    from pases pa
   where pa.token = p_token
     for update;

  if found then
    select * into v_persona from personas where id = v_pase_persona;

    if not v_pase_activo then
      return query select 'PASE_REVOCADO'::text, v_persona.nombre,
                          v_persona.codigo_corto, null::time;
      return;
    end if;

    --  Un pase no sirve un martes: solo en dia de entrega abierto.
    if not exists (select 1 from dias_entrega d
                    where d.fecha = current_date and not d.cerrado) then
      return query select 'NO_ES_DIA_DE_ENTREGA'::text, v_persona.nombre,
                          v_persona.codigo_corto, null::time;
      return;
    end if;

    if exists (select 1 from entregas_pase e
                where e.pase_id = v_pase_id and e.fecha = current_date) then
      return query select 'YA_USADO'::text, v_persona.nombre,
                          v_persona.codigo_corto, null::time;
      return;
    end if;

    insert into entregas_pase (pase_id, fecha, usuario_id, fila)
    values (v_pase_id, current_date, v_usuario, fila_de_entrega());

    return query select 'VALIDO_PASE'::text, v_persona.nombre,
                        v_persona.codigo_corto, null::time;
    return;
  end if;

  select * into v_cita
    from citas
   where token_qr = p_token
     for update;

  if not found then
    return query select 'NO_EXISTE'::text, null::text, null::text, null::time;
    return;
  end if;

  select * into v_persona from personas where id = v_cita.persona_id;
  select * into v_bloque  from bloques  where id = v_cita.bloque_id;

  if v_bloque.fecha <> current_date then
    insert into escaneos (cita_id, usuario_id, resultado)
    values (v_cita.id, v_usuario, 'OTRA_FECHA');

    return query select 'OTRA_FECHA'::text, v_persona.nombre,
                        v_persona.codigo_corto, v_bloque.hora;
    return;
  end if;

  --  Cada fila tiene su gente (seccion 32). Quien escanea en la fila de
  --  carros no entrega un codigo de la fila a pie: se le dice a donde
  --  mandarlo y el codigo NO se quema, para que en su fila si pase.
  if not puede_escanear_fila(v_bloque.fila) then
    insert into escaneos (cita_id, usuario_id, resultado)
    values (v_cita.id, v_usuario, 'OTRA_FILA');

    return query select 'OTRA_FILA'::text, v_persona.nombre,
                        v_persona.codigo_corto, v_bloque.hora;
    return;
  end if;

  if v_cita.estado = 'entregada' then
    insert into escaneos (cita_id, usuario_id, resultado)
    values (v_cita.id, v_usuario, 'YA_USADO');

    return query select 'YA_USADO'::text, v_persona.nombre,
                        v_persona.codigo_corto, v_bloque.hora;
    return;
  end if;

  if v_cita.estado = 'cancelada' then
    return query select 'CANCELADA'::text, v_persona.nombre,
                        v_persona.codigo_corto, v_bloque.hora;
    return;
  end if;

  --  Fila a pie: desde el 9 de octubre de 2026 "no se presento" ya NO
  --  pierde el turno (seccion 44). Si la persona llega despues, su QR
  --  entrega igual: la voluntaria se arregla con ella.

  update citas
     set estado   = 'entregada',
         usado_en = now()
   where id = v_cita.id;

  insert into escaneos (cita_id, usuario_id, resultado)
  values (v_cita.id, v_usuario, 'VALIDO');

  return query select 'VALIDO'::text, v_persona.nombre,
                      v_persona.codigo_corto, v_bloque.hora;
end;
$$;



-- ============================================================
--  9. RESUMEN DEL DÍA
-- ============================================================
--  Los cuatro números del panel administrativo, en una consulta.

create or replace view resumen_dia as
select
  b.fecha,
  count(*) filter (where c.estado in ('reservada','llego','entregada'))       as con_cita,
  count(*) filter (where c.estado = 'entregada')                             as ya_recibieron,
  count(*) filter (where c.estado = 'reservada')                             as faltan_por_llegar,
  (select count(*) from entradas_sin_cita s where s.fecha = b.fecha)         as sin_cita,
  (select count(*) from escaneos e
     join citas c2 on c2.id = e.cita_id
     join bloques b2 on b2.id = c2.bloque_id
    where e.resultado = 'YA_USADO' and b2.fecha = b.fecha)                   as intentos_repetidos
from bloques b
left join citas c on c.bloque_id = b.id
group by b.fecha;


-- ============================================================
--  10. ROW LEVEL SECURITY
-- ============================================================
--  Se activa aqui, explicitamente, y no se deja a la casilla
--  "Enable automatic RLS" del panel de Supabase: este archivo tiene
--  que bastarse solo. Si alguien recrea la base sin esa casilla
--  palomeada, las tablas nacerian abiertas.
--
--  Sin politicas, RLS significa "no pasa nadie". Ese es el estado
--  seguro de partida. El acceso legitimo entra por las dos funciones
--  de mas abajo, nunca tocando las tablas directamente.

alter table personas          enable row level security;
alter table bloques           enable row level security;
alter table citas             enable row level security;
alter table escaneos          enable row level security;
alter table entradas_sin_cita enable row level security;
alter table excepciones       enable row level security;


-- ============================================================
--  11. ZONA HORARIA
-- ============================================================
--  Supabase deja la base en UTC. Con entregas de 2:45 a 6:30 PM en
--  San Diego, todo lo que pasa despues de las 5 PM cae en el "dia
--  siguiente" segun UTC. Sin esto, registrar_entrega() rechazaria
--  citas validas con OTRA_FECHA y reservar_cita() las rechazaria con
--  FECHA_PASADA, justo en la hora mas cargada y con la fila afuera.
--
--  Se usa el NOMBRE de la zona, no un desfase fijo: America/Los_Angeles
--  se ajusta solo al horario de verano. Un -8 escrito a mano se
--  romperia dos veces al año.

alter database postgres set timezone to 'America/Los_Angeles';


-- ============================================================
--  12. PERMISOS
-- ============================================================
--  Las tablas estan cerradas. Estas dos funciones son la unica puerta,
--  y por eso corren con los permisos de su dueño en vez de los de
--  quien las llama.
--
--  El search_path fijo NO es opcional: sin el, una funcion security
--  definer se puede secuestrar apuntandola a tablas falsas. El schema
--  extensions hace falta para gen_random_bytes().
--
--  La zona se fija tambien aqui para no depender de la sesion ni de
--  conexiones viejas que sigan en el pool con la configuracion previa.

alter function reservar_cita(uuid, uuid, uuid)
  security definer
  set search_path = public, extensions, pg_temp
  set timezone    = 'America/Los_Angeles';

alter function registrar_entrega(text)
  security definer
  set search_path = public, extensions, pg_temp
  set timezone    = 'America/Los_Angeles';

--  Postgres regala EXECUTE a todo el mundo por defecto. Con security
--  definer eso es peligroso: se retira y se entrega a mano.
--  Tambien a anon y authenticated: Supabase se las da solo. Nadie la llama
--  desde el navegador; las puertas son registrar_y_reservar() y el panel.
revoke execute on function reservar_cita(uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function registrar_entrega(text)   from public;

--  reservar_cita     -> nadie desde el navegador. Solo la llaman
--                       registrar_y_reservar() y registrar_desde_panel(),
--                       que antes revisan la apertura del dia y el limite
--                       por dispositivo (secciones 15, 20 y 21).
--  registrar_entrega -> solo personal con sesion iniciada. Un visitante
--                       no tiene por que poder quemar codigos QR.
grant execute on function registrar_entrega(text)   to authenticated;


-- ============================================================
--  13. CONSULTAR DISPONIBILIDAD
-- ============================================================
--  Alimenta /calendario y /horarios/:fecha.
--
--  Es una funcion y no una politica de lectura sobre citas a
--  proposito: devuelve unicamente numeros agregados. Nunca sale de
--  aqui quien reservo, ni su nombre, ni su telefono. Parte de la
--  comunidad atendida tiene estatus migratorio delicado; una funcion
--  estrecha no puede filtrar de mas, una politica mal escrita si.
--
--  No se filtra por lunes y jueves. El calendario muestra las fechas
--  que TIENEN bloques, y el administrador decide cuales crear. Asi una
--  entrega especial en miercoles funciona sin tocar el codigo.

drop function if exists consultar_disponibilidad(date, date);

create or replace function consultar_disponibilidad(
  p_desde date default null,
  p_hasta date default null,
  p_fila  text default 'carro'
)
returns table (
  bloque_id          uuid,
  fecha              date,
  hora               time,
  capacidad          int,
  ocupados           int,
  libres             int,
  abierto            boolean,
  abre_en            timestamp,
  abre_anticipado_en timestamp
)
-- PL/pgSQL y no SQL: su cuerpo usa dias_entrega (seccion 21), y asi la
-- tabla se resuelve al ejecutarse, no al crearse la funcion.
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  return query
  select b.id,
         b.fecha,
         b.hora,
         b.capacidad,
         --  Carros, no personas: el acompanante no ocupa lugar (seccion 39).
         count(c.id) filter (where c.estado <> 'cancelada' and c.acompana_a is null)::int,
         greatest(
           b.capacidad - count(c.id) filter (where c.estado <> 'cancelada' and c.acompana_a is null),
           0
         )::int,
         -- Las fechas aun no abiertas SI se muestran, con su hora de
         -- apertura: el publico sabe cuando volver. Reservar lo impide
         -- registrar_y_reservar(), no esta consulta. La fila a pie abre a
         -- su propia hora y sin codigo de suscriptores (seccion 38).
         now() >= case when b.fila = 'a_pie' then d.a_pie_abre_en else d.abre_en end,
         (case when b.fila = 'a_pie' then d.a_pie_abre_en else d.abre_en end) at time zone 'America/Los_Angeles',
         case when b.fila = 'a_pie' then null::timestamp
              else d.abre_anticipado_en at time zone 'America/Los_Angeles' end
    from bloques b
    join dias_entrega d on d.fecha = b.fecha and not d.cerrado
    left join citas c on c.bloque_id = b.id
   where b.cerrado = false
     --  Una fila a la vez. La de a pie sale solo cuando ya tiene su hora
     --  de apertura (seccion 38); sin ella esta cerrada.
     and b.fila = coalesce(p_fila, 'carro')
     and (b.fila = 'carro' or d.a_pie_abre_en is not null)
     -- Nunca se ofrecen fechas pasadas: reservar_cita() las rechazaria
     -- con FECHA_PASADA y el usuario no entenderia por que.
     and b.fecha >= greatest(coalesce(p_desde, current_date), current_date)
     and b.fecha <= coalesce(p_hasta, current_date + 60)
   group by b.id, b.fecha, b.hora, b.capacidad, b.fila, d.abre_en, d.abre_anticipado_en, d.a_pie_abre_en
   order by b.fecha, b.hora;
end;
$$;


revoke execute on function consultar_disponibilidad(date, date, text) from public;
grant  execute on function consultar_disponibilidad(date, date, text) to anon, authenticated;


-- ============================================================
--  14. CONFIGURACION
-- ============================================================
--  Ajustes que el administrador cambia sin tocar codigo.

create table if not exists configuracion (
  clave text primary key,
  valor text not null,
  nota  text
);

insert into configuracion (clave, valor, nota) values
  ('limite_citas_por_dispositivo', '1',
   'Cuantas citas puede crear un mismo telefono POR FECHA DE ENTREGA. Con ' ||
   '1, el mismo telefono aparta el lunes y tambien el jueves, pero no dos ' ||
   'veces el mismo dia. Es un tope, no un muro: una ventana privada o ' ||
   'borrar datos del navegador cuenta como dispositivo nuevo. Se sube ' ||
   'cuando llega una familia que comparte un solo telefono.')
on conflict (clave) do nothing;


-- ============================================================
--  15. REGISTRO PUBLICO
-- ============================================================

--  De que dispositivo salio cada cita. Es una senal, no una identidad:
--  sirve para topar el abuso obvio y para que el panel muestre patrones.
alter table citas add column if not exists dispositivo_id text;

create index if not exists idx_citas_dispositivo
  on citas (dispositivo_id, semana)
  where estado <> 'cancelada';


--  Crea la persona y aparta su lugar, todo en una sola transaccion.
--  Si algo falla a la mitad, no queda una persona sin cita.
--
--  Pide el domicilio (validado con el catalogo, seccion 26) y la
--  confirmacion de que la persona comparte su informacion por su voluntad.
--
--  Se borran las versiones anteriores antes de crearla: cambiaron sus
--  parametros (p_email perdio su valor por defecto; despues p_ciudad dejo su
--  lugar al domicilio). Postgres no deja cambiar eso con "create or replace".
--  Borrar una funcion no toca ningun dato.
drop function if exists registrar_y_reservar(text, text, uuid, text, text, text);
drop function if exists registrar_y_reservar(text, text, text, uuid, text, text, text, text);

drop function if exists registrar_y_reservar(text, text, text, uuid, text, text, text, text, text, text, text, boolean, boolean, text, text);

--  Le crecieron p_codigo_acompanante y p_fecha (seccion 39), p_idioma y
--  p_boletin (seccion 54) y p_llave_persona (seccion 56): se borran las
--  anteriores y se vuelve a crear.
drop function if exists registrar_y_reservar(text, text, text, uuid, text, text, text, text, text, text, text, boolean, boolean, text, text, text, date);
drop function if exists registrar_y_reservar(text, text, text, uuid, text, text, text, text, text, text, text, boolean, boolean, text, text, text, date, text, boolean);

create or replace function registrar_y_reservar(
  p_nombre            text,
  p_apellidos         text,
  p_telefono          text,
  p_bloque_id         uuid,
  p_email             text,
  p_pais              text    default null,
  p_codigo_postal     text    default null,
  p_colonia           text    default null,
  p_calle             text    default null,
  p_numero            text    default null,
  p_numero_interior   text    default null,
  p_sin_domicilio     boolean default false,
  p_acepto_privacidad boolean default false,
  p_dispositivo       text    default null,
  p_codigo_anticipado text    default null,
  --  Viene en el carro de alguien que ya tiene cita (seccion 39): el codigo
  --  CB de quien maneja. Su horario es el de esa cita; con p_fecha basta
  --  (cuando ya no quedan lugares no se puede escoger horario).
  p_codigo_acompanante text   default null,
  p_fecha             date    default null,
  --  El idioma de la pantalla al registrarse (es, en, vi...): el de sus
  --  correos (seccion 54).
  p_idioma            text    default null,
  --  La casilla del boletin, que va sin marcar (seccion 54).
  p_boletin           boolean default false,
  --  "¿Ya viniste antes?" (seccion 56): la llave de abrir_mis_datos(). Con
  --  ella no se piden otra vez sus datos: se usa la persona que ya existe,
  --  con su mismo codigo CB. p_nombre, p_apellidos, p_telefono y p_email
  --  pueden ir vacios.
  p_llave_persona     text    default null
)
returns table (
  codigo_corto text,
  token_qr     text,
  fecha        date,
  hora         time,
  --  true: ya tenia su cita ese dia y se le devuelve esa (seccion 33).
  ya_existia   boolean
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_bloque_id  uuid := p_bloque_id;
  v_dia        date;
  v_duenio     citas;
  --  Sin espacios de mas: "  maria   jose " se guarda "maria jose".
  v_nombres    text := regexp_replace(trim(coalesce(p_nombre, '')), '\s+', ' ', 'g');
  v_apellidos  text := regexp_replace(trim(coalesce(p_apellidos, '')), '\s+', ' ', 'g');
  v_telefono   text := trim(coalesce(p_telefono, ''));
  v_domicilio  record;
  v_bloque     bloques;
  --  Variables sueltas y no "dias_entrega" como tipo: Postgres revisa los
  --  tipos declarados al crear la funcion, y esa tabla se crea despues
  --  (seccion 21). Las consultas si se resuelven al ejecutarse.
  v_abre_en    timestamptz;
  v_abre_ant   timestamptz;
  v_codigo_dia text;
  v_dia_cerrado boolean;
  v_abre_a_pie timestamptz;
  v_limite     int;
  v_usadas     int;
  v_persona    personas;
  v_cita       citas;
  v_codigo     text;
  v_intentos   int := 0;
  v_anticipada boolean := false;
  v_previa     citas;
  v_conocida   personas;
begin
  -- ----------------------------------------------------------
  --  ¿Ya viniste antes? (seccion 56)
  -- ----------------------------------------------------------
  if nullif(trim(coalesce(p_llave_persona, '')), '') is not null then
    select p.* into v_conocida
      from llaves_persona l
      join personas p on p.id = l.persona_id
     where l.llave = trim(p_llave_persona)
       and l.vence_en > now();

    if v_conocida.id is null then
      raise exception 'LLAVE_VENCIDA';
    end if;

    --  Sus datos de siempre: con ellos se reconoce su cita del dia.
    v_nombres   := coalesce(nullif(v_conocida.nombres, ''), v_conocida.nombre);
    v_apellidos := coalesce(v_conocida.apellidos, '');
    v_telefono  := coalesce(v_conocida.telefono, '');
  end if;

  --  Quien ya vino antes no los vuelve a escribir: ya se revisaron (y
  --  acepto el aviso de privacidad) la primera vez.
  if v_conocida.id is null then
    if v_nombres = '' then
      raise exception 'NOMBRE_REQUERIDO';
    end if;

    --  Nombre y apellidos separados: la gente escribe primero uno u otro, y
    --  asi las listas se pueden ordenar por apellido sin adivinar.
    if v_apellidos = '' then
      raise exception 'APELLIDOS_REQUERIDOS';
    end if;

    --  Un nombre con numeros casi siempre es el telefono en la casilla equivocada.
    if v_nombres ~ '[0-9]' or v_apellidos ~ '[0-9]' then
      raise exception 'NOMBRE_INVALIDO';
    end if;

    if v_telefono = '' then
      raise exception 'TELEFONO_REQUERIDO';
    end if;

    --  Formato internacional (E.164): "+", la lada y el numero, sin espacios,
    --  de 7 a 15 digitos. La pantalla ya lo convierte asi; esto asegura que
    --  nadie guarde "664 123" llamando a la funcion por fuera.
    if v_telefono !~ '^\+[1-9][0-9]{6,14}$' then
      raise exception 'TELEFONO_INVALIDO';
    end if;

    --  El correo es obligatorio en el registro publico. La columna sigue
    --  aceptando nulos a proposito: el registro desde el panel para un adulto
    --  mayor tiene que poder guardarse sin correo.
    if coalesce(trim(p_email), '') = '' then
      raise exception 'EMAIL_REQUERIDO';
    end if;

    --  Comprobacion minima de forma. No se intenta adivinar si el correo
    --  existe: eso solo se sabe mandandole algo. Solo se atajan dedazos.
    if trim(p_email) !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$' then
      raise exception 'EMAIL_INVALIDO';
    end if;

    --  Domicilio real en Mexico o Estados Unidos (seccion 26).
    select * into v_domicilio
      from validar_domicilio(p_pais, p_codigo_postal, p_colonia, p_calle,
                             p_numero, p_numero_interior, p_sin_domicilio);

    --  La casilla "comparto esta informacion por mi voluntad".
    if not coalesce(p_acepto_privacidad, false) then
      raise exception 'CONSENTIMIENTO_REQUERIDO';
    end if;
  end if;

  -- ----------------------------------------------------------
  --  Acompanante: va en el carro de quien maneja (seccion 39)
  -- ----------------------------------------------------------
  --  Se busca la cita de carro propio de ese codigo ese dia, y la persona
  --  queda en ese mismo horario. No ocupa lugar: el carro ya lo tiene.
  if nullif(trim(coalesce(p_codigo_acompanante, '')), '') is not null then
    select b.fecha into v_dia from bloques b where b.id = p_bloque_id;
    v_dia := coalesce(v_dia, p_fecha);

    select c.* into v_duenio
      from citas c
      join personas p on p.id = c.persona_id
      join bloques  b on b.id = c.bloque_id
     where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo_acompanante)
       and b.fecha = v_dia
       and b.fila = 'carro'
       and c.estado in ('reservada', 'llego')
       and c.acompana_a is null
     order by c.creada_en
     limit 1;

    if v_duenio.id is null then
      raise exception 'ACOMPANANTE_SIN_CITA';
    end if;

    v_bloque_id := v_duenio.bloque_id;
  end if;

  select * into v_bloque from bloques where id = v_bloque_id;
  if not found then
    raise exception 'BLOQUE_NO_EXISTE';
  end if;

  -- ----------------------------------------------------------
  --  Apertura del dia
  -- ----------------------------------------------------------
  select d.abre_en, d.abre_anticipado_en, d.codigo_anticipado, d.cerrado, d.a_pie_abre_en
    into v_abre_en, v_abre_ant, v_codigo_dia, v_dia_cerrado, v_abre_a_pie
    from dias_entrega d
   where d.fecha = v_bloque.fecha;

  if not found or v_dia_cerrado then
    raise exception 'DIA_CERRADO';
  end if;

  if v_bloque.fila = 'a_pie' then
    --  La fila a pie abre a su propia hora, por lo general una hora antes de
    --  empezar a entregar (seccion 38). Sin hora, esta cerrada. El codigo de
    --  suscriptores no adelanta a nadie: el turno es por orden de llegada.
    if v_abre_a_pie is null then
      raise exception 'A_PIE_CERRADO';
    end if;

    if now() < v_abre_a_pie then
      raise exception 'AUN_NO_ABRE';
    end if;

  --  Antes de la hora de apertura solo entra quien trae el codigo de
  --  suscriptor, y solo dentro de su ventana de acceso anticipado.
  elsif now() < v_abre_en then
    if v_abre_ant is null or now() < v_abre_ant then
      raise exception 'AUN_NO_ABRE';
    end if;

    if coalesce(trim(p_codigo_anticipado), '') = '' then
      raise exception 'AUN_NO_ABRE';
    end if;

    if upper(trim(p_codigo_anticipado)) <> v_codigo_dia then
      raise exception 'CODIGO_ANTICIPADO_INVALIDO';
    end if;

    v_anticipada := true;
  end if;

  -- ----------------------------------------------------------
  --  La misma persona, el mismo dia (seccion 33)
  -- ----------------------------------------------------------
  --  Con mala senal la gente toca "confirmar" otra vez, o regresa y lo
  --  vuelve a llenar. Si ya quedo registrada ese dia, se le devuelve SU
  --  cita en vez de un error que la hace creer que no tiene lugar, o en
  --  vez de una segunda cita y una segunda caja.
  --
  --  Solo se le devuelve si es el mismo telefono del registro o si fue
  --  hace menos de media hora (el reintento). Si no, se dice que ya existe
  --  y nada mas: saber el nombre y el telefono de alguien no debe bastar
  --  para sacar su codigo.
  v_previa := cita_de_la_misma_persona(v_bloque.fecha, v_telefono, v_nombres || ' ' || v_apellidos);

  if v_previa.id is not null then
    if (p_dispositivo is not null and v_previa.dispositivo_id = p_dispositivo)
       or v_previa.creada_en > now() - interval '30 minutes' then
      --  Si esta vez si palomeo el boletin, se anota (seccion 54).
      if coalesce(p_boletin, false) and coalesce(nullif(trim(p_email), ''), v_conocida.email) is not null then
        perform anotar_en_boletin(coalesce(nullif(trim(p_email), ''), v_conocida.email), p_idioma, v_previa.persona_id);
      end if;

      return query
        select p.codigo_corto, v_previa.token_qr, b.fecha, b.hora, true
          from personas p, bloques b
         where p.id = v_previa.persona_id
           and b.id = v_previa.bloque_id;
      return;
    end if;

    raise exception 'YA_REGISTRADO_ESE_DIA';
  end if;

  -- ----------------------------------------------------------
  --  Tope por dispositivo
  -- ----------------------------------------------------------
  --  Se cuenta por FECHA DE ENTREGA, no por semana: el lunes y el jueves
  --  son dos entregas distintas. Con el tope en 1, un mismo telefono
  --  aparta su lugar el lunes y tambien el jueves, pero nunca dos veces
  --  el mismo dia. Se sube a 2 o 3 cuando llega una familia que comparte
  --  un solo telefono.
  --
  --  El candado serializa los registros de un mismo telefono. Sin el,
  --  tres pestanas mandando al mismo tiempo pasarian las tres el
  --  "cuantas lleva" antes de que ninguna hubiera insertado: es el
  --  mismo patron ingenuo que reproduce el bug del Google Form.
  --  Quien viene de acompanante no cuenta: es comun que la familia se
  --  registre desde el telefono de quien maneja, y ya tiene su tope por carro.
  if p_dispositivo is not null and v_duenio.id is null then
    perform pg_advisory_xact_lock(hashtext(p_dispositivo));

    select valor::int into v_limite
      from configuracion
     where clave = 'limite_citas_por_dispositivo';

    v_limite := coalesce(v_limite, 1);

    select count(*) into v_usadas
      from citas c
      join bloques b on b.id = c.bloque_id
     where c.dispositivo_id = p_dispositivo
       and b.fecha = v_bloque.fecha
       and c.estado <> 'cancelada'
       and c.acompana_a is null;

    if v_usadas >= v_limite then
      raise exception 'LIMITE_DISPOSITIVO';
    end if;
  end if;

  -- ----------------------------------------------------------
  --  Codigo corto tipo CB-4871
  -- ----------------------------------------------------------
  --  Se reintenta porque dos registros simultaneos pueden sacar el
  --  mismo numero al azar. El indice unico los separa; aqui solo se
  --  vuelve a intentar. Desde el 10 de octubre de 2026 los nuevos son de
  --  5 numeros (CB-10000 a CB-99999, seccion 45): con 4 se iban a acabar.
  --  Los de 4 que ya existen siguen valiendo.
  if v_conocida.id is not null then
    --  Ya vino antes (seccion 56): la misma persona, con su mismo codigo CB.
    --  Su idioma de hoy queda para sus correos.
    v_persona := v_conocida;
    if p_idioma in ('es', 'en', 'vi', 'zh', 'tl', 'ko', 'ht', 'ru', 'so', 'fr') then
      update personas set idioma = p_idioma where id = v_conocida.id;
    end if;
  else
    loop
      v_codigo := 'CB-' || (10000 + floor(random() * 90000))::int::text;

      begin
        --  "nombre" guarda el nombre completo: es el que se muestra al
        --  escanear y en la confirmacion.
        insert into personas (codigo_corto, nombre, nombres, apellidos, telefono, email,
                              pais, codigo_postal, ciudad, colonia, municipio, estado,
                              calle, numero_exterior, numero_interior, direccion,
                              sin_domicilio, acepto_privacidad_en, idioma)
        values (v_codigo,
                v_nombres || ' ' || v_apellidos,
                v_nombres,
                v_apellidos,
                v_telefono,
                nullif(trim(p_email), ''),
                v_domicilio.o_pais,
                v_domicilio.o_codigo_postal,
                v_domicilio.o_ciudad,
                v_domicilio.o_colonia,
                v_domicilio.o_municipio,
                v_domicilio.o_estado,
                v_domicilio.o_calle,
                v_domicilio.o_numero,
                v_domicilio.o_numero_interior,
                v_domicilio.o_direccion,
                coalesce(p_sin_domicilio, false),
                now(),
                case when p_idioma in ('es', 'en', 'vi', 'zh', 'tl', 'ko', 'ht', 'ru', 'so', 'fr') then p_idioma else 'es' end)
        returning * into v_persona;
        exit;
      exception when unique_violation then
        v_intentos := v_intentos + 1;
        if v_intentos > 50 then
          raise exception 'SIN_CODIGOS_DISPONIBLES';
        end if;
      end;
    end loop;
  end if;

  --  reservar_cita hace el bloqueo de fila que impide el sobrecupo y
  --  aplica la regla de una cita por semana. No se duplica aqui.
  v_cita := reservar_cita(v_persona.id, v_bloque_id, v_duenio.id);

  update citas
     set dispositivo_id        = p_dispositivo,
         con_codigo_anticipado = v_anticipada
   where id = v_cita.id;

  --  Solo con la casilla marcada (seccion 54).
  if coalesce(p_boletin, false) and coalesce(nullif(trim(p_email), ''), v_persona.email) is not null then
    perform anotar_en_boletin(coalesce(nullif(trim(p_email), ''), v_persona.email), p_idioma, v_persona.id);
  end if;

  return query
    select v_persona.codigo_corto, v_cita.token_qr, v_bloque.fecha, v_bloque.hora, false;
end;
$$;


revoke execute on function registrar_y_reservar(text, text, text, uuid, text, text, text, text, text, text, text, boolean, boolean, text, text, text, date, text, boolean, text) from public;
grant  execute on function registrar_y_reservar(text, text, text, uuid, text, text, text, text, text, text, text, boolean, boolean, text, text, text, date, text, boolean, text) to anon, authenticated;


-- ============================================================
--  16. CONSULTAR LA PROPIA CITA
-- ============================================================
--  Alimenta /confirmacion/:token. Permite recargar la pagina o volver
--  al enlace despues, sin perder el codigo.
--
--  Devuelve el nombre porque el mockup lo muestra ("A nombre de...") y
--  porque el voluntario lo necesita para cotejar. No expone telefono,
--  correo ni direccion: quien tiene el token ve su cita, nada mas.
--
--  El token son 24 bytes aleatorios, no se adivina.
--
--  Le crecieron saltado_en y anulado (seccion 46): se borra y se vuelve a
--  crear.

drop function if exists consultar_cita(text);

create or replace function consultar_cita(p_token text)
returns table (
  codigo_corto text,
  nombre       text,
  fecha        date,
  hora         time,
  estado       text,
  fila         text,
  --  Su numero en la fila a pie (seccion 38). Nulo en carro.
  turno        int,
  --  A pie (seccion 46): a que hora lo llamaron y no estaba, y si su turno
  --  se anulo. El escaner pregunta antes de entregarle a quien llega tarde.
  saltado_en   timestamp,
  anulado      boolean
)
language sql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select p.codigo_corto, p.nombre, b.fecha, b.hora, c.estado, b.fila, c.turno,
         c.turno_saltado_en at time zone 'America/Los_Angeles',
         c.turno_anulado_en is not null
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
   where c.token_qr = p_token;
$$;


revoke execute on function consultar_cita(text) from public;
grant  execute on function consultar_cita(text) to anon, authenticated;


-- ============================================================
--  17. PANEL: CITAS DE HOY
-- ============================================================
--  Alimenta /admin. Todo aqui es solo para personal con sesion: nada
--  se otorga a anon.
--
--  ROLES: estas funciones son solo del administrador (seccion 20). La
--  restriccion va dentro de cada funcion, no en la pantalla: una
--  pantalla se esquiva, una funcion no.

--  Los numeros del encabezado del panel.
--
--  Un dia que ya paso no tiene "faltan por llegar": quien tenia cita y nunca
--  se escaneo cuenta como "no asistio". No se guarda asi en la tabla (nada
--  corre a medianoche); se calcula al leer, y siempre sale al dia.
--
--  Se borra antes de crearla porque cambian sus columnas de salida, y
--  Postgres no deja cambiarlas con "create or replace".
drop function if exists resumen_del_dia(date);

create or replace function resumen_del_dia(p_fecha date default null, p_fila text default null)
returns table (
  fecha              date,
  con_cita           int,
  ya_recibieron      int,
  faltan_por_llegar  int,
  no_asistieron      int,
  canceladas         int,
  sin_cita           int,
  con_pase           int,
  intentos_repetidos int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_fecha  date    := coalesce(p_fecha, current_date);
  v_pasado boolean := coalesce(p_fecha, current_date) < current_date;
begin
  -- Los numeros del dia: el administrador siempre, y el voluntario si
  -- tiene puesta su palomita (seccion 31).
  perform exigir_permiso('ver_citas_del_dia');

  if p_fila is not null and p_fila not in ('carro', 'a_pie') then
    raise exception 'FILA_INVALIDA';
  end if;

  return query
  select
    v_fecha,
    x.n_con_cita,
    x.n_recibieron,
    case when v_pasado then 0 else x.n_sin_escanear end,
    x.n_no_asistio + case when v_pasado then x.n_sin_escanear else 0 end,
    x.n_canceladas,
    --  Las anotadas por error se anulan y ya no cuentan (seccion 22).
    (select count(*)::int from entradas_sin_cita s
      where s.fecha = v_fecha and s.anulada_en is null and (p_fila is null or s.fila = p_fila)),
    --  Las cajas de los pases permanentes (seccion 29). No tienen
    --  cita: no apartan lugar, pero si cuentan como caja entregada.
    (select count(*)::int from entregas_pase e where e.fecha = v_fecha and (p_fila is null or e.fila = p_fila)),
    --  Intentos repetidos: alguien trato de usar dos veces el mismo
    --  codigo. Es la senal de que el corte esta funcionando y de que
    --  hay quien lo esta intentando.
    (select count(*)::int from escaneos e
       join citas   c on c.id = e.cita_id
       join bloques b on b.id = c.bloque_id
      where b.fecha = v_fecha and e.resultado = 'YA_USADO' and (p_fila is null or b.fila = p_fila))
  from (
    select count(*) filter (where c.estado <> 'cancelada')::int             as n_con_cita,
           count(*) filter (where c.estado = 'entregada')::int             as n_recibieron,
           count(*) filter (where c.estado in ('reservada', 'llego'))::int as n_sin_escanear,
           count(*) filter (where c.estado = 'no_asistio')::int            as n_no_asistio,
           count(*) filter (where c.estado = 'cancelada')::int             as n_canceladas
      from citas c
      join bloques b on b.id = c.bloque_id
     where b.fecha = v_fecha
       and (p_fila is null or b.fila = p_fila)
  ) x;
end;
$$;


revoke execute on function resumen_del_dia(date, text) from public;
grant  execute on function resumen_del_dia(date, text) to authenticated;


--  La lista de llegadas del mockup 8.
--
--  NO salen telefono, correo ni direccion: un voluntario en la entrada no los
--  necesita para dejar pasar a alguien, y parte de la comunidad tiene
--  estatus migratorio delicado.
--
--  Las canceladas tambien salen, con quien cancelo (su correo; nulo si fue la
--  propia persona desde su enlace), cuando y por que. En un dia que ya paso,
--  quien nunca se escaneo sale como "no_asistio".
--
--  Se borra antes de crearla porque cambian sus columnas de salida.
drop function if exists citas_del_dia(date);

create or replace function citas_del_dia(p_fecha date default null)
returns table (
  nombre             text,
  codigo_corto       text,
  ciudad             text,
  hora               time,
  estado             text,
  usado_en           timestamptz,
  cancelada_en       timestamptz,
  cancelada_por      text,
  motivo_cancelacion text,
  fila               text,
  --  Quien la marco entregada a mano (seccion 35); null si se escaneo.
  marcada_por        text,
  --  Acompanantes (seccion 39): si viene en el carro de alguien, el codigo
  --  y el nombre de quien maneja; si maneja, cuantos trae.
  en_carro_de        text,
  en_carro_de_nombre text,
  acompanantes       int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  -- La lista de personas es solo del administrador: un voluntario no ve
  -- el padron, solo lo necesario para escanear.
  perform exigir_permiso('ver_citas_del_dia');

  return query
  select p.nombre,
         p.codigo_corto,
         p.ciudad,
         b.hora,
         case when c.estado in ('reservada', 'llego') and b.fecha < current_date
              then 'no_asistio'
              else c.estado
         end,
         c.usado_en,
         c.cancelada_en,
         u.email::text,
         c.motivo_cancelacion,
         b.fila,
         (select um.email::text
            from entregas_marcadas m
            left join auth.users um on um.id = m.marcada_por
           where m.cita_id = c.id
           order by m.marcada_en desc
           limit 1),
         pd.codigo_corto,
         pd.nombre,
         (select count(*)::int from citas a
           where a.acompana_a = c.id and a.estado <> 'cancelada')
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
    left join auth.users u on u.id = c.cancelada_por
    left join citas    cd on cd.id = c.acompana_a
    left join personas pd on pd.id = cd.persona_id
   where b.fecha = coalesce(p_fecha, current_date)
   order by b.hora, p.nombre;
end;
$$;


revoke execute on function citas_del_dia(date) from public, anon;
grant  execute on function citas_del_dia(date) to authenticated;


--  Los cupos por horario, para el bloque "Cupo de cada horario".
--
--  Distinta de consultar_disponibilidad(): esa es para el publico y
--  esconde los horarios cerrados. El administrador necesita verlos,
--  justamente para poder reabrirlos.
drop function if exists bloques_del_dia(date);

create or replace function bloques_del_dia(p_fecha date default null)
returns table (
  bloque_id uuid,
  hora      time,
  capacidad int,
  ocupados  int,
  libres    int,
  cerrado   boolean,
  fila      text
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_permiso('ver_citas_del_dia');

  return query
  select b.id,
         b.hora,
         b.capacidad,
         --  Carros, no personas (seccion 39).
         count(c.id) filter (where c.estado <> 'cancelada' and c.acompana_a is null)::int,
         greatest(b.capacidad - count(c.id) filter (where c.estado <> 'cancelada' and c.acompana_a is null), 0)::int,
         b.cerrado,
         b.fila
    from bloques b
    left join citas c on c.bloque_id = b.id
   where b.fecha = coalesce(p_fecha, current_date)
   group by b.id, b.hora, b.capacidad, b.cerrado, b.fila
   order by b.fila = 'a_pie', b.hora;
end;
$$;


revoke execute on function bloques_del_dia(date) from public;
grant  execute on function bloques_del_dia(date) to authenticated;


-- ============================================================
--  18. ESCANEO: RESPALDO MANUAL
-- ============================================================
--  Cuando el QR no se deja leer -- pantalla rota, sol de frente, el
--  senor que no trae el telefono -- el voluntario busca por nombre o
--  por el codigo corto. Es el plan B que exige CLAUDE.md, y la razon
--  de que el codigo corto exista.

--  Busca citas para el respaldo manual del escaneo.
--
--  Dos modos, a proposito distintos:
--
--  * Por NOMBRE o parte del codigo: solo las citas de HOY. No es un
--    buscador del padron; fuera del dia de entrega no devuelve nada.
--
--  * Con el codigo corto EXACTO (CB-4871): tambien sus citas cercanas de
--    otros dias, de una semana antes a dos semanas despues, para poder
--    autorizarlas si llego en otra fecha. Tener el codigo completo ya
--    identifica a la persona, asi que no abre el padron.
--
--  Nunca expone telefono, correo, direccion ni el token del QR.
--
--  Se borra antes de crearla porque cambian las columnas de salida (la
--  fecha; despues la fila y el turno, seccion 44), y Postgres no deja
--  cambiarlas con "create or replace".
drop function if exists buscar_para_escaneo(text);

create or replace function buscar_para_escaneo(p_texto text)
returns table (
  nombre       text,
  codigo_corto text,
  fecha        date,
  hora         time,
  estado       text,
  --  true: no hubo coincidencia exacta y este codigo se parece al
  --  tecleado (un digito distinto o dos al reves). Solo citas de hoy.
  parecido     boolean,
  --  De que fila es, y su turno si es a pie (seccion 44): en la fila a pie
  --  el escaner muestra solo turnos a pie, con su numero.
  fila         text,
  turno        int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_texto    text   := trim(coalesce(p_texto, ''));
  --  "cb 4871", "4871" o "CB487l" se buscan como CB-4871 (seccion 33).
  v_codigo   text   := normalizar_codigo_corto(p_texto);
  --  Sin acentos y en cualquier orden: "garcia maria" encuentra a
  --  "María García". En el telefono casi nadie escribe acentos.
  v_palabras text[] := array_remove(string_to_array(normalizar_texto(p_texto), ' '), '');
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if v_texto = '' then
    return;
  end if;

  return query
  select p.nombre, p.codigo_corto, b.fecha, b.hora, c.estado, false, b.fila, c.turno
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
   where c.estado <> 'cancelada'
     and (
       --  Los turnos sin datos (personas.anonima) solo salen con el codigo
       --  EXACTO: su codigo es lo unico que prueba de quien es el turno. Si
       --  dos dicen "yo soy el 50", gana quien sabe el codigo (seccion 43).
       (b.fecha = current_date
        and not p.anonima
        and (p.codigo_corto ilike '%' || v_texto || '%'
             or (cardinality(v_palabras) > 0
                 and not exists (select 1 from unnest(v_palabras) w
                                  where normalizar_texto(p.nombre) not like '%' || w || '%'))))
       or
       (upper(p.codigo_corto) = v_codigo
        and b.fecha between current_date - 7 and current_date + 14)
     )
   order by (b.fecha = current_date) desc,
            abs(b.fecha - current_date),
            p.nombre
   limit 20;

  --  Nada con ese codigo: casi siempre es un digito mal tecleado. Se
  --  ofrecen los de HOY que se le parecen, y el voluntario confirma con
  --  el nombre. No abre el padron: son las mismas citas que ya salen al
  --  buscar por nombre.
  if found or v_codigo !~ '^CB-[0-9]{4,5}$' then
    return;
  end if;

  return query
  select p.nombre, p.codigo_corto, b.fecha, b.hora, c.estado, true, b.fila, c.turno
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
   where c.estado <> 'cancelada'
     and b.fecha = current_date
     and not p.anonima
     and codigos_parecidos(upper(p.codigo_corto), v_codigo)
   order by p.nombre
   limit 5;
end;
$$;


revoke execute on function buscar_para_escaneo(text) from public;
grant  execute on function buscar_para_escaneo(text) to authenticated;


--  Registra la entrega usando el codigo corto en vez del QR.
--
--  NO reimplementa la logica: busca el token de la cita de hoy y llama
--  a registrar_entrega(), que es la que tiene el bloqueo de fila ya
--  probado con diez escaneos simultaneos. Duplicar esa logica seria
--  crear una segunda puerta sin candado.
create or replace function registrar_entrega_por_codigo(p_codigo text)
returns table (
  resultado    text,
  nombre       text,
  codigo_corto text,
  hora         time
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_token text;
begin
  select c.token_qr into v_token
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
   where b.fecha = current_date
     and c.estado <> 'cancelada'
     and upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
   limit 1;

  if v_token is null then
    return query select 'NO_EXISTE'::text, null::text, null::text, null::time;
    return;
  end if;

  return query select * from registrar_entrega(v_token);
end;
$$;


revoke execute on function registrar_entrega_por_codigo(text) from public;
grant  execute on function registrar_entrega_por_codigo(text) to authenticated;


-- ============================================================
--  19. AUTORIZAR UNA ENTREGA DE OTRA FECHA
-- ============================================================
--  A veces el administrador decide entregar a alguien cuya cita era de
--  otro dia: llego un dia antes, o se le paso la fecha. Se permite, pero
--  solo con el codigo personal de quien autoriza, y queda en la bitacora
--  quien lo autorizo.
--
--  Solo se salta la FECHA. Lo demas no se negocia: un codigo ya usado
--  sigue siendo YA_USADO y una cita cancelada sigue sin proceder.
--  1 QR = 1 caja.

--  Quien puede autorizar. Se da de alta desde el SQL Editor con
--  definir_autorizador(): un voluntario no puede darse de alta a si mismo.
--  El codigo se guarda cifrado con bcrypt, nunca en claro.
create table if not exists autorizadores (
  usuario_id     uuid primary key references auth.users(id) on delete cascade,
  codigo_hash    text not null,
  activo         boolean not null default true,
  actualizado_en timestamptz not null default now()
);

alter table autorizadores enable row level security;

--  Intentos de autorizacion, para frenar a quien quiera adivinar un codigo.
create table if not exists intentos_autorizacion (
  id         uuid primary key default gen_random_uuid(),
  usuario_id uuid not null,
  exitoso    boolean not null,
  creado_en  timestamptz not null default now()
);

alter table intentos_autorizacion enable row level security;

create index if not exists idx_intentos_autorizacion
  on intentos_autorizacion (usuario_id, creado_en);

--  Quien autorizo cada entrega fuera de fecha. Nulo en las entregas normales.
alter table escaneos add column if not exists autorizado_por uuid;


--  Da de alta (o cambia el codigo de) una persona que puede autorizar.
--
--  Uso, en el SQL Editor:
--    select definir_autorizador('pastor@correo.com', 'su-codigo-personal');
--
--  Para quitarle el permiso:
--    update autorizadores set activo = false
--     where usuario_id = (select id from auth.users where email = 'pastor@correo.com');
create or replace function definir_autorizador(p_correo text, p_codigo text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_usuario uuid;
begin
  if length(coalesce(p_codigo, '')) < 6 then
    raise exception 'CODIGO_MUY_CORTO: el codigo debe tener al menos 6 caracteres';
  end if;

  select id into v_usuario
    from auth.users
   where lower(email) = lower(trim(p_correo));

  if v_usuario is null then
    raise exception 'USUARIO_NO_EXISTE: primero crea la cuenta en Authentication';
  end if;

  -- El codigo es "la contrasena del admin" que el voluntario pide para una
  -- entrega de otra fecha. Solo un administrador puede tenerlo.
  if not exists (select 1 from personal
                  where usuario_id = v_usuario and rol = 'admin' and activo) then
    raise exception 'NO_ES_ADMIN: primero corre definir_personal(correo, ''admin'')';
  end if;

  insert into autorizadores (usuario_id, codigo_hash, activo, actualizado_en)
  values (v_usuario, crypt(p_codigo, gen_salt('bf')), true, now())
  on conflict (usuario_id) do update
     set codigo_hash    = excluded.codigo_hash,
         activo         = true,
         actualizado_en = now();

  return 'AUTORIZADOR_LISTO';
end;
$$;

--  Solo desde el SQL Editor. No se otorga a nadie mas.
revoke execute on function definir_autorizador(text, text) from public, anon, authenticated;


--  Registra la entrega de una cita de otra fecha, con codigo de autorizacion.
create or replace function registrar_entrega_autorizada(p_token text, p_codigo text)
returns table (
  resultado    text,
  nombre       text,
  codigo_corto text,
  hora         time
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario     uuid := auth.uid();
  v_rol         text;
  v_autorizador uuid;
  v_fallidos    int;
  v_cita        citas;
  v_persona     personas;
  v_bloque      bloques;
begin
  if v_usuario is null then
    raise exception 'SIN_SESION';
  end if;

  v_rol := exigir_rol(array['admin', 'voluntario']);

  if v_rol = 'admin' then
    -- El administrador autoriza con su propia sesion: no necesita codigo.
    -- Queda registrado a su nombre igual.
    v_autorizador := v_usuario;
  else
    -- Freno contra adivinar: 5 intentos fallidos en 15 minutos dejan a
    -- esa cuenta sin poder intentar durante otros 15.
    select count(*) into v_fallidos
      from intentos_autorizacion
     where usuario_id = v_usuario
       and not exitoso
       and creado_en > now() - interval '15 minutes';

    if v_fallidos >= 5 then
      return query select 'BLOQUEADO'::text, null::text, null::text, null::time;
      return;
    end if;

    -- El codigo tiene que ser de un administrador activo.
    select a.usuario_id into v_autorizador
      from autorizadores a
      join personal pe on pe.usuario_id = a.usuario_id
                      and pe.rol = 'admin'
                      and pe.activo
     where a.activo
       and a.codigo_hash = crypt(coalesce(p_codigo, ''), a.codigo_hash)
     limit 1;

    if v_autorizador is null then
      -- Se registra y se RESPONDE (no se lanza error): un error desharia
      -- el registro del intento fallido y el freno nunca se activaria.
      insert into intentos_autorizacion (usuario_id, exitoso) values (v_usuario, false);
      return query select 'CODIGO_INVALIDO'::text, null::text, null::text, null::time;
      return;
    end if;

    insert into intentos_autorizacion (usuario_id, exitoso) values (v_usuario, true);
  end if;

  -- Mismo candado de fila que registrar_entrega(): dos escaneos
  -- simultaneos del mismo codigo no pueden entregar dos cajas.
  select * into v_cita
    from citas
   where token_qr = p_token
     for update;

  if not found then
    return query select 'NO_EXISTE'::text, null::text, null::text, null::time;
    return;
  end if;

  select * into v_persona from personas where id = v_cita.persona_id;
  select * into v_bloque  from bloques  where id = v_cita.bloque_id;

  --  Cada fila tiene su gente (seccion 32). Autorizar salta la
  --  FECHA, no la fila. Quien escanea en la fila de
  --  carros no entrega un codigo de la fila a pie: se le dice a donde
  --  mandarlo y el codigo NO se quema, para que en su fila si pase.
  if not puede_escanear_fila(v_bloque.fila) then
    insert into escaneos (cita_id, usuario_id, resultado)
    values (v_cita.id, v_usuario, 'OTRA_FILA');

    return query select 'OTRA_FILA'::text, v_persona.nombre,
                        v_persona.codigo_corto, v_bloque.hora;
    return;
  end if;

  if v_cita.estado = 'entregada' then
    insert into escaneos (cita_id, usuario_id, resultado)
    values (v_cita.id, v_usuario, 'YA_USADO');

    return query select 'YA_USADO'::text, v_persona.nombre,
                        v_persona.codigo_corto, v_bloque.hora;
    return;
  end if;

  if v_cita.estado = 'cancelada' then
    return query select 'CANCELADA'::text, v_persona.nombre,
                        v_persona.codigo_corto, v_bloque.hora;
    return;
  end if;

  update citas
     set estado   = 'entregada',
         usado_en = now()
   where id = v_cita.id;

  insert into escaneos (cita_id, usuario_id, resultado, autorizado_por)
  values (v_cita.id, v_usuario, 'VALIDO_AUTORIZADO', v_autorizador);

  return query select 'VALIDO_AUTORIZADO'::text, v_persona.nombre,
                      v_persona.codigo_corto, v_bloque.hora;
end;
$$;


revoke execute on function registrar_entrega_autorizada(text, text) from public;
grant  execute on function registrar_entrega_autorizada(text, text) to authenticated;


--  Autoriza la entrega de otra fecha usando el codigo corto en vez del QR.
--
--  NO reimplementa nada: busca el token de esa cita y llama a
--  registrar_entrega_autorizada(), que tiene el candado de fila, el freno
--  de intentos fallidos y el registro de quien autorizo.
create or replace function registrar_entrega_autorizada_por_codigo(
  p_codigo              text,
  p_fecha               date,
  p_codigo_autorizacion text
)
returns table (
  resultado    text,
  nombre       text,
  codigo_corto text,
  hora         time
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_token text;
begin
  select c.token_qr into v_token
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
     and b.fecha = p_fecha
     and c.estado <> 'cancelada'
   limit 1;

  if v_token is null then
    return query select 'NO_EXISTE'::text, null::text, null::text, null::time;
    return;
  end if;

  return query select * from registrar_entrega_autorizada(v_token, p_codigo_autorizacion);
end;
$$;


revoke execute on function registrar_entrega_autorizada_por_codigo(text, date, text) from public;
grant  execute on function registrar_entrega_autorizada_por_codigo(text, date, text) to authenticated;


-- ============================================================
--  20. ROLES DEL PERSONAL
-- ============================================================
--  Tres roles:
--    admin      -> el pastor. Ve todo el panel y las estadisticas,
--                  registra personas desde el panel sin limite por
--                  dispositivo, y autoriza entregas de otra fecha sin codigo.
--    voluntario -> solo escanea. Entrega las citas del dia; para una de
--                  otra fecha necesita el codigo de autorizacion de un admin.
--    usuario    -> el publico. En la V1 no tiene cuenta y no aparece aqui.
--
--  Una cuenta de Authentication que no este en esta tabla no puede hacer
--  nada en el panel. Los permisos se revisan DENTRO de cada funcion: una
--  pantalla escondida se esquiva escribiendo la direccion, una funcion no.
--
--  Varias funciones de secciones anteriores (8, 17, 18 y 19) llaman a
--  exigir_rol(). PL/pgSQL resuelve esas llamadas al ejecutarse, no al
--  crearse, por eso pueden estar definidas antes que esta seccion.

create table if not exists personal (
  usuario_id     uuid primary key references auth.users(id) on delete cascade,
  rol            text not null check (rol in ('admin', 'voluntario')),
  activo         boolean not null default true,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);

alter table personal enable row level security;


--  Revisa que quien llama tenga uno de los roles pedidos. Devuelve su rol.
--  El codigo de error 42501 es "permiso denegado": la aplicacion ya sabe
--  mostrarlo como tal.
create or replace function exigir_rol(p_roles text[])
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_rol text;
begin
  if auth.uid() is null then
    raise exception 'SIN_SESION' using errcode = '42501';
  end if;

  select rol into v_rol
    from personal
   where usuario_id = auth.uid()
     and activo;

  if v_rol is null or not (v_rol = any (p_roles)) then
    raise exception 'SIN_PERMISO' using errcode = '42501';
  end if;

  return v_rol;
end;
$$;

revoke execute on function exigir_rol(text[]) from public, anon, authenticated;


--  El rol de la cuenta con sesion, para que la aplicacion sepa que
--  pantallas mostrar. Devuelve null si la cuenta no es del personal.
create or replace function mi_rol()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select rol from personal where usuario_id = auth.uid() and activo;
$$;

revoke execute on function mi_rol() from public;
grant  execute on function mi_rol() to authenticated;


--  Da de alta o cambia el rol de una cuenta del personal.
--
--  Uso, en el SQL Editor. Funciona aunque la persona todavia no haya
--  entrado: el rol queda pendiente y se aplica al entrar con Google (seccion 23).
--    select definir_personal('pastor@correo.com', 'admin');
--    select definir_personal('voluntario@correo.com', 'voluntario');
--
--  Para quitarle el acceso:
--    update personal set activo = false
--     where usuario_id = (select id from auth.users where email = 'voluntario@correo.com');
create or replace function definir_personal(p_correo text, p_rol text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_correo  text := lower(trim(coalesce(p_correo, '')));
  v_usuario uuid;
begin
  if p_rol not in ('admin', 'voluntario') then
    raise exception 'ROL_INVALIDO: usa admin o voluntario';
  end if;

  if v_correo !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$' then
    raise exception 'CORREO_INVALIDO: revisa como esta escrito el correo';
  end if;

  select id into v_usuario
    from auth.users
   where lower(email) = v_correo;

  --  Todavia no tiene cuenta (va a entrar con Google por primera vez): el
  --  correo queda autorizado y el rol se aplica solo al entrar (seccion 23).
  if v_usuario is null then
    insert into personal_pendiente (correo, rol)
    values (v_correo, p_rol)
    on conflict (correo) do update
       set rol       = excluded.rol,
           creado_en = now();

    return 'PENDIENTE: ' || v_correo || ' sera ' || p_rol || ' en cuanto entre con Google';
  end if;

  insert into personal (usuario_id, rol, activo)
  values (v_usuario, p_rol, true)
  on conflict (usuario_id) do update
     set rol            = excluded.rol,
         activo         = true,
         actualizado_en = now();

  delete from personal_pendiente where correo = v_correo;

  return 'PERSONAL_LISTO: ' || p_rol;
end;
$$;

--  Solo desde el SQL Editor.
revoke execute on function definir_personal(text, text) from public, anon, authenticated;


--  Quien del personal hizo cada registro desde el panel. Nulo en los
--  registros que las familias hacen por su cuenta.
alter table citas add column if not exists registrado_por uuid;


--  Registro desde el panel, para quien no puede registrarse por su cuenta.
--
--  Solo admin. A diferencia del formulario publico:
--    * no aplica el limite por dispositivo: la computadora de la oficina
--      registra a muchas personas;
--    * el correo es opcional: muchos adultos mayores no tienen.
--  El domicilio y la confirmacion de privacidad se piden igual que en el
--  publico (la persona se la confirma al pastor). El corte de cupo y la
--  regla de una cita por semana siguen igual, porque la cita la aparta
--  reservar_cita().
--
--  Se borra la version anterior: su p_ciudad dejo su lugar al domicilio.
drop function if exists registrar_desde_panel(text, text, text, uuid, text, text);

drop function if exists registrar_desde_panel(text, text, text, uuid, text, text, text, text, text, text, text, boolean, boolean);

--  Le crecieron p_codigo_acompanante y p_fecha, como al registro publico
--  (seccion 39).
drop function if exists registrar_desde_panel(text, text, text, uuid, text, text, text, text, text, text, text, boolean, boolean, text, date);

create or replace function registrar_desde_panel(
  p_nombre            text,
  p_apellidos         text,
  p_telefono          text,
  p_bloque_id         uuid,
  p_email             text    default null,
  p_pais              text    default null,
  p_codigo_postal     text    default null,
  p_colonia           text    default null,
  p_calle             text    default null,
  p_numero            text    default null,
  p_numero_interior   text    default null,
  p_sin_domicilio     boolean default false,
  p_acepto_privacidad boolean default false,
  --  Viene en el carro de alguien que ya tiene cita (seccion 39): el codigo
  --  CB de quien maneja. Va a su horario; con p_fecha basta.
  p_codigo_acompanante text   default null,
  p_fecha             date    default null
)
returns table (
  codigo_corto text,
  token_qr     text,
  fecha        date,
  hora         time,
  --  true: ya tenia su cita ese dia y se le devuelve esa (seccion 33).
  ya_existia   boolean
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario   uuid := auth.uid();
  v_bloque_id uuid := p_bloque_id;
  v_dia       date;
  v_duenio    citas;
  v_nombres   text := regexp_replace(trim(coalesce(p_nombre, '')), '\s+', ' ', 'g');
  v_apellidos text := regexp_replace(trim(coalesce(p_apellidos, '')), '\s+', ' ', 'g');
  v_telefono  text := trim(coalesce(p_telefono, ''));
  v_domicilio record;
  v_bloque    bloques;
  v_persona   personas;
  v_cita      citas;
  v_codigo    text;
  v_intentos  int := 0;
  v_previa    citas;
begin
  perform exigir_permiso('registrar_personas');

  if v_nombres = '' then
    raise exception 'NOMBRE_REQUERIDO';
  end if;

  if v_apellidos = '' then
    raise exception 'APELLIDOS_REQUERIDOS';
  end if;

  if v_nombres ~ '[0-9]' or v_apellidos ~ '[0-9]' then
    raise exception 'NOMBRE_INVALIDO';
  end if;

  if v_telefono = '' then
    raise exception 'TELEFONO_REQUERIDO';
  end if;

  if v_telefono !~ '^\+[1-9][0-9]{6,14}$' then
    raise exception 'TELEFONO_INVALIDO';
  end if;

  if coalesce(trim(p_email), '') <> ''
     and trim(p_email) !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$' then
    raise exception 'EMAIL_INVALIDO';
  end if;

  select * into v_domicilio
    from validar_domicilio(p_pais, p_codigo_postal, p_colonia, p_calle,
                           p_numero, p_numero_interior, p_sin_domicilio);

  if not coalesce(p_acepto_privacidad, false) then
    raise exception 'CONSENTIMIENTO_REQUERIDO';
  end if;

  --  Acompanante: la cita de carro propio de ese codigo ese dia, igual que
  --  en el registro publico. Queda en ese horario y no ocupa otro lugar; el
  --  tope por carro lo revisa reservar_cita().
  if nullif(trim(coalesce(p_codigo_acompanante, '')), '') is not null then
    select b.fecha into v_dia from bloques b where b.id = p_bloque_id;
    v_dia := coalesce(v_dia, p_fecha);

    select c.* into v_duenio
      from citas c
      join personas p on p.id = c.persona_id
      join bloques  b on b.id = c.bloque_id
     where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo_acompanante)
       and b.fecha = v_dia
       and b.fila = 'carro'
       and c.estado in ('reservada', 'llego')
       and c.acompana_a is null
     order by c.creada_en
     limit 1;

    if v_duenio.id is null then
      raise exception 'ACOMPANANTE_SIN_CITA';
    end if;

    v_bloque_id := v_duenio.bloque_id;
  end if;

  --  Sin horario se da de alta a la persona y ya: es lo que hace falta
  --  para darle un pase permanente (seccion 29), que no aparta lugar.
  if v_bloque_id is not null then
    select * into v_bloque from bloques where id = v_bloque_id;
    if not found then
      raise exception 'BLOQUE_NO_EXISTE';
    end if;

    --  La fila a pie no recibe citas hasta que el administrador la arme con
    --  su hora de apertura (seccion 38). El equipo si registra antes de esa
    --  hora, igual que en carro.
    if v_bloque.fila = 'a_pie'
       and not exists (select 1 from dias_entrega d
                        where d.fecha = v_bloque.fecha and d.a_pie_abre_en is not null) then
      raise exception 'A_PIE_CERRADO';
    end if;

    --  El admin puede registrar aunque el dia no se haya abierto al publico,
    --  pero no en un dia cerrado (dia festivo, entrega cancelada).
    --  "d.fecha" calificado: sin prefijo chocaria con la columna "fecha" que
    --  devuelve esta funcion.
    if not exists (select 1 from dias_entrega d where d.fecha = v_bloque.fecha and not d.cerrado) then
      raise exception 'DIA_CERRADO';
    end if;

    --  La misma persona ya tiene cita ese dia (seccion 33): se devuelve la
    --  suya, que el personal puede ver, en vez de darle una segunda.
    v_previa := cita_de_la_misma_persona(v_bloque.fecha, v_telefono, v_nombres || ' ' || v_apellidos);

    if v_previa.id is not null then
      return query
        select p.codigo_corto, v_previa.token_qr, b.fecha, b.hora, true
          from personas p, bloques b
         where p.id = v_previa.persona_id
           and b.id = v_previa.bloque_id;
      return;
    end if;
  end if;

  --  5 numeros, como en el registro publico (seccion 45).
  loop
    v_codigo := 'CB-' || (10000 + floor(random() * 90000))::int::text;

    begin
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono, email,
                            pais, codigo_postal, ciudad, colonia, municipio, estado,
                            calle, numero_exterior, numero_interior, direccion,
                            sin_domicilio, acepto_privacidad_en)
      values (v_codigo,
              v_nombres || ' ' || v_apellidos,
              v_nombres,
              v_apellidos,
              v_telefono,
              nullif(trim(p_email), ''),
              v_domicilio.o_pais,
              v_domicilio.o_codigo_postal,
              v_domicilio.o_ciudad,
              v_domicilio.o_colonia,
              v_domicilio.o_municipio,
              v_domicilio.o_estado,
              v_domicilio.o_calle,
              v_domicilio.o_numero,
              v_domicilio.o_numero_interior,
              v_domicilio.o_direccion,
              coalesce(p_sin_domicilio, false),
              now())
      returning * into v_persona;
      exit;
    exception when unique_violation then
      v_intentos := v_intentos + 1;
      if v_intentos > 50 then
        raise exception 'SIN_CODIGOS_DISPONIBLES';
      end if;
    end;
  end loop;

  if v_bloque_id is null then
    return query select v_persona.codigo_corto, null::text, null::date, null::time, false;
    return;
  end if;

  v_cita := reservar_cita(v_persona.id, v_bloque_id, v_duenio.id);

  update citas set registrado_por = v_usuario where id = v_cita.id;

  return query
    select v_persona.codigo_corto, v_cita.token_qr, v_bloque.fecha, v_bloque.hora, false;
end;
$$;


revoke execute on function registrar_desde_panel(text, text, text, uuid, text, text, text, text, text, text, text, boolean, boolean, text, date) from public, anon;
grant  execute on function registrar_desde_panel(text, text, text, uuid, text, text, text, text, text, text, text, boolean, boolean, text, date) to authenticated;


-- ============================================================
--  21. DIAS DE ENTREGA: APERTURA Y ACCESO ANTICIPADO
-- ============================================================
--  Cada fecha de entrega se abre al publico a la hora que decide el
--  administrador. Antes de esa hora nadie puede reservar, salvo quien tenga
--  el codigo de suscriptor de Facebook de esa fecha, y solo desde
--  abre_anticipado_en. Si abre_anticipado_en es nulo, no hay acceso
--  anticipado para esa fecha.
--
--  La regla vive en registrar_y_reservar(), la unica puerta publica.
--  Esconder la fecha en el calendario no bastaria: es el mismo error del
--  Google Form, que avisaba "lleno" pero no bloqueaba.

--  Codigo aleatorio de 6 caracteres. Sin 0/O ni 1/I: el pastor lo publica
--  en Facebook y la gente lo teclea, y esas letras se confunden.
create or replace function generar_codigo_anticipado()
returns text
language plpgsql
volatile
set search_path = public, extensions, pg_temp
as $$
declare
  v_letras constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_codigo text := '';
begin
  for i in 1..6 loop
    -- 32 letras: el residuo de un byte entre 32 no favorece a ninguna.
    v_codigo := v_codigo || substr(v_letras, 1 + (get_byte(gen_random_bytes(1), 0) % 32), 1);
  end loop;
  return v_codigo;
end;
$$;

revoke execute on function generar_codigo_anticipado() from public, anon, authenticated;


create table if not exists dias_entrega (
  fecha              date primary key,
  abre_en            timestamptz not null,
  abre_anticipado_en timestamptz,
  codigo_anticipado  text not null,
  cerrado            boolean not null default false,
  --  A que hora abre el registro de la fila a pie (seccion 38). Nulo: ese
  --  dia no hay fila a pie.
  a_pie_abre_en      timestamptz,
  creado_en          timestamptz not null default now(),
  actualizado_en     timestamptz not null default now(),
  check (abre_anticipado_en is null or abre_anticipado_en <= abre_en)
);

alter table dias_entrega enable row level security;

--  Las fechas que ya tenian horarios quedan abiertas desde ya, para no
--  cerrar de golpe lo que esta en uso.
insert into dias_entrega (fecha, abre_en, codigo_anticipado)
select d.fecha, now(), generar_codigo_anticipado()
  from (select distinct fecha from bloques) d
on conflict (fecha) do nothing;

--  Todo horario pertenece a un dia de entrega.
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'bloques_fecha_dia_fk') then
    alter table bloques
      add constraint bloques_fecha_dia_fk
      foreign key (fecha) references dias_entrega (fecha) on delete cascade;
  end if;
end;
$$;

--  Para vigilar filtraciones del codigo: el panel cuenta cuantas citas
--  entraron con el antes de la apertura.
alter table citas add column if not exists con_codigo_anticipado boolean not null default false;

--  El publico escribe el codigo en /horarios/:fecha. Solo dice si sirve
--  ahora; nunca revela el codigo.
create or replace function validar_codigo_anticipado(p_fecha date, p_codigo text)
returns boolean
language sql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
  select exists (
    select 1
      from dias_entrega d
     where d.fecha = p_fecha
       and not d.cerrado
       and now() < d.abre_en
       and d.abre_anticipado_en is not null
       and now() >= d.abre_anticipado_en
       and upper(trim(coalesce(p_codigo, ''))) = d.codigo_anticipado
  );
$$;

revoke execute on function validar_codigo_anticipado(date, text) from public;
grant  execute on function validar_codigo_anticipado(date, text) to anon, authenticated;


--  ---------- Funciones del administrador ----------
--  Las fechas y horas se intercambian como hora LOCAL de San Diego
--  ("2026-09-11T12:00"), no con zona: asi no importa en que zona este la
--  computadora de quien las captura.

--  Se borra antes de crearla: le crecieron columnas (la fila a pie), y
--  Postgres no deja cambiar lo que devuelve con "create or replace".
drop function if exists listar_dias_entrega(date);

create or replace function listar_dias_entrega(p_desde date default null)
returns table (
  fecha              date,
  abre_en            timestamp,
  abre_anticipado_en timestamp,
  codigo_anticipado  text,
  cerrado            boolean,
  abierto            boolean,
  total_bloques      int,
  capacidad_total    int,
  ocupados           int,
  anticipadas        int,
  --  La fila a pie del dia (seccion 38), si la hay. Los de arriba cuentan
  --  solo los horarios de carro: el cupo a pie va aparte y puede ser sin limite.
  a_pie_bloque_id    uuid,
  a_pie_hora         time,
  a_pie_capacidad    int,
  a_pie_cerrado      boolean,
  a_pie_abre_en      timestamp,
  a_pie_ocupados     int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin']);

  return query
  select d.fecha,
         d.abre_en at time zone 'America/Los_Angeles',
         d.abre_anticipado_en at time zone 'America/Los_Angeles',
         d.codigo_anticipado,
         d.cerrado,
         now() >= d.abre_en,
         (select count(*)::int from bloques b where b.fecha = d.fecha and b.fila = 'carro'),
         (select coalesce(sum(b.capacidad), 0)::int from bloques b where b.fecha = d.fecha and b.fila = 'carro'),
         (select count(*)::int from citas c
            join bloques b on b.id = c.bloque_id
           where b.fecha = d.fecha and b.fila = 'carro' and c.estado <> 'cancelada' and c.acompana_a is null),
         (select count(*)::int from citas c
            join bloques b on b.id = c.bloque_id
           where b.fecha = d.fecha and c.estado <> 'cancelada' and c.con_codigo_anticipado),
         pie.id,
         pie.hora,
         pie.capacidad,
         pie.cerrado,
         d.a_pie_abre_en at time zone 'America/Los_Angeles',
         (select count(*)::int from citas c where c.bloque_id = pie.id and c.estado <> 'cancelada')
    from dias_entrega d
    left join bloques pie on pie.fecha = d.fecha and pie.fila = 'a_pie'
   where d.fecha >= coalesce(p_desde, current_date)
   order by d.fecha;
end;
$$;

revoke execute on function listar_dias_entrega(date) from public;
grant  execute on function listar_dias_entrega(date) to authenticated;


--  Crea el dia y sus horarios de 15 en 15 minutos. Devuelve el codigo.
create or replace function crear_dia_entrega(
  p_fecha              date,
  p_hora_inicio        time,
  p_hora_fin           time,
  p_capacidad          int,
  p_abre_en            timestamp,
  p_abre_anticipado_en timestamp default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_codigo text;
begin
  perform exigir_rol(array['admin']);

  if p_fecha is null or p_fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;
  if p_hora_inicio is null or p_hora_fin is null or p_hora_fin < p_hora_inicio then
    raise exception 'HORARIO_INVALIDO';
  end if;
  if p_capacidad is null or p_capacidad < 0 then
    raise exception 'CAPACIDAD_INVALIDA';
  end if;
  if p_abre_en is null then
    raise exception 'APERTURA_REQUERIDA';
  end if;
  if p_abre_anticipado_en is not null and p_abre_anticipado_en > p_abre_en then
    raise exception 'ANTICIPADO_DESPUES_DE_APERTURA';
  end if;
  if exists (select 1 from dias_entrega where fecha = p_fecha) then
    raise exception 'DIA_YA_EXISTE';
  end if;

  v_codigo := generar_codigo_anticipado();

  insert into dias_entrega (fecha, abre_en, abre_anticipado_en, codigo_anticipado)
  values (p_fecha,
          p_abre_en at time zone 'America/Los_Angeles',
          p_abre_anticipado_en at time zone 'America/Los_Angeles',
          v_codigo);

  insert into bloques (fecha, hora, capacidad)
  select p_fecha, t::time, p_capacidad
    from generate_series(p_fecha + p_hora_inicio, p_fecha + p_hora_fin, interval '15 minutes') t
  on conflict (fecha, hora, fila) do nothing;

  return v_codigo;
end;
$$;


revoke execute on function crear_dia_entrega(date, time, time, int, timestamp, timestamp) from public;
grant  execute on function crear_dia_entrega(date, time, time, int, timestamp, timestamp) to authenticated;


create or replace function actualizar_dia_entrega(
  p_fecha              date,
  p_abre_en            timestamp,
  p_abre_anticipado_en timestamp,
  p_cerrado            boolean
)
returns void
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin']);

  if p_abre_en is null then
    raise exception 'APERTURA_REQUERIDA';
  end if;
  if p_abre_anticipado_en is not null and p_abre_anticipado_en > p_abre_en then
    raise exception 'ANTICIPADO_DESPUES_DE_APERTURA';
  end if;

  update dias_entrega
     set abre_en            = p_abre_en at time zone 'America/Los_Angeles',
         abre_anticipado_en = p_abre_anticipado_en at time zone 'America/Los_Angeles',
         cerrado            = coalesce(p_cerrado, cerrado),
         actualizado_en     = now()
   where fecha = p_fecha;

  if not found then
    raise exception 'DIA_NO_EXISTE';
  end if;
end;
$$;

revoke execute on function actualizar_dia_entrega(date, timestamp, timestamp, boolean) from public;
grant  execute on function actualizar_dia_entrega(date, timestamp, timestamp, boolean) to authenticated;


--  Si el codigo se filtro, se genera otro. El anterior deja de servir.
create or replace function regenerar_codigo_anticipado(p_fecha date)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_codigo text := generar_codigo_anticipado();
begin
  perform exigir_rol(array['admin']);

  update dias_entrega
     set codigo_anticipado = v_codigo,
         actualizado_en    = now()
   where fecha = p_fecha;

  if not found then
    raise exception 'DIA_NO_EXISTE';
  end if;

  return v_codigo;
end;
$$;

revoke execute on function regenerar_codigo_anticipado(date) from public;
grant  execute on function regenerar_codigo_anticipado(date) to authenticated;


--  Solo si no hay citas. Con citas el dia se CIERRA, no se borra: borrarlo
--  perderia el historial de entregas.
create or replace function eliminar_dia_entrega(p_fecha date)
returns void
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  perform exigir_rol(array['admin']);

  if exists (select 1 from citas c
               join bloques b on b.id = c.bloque_id
              where b.fecha = p_fecha) then
    raise exception 'DIA_CON_CITAS';
  end if;

  delete from dias_entrega where fecha = p_fecha;

  if not found then
    raise exception 'DIA_NO_EXISTE';
  end if;
end;
$$;

revoke execute on function eliminar_dia_entrega(date) from public;
grant  execute on function eliminar_dia_entrega(date) to authenticated;


--  Cambiar cupo o cerrar un horario. Bajar el cupo por debajo de lo ya
--  reservado es valido (el camion llego tarde): las citas existentes se
--  respetan y ya no entran nuevas.
create or replace function actualizar_bloque(p_bloque_id uuid, p_capacidad int, p_cerrado boolean)
returns void
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  perform exigir_rol(array['admin']);

  if p_capacidad is not null and p_capacidad < 0 then
    raise exception 'CAPACIDAD_INVALIDA';
  end if;

  update bloques
     set capacidad = coalesce(p_capacidad, capacidad),
         cerrado   = coalesce(p_cerrado, cerrado)
   where id = p_bloque_id;

  if not found then
    raise exception 'BLOQUE_NO_EXISTE';
  end if;
end;
$$;

revoke execute on function actualizar_bloque(uuid, int, boolean) from public;
grant  execute on function actualizar_bloque(uuid, int, boolean) to authenticated;


create or replace function agregar_bloque(p_fecha date, p_hora time, p_capacidad int)
returns uuid
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_id uuid;
begin
  perform exigir_rol(array['admin']);

  if not exists (select 1 from dias_entrega where fecha = p_fecha) then
    raise exception 'DIA_NO_EXISTE';
  end if;
  if p_hora is null then
    raise exception 'HORARIO_INVALIDO';
  end if;
  if p_capacidad is null or p_capacidad < 0 then
    raise exception 'CAPACIDAD_INVALIDA';
  end if;

  insert into bloques (fecha, hora, capacidad)
  values (p_fecha, p_hora, p_capacidad)
  on conflict (fecha, hora, fila) do nothing
  returning id into v_id;

  if v_id is null then
    raise exception 'BLOQUE_YA_EXISTE';
  end if;

  return v_id;
end;
$$;


revoke execute on function agregar_bloque(date, time, int) from public;
grant  execute on function agregar_bloque(date, time, int) to authenticated;


create or replace function eliminar_bloque(p_bloque_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  perform exigir_rol(array['admin']);

  if exists (select 1 from citas where bloque_id = p_bloque_id) then
    raise exception 'BLOQUE_CON_CITAS';
  end if;

  delete from bloques where id = p_bloque_id;

  if not found then
    raise exception 'BLOQUE_NO_EXISTE';
  end if;
end;
$$;

revoke execute on function eliminar_bloque(uuid) from public;
grant  execute on function eliminar_bloque(uuid) to authenticated;


-- ============================================================
--  22. CANCELAR, ENTRO SIN CITA Y EXCEPCION SEMANAL
-- ============================================================
--  Tres reglas del Pastor David que completan la V1:
--    * Cancelar una cita libera el lugar al momento y deja reagendar esa
--      semana. La persona cancela desde su enlace; el admin, desde el panel.
--    * "Entro sin cita" anota a quien paso sin cita: solo su nombre, un codigo
--      de comprobante, quien lo anoto y a que hora. Un error se anula, no se borra.
--    * Una segunda cita en la misma semana solo con autorizacion del admin,
--      guardando el motivo y quien la autorizo.

--  Quien cancelo, cuando y por que. cancelada_por nulo: la propia persona.
alter table citas add column if not exists cancelada_en       timestamptz;
alter table citas add column if not exists cancelada_por      uuid;
alter table citas add column if not exists motivo_cancelacion text;

--  Una cita autorizada como excepcion apunta a su autorizacion.
alter table citas add column if not exists excepcion_id uuid references excepciones(id);

--  La regla de una cita por semana (seccion 3) deja fuera las citas de
--  excepcion. Esas tienen su propio indice: UNA excepcion activa por persona
--  por semana. En total, como maximo dos citas esa semana, y la segunda
--  siempre autorizada.
drop index if exists una_cita_activa_por_semana;
create unique index una_cita_activa_por_semana
  on citas (persona_id, semana)
  where estado in ('reservada','llego','entregada') and excepcion_id is null;

create unique index if not exists una_excepcion_activa_por_semana
  on citas (persona_id, semana)
  where estado in ('reservada','llego','entregada') and excepcion_id is not null;


--  La persona cancela su propia cita desde /confirmacion/:token.
--
--  Tener el token es ser dueno de la cita: son 24 bytes al azar que solo
--  estan en su QR y en su enlace. El candado de fila es el mismo que usa el
--  escaneo: cancelar y escanear al mismo tiempo no pueden pasar los dos.
create or replace function cancelar_mi_cita(p_token text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_cita  citas;
  v_fecha date;
begin
  select * into v_cita from citas c where c.token_qr = p_token for update;
  if not found then
    raise exception 'CITA_NO_EXISTE';
  end if;

  if v_cita.estado = 'cancelada' then
    raise exception 'CITA_YA_CANCELADA';
  end if;

  if v_cita.estado in ('entregada', 'llego') then
    raise exception 'CITA_YA_ENTREGADA';
  end if;

  select b.fecha into v_fecha from bloques b where b.id = v_cita.bloque_id;
  if v_fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  update citas
     set estado        = 'cancelada',
         cancelada_en  = now(),
         cancelada_por = null
   where id = v_cita.id;

  return 'CANCELADA';
end;
$$;

revoke execute on function cancelar_mi_cita(text) from public;
grant  execute on function cancelar_mi_cita(text) to anon, authenticated;


--  El administrador cancela una cita desde Citas de hoy.
--
--  Se identifica con el codigo de la persona, la fecha y la hora, que es lo
--  que muestra la lista. Asi el token del QR no tiene que viajar al panel.
create or replace function cancelar_cita_panel(
  p_codigo text,
  p_fecha  date,
  p_hora   time,
  p_motivo text default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario uuid := auth.uid();
  v_cita    citas;
begin
  perform exigir_permiso('cancelar_citas');

  select c.* into v_cita
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
     and b.fecha = p_fecha
     and b.hora  = p_hora
     and c.estado <> 'cancelada'
   limit 1
     for update of c;

  if not found then
    raise exception 'CITA_NO_EXISTE';
  end if;

  if v_cita.estado in ('entregada', 'llego') then
    raise exception 'CITA_YA_ENTREGADA';
  end if;

  if p_fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  update citas
     set estado             = 'cancelada',
         cancelada_en       = now(),
         cancelada_por      = v_usuario,
         motivo_cancelacion = nullif(trim(p_motivo), '')
   where id = v_cita.id;

  return 'CANCELADA';
end;
$$;


revoke execute on function cancelar_cita_panel(text, date, time, text) from public;
grant  execute on function cancelar_cita_panel(text, date, time, text) to authenticated;


--  "Entro sin cita" guarda el nombre (y el telefono, ver abajo) y un codigo de
--  comprobante que se le da a la persona, por si hay que aclarar un error
--  despues. No se borra: se anula, y queda quien lo anulo y cuando.
alter table entradas_sin_cita add column if not exists nombre      text;
alter table entradas_sin_cita add column if not exists codigo      text;
alter table entradas_sin_cita add column if not exists anulada_en  timestamptz;
alter table entradas_sin_cita add column if not exists anulada_por uuid;

--  El telefono de quien paso sin cita (decision del pastor, 24 de septiembre
--  de 2026): para mandarle despues su comprobante o avisos, cuando se decida
--  el canal (WhatsApp o mensaje). Opcional: quien no lo tiene o no lo quiere
--  dar, pasa igual.
alter table entradas_sin_cita add column if not exists telefono text;

--  El codigo SC-1234 no se repite en un mismo dia.
create unique index if not exists entradas_sin_cita_codigo_por_dia
  on entradas_sin_cita (fecha, codigo)
  where codigo is not null;


--  "Entro sin cita": anota a una persona que paso sin cita. Devuelve su
--  codigo de comprobante y cuantas van hoy.
--
--  Nunca al alcance del publico: pide la palomita anotar_sin_cita (el admin
--  siempre puede). El nombre, y el telefono si lo da (en formato
--  internacional, +lada y numero).
drop function if exists registrar_entrada_sin_cita(text);

drop function if exists registrar_entrada_sin_cita(text, text);

drop function if exists registrar_entrada_sin_cita(text, text, boolean);

create or replace function registrar_entrada_sin_cita(
  p_nombre             text,
  p_fila               text    default null,
  p_confirmar_repetido boolean default false,
  p_telefono           text    default null
)
returns table (
  codigo text,
  total  int
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario  uuid := auth.uid();
  v_nombre   text := regexp_replace(trim(coalesce(p_nombre, '')), '\s+', ' ', 'g');
  --  Sin espacios: "+1 619 555 0123" se guarda "+16195550123". Vacio = sin telefono.
  v_telefono text := nullif(regexp_replace(coalesce(p_telefono, ''), '\s', '', 'g'), '');
  v_codigo   text;
  v_intentos int := 0;
  --  Sin fila, la de quien la anota (seccion 32).
  v_fila     text := coalesce(p_fila, fila_de_entrega());
  v_repetido text;
begin
  perform exigir_permiso('anotar_sin_cita');

  if v_fila not in ('carro', 'a_pie') then
    raise exception 'FILA_INVALIDA';
  end if;

  if not puede_escanear_fila(v_fila) then
    raise exception 'OTRA_FILA';
  end if;

  if v_nombre = '' then
    raise exception 'NOMBRE_REQUERIDO';
  end if;

  if v_nombre ~ '[0-9]' then
    raise exception 'NOMBRE_INVALIDO';
  end if;

  --  El mismo formato que el registro: la pantalla ya lo convierte asi.
  if v_telefono is not null and v_telefono !~ '^\+[1-9][0-9]{6,14}$' then
    raise exception 'TELEFONO_INVALIDO';
  end if;

  --  La misma persona anotada dos veces hoy (seccion 33): dos voluntarios
  --  en la puerta, o el mismo que toco dos veces. Cada anotacion es una caja
  --  que se reporta al banco de alimentos; una de mas descuadra la cuenta.
  --  Se avisa con el comprobante que ya tiene, y si de verdad es otra
  --  persona (mismo nombre, o una familia que comparte telefono), se
  --  confirma y pasa.
  --
  --  Los candados hacen que dos anotaciones iguales al mismo tiempo esperen
  --  su turno: la segunda ya ve la primera. Siempre en el mismo orden
  --  (nombre, luego telefono) para que dos no se esperen entre si.
  if not coalesce(p_confirmar_repetido, false) then
    perform pg_advisory_xact_lock(hashtext('sin-cita:' || current_date::text || ':' || normalizar_texto(v_nombre)));
    if v_telefono is not null then
      perform pg_advisory_xact_lock(hashtext('sin-cita-tel:' || current_date::text || ':' || v_telefono));
    end if;

    select s.codigo into v_repetido
      from entradas_sin_cita s
     where s.fecha = current_date
       and s.anulada_en is null
       and normalizar_texto(s.nombre) = normalizar_texto(v_nombre)
     order by s.registrado_en desc
     limit 1;

    if v_repetido is not null then
      raise exception 'NOMBRE_YA_ANOTADO_HOY:%', v_repetido;
    end if;

    if v_telefono is not null then
      select s.codigo into v_repetido
        from entradas_sin_cita s
       where s.fecha = current_date
         and s.anulada_en is null
         and s.telefono = v_telefono
       order by s.registrado_en desc
       limit 1;

      if v_repetido is not null then
        raise exception 'TELEFONO_YA_ANOTADO_HOY:%', v_repetido;
      end if;
    end if;
  end if;

  --  Se reintenta si dos anotaciones del mismo dia sacan el mismo numero.
  loop
    v_codigo := 'SC-' || lpad((floor(random() * 10000))::int::text, 4, '0');

    begin
      insert into entradas_sin_cita (fecha, nombre, telefono, codigo, registrado_por, fila)
      values (current_date, v_nombre, v_telefono, v_codigo, v_usuario, v_fila);
      exit;
    exception when unique_violation then
      v_intentos := v_intentos + 1;
      if v_intentos > 50 then
        raise exception 'SIN_CODIGOS_DISPONIBLES';
      end if;
    end;
  end loop;

  return query
    select v_codigo,
           (select count(*)::int from entradas_sin_cita s
             where s.fecha = current_date and s.anulada_en is null and s.fila = v_fila);
end;
$$;


revoke execute on function registrar_entrada_sin_cita(text, text, boolean, text) from public, anon;
grant  execute on function registrar_entrada_sin_cita(text, text, boolean, text) to authenticated;


--  Anula una entrada sin cita anotada por error. No la borra: deja de contar
--  y queda quien la anulo y cuando. Devuelve cuantas cuentan ese dia.
create or replace function anular_entrada_sin_cita(p_codigo text, p_fecha date default null)
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario uuid := auth.uid();
  v_fecha   date := coalesce(p_fecha, current_date);
  v_id      uuid;
  v_anulada timestamptz;
begin
  perform exigir_permiso('anotar_sin_cita');

  select s.id, s.anulada_en into v_id, v_anulada
    from entradas_sin_cita s
   where s.fecha = v_fecha
     and upper(s.codigo) = upper(trim(coalesce(p_codigo, '')))
     for update;

  if v_id is null then
    raise exception 'ENTRADA_NO_EXISTE';
  end if;

  if v_anulada is not null then
    raise exception 'ENTRADA_YA_ANULADA';
  end if;

  update entradas_sin_cita
     set anulada_en  = now(),
         anulada_por = v_usuario
   where id = v_id;

  return (select count(*)::int from entradas_sin_cita s
           where s.fecha = v_fecha and s.anulada_en is null);
end;
$$;

revoke execute on function anular_entrada_sin_cita(text, date) from public;
grant  execute on function anular_entrada_sin_cita(text, date) to authenticated;


--  La lista del dia: quien paso sin cita, su telefono si lo dio, quien lo
--  anoto y a que hora. De quien anoto se muestra su correo, que es como el
--  pastor reconoce a su equipo. Con la palomita anotar_sin_cita.
drop function if exists entradas_sin_cita_del_dia(date);

create or replace function entradas_sin_cita_del_dia(p_fecha date default null)
returns table (
  codigo        text,
  nombre        text,
  telefono      text,
  registrado_en timestamptz,
  anotado_por   text,
  anulada       boolean,
  anulada_en    timestamptz,
  anulada_por   text,
  fila          text
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_permiso('anotar_sin_cita');

  return query
  select s.codigo,
         s.nombre,
         s.telefono,
         s.registrado_en,
         u.email::text,
         s.anulada_en is not null,
         s.anulada_en,
         ua.email::text,
         s.fila
    from entradas_sin_cita s
    left join auth.users u  on u.id  = s.registrado_por
    left join auth.users ua on ua.id = s.anulada_por
   where s.fecha = coalesce(p_fecha, current_date)
   order by s.registrado_en desc;
end;
$$;


revoke execute on function entradas_sin_cita_del_dia(date) from public, anon;
grant  execute on function entradas_sin_cita_del_dia(date) to authenticated;


--  Segunda cita en la misma semana, autorizada por el administrador.
--
--  Para una persona que YA tiene su cita de la semana (se busca por su
--  codigo CB). Guarda el motivo y quien la autorizo en "excepciones".
--
--  No llama a reservar_cita(): esa rechaza, a proposito, una segunda cita
--  en la semana. Repite su candado de fila sobre el bloque ("for update")
--  para que el cupo no se pueda pasar ni con dos excepciones al mismo
--  tiempo. NO usar el patron de "consulto y despues inserto" sin el candado.
create or replace function reservar_con_excepcion(
  p_codigo    text,
  p_bloque_id uuid,
  p_motivo    text
)
returns table (
  codigo_corto text,
  token_qr     text,
  fecha        date,
  hora         time
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario   uuid := auth.uid();
  v_persona   personas;
  v_bloque    bloques;
  v_semana    date;
  v_ocupados  int;
  v_excepcion uuid;
  v_cita      citas;
begin
  perform exigir_rol(array['admin']);

  if length(trim(coalesce(p_motivo, ''))) < 3 then
    raise exception 'MOTIVO_REQUERIDO';
  end if;

  select * into v_persona
    from personas p
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo);
  if not found then
    raise exception 'PERSONA_NO_EXISTE';
  end if;

  --  El mismo candado que reservar_cita(): las demas reservas sobre este
  --  horario esperan aqui.
  select * into v_bloque from bloques b where b.id = p_bloque_id for update;
  if not found then
    raise exception 'BLOQUE_NO_EXISTE';
  end if;

  if v_bloque.cerrado then
    raise exception 'BLOQUE_CERRADO';
  end if;

  if v_bloque.fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  if not exists (select 1 from dias_entrega d where d.fecha = v_bloque.fecha and not d.cerrado) then
    raise exception 'DIA_CERRADO';
  end if;

  v_semana := date_trunc('week', v_bloque.fecha)::date;

  --  La excepcion es para una SEGUNDA cita. Sin cita esa semana no hace falta.
  if not exists (select 1 from citas c
                  where c.persona_id = v_persona.id
                    and c.semana = v_semana
                    and c.estado in ('reservada', 'llego', 'entregada')
                    and c.excepcion_id is null) then
    raise exception 'NO_NECESITA_EXCEPCION';
  end if;

  if exists (select 1 from citas c
              where c.persona_id = v_persona.id
                and c.semana = v_semana
                and c.estado in ('reservada', 'llego', 'entregada')
                and c.excepcion_id is not null) then
    raise exception 'YA_TIENE_EXCEPCION_ESTA_SEMANA';
  end if;

  select count(*) into v_ocupados
    from citas c
   where c.bloque_id = p_bloque_id
     and c.estado <> 'cancelada'
     and c.acompana_a is null;

  if v_ocupados >= v_bloque.capacidad then
    raise exception 'BLOQUE_LLENO';
  end if;

  insert into excepciones (persona_id, semana, motivo, autorizado_por)
  values (v_persona.id, v_semana, trim(p_motivo), v_usuario)
  returning id into v_excepcion;

  insert into citas (persona_id, bloque_id, semana, token_qr, excepcion_id, registrado_por)
  values (v_persona.id, p_bloque_id, v_semana, encode(gen_random_bytes(24), 'hex'), v_excepcion, v_usuario)
  returning * into v_cita;

  return query
    select v_persona.codigo_corto, v_cita.token_qr, v_bloque.fecha, v_bloque.hora;

exception
  --  Lo lanza el indice de una excepcion por semana si dos llegan juntas.
  when unique_violation then
    raise exception 'YA_TIENE_EXCEPCION_ESTA_SEMANA';
end;
$$;


revoke execute on function reservar_con_excepcion(text, uuid, text) from public;
grant  execute on function reservar_con_excepcion(text, uuid, text) to authenticated;


-- ============================================================
--  23. PERSONAL QUE ENTRA CON GOOGLE
-- ============================================================
--  El personal puede entrar al panel con su cuenta de Google (el publico
--  sigue sin cuenta en la V1). Google solo confirma quien es; el permiso lo
--  sigue dando la tabla personal.
--
--  Con Google, la cuenta no existe hasta la primera vez que la persona
--  entra. Para no obligar al pastor a entrar, ver "sin acceso" y esperar a
--  que alguien corra definir_personal(), su correo se autoriza ANTES: queda
--  aqui pendiente y el rol se aplica solo en cuanto entra.

create table if not exists personal_pendiente (
  correo    text primary key,
  rol       text not null check (rol in ('admin', 'voluntario')),
  creado_en timestamptz not null default now()
);

alter table personal_pendiente enable row level security;


--  Al crearse una cuenta, si su correo estaba autorizado, se le da su rol.
--
--  SOLO si la cuenta se creo entrando con Google, que ya comprobo que el
--  correo es de esa persona. Una cuenta de correo y contrasena con el mismo
--  correo NO recibe el rol: si en Supabase estuviera apagada la confirmacion
--  de correo, cualquiera podria registrarse con el correo del pastor y
--  quedarse con el panel. Esas cuentas se asignan a mano con definir_personal.
create or replace function aplicar_personal_pendiente()
returns trigger
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_rol text;
begin
  if coalesce(new.raw_app_meta_data ->> 'provider', '') <> 'google'
     or new.email_confirmed_at is null
     or new.email is null then
    return new;
  end if;

  select p.rol into v_rol
    from personal_pendiente p
   where p.correo = lower(new.email);

  if v_rol is not null then
    insert into personal (usuario_id, rol, activo)
    values (new.id, v_rol, true)
    on conflict (usuario_id) do update
       set rol            = excluded.rol,
           activo         = true,
           actualizado_en = now();

    delete from personal_pendiente where correo = lower(new.email);
  end if;

  return new;

exception
  --  Un problema aqui nunca debe impedir que alguien entre: a lo mucho se
  --  queda sin rol y se le asigna a mano.
  when others then
    return new;
end;
$$;

revoke execute on function aplicar_personal_pendiente() from public, anon, authenticated;

drop trigger if exists al_crear_cuenta_aplicar_personal on auth.users;
create trigger al_crear_cuenta_aplicar_personal
  after insert on auth.users
  for each row execute function aplicar_personal_pendiente();


-- ============================================================
--  24. ADMINISTRAR AL EQUIPO DESDE EL PANEL
-- ============================================================
--  El pastor da y quita accesos desde el panel, sin entrar a Supabase.
--
--  Por dentro usa definir_personal() y definir_autorizador(), que siguen
--  funcionando en el SQL Editor para recuperar el acceso si algo sale mal.
--  Estas versiones del panel agregan un freno que el SQL Editor no tiene:
--  nadie se quita a si mismo el rol de admin, asi el panel nunca se queda
--  sin quien lo administre.

--  El equipo: quienes tienen cuenta con rol y los correos autorizados que
--  todavia no han entrado. Solo admin.
drop function if exists listar_personal();

create or replace function listar_personal()
returns table (
  correo        text,
  rol           text,
  estado        text,
  ultimo_acceso timestamptz,
  es_yo         boolean,
  tiene_codigo  boolean,
  fila          text,
  --  Seccion 49: escanea y registra voluntarios sin ser administrador.
  atiende_voluntarios boolean
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin']);

  return query
  select u.email::text,
         pe.rol,
         case when pe.activo then 'activo' else 'sin_acceso' end,
         u.last_sign_in_at,
         pe.usuario_id = auth.uid(),
         exists (select 1 from autorizadores a where a.usuario_id = pe.usuario_id and a.activo),
         pe.fila,
         pe.atiende_voluntarios
    from personal pe
    join auth.users u on u.id = pe.usuario_id
  union all
  select pp.correo,
         pp.rol,
         'pendiente',
         null::timestamptz,
         false,
         false,
         'ambas'::text,
         false
    from personal_pendiente pp
   order by 3, 2, 1;
end;
$$;


revoke execute on function listar_personal() from public;
grant  execute on function listar_personal() to authenticated;


--  Da acceso o cambia el rol. Si la persona no ha entrado nunca, queda
--  pendiente hasta que entre con Google (seccion 23).
create or replace function guardar_personal(p_correo text, p_rol text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_correo  text := lower(trim(coalesce(p_correo, '')));
  v_usuario uuid;
begin
  perform exigir_rol(array['admin']);

  select u.id into v_usuario from auth.users u where lower(u.email) = v_correo;

  if v_usuario = auth.uid() and p_rol is distinct from 'admin' then
    raise exception 'NO_PUEDES_QUITARTE_ADMIN';
  end if;

  --  definir_personal revisa el rol y el correo, y hace el trabajo.
  return definir_personal(v_correo, p_rol);
end;
$$;

revoke execute on function guardar_personal(text, text) from public;
grant  execute on function guardar_personal(text, text) to authenticated;


--  Quita el acceso. A una cuenta la desactiva (no la borra: queda el
--  historial de quien anoto y escaneo); a un correo pendiente le quita la
--  autorizacion. Tambien apaga su codigo de autorizacion.
create or replace function quitar_acceso_personal(p_correo text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_correo  text := lower(trim(coalesce(p_correo, '')));
  v_usuario uuid;
begin
  perform exigir_rol(array['admin']);

  delete from personal_pendiente where correo = v_correo;
  if found then
    return 'AUTORIZACION_QUITADA';
  end if;

  select u.id into v_usuario from auth.users u where lower(u.email) = v_correo;

  if v_usuario is null
     or not exists (select 1 from personal pe where pe.usuario_id = v_usuario and pe.activo) then
    raise exception 'PERSONAL_NO_EXISTE';
  end if;

  if v_usuario = auth.uid() then
    raise exception 'NO_PUEDES_QUITARTE_ADMIN';
  end if;

  update personal
     set activo = false, actualizado_en = now()
   where usuario_id = v_usuario;

  update autorizadores
     set activo = false, actualizado_en = now()
   where usuario_id = v_usuario;

  return 'ACCESO_QUITADO';
end;
$$;

revoke execute on function quitar_acceso_personal(text) from public;
grant  execute on function quitar_acceso_personal(text) to authenticated;


--  El admin pone o cambia SU PROPIO codigo de autorizacion: el que le pide
--  un voluntario para entregar una cita de otra fecha. Se guarda cifrado.
create or replace function definir_mi_codigo_autorizacion(p_codigo text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_correo text;
begin
  perform exigir_rol(array['admin']);

  select u.email into v_correo from auth.users u where u.id = auth.uid();

  return definir_autorizador(v_correo, p_codigo);
end;
$$;

revoke execute on function definir_mi_codigo_autorizacion(text) from public;
grant  execute on function definir_mi_codigo_autorizacion(text) to authenticated;


-- ============================================================
--  25. REPORTES POR RANGO DE FECHAS
-- ============================================================
--  Un renglon por dia con entrega entre dos fechas: cupo, citas, cuantos
--  recibieron, no asistieron, cancelaron, entraron sin cita y el total de
--  cajas. Es lo que se reporta al banco de alimentos.
--
--  Cajas = citas escaneadas ESE dia + entradas sin cita no anuladas.
--  Las citas escaneadas cuentan el dia en que salio la caja (usado_en), no el
--  de la cita: una entrega autorizada de otra fecha suma el dia en que de
--  verdad se entrego. Asi el total cuadra con los escaneos (1 QR = 1 caja).
--
--  "No asistieron" y "por venir" si van por el dia de la cita: una cita de un
--  dia que ya paso y nunca se escaneo es "no asistio"; de hoy en adelante,
--  "por venir".
--
--  Maximo 366 dias por consulta. Solo admin.
drop function if exists reporte_por_dias(date, date);

--  Le crecio cambios_a_pie (seccion 42), turnos_anulados (seccion 46) y
--  con_pase_preferente (seccion 50).
drop function if exists reporte_por_dias(date, date, text);

create or replace function reporte_por_dias(p_desde date, p_hasta date, p_fila text default null)
returns table (
  fecha              date,
  capacidad          int,
  con_cita           int,
  recibieron         int,
  no_asistieron      int,
  pendientes         int,
  canceladas         int,
  con_excepcion      int,
  sin_cita           int,
  con_pase           int,
  cajas              int,
  intentos_repetidos int,
  --  Citas de carro que se cancelaron porque la persona se paso a la fila a
  --  pie (seccion 42): cuantos prefirieron no esperar en carro.
  cambios_a_pie      int,
  --  Turnos a pie que la voluntaria anulo porque llegaron tarde (seccion 46).
  turnos_anulados    int,
  --  De las cajas con pase, las de pases preferentes (seccion 50).
  con_pase_preferente int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_permiso('ver_reportes');

  if p_desde is null or p_hasta is null or p_desde > p_hasta then
    raise exception 'RANGO_INVALIDO';
  end if;

  if p_hasta - p_desde > 366 then
    raise exception 'RANGO_MUY_LARGO';
  end if;

  if p_fila is not null and p_fila not in ('carro', 'a_pie') then
    raise exception 'FILA_INVALIDA';
  end if;

  --  Con la zona de San Diego puesta, usado_en::date es la fecha de San Diego.
  return query
  with dias as (
    select b.fecha as dia from bloques b where b.fecha between p_desde and p_hasta and (p_fila is null or b.fila = p_fila)
    union
    select s.fecha from entradas_sin_cita s where s.fecha between p_desde and p_hasta and (p_fila is null or s.fila = p_fila)
    union
    select c.usado_en::date from citas c
      join bloques b on b.id = c.bloque_id
     where c.estado = 'entregada' and c.usado_en::date between p_desde and p_hasta
       and (p_fila is null or b.fila = p_fila)
    union
    select e.fecha from entregas_pase e where e.fecha between p_desde and p_hasta and (p_fila is null or e.fila = p_fila)
  ),
  cupos as (
    --  Una fila a pie "sin limite" (seccion 38) no suma cupo: no lo tiene.
    select b.fecha as dia,
           sum(case when b.capacidad >= cupo_sin_limite() then 0 else b.capacidad end)::int as n
      from bloques b
     where b.fecha between p_desde and p_hasta
       and (p_fila is null or b.fila = p_fila)
     group by b.fecha
  ),
  agenda as (
    select b.fecha as dia,
           count(*) filter (where c.estado <> 'cancelada')::int as n_con_cita,
           count(*) filter (where c.estado = 'no_asistio'
                              or (c.estado in ('reservada', 'llego') and b.fecha < current_date))::int as n_no_asistieron,
           count(*) filter (where c.estado in ('reservada', 'llego') and b.fecha >= current_date)::int as n_pendientes,
           count(*) filter (where c.estado = 'cancelada')::int as n_canceladas,
           count(*) filter (where c.estado <> 'cancelada' and c.excepcion_id is not null)::int as n_excepcion
      from citas c
      join bloques b on b.id = c.bloque_id
     where b.fecha between p_desde and p_hasta
       and (p_fila is null or b.fila = p_fila)
     group by b.fecha
  ),
  entregas as (
    select c.usado_en::date as dia, count(*)::int as n
      from citas c
      join bloques b on b.id = c.bloque_id
     where c.estado = 'entregada' and c.usado_en::date between p_desde and p_hasta
       and (p_fila is null or b.fila = p_fila)
     group by c.usado_en::date
  ),
  sin_cita_dia as (
    select s.fecha as dia, count(*)::int as n
      from entradas_sin_cita s
     where s.fecha between p_desde and p_hasta and s.anulada_en is null and (p_fila is null or s.fila = p_fila)
     group by s.fecha
  ),
  pases_dia as (
    select e.fecha as dia, count(*)::int as n
      from entregas_pase e
     where e.fecha between p_desde and p_hasta and (p_fila is null or e.fila = p_fila)
     group by e.fecha
  ),
  repetidos as (
    select e.escaneado_en::date as dia, count(*)::int as n
      from escaneos e
      join citas   c on c.id = e.cita_id
      join bloques b on b.id = c.bloque_id
     where e.resultado = 'YA_USADO' and e.escaneado_en::date between p_desde and p_hasta
       and (p_fila is null or b.fila = p_fila)
     group by e.escaneado_en::date
  ),
  cambios as (
    select b.fecha as dia, count(*)::int as n
      from citas c
      join bloques b on b.id = c.bloque_id
     where c.se_cambio_a_pie and b.fecha between p_desde and p_hasta
       and (p_fila is null or p_fila = 'carro')
     group by b.fecha
  ),
  anulados as (
    select b.fecha as dia, count(*)::int as n
      from citas c
      join bloques b on b.id = c.bloque_id
     where c.turno_anulado_en is not null and b.fecha between p_desde and p_hasta
       and (p_fila is null or p_fila = 'a_pie')
     group by b.fecha
  ),
  preferentes as (
    select e.fecha as dia, count(*)::int as n
      from entregas_pase e
      join pases pa on pa.id = e.pase_id
     where pa.preferente and e.fecha between p_desde and p_hasta
       and (p_fila is null or e.fila = p_fila)
     group by e.fecha
  )
  select d.dia,
         coalesce(cu.n, 0),
         coalesce(ag.n_con_cita, 0),
         coalesce(en.n, 0),
         coalesce(ag.n_no_asistieron, 0),
         coalesce(ag.n_pendientes, 0),
         coalesce(ag.n_canceladas, 0),
         coalesce(ag.n_excepcion, 0),
         coalesce(sc.n, 0),
         coalesce(pa.n, 0),
         --  Cajas del dia: las de cita, las de "entro sin cita" y las de
         --  los pases permanentes. Es el numero que se le reporta al
         --  banco de alimentos.
         coalesce(en.n, 0) + coalesce(sc.n, 0) + coalesce(pa.n, 0),
         coalesce(re.n, 0),
         coalesce(ca.n, 0),
         coalesce(an.n, 0),
         coalesce(pr.n, 0)
    from dias d
    left join cupos        cu on cu.dia = d.dia
    left join agenda       ag on ag.dia = d.dia
    left join entregas     en on en.dia = d.dia
    left join sin_cita_dia sc on sc.dia = d.dia
    left join pases_dia    pa on pa.dia = d.dia
    left join repetidos    re on re.dia = d.dia
    left join cambios      ca on ca.dia = d.dia
    left join anulados     an on an.dia = d.dia
    left join preferentes  pr on pr.dia = d.dia
   order by d.dia;
end;
$$;


revoke execute on function reporte_por_dias(date, date, text) from public;
grant  execute on function reporte_por_dias(date, date, text) to authenticated;


-- ============================================================
--  26. DOMICILIO Y AVISO DE PRIVACIDAD
-- ============================================================
--  Decision del Pastor David (15 sep 2026): el registro pide un domicilio
--  real en Mexico o Estados Unidos, y la persona confirma que comparte su
--  informacion por su propia voluntad.
--
--  "Real" se revisa contra un catalogo de codigos postales de California y
--  Baja California (datos de GeoNames, licencia CC BY 4.0), que se carga con
--  supabase/migraciones/2026-09-15-codigos-postales-datos.sql. No hay API de
--  mapas: las direcciones de esta comunidad no salen de la base.
--
--  Se comprueba que el codigo postal exista, que la colonia sea de ese codigo
--  y que calle y numero tengan forma de calle y numero. No se comprueba que
--  la casa exista. Quien no tiene domicilio fijo lo marca y basta su codigo
--  postal.

create table if not exists codigos_postales (
  id         bigint generated always as identity primary key,
  pais       text not null check (pais in ('US', 'MX')),
  codigo     text not null check (codigo ~ '^[0-9]{5}$'),
  colonia    text,          -- Mexico: el asentamiento. Estados Unidos: nulo.
  ciudad     text not null,
  municipio  text,          -- Mexico: el municipio. Estados Unidos: el condado.
  estado     text not null
);

create index if not exists idx_codigos_postales on codigos_postales (pais, codigo);

--  Sin politicas: nadie la lee directo. El formulario usa buscar_codigo_postal().
alter table codigos_postales enable row level security;

--  Quien se registro antes de pedir domicilio (15 sep 2026) se respeta tal
--  cual: conserva su zona en "ciudad" y su "pais" queda vacio.
alter table personas add column if not exists pais                 text;
alter table personas add column if not exists estado               text;
alter table personas add column if not exists municipio            text;
alter table personas add column if not exists colonia              text;
alter table personas add column if not exists calle                text;
alter table personas add column if not exists numero_exterior      text;
alter table personas add column if not exists numero_interior      text;
alter table personas add column if not exists sin_domicilio        boolean not null default false;
--  Cuando confirmo que comparte su informacion por su voluntad.
alter table personas add column if not exists acepto_privacidad_en timestamptz;


--  Lo que el formulario muestra al escribir el codigo postal: ciudad, estado
--  y, en Mexico, sus colonias. Son datos publicos del catalogo y no tocan a
--  ninguna persona; por eso se abre a anon (el registro es sin sesion).
create or replace function buscar_codigo_postal(p_pais text, p_codigo text)
returns table (
  ciudad    text,
  colonia   text,
  municipio text,
  estado    text
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select distinct cp.ciudad, cp.colonia, cp.municipio, cp.estado
    from codigos_postales cp
   where cp.pais   = upper(trim(coalesce(p_pais, '')))
     and cp.codigo = trim(coalesce(p_codigo, ''))
   order by cp.ciudad, cp.colonia;
$$;

revoke execute on function buscar_codigo_postal(text, text) from public;
grant  execute on function buscar_codigo_postal(text, text) to anon, authenticated;


--  Revisa el domicilio y lo devuelve limpio, con la ciudad, municipio y
--  estado del catalogo (no los que escriba la persona) y la direccion armada.
--  La usan registrar_y_reservar() y registrar_desde_panel(). Las mismas
--  reglas avisan a tiempo en la pantalla (src/datos/domicilio.js).
create or replace function validar_domicilio(
  p_pais              text,
  p_codigo_postal     text,
  p_colonia           text,
  p_calle             text,
  p_numero            text,
  p_numero_interior   text,
  p_sin_domicilio     boolean,
  out o_pais            text,
  out o_codigo_postal   text,
  out o_ciudad          text,
  out o_colonia         text,
  out o_municipio       text,
  out o_estado          text,
  out o_calle           text,
  out o_numero          text,
  out o_numero_interior text,
  out o_direccion       text
)
language plpgsql
stable
set search_path = public, extensions, pg_temp
as $$
declare
  v_sin     boolean := coalesce(p_sin_domicilio, false);
  v_colonia text    := regexp_replace(trim(coalesce(p_colonia, '')), '\s+', ' ', 'g');
  v_letras  text;
begin
  o_pais := upper(trim(coalesce(p_pais, '')));
  if o_pais not in ('US', 'MX') then
    raise exception 'PAIS_INVALIDO';
  end if;

  --  "92105-1234" (ZIP+4) se guarda como 92105.
  o_codigo_postal := regexp_replace(trim(coalesce(p_codigo_postal, '')), '^([0-9]{5})-[0-9]{4}$', '\1');
  if o_codigo_postal = '' then
    raise exception 'CODIGO_POSTAL_REQUERIDO';
  end if;

  if o_codigo_postal !~ '^[0-9]{5}$' then
    raise exception 'CODIGO_POSTAL_INVALIDO';
  end if;

  if not exists (select 1 from codigos_postales cp
                  where cp.pais = o_pais and cp.codigo = o_codigo_postal) then
    raise exception 'CODIGO_POSTAL_NO_EXISTE';
  end if;

  --  En Mexico un codigo postal abarca varias colonias: la persona elige la
  --  suya de la lista. Sin domicilio fijo la colonia es opcional.
  if o_pais = 'MX' and (v_colonia <> '' or not v_sin) then
    if v_colonia = '' then
      raise exception 'COLONIA_REQUERIDA';
    end if;

    select cp.colonia, cp.ciudad, cp.municipio, cp.estado
      into o_colonia, o_ciudad, o_municipio, o_estado
      from codigos_postales cp
     where cp.pais = o_pais
       and cp.codigo = o_codigo_postal
       and lower(cp.colonia) = lower(v_colonia)
     limit 1;

    if not found then
      raise exception 'COLONIA_INVALIDA';
    end if;
  else
    select cp.ciudad, cp.municipio, cp.estado
      into o_ciudad, o_municipio, o_estado
      from codigos_postales cp
     where cp.pais = o_pais and cp.codigo = o_codigo_postal
     order by cp.ciudad
     limit 1;
  end if;

  if v_sin then
    o_direccion := 'Sin domicilio fijo'
                   || coalesce(', ' || o_colonia, '')
                   || ', ' || o_codigo_postal || ' ' || o_ciudad || ', ' || o_estado;
    return;
  end if;

  o_calle := regexp_replace(trim(coalesce(p_calle, '')), '\s+', ' ', 'g');
  if o_calle = '' then
    raise exception 'CALLE_REQUERIDA';
  end if;

  --  Una calle tiene nombre: al menos 3 letras y no la misma repetida. Asi no
  --  pasan ".", "123" ni "aaaa".
  v_letras := lower(regexp_replace(o_calle, '[^[:alpha:]áéíóúüñÁÉÍÓÚÜÑ]', '', 'g'));
  if length(o_calle) > 120
     or length(v_letras) < 3
     or (select count(distinct letra) from regexp_split_to_table(v_letras, '') letra) < 2 then
    raise exception 'CALLE_INVALIDA';
  end if;

  --  Numero: 4250, 12B o 1234-5. En Mexico tambien "S/N" (sin numero).
  o_numero := upper(regexp_replace(trim(coalesce(p_numero, '')), '\s+', '', 'g'));
  if o_numero = '' then
    raise exception 'NUMERO_REQUERIDO';
  end if;

  if o_pais = 'MX' and o_numero in ('SN', 'S/N', 'S.N.', 'S-N') then
    o_numero := 'S/N';
  elsif o_numero !~ '^[0-9]{1,6}[A-Z]?(-[0-9A-Z]{1,4})?$' then
    raise exception 'NUMERO_INVALIDO';
  end if;

  o_numero_interior := nullif(upper(regexp_replace(trim(coalesce(p_numero_interior, '')), '\s+', ' ', 'g')), '');
  if o_numero_interior is not null and o_numero_interior !~ '^[0-9A-Z #-]{1,10}$' then
    raise exception 'NUMERO_INTERIOR_INVALIDO';
  end if;

  if o_pais = 'MX' then
    o_direccion := o_calle || ' ' || o_numero
                   || coalesce(' Int. ' || o_numero_interior, '')
                   || ', ' || o_colonia
                   || ', ' || o_codigo_postal || ' ' || o_ciudad || ', ' || o_estado || ', México';
  else
    o_direccion := o_numero || ' ' || o_calle
                   || coalesce(' Apt ' || o_numero_interior, '')
                   || ', ' || o_ciudad || ', ' || o_estado || ' ' || o_codigo_postal || ', USA';
  end if;
end;
$$;

--  Solo por dentro de las funciones de registro.
revoke execute on function validar_domicilio(text, text, text, text, text, text, boolean) from public, anon, authenticated;


-- ============================================================
--  27. CAMBIAR EL HORARIO DE UNA CITA
-- ============================================================
--  Decision del Pastor David (21 sep 2026): quien ya tiene cita puede
--  cambiarse de horario sin perder su codigo CB ni su QR.
--
--  Antes, la unica salida era cancelar y volver a registrarse: la persona
--  quedaba duplicada en el padron, con otro codigo, y el QR que ya habia
--  guardado dejaba de servir.
--
--  La persona lo hace una sola vez desde su enlace de confirmacion. El
--  panel no tiene ese limite, para cuando le hablan por telefono. Cada
--  movimiento queda en movimientos_cita: de que horario a cual, quien y
--  cuando.

-- ------------------------------------------------------------
--  Historial
-- ------------------------------------------------------------
--  Una fila por cambio. Nunca se borra: es lo que contesta "esta
--  persona cambio su horario" cuando llega a la hora equivocada.
create table if not exists movimientos_cita (
  id           uuid primary key default gen_random_uuid(),
  cita_id      uuid not null references citas(id)   on delete restrict,
  de_bloque_id uuid not null references bloques(id) on delete restrict,
  a_bloque_id  uuid not null references bloques(id) on delete restrict,

  --  'publico' = lo hizo la persona con su enlace. 'panel' = alguien del
  --  equipo. Solo los de 'publico' gastan el cambio que le toca.
  origen       text not null check (origen in ('publico', 'panel')),
  usuario_id   uuid,
  creado_en    timestamptz not null default now()
);

create index if not exists idx_movimientos_cita on movimientos_cita (cita_id, creado_en);

--  Como todo lo demas: sin politicas, solo se llega por estas funciones.
alter table movimientos_cita enable row level security;

--  Cuantas veces puede cambiar la persona por su cuenta. Se sube desde
--  configuracion si un dia se decide ser mas flexible, sin tocar codigo.
insert into configuracion (clave, valor, nota)
values ('cambios_de_horario_permitidos', '1',
        'Cuantas veces puede una persona cambiar su horario desde su ' ||
        'enlace de confirmacion. El panel no tiene este limite.')
on conflict (clave) do nothing;


-- ------------------------------------------------------------
--  El movimiento
-- ------------------------------------------------------------
--  El candado va en el mismo orden que reservar_cita: primero la cita,
--  luego el bloque de destino. El conteo de ocupados se hace con el
--  bloque ya bloqueado, que es lo que impide el sobrecupo cuando dos
--  personas se mueven al mismo horario al mismo tiempo.
--
--  Si el horario nuevo se lleno justo antes, se levanta BLOQUE_LLENO y
--  la transaccion se deshace entera: la persona se queda con su cita
--  original. Nunca se queda sin nada.
create or replace function mover_cita(
  p_cita_id   uuid,
  p_bloque_id uuid,
  p_origen    text
)
returns citas
language plpgsql
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_cita     citas;
  v_actual   bloques;
  v_nuevo    bloques;
  v_abre_en  timestamptz;
  v_cerrado  boolean;
  v_ocupados int;
begin
  select * into v_cita from citas where id = p_cita_id for update;
  if not found then
    raise exception 'CITA_NO_EXISTE';
  end if;

  if v_cita.estado = 'cancelada' then
    raise exception 'CITA_YA_CANCELADA';
  end if;

  --  Ya la escanearon: no hay nada que mover.
  if v_cita.estado in ('llego', 'entregada') then
    raise exception 'CITA_YA_ENTREGADA';
  end if;

  --  Quien viene de acompanante va a la hora de quien maneja (seccion 39):
  --  si cambia el horario, lo cambia quien maneja y se mueven juntos.
  if v_cita.acompana_a is not null then
    raise exception 'ACOMPANANTE_SIN_CAMBIO';
  end if;

  select * into v_actual from bloques where id = v_cita.bloque_id;
  if v_actual.fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  if v_cita.bloque_id = p_bloque_id then
    raise exception 'MISMO_HORARIO';
  end if;

  --  Las demas peticiones sobre el bloque de destino esperan aqui.
  select * into v_nuevo from bloques where id = p_bloque_id for update;
  if not found then
    raise exception 'BLOQUE_NO_EXISTE';
  end if;

  --  Una cita no se cambia de fila: carro y a pie tienen su propio cupo y
  --  su propia gente (seccion 32).
  if v_nuevo.fila <> v_actual.fila then
    raise exception 'OTRA_FILA';
  end if;

  --  En la fila a pie el lugar de cada quien es su turno del dia (seccion
  --  38): en otro dia seria otro turno. Se saca uno nuevo ese dia.
  if v_nuevo.fila = 'a_pie' then
    raise exception 'A_PIE_SIN_CAMBIO';
  end if;

  if v_nuevo.cerrado then
    raise exception 'BLOQUE_CERRADO';
  end if;

  if v_nuevo.fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  --  El dia de destino tiene que estar abierto, igual que para
  --  registrarse. Si no, mover la cita seria la puerta de atras para
  --  apartar lugar en un dia que todavia no abre.
  select d.abre_en, d.cerrado into v_abre_en, v_cerrado
    from dias_entrega d
   where d.fecha = v_nuevo.fecha;

  if not found or v_cerrado then
    raise exception 'DIA_CERRADO';
  end if;

  if now() < v_abre_en then
    raise exception 'AUN_NO_ABRE';
  end if;

  --  La propia cita no cuenta: se esta moviendo, no agregando.
  select count(*) into v_ocupados
    from citas c
   where c.bloque_id = p_bloque_id
     and c.estado <> 'cancelada'
     and c.acompana_a is null
     and c.id <> v_cita.id;

  if v_ocupados >= v_nuevo.capacidad then
    raise exception 'BLOQUE_LLENO';
  end if;

  update citas
     set bloque_id = p_bloque_id,
         semana    = date_trunc('week', v_nuevo.fecha)::date
   where id = v_cita.id
  returning * into v_cita;

  insert into movimientos_cita (cita_id, de_bloque_id, a_bloque_id, origen, usuario_id)
  values (v_cita.id, v_actual.id, v_nuevo.id, p_origen, auth.uid());

  --  Quienes vienen en su carro se mueven con el (seccion 39): mismo carro,
  --  misma hora. No ocupan lugar, asi que no se vuelven a contar.
  insert into movimientos_cita (cita_id, de_bloque_id, a_bloque_id, origen, usuario_id)
  select c.id, v_actual.id, v_nuevo.id, p_origen, auth.uid()
    from citas c
   where c.acompana_a = v_cita.id and c.estado in ('reservada', 'llego');

  update citas
     set bloque_id = p_bloque_id,
         semana    = date_trunc('week', v_nuevo.fecha)::date
   where acompana_a = v_cita.id
     and estado in ('reservada', 'llego');

  return v_cita;

exception
  --  Lo levanta el indice unico parcial: ya tiene otra cita activa en la
  --  semana a la que se quiere mover.
  when unique_violation then
    raise exception 'YA_TIENE_CITA_ESTA_SEMANA';
end;
$$;



--  Solo se llama desde las dos funciones de abajo, que son las que
--  revisan de quien es la cita y cuantos cambios lleva.
revoke execute on function mover_cita(uuid, uuid, text) from public, anon, authenticated;


-- ------------------------------------------------------------
--  La persona, desde su enlace de confirmacion
-- ------------------------------------------------------------
--  Tener el token es ser dueno de la cita, igual que en cancelar_mi_cita.
create or replace function mover_mi_cita(p_token text, p_bloque_id uuid)
returns table (
  fecha              date,
  hora               time,
  codigo_corto       text,
  cambios_restantes  int
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_cita   citas;
  v_limite int;
  v_hechos int;
begin
  select * into v_cita from citas c where c.token_qr = p_token;
  if not found then
    raise exception 'CITA_NO_EXISTE';
  end if;

  select valor::int into v_limite
    from configuracion
   where clave = 'cambios_de_horario_permitidos';

  v_limite := coalesce(v_limite, 1);

  select count(*) into v_hechos
    from movimientos_cita m
   where m.cita_id = v_cita.id
     and m.origen = 'publico';

  --  Los movimientos que hizo el equipo no le gastan el suyo.
  if v_hechos >= v_limite then
    raise exception 'YA_CAMBIO_HORARIO';
  end if;

  v_cita := mover_cita(v_cita.id, p_bloque_id, 'publico');

  return query
    select b.fecha,
           b.hora,
           p.codigo_corto,
           greatest(v_limite - v_hechos - 1, 0)
      from bloques b
      join personas p on p.id = v_cita.persona_id
     where b.id = v_cita.bloque_id;
end;
$$;

revoke execute on function mover_mi_cita(text, uuid) from public;
grant  execute on function mover_mi_cita(text, uuid) to anon, authenticated;


--  Cuantos cambios le quedan, para avisarle antes de que elija.
create or replace function cambios_restantes(p_token text)
returns int
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_cita_id uuid;
  v_limite  int;
  v_hechos  int;
begin
  select c.id into v_cita_id from citas c where c.token_qr = p_token;
  if not found then
    return 0;
  end if;

  select valor::int into v_limite
    from configuracion
   where clave = 'cambios_de_horario_permitidos';

  select count(*) into v_hechos
    from movimientos_cita m
   where m.cita_id = v_cita_id
     and m.origen = 'publico';

  return greatest(coalesce(v_limite, 1) - v_hechos, 0);
end;
$$;

revoke execute on function cambios_restantes(text) from public;
grant  execute on function cambios_restantes(text) to anon, authenticated;


-- ------------------------------------------------------------
--  El equipo, desde el panel
-- ------------------------------------------------------------
--  Sin limite de cambios: es para cuando le hablan por telefono al
--  pastor. Queda guardado quien lo movio.
create or replace function mover_cita_panel(p_cita_id uuid, p_bloque_id uuid)
returns table (
  fecha        date,
  hora         time,
  codigo_corto text
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_cita citas;
begin
  perform exigir_permiso('mover_citas');

  v_cita := mover_cita(p_cita_id, p_bloque_id, 'panel');

  return query
    select b.fecha, b.hora, p.codigo_corto
      from bloques b
      join personas p on p.id = v_cita.persona_id
     where b.id = v_cita.bloque_id;
end;
$$;

revoke execute on function mover_cita_panel(uuid, uuid) from public;
grant  execute on function mover_cita_panel(uuid, uuid) to authenticated;


--  El historial de una cita, para mostrarlo en el panel.
create or replace function historial_de_cita(p_cita_id uuid)
returns table (
  de_fecha  date,
  de_hora   time,
  a_fecha   date,
  a_hora    time,
  origen    text,
  quien     text,
  cuando    timestamptz
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin', 'voluntario']);

  return query
    select viejo.fecha,
           viejo.hora,
           nuevo.fecha,
           nuevo.hora,
           m.origen,
           u.email::text,
           m.creado_en
      from movimientos_cita m
      join bloques viejo on viejo.id = m.de_bloque_id
      join bloques nuevo on nuevo.id = m.a_bloque_id
      left join auth.users u on u.id = m.usuario_id
     where m.cita_id = p_cita_id
     order by m.creado_en;
end;
$$;

revoke execute on function historial_de_cita(uuid) from public;
grant  execute on function historial_de_cita(uuid) to authenticated;


-- ============================================================
--  28. LA FICHA COMPLETA DE UNA PERSONA
-- ============================================================
--  El boton "Ver" de la lista del dia. Las listas muestran lo minimo
--  para trabajar en la fila; cuando de verdad hace falta el domicilio
--  exacto, se abre la ficha y queda claro que es otra cosa.

--  Las listas del dia muestran solo la ciudad, a proposito: son para
--  trabajar en la fila. Cuando hace falta el domicilio exacto (aclarar
--  una entrega, corregir un dato) se abre esta ficha.
--
--  Solo admin. Un voluntario escanea, no lee el padron: es la misma
--  regla que ya aplican citas_del_dia() y los reportes.
create or replace function detalle_de_persona(p_codigo text)
returns table (
  codigo_corto         text,
  nombre               text,
  nombres              text,
  apellidos            text,
  telefono             text,
  email                text,
  pais                 text,
  direccion            text,
  calle                text,
  numero_exterior      text,
  numero_interior      text,
  colonia              text,
  ciudad               text,
  municipio            text,
  estado               text,
  codigo_postal        text,
  sin_domicilio        boolean,
  acepto_privacidad_en timestamptz,
  registrada_en        timestamptz,
  citas_totales        int,
  cajas_recibidas      int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_codigo text := normalizar_codigo_corto(p_codigo);
begin
  perform exigir_permiso('ver_personas');

  if v_codigo = '' then
    raise exception 'PERSONA_NO_EXISTE';
  end if;

  return query
  select p.codigo_corto,
         p.nombre,
         p.nombres,
         p.apellidos,
         p.telefono,
         p.email,
         p.pais,
         p.direccion,
         p.calle,
         p.numero_exterior,
         p.numero_interior,
         p.colonia,
         p.ciudad,
         p.municipio,
         p.estado,
         p.codigo_postal,
         p.sin_domicilio,
         p.acepto_privacidad_en,
         p.creado_en,
         (select count(*)::int from citas c
           where c.persona_id = p.id and c.estado <> 'cancelada'),
         (select count(*)::int from citas c
           where c.persona_id = p.id and c.estado = 'entregada')
    from personas p
   where upper(p.codigo_corto) = v_codigo;

  if not found then
    raise exception 'PERSONA_NO_EXISTE';
  end if;
end;
$$;


revoke execute on function detalle_de_persona(text) from public;
grant  execute on function detalle_de_persona(text) to authenticated;


--  Sus citas, de la mas reciente para atras. Se marca "no asistio" igual
--  que en la lista del dia: no se guarda asi, se calcula al leer.
create or replace function citas_de_persona(p_codigo text)
returns table (
  fecha    date,
  hora     time,
  estado   text,
  usado_en timestamptz
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_permiso('ver_personas');

  return query
  select b.fecha,
         b.hora,
         case
           when c.estado = 'reservada' and b.fecha < current_date then 'no_asistio'
           else c.estado
         end,
         c.usado_en
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
   order by b.fecha desc, b.hora desc
   limit 30;
end;
$$;


revoke execute on function citas_de_persona(text) from public;
grant  execute on function citas_de_persona(text) to authenticated;


-- ============================================================
--  29. PASES PERMANENTES
-- ============================================================
--  El pase que el pastor le da a ciertas personas para que no tengan
--  que registrarse cada semana. Reemplaza las tarjetas de papel.
--
--  No es "entrada libre": el codigo identifica a la persona y da UNA
--  caja por dia de entrega. Una foto del codigo no consigue una
--  segunda caja ese dia, y revocarlo lo apaga al momento.
--
--  No aparta lugar del cupo, por eso su caja no es una cita: se cuenta
--  aparte, igual que "entro sin cita", y suma al total del dia.

--  El pase es de la PERSONA, no de una cita: su codigo no se quema y
--  sirve todos los dias de entrega, hasta que un administrador lo
--  revoca. Lo que si se quema es el dia: una caja por pase por fecha.
--
--  Decision del Pastor David (21 sep 2026): el pase no aparta lugar
--  del cupo. Quien lo trae llega y pasa; por eso no hay cita que
--  reservar y la caja se cuenta aparte, igual que "entro sin cita".
create table if not exists pases (
  id                uuid primary key default gen_random_uuid(),
  persona_id        uuid not null unique references personas(id) on delete restrict,

  --  Lo que lleva el codigo QR. 24 bytes al azar, sin datos adentro.
  token             text unique not null,

  --  Por que se le dio. No lleva hora: la persona llega cuando puede y
  --  muestra su codigo.
  motivo            text,

  activo            boolean not null default true,
  creado_por        uuid,
  creado_en         timestamptz not null default now(),

  --  Suscriptor VIP (seccion 40): su pase es dorado y pasa directo, sin
  --  hacer fila. Lo pone o lo quita el administrador.
  vip               boolean not null default false,
  vip_por           uuid,
  vip_desde         timestamptz,

  --  Preferente (seccion 50): tercera edad o movilidad reducida. Pasa sin
  --  fila y, al escanear, quien escanea ve su nota y confirma que es ella.
  preferente        boolean not null default false,
  --  Para reconocerla al escanear ("andadera azul, viene con su nieto Luis").
  --  Solo la ve el equipo.
  nota              text,

  --  Revocar no borra: queda quien lo quito, cuando y por que.
  revocado_por      uuid,
  revocado_en       timestamptz,
  motivo_revocacion text,

  --  Seccion 61: "Borrar de la lista" de un pase quitado que ya recibio
  --  cajas lo esconde. Sus cajas siguen en los reportes.
  oculto_en         timestamptz,
  oculto_por        uuid
);

--  UNA caja por pase por dia. El indice unico es lo que de verdad lo
--  impide: si dos voluntarios escanean el mismo pase al mismo tiempo,
--  uno inserta y el otro choca. No se confia en "consulto y luego
--  inserto", que es el patron que reproduce el bug del Google Form.
create table if not exists entregas_pase (
  id           uuid primary key default gen_random_uuid(),
  pase_id      uuid not null references pases(id) on delete restrict,
  fecha        date not null,
  entregada_en timestamptz not null default now(),
  usuario_id   uuid not null,

  unique (pase_id, fecha)
);

create index if not exists idx_entregas_pase_fecha on entregas_pase (fecha);

alter table pases         enable row level security;
alter table entregas_pase enable row level security;


-- ------------------------------------------------------------
--  Dar, cambiar y quitar el pase
-- ------------------------------------------------------------
--  Crear y revocar pases es el permiso mas delicado del sistema: es
--  dar acceso permanente. Solo administradores.
--
--  Llamarla otra vez sobre alguien que ya tiene pase le actualiza el
--  motivo. Si estaba revocado, se reactiva CON OTRO CODIGO, para que las
--  copias del anterior no vuelvan a servir.
create or replace function crear_pase(
  p_codigo text,
  p_motivo text default null
)
returns table (
  codigo_corto text,
  nombre       text,
  token        text
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_persona personas;
  v_pase    pases;
begin
  perform exigir_permiso('dar_pases');

  select * into v_persona
    from personas p
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo);

  if not found then
    raise exception 'PERSONA_NO_EXISTE';
  end if;

  insert into pases (persona_id, token, motivo, creado_por)
  values (v_persona.id,
          encode(gen_random_bytes(24), 'hex'),
          nullif(trim(coalesce(p_motivo, '')), ''),
          auth.uid())
  on conflict (persona_id) do update
     set motivo            = excluded.motivo,
         --  Uno que sigue activo conserva su codigo, para que el papel
         --  que ya trae la persona siga sirviendo. Para cambiarselo esta
         --  renovar_pase(). Uno revocado empieza de cero: asi las copias
         --  del viejo no reviven.
         token             = case when pases.activo then pases.token else excluded.token end,
         activo            = true,
         creado_por        = excluded.creado_por,
         creado_en         = now(),
         revocado_por      = null,
         revocado_en       = null,
         motivo_revocacion = null,
         --  Seccion 61: si se habia borrado de la lista, vuelve a salir.
         oculto_en         = null,
         oculto_por        = null
  returning * into v_pase;

  return query select v_persona.codigo_corto, v_persona.nombre, v_pase.token;
end;
$$;


revoke execute on function crear_pase(text, text) from public;
grant  execute on function crear_pase(text, text) to authenticated;


--  Renovar el codigo. Es lo que se usa cuando el pase anda circulando o
--  alguien mas lo trae: se le genera otro a la MISMA persona, el viejo
--  deja de servir al momento y el nuevo se le entrega a ella.
--
--  No revive uno revocado: para eso se le vuelve a dar con crear_pase().
create or replace function renovar_pase(p_codigo text)
returns table (
  codigo_corto text,
  nombre       text,
  token        text
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  --  Todo escalar: un 'select ... into' con varios destinos no admite
  --  una variable de fila en medio.
  v_pase_id uuid;
  v_activo  boolean;
  v_token   text;
  v_codigo  text;
  v_nombre  text;
begin
  perform exigir_permiso('dar_pases');

  select pa.id, pa.activo, p.codigo_corto, p.nombre
    into v_pase_id, v_activo, v_codigo, v_nombre
    from pases pa
    join personas p on p.id = pa.persona_id
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
     for update of pa;

  if not found then
    raise exception 'PASE_NO_EXISTE';
  end if;

  if not v_activo then
    raise exception 'PASE_YA_REVOCADO';
  end if;

  --  Todo calificado con el alias: 'token' tambien es el nombre de una
  --  de las columnas que devuelve esta funcion, y sin el alias Postgres
  --  no sabe a cual se refiere.
  update pases pa
     set token = encode(gen_random_bytes(24), 'hex')
   where pa.id = v_pase_id
  returning pa.token into v_token;

  return query select v_codigo, v_nombre, v_token;
end;
$$;


revoke execute on function renovar_pase(text) from public;
grant  execute on function renovar_pase(text) to authenticated;


create or replace function revocar_pase(p_codigo text, p_motivo text default null)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_pase_id uuid;
begin
  perform exigir_permiso('dar_pases');

  select pa.id into v_pase_id
    from pases pa
    join personas p on p.id = pa.persona_id
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
     for update;

  if not found then
    raise exception 'PASE_NO_EXISTE';
  end if;

  update pases
     set activo            = false,
         revocado_por      = auth.uid(),
         revocado_en       = now(),
         motivo_revocacion = nullif(trim(coalesce(p_motivo, '')), '')
   where id = v_pase_id
     and activo;

  if not found then
    raise exception 'PASE_YA_REVOCADO';
  end if;

  return 'PASE_REVOCADO';
end;
$$;


revoke execute on function revocar_pase(text, text) from public;
grant  execute on function revocar_pase(text, text) to authenticated;


--  Todos los pases, para la pantalla que los administra.
--  Le crecio una columna (vip, seccion 40): se borra y se vuelve a crear.
drop function if exists listar_pases();

create or replace function listar_pases()
returns table (
  codigo_corto      text,
  nombre            text,
  telefono          text,
  token             text,
  motivo            text,
  activo            boolean,
  creado_en         timestamptz,
  creado_por        text,
  revocado_en       timestamptz,
  motivo_revocacion text,
  cajas_entregadas  int,
  ultima_entrega    date,
  vip               boolean,
  preferente        boolean,
  nota              text
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_permiso('dar_pases');

  return query
  select p.codigo_corto,
         p.nombre,
         p.telefono,
         --  Lo necesita el panel para volver a mostrar su QR si lo perdio.
         pa.token,
         pa.motivo,
         pa.activo,
         pa.creado_en,
         u.email::text,
         pa.revocado_en,
         pa.motivo_revocacion,
         (select count(*)::int from entregas_pase e where e.pase_id = pa.id),
         (select max(e.fecha) from entregas_pase e where e.pase_id = pa.id),
         pa.vip,
         pa.preferente,
         pa.nota
    from pases pa
    join personas p on p.id = pa.persona_id
    left join auth.users u on u.id = pa.creado_por
   --  Seccion 61: los que se borraron de la lista ya no salen.
   where pa.oculto_en is null
   order by pa.activo desc, p.nombre;
end;
$$;

revoke execute on function listar_pases() from public;
grant  execute on function listar_pases() to authenticated;


--  Los pases que pasaron ese dia, para la lista del panel.
create or replace function entregas_pase_del_dia(p_fecha date default null)
returns table (
  nombre       text,
  codigo_corto text,
  entregada_en timestamptz,
  entregada_por text
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_permiso('dar_pases');

  return query
  select p.nombre,
         p.codigo_corto,
         e.entregada_en,
         u.email::text
    from entregas_pase e
    join pases    pa on pa.id = e.pase_id
    join personas p  on p.id = pa.persona_id
    left join auth.users u on u.id = e.usuario_id
   where e.fecha = coalesce(p_fecha, current_date)
   order by e.entregada_en;
end;
$$;

revoke execute on function entregas_pase_del_dia(date) from public;
grant  execute on function entregas_pase_del_dia(date) to authenticated;


--  La pantalla donde la persona ve y guarda su pase.
--
--  Tener el codigo es ser dueno del pase, igual que con el enlace de la
--  cita: son 24 bytes al azar. Devuelve solo lo que se imprime.
--  Le crecio una columna (vip, seccion 40): se borra y se vuelve a crear.
drop function if exists pase_por_token(text);

create or replace function pase_por_token(p_token text)
returns table (
  nombre       text,
  codigo_corto text,
  activo       boolean,
  vip          boolean,
  --  Seccion 50. La nota, solo para el equipo: quien abre el enlace no la ve.
  preferente   boolean,
  nota         text
)
language sql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select p.nombre, p.codigo_corto, pa.activo, pa.vip, pa.preferente,
         case when exists (select 1 from personal pe where pe.usuario_id = auth.uid() and pe.activo)
              then pa.nota end
    from pases pa
    join personas p on p.id = pa.persona_id
   where pa.token = p_token;
$$;

revoke execute on function pase_por_token(text) from public;
grant  execute on function pase_por_token(text) to anon, authenticated;


-- ============================================================
--  30. AVISOS Y REGLAS EDITABLES
-- ============================================================
--  Lo que la gente lee en la portada y antes de confirmar su cita. Vive
--  en la base y no en el codigo, porque cambia: la regla de "una cita por
--  semana" ya cambio una vez, y el pastor no deberia necesitar a un
--  programador para corregir un texto.
--
--  Estos textos explican las reglas; no las aplican. La regla de verdad
--  esta en las funciones de esta base.

--  Hasta ahora, cambiar "una cita por semana" en la portada era cambiar
--  un archivo de traducciones y volver a publicar el sitio. Las reglas de
--  la entrega cambian solas con el tiempo --la de la semana ya cambio-- y
--  el pastor no deberia necesitar a un programador para eso.
--
--  Estos textos NO son reglas que el sistema aplique: son lo que la gente
--  lee. La regla de verdad vive en las funciones de esta misma base. Si
--  alguien borra el aviso de "una caja por codigo", el sistema lo sigue
--  cumpliendo; nada mas deja de explicarlo.
create table if not exists avisos (
  id       uuid primary key default gen_random_uuid(),

  --  'inicio'   -> la lista de "Antes de empezar" en la portada
  --  'registro'       -> lo que hay que leer y aceptar antes de sacar el QR (carros)
  --  'registro_a_pie' -> lo mismo, antes de sacar turno en la fila a pie
  --  'privacidad'     -> el aviso de privacidad, en /privacidad (seccion 62)
  seccion  text not null check (seccion in ('inicio', 'registro', 'registro_a_pie', 'preguntas', 'quienes', 'privacidad')),
  orden    int  not null default 0,

  --  En las preguntas frecuentes el titulo es la pregunta y el texto la
  --  respuesta. En "quienes somos" y en el aviso de privacidad es el
  --  encabezado del parrafo. En las demas secciones va vacio.
  titulo_es text,
  titulo_en text,
  titulo_vi text,

  --  El espanol es el unico obligatorio: es el idioma en el que el pastor
  --  escribe. Si falta la traduccion, la pantalla muestra el espanol antes
  --  que dejar un hueco.
  texto_es text not null,
  texto_en text,
  texto_vi text,

  activo   boolean not null default true,

  actualizado_por uuid,
  actualizado_en  timestamptz not null default now()
);

create index if not exists idx_avisos_seccion on avisos (seccion, orden);

alter table avisos enable row level security;


--  Lo que ve el publico: solo los activos, en orden.
create or replace function avisos_publicos(p_seccion text)
returns table (
  id        uuid,
  orden     int,
  titulo_es text,
  titulo_en text,
  titulo_vi text,
  texto_es  text,
  texto_en  text,
  texto_vi  text
)
language sql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
  select a.id, a.orden, a.titulo_es, a.titulo_en, a.titulo_vi,
         a.texto_es, a.texto_en, a.texto_vi
    from avisos a
   where a.seccion = p_seccion
     and a.activo
   order by a.orden, a.actualizado_en;
$$;

revoke execute on function avisos_publicos(text) from public;
grant  execute on function avisos_publicos(text) to anon, authenticated;


--  Todos, incluidos los apagados, para la pantalla que los administra.
create or replace function listar_avisos()
returns table (
  id              uuid,
  seccion         text,
  orden           int,
  titulo_es       text,
  titulo_en       text,
  titulo_vi       text,
  texto_es        text,
  texto_en        text,
  texto_vi        text,
  activo          boolean,
  actualizado_en  timestamptz,
  actualizado_por text
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_permiso('editar_textos');

  return query
  select a.id, a.seccion, a.orden, a.titulo_es, a.titulo_en, a.titulo_vi,
         a.texto_es, a.texto_en, a.texto_vi,
         a.activo, a.actualizado_en, u.email::text
    from avisos a
    left join auth.users u on u.id = a.actualizado_por
   order by a.seccion, a.orden, a.actualizado_en;
end;
$$;

revoke execute on function listar_avisos() from public;
grant  execute on function listar_avisos() to authenticated;


--  Crear o cambiar uno. Sin id crea; con id, modifica.
create or replace function guardar_aviso(
  p_seccion   text,
  p_texto_es  text,
  p_id        uuid    default null,
  p_texto_en  text    default null,
  p_texto_vi  text    default null,
  p_activo    boolean default true,
  p_titulo_es text    default null,
  p_titulo_en text    default null,
  p_titulo_vi text    default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_id     uuid;
  v_texto  text := regexp_replace(trim(coalesce(p_texto_es, '')), '\s+', ' ', 'g');
  v_titulo text := nullif(regexp_replace(trim(coalesce(p_titulo_es, '')), '\s+', ' ', 'g'), '');
begin
  perform exigir_permiso('editar_textos');

  if p_seccion not in ('inicio', 'registro', 'registro_a_pie', 'preguntas', 'quienes', 'privacidad') then
    raise exception 'SECCION_INVALIDA';
  end if;

  if v_texto = '' then
    raise exception 'TEXTO_REQUERIDO';
  end if;

  --  Las respuestas de las preguntas frecuentes son mas largas que un
  --  aviso de una linea, por eso el tope sube.
  if length(v_texto) > 1200 then
    raise exception 'TEXTO_LARGO';
  end if;

  --  Una pregunta sin pregunta no se entiende.
  if p_seccion = 'preguntas' and v_titulo is null then
    raise exception 'TITULO_REQUERIDO';
  end if;

  if p_id is null then
    insert into avisos (seccion, orden, titulo_es, titulo_en, titulo_vi,
                        texto_es, texto_en, texto_vi, activo, actualizado_por)
    values (p_seccion,
            coalesce((select max(a.orden) + 1 from avisos a where a.seccion = p_seccion), 1),
            v_titulo,
            nullif(trim(coalesce(p_titulo_en, '')), ''),
            nullif(trim(coalesce(p_titulo_vi, '')), ''),
            v_texto,
            nullif(trim(coalesce(p_texto_en, '')), ''),
            nullif(trim(coalesce(p_texto_vi, '')), ''),
            coalesce(p_activo, true),
            auth.uid())
    returning id into v_id;

    return v_id;
  end if;

  update avisos
     set seccion         = p_seccion,
         titulo_es       = v_titulo,
         titulo_en       = nullif(trim(coalesce(p_titulo_en, '')), ''),
         titulo_vi       = nullif(trim(coalesce(p_titulo_vi, '')), ''),
         texto_es        = v_texto,
         texto_en        = nullif(trim(coalesce(p_texto_en, '')), ''),
         texto_vi        = nullif(trim(coalesce(p_texto_vi, '')), ''),
         activo          = coalesce(p_activo, true),
         actualizado_por = auth.uid(),
         actualizado_en  = now()
   where id = p_id
  returning id into v_id;

  if v_id is null then
    raise exception 'AVISO_NO_EXISTE';
  end if;

  return v_id;
end;
$$;

revoke execute on function guardar_aviso(text, text, uuid, text, text, boolean, text, text, text) from public;
grant  execute on function guardar_aviso(text, text, uuid, text, text, boolean, text, text, text) to authenticated;


--  Subirlo o bajarlo en su seccion: se intercambia el orden con el vecino.
create or replace function mover_aviso(p_id uuid, p_hacia text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_aviso  avisos;
  v_vecino avisos;
begin
  perform exigir_permiso('editar_textos');

  if p_hacia not in ('arriba', 'abajo') then
    raise exception 'DIRECCION_INVALIDA';
  end if;

  select * into v_aviso from avisos where id = p_id;
  if not found then
    raise exception 'AVISO_NO_EXISTE';
  end if;

  if p_hacia = 'arriba' then
    select * into v_vecino
      from avisos a
     where a.seccion = v_aviso.seccion and a.orden < v_aviso.orden
     order by a.orden desc
     limit 1;
  else
    select * into v_vecino
      from avisos a
     where a.seccion = v_aviso.seccion and a.orden > v_aviso.orden
     order by a.orden
     limit 1;
  end if;

  --  Ya esta en la punta: no es un error, simplemente no se mueve.
  if not found then
    return 'SIN_CAMBIO';
  end if;

  update avisos set orden = v_vecino.orden where id = v_aviso.id;
  update avisos set orden = v_aviso.orden  where id = v_vecino.id;

  return 'MOVIDO';
end;
$$;

revoke execute on function mover_aviso(uuid, text) from public;
grant  execute on function mover_aviso(uuid, text) to authenticated;


create or replace function eliminar_aviso(p_id uuid)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  perform exigir_permiso('editar_textos');

  delete from avisos where id = p_id;

  if not found then
    raise exception 'AVISO_NO_EXISTE';
  end if;

  return 'ELIMINADO';
end;
$$;

revoke execute on function eliminar_aviso(uuid) from public;
grant  execute on function eliminar_aviso(uuid) to authenticated;

-- ------------------------------------------------------------
--  Con lo que arranca
-- ------------------------------------------------------------
--  Solo si la tabla esta vacia. Asi la migracion se puede repetir sin
--  pisarle al pastor lo que haya escrito.
insert into avisos (seccion, orden, texto_es, texto_en, texto_vi)
select v.seccion, v.orden, v.texto_es, v.texto_en, v.texto_vi
  from (values
    ('registro', 1,
     'Llega 5 minutos antes de tu hora. Es obligatorio.',
     'Arrive 5 minutes before your time. This is required.',
     'Hãy đến sớm 5 phút trước giờ hẹn. Đây là bắt buộc.'),
    ('registro', 2,
     'Cada persona de 18 años o más que vaya a recibir una caja necesita su propio registro y su propio código.',
     'Each person 18 or older who will receive a box needs their own registration and their own code.',
     'Mỗi người từ 18 tuổi trở lên nhận phần quà cần đăng ký riêng và có mã riêng.'),
    ('registro', 3,
     'Solo puedes hacer un registro por cada día de entrega.',
     'You can only make one registration per delivery day.',
     'Mỗi ngày phát quà bạn chỉ được đăng ký một lần.'),
    ('registro', 4,
     'Puedes cambiar tu horario una sola vez.',
     'You can change your time only once.',
     'Bạn chỉ có thể đổi giờ một lần.'),
    ('registro', 5,
     'Tu código sirve para una sola caja y se usa una sola vez.',
     'Your code is good for one box and can be used only once.',
     'Mã của bạn chỉ dùng cho một phần quà và chỉ dùng được một lần.'),
    ('registro', 6,
     'Trae tu código listo, en el teléfono o impreso. Si no se deja leer, da tu número CB.',
     'Have your code ready, on your phone or printed. If it will not scan, give your CB number.',
     'Hãy chuẩn bị sẵn mã, trên điện thoại hoặc in ra. Nếu không quét được, hãy đọc số CB của bạn.'),
    ('registro', 7,
     'Quédate en tu carro y abre la cajuela cuando te toque.',
     'Stay in your car and open the trunk when it is your turn.',
     'Hãy ngồi trong xe và mở cốp khi đến lượt bạn.'),
    ('registro', 8,
     'Si ya no vas a poder venir, cancela tu cita para que otra persona ocupe tu lugar.',
     'If you can no longer come, cancel your appointment so someone else can take your spot.',
     'Nếu bạn không thể đến, hãy hủy lịch hẹn để người khác nhận chỗ của bạn.'),
    ('inicio', 1,
     'Cada persona de 18 años o más que reciba una caja necesita su propio registro y su propio código.',
     'Each person 18 or older who receives a box needs their own registration and their own code.',
     'Mỗi người từ 18 tuổi trở lên nhận phần quà cần đăng ký riêng và có mã riêng.'),
    ('inicio', 2,
     'Llega 5 minutos antes de la hora de tu cita.',
     'Arrive 5 minutes before your appointment time.',
     'Hãy đến sớm 5 phút trước giờ hẹn.'),
    ('inicio', 3,
     'Guarda tu código en el teléfono o imprímelo: lo necesitas el día de la entrega.',
     'Save your code on your phone or print it: you need it on delivery day.',
     'Hãy lưu mã vào điện thoại hoặc in ra: bạn cần nó vào ngày phát quà.')
  ) as v(seccion, orden, texto_es, texto_en, texto_vi)
 where not exists (select 1 from avisos);

-- ------------------------------------------------------------
--  Las reglas de la fila a pie (28 de septiembre de 2026)
-- ------------------------------------------------------------
--  Antes de sacar turno a pie se leen estas, no las de carros: a pie no hay
--  horario que cambiar, ni cajuela, ni cita que cancelar. Solo si esa
--  seccion esta vacia, para no pisarle al pastor lo que haya escrito.
--
--  Desde el 26 de octubre de 2026 son las de la pagina /turno (turnos sin
--  datos, seccion 42), que ahora las lee de aqui: antes las traia fijas y lo
--  que se editaba en "Textos y reglas" no se veia en ningun lado.
insert into avisos (seccion, orden, texto_es, texto_en, texto_vi)
select 'registro_a_pie', v.orden, v.texto_es, v.texto_en, v.texto_vi
  from (values
    (1,
     'No te pedimos nombre, edad ni teléfono. Nada de esto se guarda ni se comparte.',
     'We do not ask for your name, age or phone number. None of this is saved or shared.',
     'Chúng tôi không hỏi tên, tuổi hay số điện thoại. Không có gì được lưu hay chia sẻ.'),
    (2,
     'Tu turno es solo para hoy y es para una despensa.',
     'Your number is for today only and for one box.',
     'Số của bạn chỉ dùng hôm nay và cho một thùng.'),
    (3,
     'Deja esta página abierta: aquí ves qué turno va, y tu teléfono suena cuando falten 3 y cuando te toque.',
     'Keep this page open: you can see which number is being served, and your phone rings when you are 3 away and when it is your turn.',
     'Hãy để trang này mở: bạn thấy số đang được gọi, và điện thoại sẽ kêu khi còn 3 người và khi đến lượt bạn.'),
    (4,
     'Si te llaman y no estás, acércate en cuanto puedas. Si tardas mucho, tu turno se anula y tendrás que sacar uno nuevo, al final de la fila.',
     'If your number is called and you''re not here, come over as soon as you can. If you take too long, your number is voided and you''ll need to get a new one, at the end of the line.',
     'Nếu được gọi mà bạn không có mặt, hãy đến ngay khi có thể. Nếu đến quá trễ, số của bạn sẽ bị hủy và bạn phải lấy số mới, ở cuối hàng.'),
    (5,
     'Cada adulto saca su propio turno. Si no tienes teléfono, pídeselo a una voluntaria.',
     'Each adult gets their own number. If you do not have a phone, ask a volunteer.',
     'Mỗi người lớn lấy số riêng. Nếu không có điện thoại, hãy nhờ tình nguyện viên.')
  ) as v(orden, texto_es, texto_en, texto_vi)
 where not exists (select 1 from avisos a where a.seccion = 'registro_a_pie');

-- ------------------------------------------------------------
--  Con lo que arrancan las dos secciones nuevas
-- ------------------------------------------------------------
--  Solo si esa seccion esta vacia, para no pisarle al pastor lo que haya
--  escrito. Los datos de la iglesia salen de su propio sitio
--  (casadealabanzasd.com) y de su recaudacion en GoFundMe.
insert into avisos (seccion, orden, titulo_es, titulo_en, titulo_vi, texto_es, texto_en, texto_vi)
select v.* from (values
  ('preguntas', 1,
   '¿Cuánto cuesta?', 'How much does it cost?', 'Chi phí bao nhiêu?',
   'Nada. Los alimentos son gratuitos y tu cita no depende de ninguna donación.',
   'Nothing. The food is free and your appointment does not depend on any donation.',
   'Không mất gì cả. Thực phẩm là miễn phí và lịch hẹn của bạn không phụ thuộc vào việc quyên góp.'),
  ('preguntas', 2,
   '¿Qué días hay entrega?', 'Which days is there a delivery?', 'Những ngày nào có phát quà?',
   'Lunes y jueves.',
   'Mondays and Thursdays.',
   'Thứ Hai và thứ Năm.'),
  ('preguntas', 3,
   '¿Tengo que registrarme cada vez?', 'Do I have to register every time?', 'Tôi có phải đăng ký mỗi lần không?',
   'Sí. Necesitas un registro para cada día de entrega al que vayas a venir.',
   'Yes. You need a registration for each delivery day you plan to come to.',
   'Có. Bạn cần đăng ký cho mỗi ngày phát quà mà bạn định đến.'),
  ('preguntas', 4,
   '¿Qué llevo el día de la entrega?', 'What do I bring on delivery day?', 'Ngày phát quà tôi cần mang gì?',
   'Tu código QR, en el teléfono o impreso. Si no se deja leer, da tu número CB y te encontramos igual.',
   'Your QR code, on your phone or printed. If it will not scan, give your CB number and we will still find you.',
   'Mã QR của bạn, trên điện thoại hoặc in ra. Nếu không quét được, hãy đọc số CB và chúng tôi vẫn tìm được bạn.'),
  ('preguntas', 5,
   '¿Puedo recoger la caja de otra persona?', 'Can I pick up someone else''s box?', 'Tôi có thể nhận phần quà của người khác không?',
   'Cada persona de 18 años o más que vaya a recibir una caja necesita su propio registro y su propio código.',
   'Each person 18 or older who will receive a box needs their own registration and their own code.',
   'Mỗi người từ 18 tuổi trở lên nhận phần quà cần đăng ký riêng và có mã riêng.'),
  ('preguntas', 6,
   '¿Puedo cambiar mi horario?', 'Can I change my time?', 'Tôi có thể đổi giờ không?',
   'Sí, una sola vez. Entra al enlace de tu código y toca «Cambiar mi horario».',
   'Yes, once. Open your code''s link and tap “Change my time”.',
   'Có, một lần duy nhất. Hãy mở đường dẫn mã của bạn và bấm «Đổi giờ hẹn của tôi».'),
  ('preguntas', 7,
   '¿Y si ya no voy a poder ir?', 'What if I can no longer come?', 'Nếu tôi không thể đến thì sao?',
   'Cancela tu cita desde el enlace de tu código. Así otra persona puede ocupar tu lugar.',
   'Cancel your appointment from your code''s link. That way someone else can take your spot.',
   'Hãy hủy lịch hẹn từ đường dẫn mã của bạn. Như vậy người khác có thể nhận chỗ đó.'),
  ('preguntas', 8,
   '¿Qué pasa con mi información?', 'What happens with my information?', 'Thông tin của tôi được dùng thế nào?',
   'Solo se usa para el registro interno de Cajita de Bendición y para organizar la entrega. No la compartimos con nadie, tampoco con las autoridades.',
   'It is used only for Cajita de Bendición''s internal records and to organize the delivery. We do not share it with anyone, not with the authorities either.',
   'Chỉ dùng cho hồ sơ nội bộ của Cajita de Bendición và để tổ chức việc phát quà. Chúng tôi không chia sẻ với bất kỳ ai, kể cả nhà chức trách.'),
  ('preguntas', 9,
   '¿Necesito documentos?', 'Do I need documents?', 'Tôi có cần giấy tờ không?',
   'No. El registro pide tu nombre, tu teléfono y tu domicilio. No se piden documentos migratorios.',
   'No. Registration asks for your name, your phone and your address. No immigration documents are requested.',
   'Không. Đăng ký chỉ hỏi tên, số điện thoại và địa chỉ của bạn. Không yêu cầu giấy tờ di trú.'),
  ('preguntas', 10,
   'Perdí mi código, ¿qué hago?', 'I lost my code, what do I do?', 'Tôi mất mã rồi, phải làm sao?',
   'Ven de todos modos el día de tu cita. Con tu nombre te podemos encontrar en la lista.',
   'Come anyway on the day of your appointment. We can find you on the list with your name.',
   'Bạn cứ đến vào ngày hẹn. Chúng tôi có thể tìm bạn trong danh sách bằng tên của bạn.'),

  ('quienes', 1,
   'Cajita de Bendición', 'Cajita de Bendición', 'Cajita de Bendición',
   'Cajita de Bendición es el banco de alimentos de la Iglesia Casa de Alabanza, en City Heights, San Diego. Cada lunes y jueves se entrega despensa gratuita a quien la necesita, sin costo y sin condiciones.',
   'Cajita de Bendición is the food bank of Iglesia Casa de Alabanza, in City Heights, San Diego. Every Monday and Thursday we hand out free groceries to whoever needs them, at no cost and with no strings attached.',
   'Cajita de Bendición là ngân hàng thực phẩm của Iglesia Casa de Alabanza, ở City Heights, San Diego. Mỗi thứ Hai và thứ Năm, chúng tôi phát thực phẩm miễn phí cho những ai cần, không tốn phí và không điều kiện.'),
  ('quienes', 2,
   'La iglesia', 'The church', 'Nhà thờ',
   'Casa de Alabanza — Comunidad en Cristo la fundaron en 2009 los pastores Raúl y Teresa Villalobos, originarios de Tecate, Baja California. Los pastores de jóvenes son David y Jennifer Villalobos. La iglesia está en 4250 El Cajon Blvd.',
   'Casa de Alabanza — Comunidad en Cristo was founded in 2009 by pastors Raúl and Teresa Villalobos, originally from Tecate, Baja California. The youth pastors are David and Jennifer Villalobos. The church is at 4250 El Cajon Blvd.',
   'Casa de Alabanza — Comunidad en Cristo được thành lập năm 2009 bởi mục sư Raúl và Teresa Villalobos, quê ở Tecate, Baja California. Mục sư thanh niên là David và Jennifer Villalobos. Nhà thờ ở số 4250 El Cajon Blvd.'),
  ('quienes', 3,
   'Más de 4,000 familias al mes', 'More than 4,000 families a month', 'Hơn 4.000 gia đình mỗi tháng',
   'Hoy la iglesia alimenta a más de 4,000 familias cada mes, y su trabajo no termina en la comida: acompaña a las familias, guía a los jóvenes y sostiene a la comunidad.',
   'Today the church feeds more than 4,000 families every month, and its work does not end with food: it walks with families, mentors young people and holds the community together.',
   'Hiện nay nhà thờ nuôi hơn 4.000 gia đình mỗi tháng, và công việc không dừng ở thực phẩm: đồng hành cùng các gia đình, dìu dắt người trẻ và gắn kết cộng đồng.'),
  ('quienes', 4,
   'Un espacio más grande', 'A bigger space', 'Một không gian lớn hơn',
   'El lugar actual ya no alcanza. La iglesia está juntando fondos para comprar un edificio que le permita seguir creciendo; sin él, el banco de alimentos está en riesgo.',
   'The current space is no longer enough. The church is raising funds to buy a building that will let it keep growing; without it, the food bank is at risk.',
   'Không gian hiện tại không còn đủ. Nhà thờ đang gây quỹ để mua một tòa nhà cho phép tiếp tục phát triển; nếu không, ngân hàng thực phẩm sẽ gặp rủi ro.'),
  ('quienes', 5,
   'Esta página', 'This page', 'Trang này',
   'Este sitio existe para una sola cosa: que apartar tu lugar sea sencillo y que nadie pierda la tarde formado sin necesidad. Tu información se usa solo para organizar la entrega.',
   'This site exists for one thing: to make saving your spot simple, so nobody loses an afternoon standing in line for nothing. Your information is used only to organize the delivery.',
   'Trang này tồn tại vì một điều: giúp bạn giữ chỗ dễ dàng, để không ai phải mất cả buổi chiều xếp hàng vô ích. Thông tin của bạn chỉ dùng để tổ chức việc phát quà.')
) as v(seccion, orden, titulo_es, titulo_en, titulo_vi, texto_es, texto_en, texto_vi)
 where not exists (select 1 from avisos a where a.seccion in ('preguntas', 'quienes'));


-- ============================================================
--  31. PERMISOS DEL VOLUNTARIO
-- ============================================================
--  Una lista de palomitas que el administrador prende y apaga. Sin ellas
--  el rol decidia todo y abrirle una pantalla a los voluntarios era
--  programar; ahora es una casilla.
--
--  Las funciones de arriba ya no preguntan "eres admin" sino "tienes esta
--  palomita", salvo las tres que nunca se abren: Equipo y accesos,
--  Horarios y cupos, y autorizar una segunda caja en la semana.

--  Hasta ahora el rol decidia todo: el voluntario escaneaba y nada mas,
--  y cualquier cosa que se le quisiera abrir habia que programarla. Esto
--  lo vuelve una lista de palomitas que el administrador prende y apaga.
--
--  Lo que NO se puede prender nunca, ni con una palomita:
--
--   * Equipo y accesos. Un voluntario que pueda dar roles se hace
--     administrador solo, y entonces la lista de permisos no sirve de nada.
--   * Horarios y cupos. Crear o borrar una fecha mueve el cupo de toda la
--     comunidad.
--   * Autorizar una segunda caja en la semana. Es la excepcion que por
--     definicion autoriza el pastor.
--
--  Esas tres siguen con exigir_rol(array['admin']) a secas, y asi deben
--  quedarse.
create table if not exists permisos (
  clave           text primary key,
  activo          boolean not null default false,
  actualizado_por uuid,
  actualizado_en  timestamptz not null default now()
);

alter table permisos enable row level security;

--  Arrancan todos apagados: el dia que esto se aplica, el voluntario
--  sigue pudiendo exactamente lo mismo que antes. Se prende a mano lo
--  que se quiera abrir.
insert into permisos (clave) values
  ('ver_citas_del_dia'),
  ('anotar_sin_cita'),
  ('registrar_personas'),
  ('mover_citas'),
  ('cancelar_citas'),
  ('ver_personas'),
  ('ver_reportes'),
  ('dar_pases'),
  ('editar_textos')
on conflict (clave) do nothing;


-- ------------------------------------------------------------
--  El candado
-- ------------------------------------------------------------
--  Igual que exigir_rol, pero preguntando por una palomita. El
--  administrador pasa siempre: la lista es para el voluntario.
--
--  Que esto viva en la base y no en la pantalla es lo que lo hace un
--  permiso de verdad. Esconder un boton no le impide a nadie escribir la
--  direccion a mano.
create or replace function exigir_permiso(p_clave text)
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_rol text;
begin
  if auth.uid() is null then
    raise exception 'SIN_SESION' using errcode = '42501';
  end if;

  select rol into v_rol
    from personal
   where usuario_id = auth.uid()
     and activo;

  if v_rol = 'admin' then
    return v_rol;
  end if;

  if v_rol = 'voluntario'
     and exists (select 1 from permisos p where p.clave = p_clave and p.activo) then
    return v_rol;
  end if;

  raise exception 'SIN_PERMISO' using errcode = '42501';
end;
$$;

revoke execute on function exigir_permiso(text) from public, anon, authenticated;


--  Lo que puede hacer quien tiene la sesion abierta. La usa el panel para
--  decidir que secciones ensenar; el permiso de verdad lo revisa cada
--  funcion por su cuenta.
create or replace function mis_permisos()
returns table (
  clave  text,
  activo boolean
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_rol text;
begin
  v_rol := exigir_rol(array['admin', 'voluntario']);

  --  Seccion 49: "atender_voluntarios" no es una palomita de todos: es de
  --  cada persona (Equipo y accesos). Se manda aqui para que el panel la
  --  trate igual que las demas.
  return query
  select p.clave, case when v_rol = 'admin' then true else p.activo end
    from permisos p
  union all
  select 'atender_voluntarios'::text,
         v_rol = 'admin'
         or coalesce((select pe.atiende_voluntarios from personal pe
                       where pe.usuario_id = auth.uid() and pe.activo), false)
   order by 1;
end;
$$;

revoke execute on function mis_permisos() from public;
grant  execute on function mis_permisos() to authenticated;


--  La lista para la pantalla que los administra.
create or replace function listar_permisos()
returns table (
  clave           text,
  activo          boolean,
  actualizado_en  timestamptz,
  actualizado_por text
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin']);

  return query
  select p.clave, p.activo, p.actualizado_en, u.email::text
    from permisos p
    left join auth.users u on u.id = p.actualizado_por
   order by p.clave;
end;
$$;

revoke execute on function listar_permisos() from public;
grant  execute on function listar_permisos() to authenticated;


--  Prender o apagar una palomita. Solo el administrador, y a proposito no
--  se puede crear una clave nueva desde aqui: las claves las define el
--  codigo, no el panel.
create or replace function guardar_permiso(p_clave text, p_activo boolean)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_clave text;
begin
  perform exigir_rol(array['admin']);

  update permisos
     set activo          = coalesce(p_activo, false),
         actualizado_por = auth.uid(),
         actualizado_en  = now()
   where clave = p_clave
  returning clave into v_clave;

  if v_clave is null then
    raise exception 'PERMISO_NO_EXISTE';
  end if;

  return v_clave;
end;
$$;

revoke execute on function guardar_permiso(text, boolean) from public;
grant  execute on function guardar_permiso(text, boolean) to authenticated;


-- ============================================================
--  32. DOS FILAS: CARRO Y A PIE
-- ============================================================
--  Fase 2 (CLAUDE.md > Alcance). La entrega tiene dos filas con su propio
--  cupo, sus propios horarios y su propia gente escaneando. Esto pone la
--  base; la fila a pie por turnos esta en la seccion 38.
--
--  La fila vive en el HORARIO, no en la cita: una cita es de la fila de su
--  bloque. Asi el candado de reservar_cita() sobre la fila del bloque sigue
--  siendo el unico que decide el cupo, igual en las dos filas.

alter table bloques add column if not exists fila text not null default 'carro';

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'bloques_fila_valida') then
    alter table bloques add constraint bloques_fila_valida check (fila in ('carro', 'a_pie'));
  end if;

  --  A la misma hora caben un horario de carro y uno a pie. El unico viejo
  --  era por fecha y hora; ahora es por fecha, hora y fila.
  if exists (select 1 from pg_constraint where conname = 'bloques_fecha_hora_key') then
    alter table bloques drop constraint bloques_fecha_hora_key;
  end if;

  if not exists (select 1 from pg_constraint where conname = 'bloques_fecha_hora_fila_key') then
    alter table bloques add constraint bloques_fecha_hora_fila_key unique (fecha, hora, fila);
  end if;
end;
$$;

--  En que fila escanea cada quien. 'ambas' deja todo como estaba: hoy
--  solo existe la fila de carros. El administrador escanea en las dos,
--  diga lo que diga aqui.
alter table personal add column if not exists fila text not null default 'ambas';

--  La fila en que esta HOY (seccion 38). Cada quien la elige al abrir el
--  escaner y manda sobre la de arriba; al dia siguiente se vuelve a elegir.
--  Aqui y no en la seccion 38: las funciones de abajo son SQL y las leen al
--  crearse.
alter table personal add column if not exists fila_hoy       text;
alter table personal add column if not exists fila_hoy_fecha date;

--  "Entro sin cita" y los pases no tienen horario: se anotan en la fila de
--  quien los registra.
alter table entradas_sin_cita add column if not exists fila text not null default 'carro';
alter table entregas_pase     add column if not exists fila text not null default 'carro';

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'personal_fila_valida') then
    alter table personal add constraint personal_fila_valida check (fila in ('carro', 'a_pie', 'ambas'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'personal_fila_hoy_valida') then
    alter table personal add constraint personal_fila_hoy_valida check (fila_hoy in ('carro', 'a_pie'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'entradas_sin_cita_fila_valida') then
    alter table entradas_sin_cita add constraint entradas_sin_cita_fila_valida check (fila in ('carro', 'a_pie'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'entregas_pase_fila_valida') then
    alter table entregas_pase add constraint entregas_pase_fila_valida check (fila in ('carro', 'a_pie'));
  end if;
end;
$$;

create index if not exists idx_bloques_fecha_fila on bloques (fecha, fila);

--  Si quien tiene la sesion puede entregar en esa fila. Si hoy eligio fila
--  (seccion 38), solo en esa, sea quien sea. Si no, la regla de siempre:
--  el administrador en las dos; el voluntario, en la suya o en las dos si
--  asi lo dejaron.
create or replace function puede_escanear_fila(p_fila text)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select coalesce(
    (select case
              when pe.fila_hoy_fecha = current_date and pe.fila_hoy is not null then pe.fila_hoy = p_fila
              else pe.rol = 'admin' or pe.fila = 'ambas' or pe.fila = p_fila
            end
       from personal pe
      where pe.usuario_id = auth.uid() and pe.activo),
    false);
$$;

revoke execute on function puede_escanear_fila(text) from public, anon, authenticated;


--  En que fila se cuenta un pase o una entrada sin cita: la de quien la
--  registra. La que eligio hoy (seccion 38); si no eligio, la suya, y
--  quien escanea en las dos se cuenta en la de carros.
create or replace function fila_de_entrega()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select coalesce(
    (select case
              when pe.fila_hoy_fecha = current_date and pe.fila_hoy is not null then pe.fila_hoy
              when pe.rol <> 'admin' and pe.fila = 'a_pie' then 'a_pie'
              else 'carro'
            end
       from personal pe
      where pe.usuario_id = auth.uid() and pe.activo),
    'carro');
$$;

revoke execute on function fila_de_entrega() from public, anon, authenticated;


--  La fila de quien tiene la sesion, para la pantalla de escaneo. El
--  administrador siempre 'ambas'. Null si la cuenta no es del personal.
create or replace function mi_fila()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select case when pe.rol = 'admin' then 'ambas' else pe.fila end
    from personal pe
   where pe.usuario_id = auth.uid() and pe.activo;
$$;

revoke execute on function mi_fila() from public;
grant  execute on function mi_fila() to authenticated;


--  En que fila escanea alguien del equipo. Solo el administrador, igual
--  que dar roles: es parte de Equipo y accesos.
create or replace function guardar_fila_personal(p_correo text, p_fila text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_correo  text := lower(trim(coalesce(p_correo, '')));
  v_usuario uuid;
begin
  perform exigir_rol(array['admin']);

  if p_fila is null or p_fila not in ('carro', 'a_pie', 'ambas') then
    raise exception 'FILA_INVALIDA';
  end if;

  update personal pe
     set fila           = p_fila,
         actualizado_en = now()
    from auth.users u
   where u.id = pe.usuario_id
     and lower(u.email) = v_correo
  returning pe.usuario_id into v_usuario;

  if v_usuario is null then
    raise exception 'PERSONAL_NO_EXISTE';
  end if;

  return p_fila;
end;
$$;

revoke execute on function guardar_fila_personal(text, text) from public;
grant  execute on function guardar_fila_personal(text, text) to authenticated;


-- ============================================================
--  33. ERRORES DE DEDO Y ERRORES DE GENTE
-- ============================================================
--  Nadie se equivoca a proposito. La senal se cae y se toca "confirmar"
--  otra vez; en el telefono nadie escribe acentos; el voluntario teclea
--  "cb 4817" en vez de "CB-4871"; en la prisa se le entrega la caja a la
--  Maria equivocada. Esta seccion hace que esos errores no cuesten una
--  caja de mas ni una persona sin su caja.

--  Texto para COMPARAR, no para guardar: sin acentos, en minusculas, sin
--  puntos ni apostrofos y con un solo espacio. "MARÍA  de la Luz" y
--  "maria de la luz" quedan iguales. Las mayusculas con acento se
--  traducen antes de bajar a minusculas: asi no depende del idioma del
--  servidor.
create or replace function normalizar_texto(p_texto text)
returns text
language sql
immutable
parallel safe
set search_path = public, pg_temp
as $$
  select trim(regexp_replace(
           regexp_replace(
             lower(translate(coalesce(p_texto, ''),
                             'ÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇÝáàäâãéèëêíìïîóòöôõúùüûñçý',
                             'AAAAAEEEEIIIIOOOOOUUUUNCYaaaaaeeeeiiiiooooouuuuncy')),
             '[''’.]', '', 'g'),
           '[\s-]+', ' ', 'g'));
$$;

revoke execute on function normalizar_texto(text) from public, anon, authenticated;


--  El codigo corto como lo teclea la gente -> como esta guardado.
--    "cb 4871", "CB4871", "4871", "cb-487l", "CBO871"  ->  "CB-4871"/"CB-0871"
--  La O se lee como cero y la I y la L como uno, solo en los cuatro
--  digitos. Tiene que haber al menos un digito: "Lili" es un nombre, no un
--  codigo. Lo que no parece codigo se devuelve en mayusculas y sin
--  espacios a los lados, igual que antes.
create or replace function normalizar_codigo_corto(p_texto text)
returns text
language sql
immutable
parallel safe
set search_path = public, pg_temp
as $$
  --  4 numeros (los de antes) o 5 (desde el 10 de octubre de 2026).
  select case
           when x ~ '^(CB|C8)?[0-9OIL]{4,5}$' and x ~ '[0-9]'
             then 'CB-' || translate(regexp_replace(x, '^(CB|C8)', ''), 'OIL', '011')
           else upper(trim(coalesce(p_texto, '')))
         end
    from (select regexp_replace(upper(coalesce(p_texto, '')), '[^A-Z0-9]', '', 'g') as x) s;
$$;

revoke execute on function normalizar_codigo_corto(text) from public, anon, authenticated;


--  Si dos codigos se parecen tanto que uno es el otro mal tecleado: un
--  solo caracter distinto (4871 / 4881) o dos vecinos al reves
--  (4871 / 4817).
create or replace function codigos_parecidos(p_a text, p_b text)
returns boolean
language plpgsql
immutable
set search_path = public, pg_temp
as $$
declare
  v_distintos int[] := '{}';
  i           int;
begin
  if p_a is null or p_b is null or length(p_a) <> length(p_b) or p_a = p_b then
    return false;
  end if;

  for i in 1 .. length(p_a) loop
    if substr(p_a, i, 1) <> substr(p_b, i, 1) then
      v_distintos := v_distintos || i;
    end if;
  end loop;

  if cardinality(v_distintos) = 1 then
    return true;
  end if;

  return cardinality(v_distintos) = 2
     and v_distintos[2] = v_distintos[1] + 1
     and substr(p_a, v_distintos[1], 1) = substr(p_b, v_distintos[2], 1)
     and substr(p_a, v_distintos[2], 1) = substr(p_b, v_distintos[1], 1);
end;
$$;

revoke execute on function codigos_parecidos(text, text) from public, anon, authenticated;


--  La cita que la misma persona (mismo telefono, mismo nombre sin fijarse
--  en acentos ni mayusculas) ya tiene ese dia, o una fila vacia.
--
--  El candado va primero: dos envios iguales al mismo tiempo -- el doble
--  toque con mala senal -- esperan aqui su turno, y el segundo ya encuentra
--  la cita del primero. Sin el candado, los dos preguntarian "ya tiene?"
--  antes de que ninguno guardara: el mismo patron ingenuo del Google Form.
create or replace function cita_de_la_misma_persona(p_fecha date, p_telefono text, p_nombre text)
returns citas
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_cita citas;
begin
  perform pg_advisory_xact_lock(hashtext('misma-persona:' || coalesce(p_telefono, '') || ':' || p_fecha::text));

  select c.* into v_cita
    from citas c
    join bloques  b on b.id = c.bloque_id
    join personas p on p.id = c.persona_id
   where b.fecha = p_fecha
     and c.estado <> 'cancelada'
     and p.telefono = p_telefono
     and normalizar_texto(p.nombre) = normalizar_texto(p_nombre)
   order by c.creada_en
   limit 1;

  return v_cita;
end;
$$;

revoke execute on function cita_de_la_misma_persona(date, text, text) from public, anon, authenticated;


-- ------------------------------------------------------------
--  Deshacer una entrega marcada por error
-- ------------------------------------------------------------
--  En la prisa se escanea a la Maria equivocada, o se toca "entregar" en
--  la persona de arriba en la lista. Sin esto, la Maria de verdad llega y
--  su codigo dice YA_USADO. Se deshace solo lo de HOY: lo de dias pasados
--  ya se reporto al banco de alimentos. No se borra nada: queda quien lo
--  deshizo, cuando y por que.
create table if not exists anulaciones_entrega (
  id            uuid primary key default gen_random_uuid(),
  cita_id       uuid references citas(id),
  pase_id       uuid references pases(id),
  fecha         date not null,
  entregada_en  timestamptz,
  anulada_por   uuid not null,
  anulada_en    timestamptz not null default now(),
  motivo        text not null
);

alter table anulaciones_entrega enable row level security;

create index if not exists idx_anulaciones_entrega_fecha on anulaciones_entrega (fecha);

--  Una palomita mas, apagada: deshacer una entrega es poder volver a
--  entregar ese codigo. El administrador siempre puede.
insert into permisos (clave) values ('anular_entregas')
on conflict (clave) do nothing;

create or replace function anular_entrega(p_codigo text, p_motivo text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario      uuid := auth.uid();
  v_codigo       text := normalizar_codigo_corto(p_codigo);
  v_motivo       text := regexp_replace(trim(coalesce(p_motivo, '')), '\s+', ' ', 'g');
  v_cita         citas;
  v_pase         entregas_pase;
  v_con_palomita boolean;
begin
  --  Con la palomita anular_entregas (el admin siempre), cualquier entrega
  --  de hoy. Sin ella, quien escaneo deshace SU entrega durante el primer
  --  minuto (seccion 35): escanear ya entrega de una vez, y equivocarse de
  --  telefono se arregla ahi mismo, no una hora despues.
  perform exigir_rol(array['admin', 'voluntario']);

  begin
    perform exigir_permiso('anular_entregas');
    v_con_palomita := true;
  exception when insufficient_privilege then
    v_con_palomita := false;
  end;

  if v_motivo = '' then
    raise exception 'MOTIVO_REQUERIDO';
  end if;

  --  El mismo candado que registrar_entrega(): mientras se deshace, nadie
  --  la puede entregar a medias.
  select c.* into v_cita
    from citas c
    join personas p on p.id = c.persona_id
   where upper(p.codigo_corto) = v_codigo
     and c.estado = 'entregada'
     and c.usado_en::date = current_date
   order by c.usado_en desc
   limit 1
     for update of c;

  if found then
    if not v_con_palomita and not exists (
         select 1
           from escaneos e
          where e.cita_id = v_cita.id
            and e.usuario_id = v_usuario
            and e.resultado in ('VALIDO', 'VALIDO_AUTORIZADO')
            and e.escaneado_en > now() - interval '1 minute') then
      raise exception 'FUERA_DE_PLAZO';
    end if;

    update citas
       set estado   = 'reservada',
           usado_en = null
     where id = v_cita.id;

    insert into escaneos (cita_id, usuario_id, resultado)
    values (v_cita.id, v_usuario, 'ANULADA');

    insert into anulaciones_entrega (cita_id, fecha, entregada_en, anulada_por, motivo)
    values (v_cita.id, current_date, v_cita.usado_en, v_usuario, v_motivo);

    return 'ANULADA';
  end if;

  --  Un pase permanente: se quita la caja de hoy, y el pase vuelve a
  --  servir hoy.
  select e.* into v_pase
    from entregas_pase e
    join pases    pa on pa.id = e.pase_id
    join personas p  on p.id  = pa.persona_id
   where upper(p.codigo_corto) = v_codigo
     and e.fecha = current_date
     for update of e;

  if found then
    if not v_con_palomita
       and not (v_pase.usuario_id = v_usuario and v_pase.entregada_en > now() - interval '1 minute') then
      raise exception 'FUERA_DE_PLAZO';
    end if;

    insert into anulaciones_entrega (pase_id, fecha, entregada_en, anulada_por, motivo)
    values (v_pase.pase_id, v_pase.fecha, v_pase.entregada_en, v_usuario, v_motivo);

    delete from entregas_pase where id = v_pase.id;

    return 'ANULADA';
  end if;

  raise exception 'ENTREGA_NO_EXISTE';
end;
$$;

revoke execute on function anular_entrega(text, text) from public, anon;
grant  execute on function anular_entrega(text, text) to authenticated;


-- ============================================================
--  34. VER EL QR DESDE EL PANEL
-- ============================================================
--  Para las pruebas, y para quien perdio el suyo y esta en la fila: el
--  administrador ve el QR de una cita en la ficha de la persona (Ver). Sale borroso y
--  se ve al tocarlo.
--
--  El QR vale una caja. Por eso:
--    * Solo el administrador. Ninguna palomita se lo abre a un voluntario:
--      con el QR de otro en la pantalla, cualquiera se lleva su caja.
--    * La lista del dia (citas_del_dia) sigue sin traer tokens: el token
--      se pide de uno en uno, al tocar, y no antes.
--    * Queda quien lo vio y cuando (qr_vistos).

create table if not exists qr_vistos (
  id         uuid primary key default gen_random_uuid(),
  cita_id    uuid not null references citas(id) on delete cascade,
  visto_por  uuid not null,
  visto_en   timestamptz not null default now()
);

alter table qr_vistos enable row level security;

create index if not exists idx_qr_vistos_cita on qr_vistos (cita_id);

--  La misma cita que cancelar_cita_panel(): codigo, fecha y hora. Las
--  canceladas no: su QR ya no sirve.
create or replace function qr_de_cita(p_codigo text, p_fecha date, p_hora time)
returns table (
  token        text,
  codigo_corto text,
  nombre       text,
  estado       text
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_cita    citas;
  v_persona personas;
begin
  perform exigir_rol(array['admin']);

  select c.* into v_cita
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
     and b.fecha = p_fecha
     and b.hora  = p_hora
     and c.estado <> 'cancelada'
   order by c.creada_en desc
   limit 1;

  if not found then
    raise exception 'CITA_NO_EXISTE';
  end if;

  select * into v_persona from personas where id = v_cita.persona_id;

  insert into qr_vistos (cita_id, visto_por) values (v_cita.id, auth.uid());

  return query select v_cita.token_qr, v_persona.codigo_corto, v_persona.nombre, v_cita.estado;
end;
$$;

revoke execute on function qr_de_cita(text, date, time) from public, anon;
grant  execute on function qr_de_cita(text, date, time) to authenticated;


-- ============================================================
--  35. ENTREGAS: MARCARLAS A MANO
-- ============================================================
--  El 24 de septiembre de 2026 los voluntarios escaneaban y no tocaban
--  "Registrar entrega": dos o tres horas de cajas entregadas que el sistema
--  no conto. Desde entonces escanear entrega de una vez (la pantalla), y
--  aqui el administrador marca las que se entregaron sin quedar
--  registradas.
--
--  Queda quien la marco, cuando y por que (entregas_marcadas). La fecha de
--  entrega es la de su cita: reporte_por_dias cuenta por usado_en, y la caja
--  se dio ese dia, no el dia en que se marco.

create table if not exists entregas_marcadas (
  id          uuid primary key default gen_random_uuid(),
  cita_id     uuid not null references citas(id) on delete cascade,
  marcada_por uuid not null,
  marcada_en  timestamptz not null default now(),
  motivo      text
);

alter table entregas_marcadas enable row level security;
revoke all on entregas_marcadas from anon, authenticated;

create index if not exists idx_entregas_marcadas_cita on entregas_marcadas (cita_id);

--  Solo el administrador: cuenta una caja en el reporte al banco de
--  alimentos sin que nadie haya escaneado. Ninguna palomita lo abre.
create or replace function marcar_entregada_panel(
  p_codigo text,
  p_fecha  date,
  p_hora   time,
  p_motivo text default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario uuid := auth.uid();
  v_cita    citas;
  v_bloque  bloques;
begin
  perform exigir_rol(array['admin']);

  if p_fecha > current_date then
    raise exception 'FECHA_FUTURA';
  end if;

  --  El mismo candado que registrar_entrega(): si justo la estan
  --  escaneando, una espera a la otra y ya la ve entregada. Una sola caja.
  select c.* into v_cita
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
     and b.fecha = p_fecha
     and b.hora  = p_hora
     and c.estado <> 'cancelada'
   order by c.creada_en desc
   limit 1
     for update of c;

  if not found then
    raise exception 'CITA_NO_EXISTE';
  end if;

  if v_cita.estado = 'entregada' then
    raise exception 'CITA_YA_ENTREGADA';
  end if;

  select * into v_bloque from bloques where id = v_cita.bloque_id;

  --  La hora exacta no se sabe: va la de su cita (o ahora, si su hora
  --  todavia no llega). entregas_marcadas dice que fue a mano.
  update citas
     set estado   = 'entregada',
         usado_en = least(now(), (v_bloque.fecha + v_bloque.hora) at time zone 'America/Los_Angeles')
   where id = v_cita.id;

  insert into entregas_marcadas (cita_id, marcada_por, motivo)
  values (v_cita.id, v_usuario, nullif(regexp_replace(trim(coalesce(p_motivo, '')), '\s+', ' ', 'g'), ''));

  return 'MARCADA';
end;
$$;

revoke execute on function marcar_entregada_panel(text, date, time, text) from public, anon;
grant  execute on function marcar_entregada_panel(text, date, time, text) to authenticated;


-- ============================================================
--  36. INCIDENCIAS DEL DIA: RETRASO, MOVER O CANCELAR LA ENTREGA
-- ============================================================
--  El camion llega tarde, llueve, cae en dia festivo. Tres salidas, desde
--  Horarios y solo del administrador (decision del 25 de septiembre de 2026,
--  pendiente del visto bueno del pastor):
--
--    * retraso: nadie se mueve. Se avisa cuantos minutos y cada quien ve su
--      hora nueva, en el mismo orden de siempre. El QR se revisa por FECHA,
--      no por hora: un retraso no rompe nada.
--    * movida: todas las citas pasan a otra fecha con su mismo QR, su codigo
--      y su hora. La fecha original se cierra.
--    * cancelada: las citas se cancelan con el motivo y el lugar queda
--      libre para sacar otra. No cuentan como "no asistio".
--
--  No se recorren las demas fechas: moveria a gente que no tenia problema.
--  Queda quien lo decidio, cuando y a cuantas personas toco (incidencias).

create table if not exists incidencias (
  id           uuid primary key default gen_random_uuid(),
  fecha        date not null,
  tipo         text not null check (tipo in ('retraso', 'movida', 'cancelada')),
  minutos      int,
  fecha_nueva  date,
  mensaje      text,
  afectadas    int not null default 0,
  creada_por   uuid not null,
  creada_en    timestamptz not null default now(),
  retirada_en  timestamptz,
  retirada_por uuid
);

alter table incidencias enable row level security;
revoke all on incidencias from anon, authenticated;

create index if not exists idx_incidencias_fecha       on incidencias (fecha);
create index if not exists idx_incidencias_fecha_nueva on incidencias (fecha_nueva);

--  Las citas movidas por una incidencia quedan en su historial como tales
--  (y no gastan el cambio de horario que le toca a la persona).
alter table movimientos_cita drop constraint if exists movimientos_cita_origen_check;
alter table movimientos_cita add constraint movimientos_cita_origen_check
  check (origen in ('publico', 'panel', 'incidencia'));

--  Una fecha que ya se movio o se cancelo no se vuelve a tocar por aqui.
create or replace function dia_ya_resuelto(p_fecha date)
returns boolean
language sql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
  select exists (
    select 1 from incidencias i
     where i.fecha = p_fecha and i.tipo in ('movida', 'cancelada') and i.retirada_en is null
  );
$$;

revoke execute on function dia_ya_resuelto(date) from public, anon, authenticated;


--  Retraso: cuantos minutos. El aviso nuevo reemplaza al anterior; con 0,
--  solo se quita.
create or replace function anunciar_retraso(p_fecha date, p_minutos int, p_mensaje text default null)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario uuid := auth.uid();
  v_n       int;
begin
  perform exigir_rol(array['admin']);

  if p_fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  if not exists (select 1 from dias_entrega d where d.fecha = p_fecha) then
    raise exception 'DIA_NO_EXISTE';
  end if;

  if dia_ya_resuelto(p_fecha) then
    raise exception 'DIA_YA_RESUELTO';
  end if;

  if p_minutos is null or p_minutos < 0 or p_minutos > 480 then
    raise exception 'MINUTOS_INVALIDOS';
  end if;

  update incidencias
     set retirada_en  = now(),
         retirada_por = v_usuario
   where fecha = p_fecha and tipo = 'retraso' and retirada_en is null;

  if p_minutos = 0 then
    return 'RETIRADO';
  end if;

  select count(*)::int into v_n
    from citas c
    join bloques b on b.id = c.bloque_id
   where b.fecha = p_fecha and c.estado in ('reservada', 'llego');

  insert into incidencias (fecha, tipo, minutos, mensaje, afectadas, creada_por)
  values (p_fecha, 'retraso', p_minutos, nullif(regexp_replace(trim(coalesce(p_mensaje, '')), '\s+', ' ', 'g'), ''), v_n, v_usuario);

  return 'AVISADO';
end;
$$;

revoke execute on function anunciar_retraso(date, int, text) from public, anon;
grant  execute on function anunciar_retraso(date, int, text) to authenticated;


--  Mover la entrega completa a otra fecha. Cada cita conserva su QR, su
--  codigo y su hora. La fecha nueva no debe tener entrega: juntar dos dias
--  en uno pasaria del cupo. Si alguien ya tiene su cita de esa semana (la
--  regla de una por semana), esa se queda y se cuenta en sin_mover.
create or replace function mover_entrega(p_fecha date, p_fecha_nueva date, p_mensaje text default null)
returns table (
  movidas   int,
  sin_mover int
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario   uuid := auth.uid();
  v_dia       dias_entrega;
  v_bloque    bloques;
  v_nuevo     uuid;
  v_cita      citas;
  v_movidas   int := 0;
  v_sin_mover int := 0;
begin
  perform exigir_rol(array['admin']);

  if p_fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  if p_fecha_nueva is null or p_fecha_nueva <= current_date or p_fecha_nueva = p_fecha then
    raise exception 'FECHA_NUEVA_INVALIDA';
  end if;

  select * into v_dia from dias_entrega d where d.fecha = p_fecha for update;
  if not found then
    raise exception 'DIA_NO_EXISTE';
  end if;

  if dia_ya_resuelto(p_fecha) then
    raise exception 'DIA_YA_RESUELTO';
  end if;

  if exists (select 1 from dias_entrega d where d.fecha = p_fecha_nueva) then
    raise exception 'FECHA_YA_TIENE_ENTREGA';
  end if;

  --  Mismo candado que reservar_cita(): quien estuviera reservando en este
  --  momento espera, y al seguir encuentra el horario cerrado.
  perform 1 from bloques b where b.fecha = p_fecha for update;

  --  La fecha nueva abre como la original, con el mismo codigo de
  --  suscriptores (el que ya se publico en Facebook sigue sirviendo). La
  --  fila a pie abre a la misma hora, pero del dia nuevo (seccion 38); cada
  --  quien toma alla su turno en el mismo orden.
  insert into dias_entrega (fecha, abre_en, abre_anticipado_en, codigo_anticipado, a_pie_abre_en)
  values (p_fecha_nueva, v_dia.abre_en, v_dia.abre_anticipado_en, v_dia.codigo_anticipado,
          v_dia.a_pie_abre_en + (p_fecha_nueva - p_fecha) * interval '1 day');

  for v_bloque in
    select * from bloques b where b.fecha = p_fecha order by b.hora, b.fila
  loop
    insert into bloques (fecha, hora, capacidad, fila, cerrado)
    values (p_fecha_nueva, v_bloque.hora, v_bloque.capacidad, v_bloque.fila, v_bloque.cerrado)
    returning id into v_nuevo;

    for v_cita in
      select * from citas c
       where c.bloque_id = v_bloque.id and c.estado in ('reservada', 'llego')
       order by c.creada_en
         for update
    loop
      begin
        update citas
           set bloque_id = v_nuevo,
               semana    = date_trunc('week', p_fecha_nueva)::date
         where id = v_cita.id;

        insert into movimientos_cita (cita_id, de_bloque_id, a_bloque_id, origen, usuario_id)
        values (v_cita.id, v_bloque.id, v_nuevo, 'incidencia', v_usuario);

        --  Su aviso por correo, si tiene (seccion 54).
        insert into correos (cita_id, tipo)
        select v_cita.id, 'entrega_movida'
          from personas p
         where p.id = v_cita.persona_id and nullif(trim(p.email), '') is not null
        on conflict (cita_id, tipo) do nothing;

        v_movidas := v_movidas + 1;
      exception when unique_violation then
        --  Ya tiene su cita de esa semana: se queda y se avisa aparte.
        v_sin_mover := v_sin_mover + 1;
      end;
    end loop;
  end loop;

  update bloques set cerrado = true where fecha = p_fecha;
  update dias_entrega set cerrado = true, actualizado_en = now() where fecha = p_fecha;

  --  El retraso que hubiera ya no aplica.
  update incidencias
     set retirada_en  = now(),
         retirada_por = v_usuario
   where fecha = p_fecha and tipo = 'retraso' and retirada_en is null;

  insert into incidencias (fecha, tipo, fecha_nueva, mensaje, afectadas, creada_por)
  values (p_fecha, 'movida', p_fecha_nueva, nullif(regexp_replace(trim(coalesce(p_mensaje, '')), '\s+', ' ', 'g'), ''), v_movidas, v_usuario);

  return query select v_movidas, v_sin_mover;
end;
$$;

revoke execute on function mover_entrega(date, date, text) from public, anon;
grant  execute on function mover_entrega(date, date, text) to authenticated;


--  Cancelar la entrega: las citas pendientes se cancelan con el motivo y el
--  lugar queda libre. Devuelve cuantas se cancelaron.
create or replace function cancelar_entrega(p_fecha date, p_mensaje text default null)
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario uuid := auth.uid();
  v_motivo  text := nullif(regexp_replace(trim(coalesce(p_mensaje, '')), '\s+', ' ', 'g'), '');
  v_n       int;
begin
  perform exigir_rol(array['admin']);

  if p_fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  perform 1 from dias_entrega d where d.fecha = p_fecha for update;
  if not found then
    raise exception 'DIA_NO_EXISTE';
  end if;

  if dia_ya_resuelto(p_fecha) then
    raise exception 'DIA_YA_RESUELTO';
  end if;

  --  Mismo candado que reservar_cita(), y el dia se cierra antes de soltarlo.
  perform 1 from bloques b where b.fecha = p_fecha for update;
  update bloques set cerrado = true where fecha = p_fecha;
  update dias_entrega set cerrado = true, actualizado_en = now() where fecha = p_fecha;

  --  Cada cita cancelada con correo deja anotado su aviso (seccion 54).
  with canceladas as (
    update citas c
       set estado             = 'cancelada',
           cancelada_en       = now(),
           cancelada_por      = v_usuario,
           motivo_cancelacion = coalesce(v_motivo, 'Se cancelo la entrega de este dia')
      from bloques b
     where b.id = c.bloque_id
       and b.fecha = p_fecha
       and c.estado in ('reservada', 'llego')
    returning c.id, c.persona_id
  ), avisos as (
    insert into correos (cita_id, tipo)
    select ca.id, 'entrega_cancelada'
      from canceladas ca
      join personas p on p.id = ca.persona_id
     where nullif(trim(p.email), '') is not null
    on conflict (cita_id, tipo) do nothing
  )
  select count(*)::int into v_n from canceladas;

  update incidencias
     set retirada_en  = now(),
         retirada_por = v_usuario
   where fecha = p_fecha and tipo = 'retraso' and retirada_en is null;

  insert into incidencias (fecha, tipo, mensaje, afectadas, creada_por)
  values (p_fecha, 'cancelada', v_motivo, v_n, v_usuario);

  return v_n;
end;
$$;

revoke execute on function cancelar_entrega(date, text) from public, anon;
grant  execute on function cancelar_entrega(date, text) to authenticated;


--  Para el aviso de la portada y el calendario: lo vigente de hoy en
--  adelante. Publico: no trae nombres ni nada de nadie.
create or replace function incidencias_publicas()
returns table (
  fecha       date,
  tipo        text,
  minutos     int,
  fecha_nueva date,
  mensaje     text
)
language sql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select i.fecha, i.tipo, i.minutos, i.fecha_nueva, i.mensaje
    from incidencias i
   where i.retirada_en is null
     and (i.fecha >= current_date or (i.tipo = 'movida' and i.fecha_nueva >= current_date))
   order by i.fecha, i.creada_en;
$$;

revoke execute on function incidencias_publicas() from public;
grant  execute on function incidencias_publicas() to anon, authenticated;


--  Lo que le toca a UNA cita, para su pagina (/confirmacion/:token): el
--  retraso de su dia, si su dia se cancelo, o de que fecha se movio.
create or replace function incidencia_de_cita(p_token text)
returns table (
  tipo        text,
  minutos     int,
  fecha       date,
  fecha_nueva date,
  mensaje     text
)
language sql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  with suya as (
    select c.id, c.estado, b.fecha
      from citas c
      join bloques b on b.id = c.bloque_id
     where c.token_qr = p_token
  )
  select i.tipo, i.minutos, i.fecha, i.fecha_nueva, i.mensaje
    from suya, incidencias i
   where i.fecha = suya.fecha
     and i.retirada_en is null
     and (i.tipo = 'retraso' or (i.tipo = 'cancelada' and suya.estado = 'cancelada'))
  union all
  select i.tipo, i.minutos, i.fecha, i.fecha_nueva, i.mensaje
    from suya
    join movimientos_cita m on m.cita_id = suya.id and m.origen = 'incidencia'
    join bloques bo         on bo.id = m.de_bloque_id
    join incidencias i      on i.tipo = 'movida' and i.fecha = bo.fecha and i.retirada_en is null;
$$;

revoke execute on function incidencia_de_cita(text) from public;
grant  execute on function incidencia_de_cita(text) to anon, authenticated;


--  El historial de una fecha (lo que se hizo con ella, o lo que llego a
--  ella movido de otra). Solo admin.
create or replace function incidencias_de_fecha(p_fecha date)
returns table (
  tipo        text,
  minutos     int,
  fecha       date,
  fecha_nueva date,
  mensaje     text,
  afectadas   int,
  creada_por  text,
  creada_en   timestamptz,
  retirada    boolean
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin']);

  return query
  select i.tipo, i.minutos, i.fecha, i.fecha_nueva, i.mensaje, i.afectadas,
         u.email::text, i.creada_en, i.retirada_en is not null
    from incidencias i
    left join auth.users u on u.id = i.creada_por
   where i.fecha = p_fecha or i.fecha_nueva = p_fecha
   order by i.creada_en desc;
end;
$$;

revoke execute on function incidencias_de_fecha(date) from public, anon;
grant  execute on function incidencias_de_fecha(date) to authenticated;


--  A quien avisar por una incidencia de esa fecha: las pendientes de ese
--  dia, las que se cancelaron por la incidencia y las que se movieron de
--  ahi. Con su telefono y su token (para mandarle el enlace a SU QR). Solo
--  admin.
create or replace function personas_a_avisar(p_fecha date)
returns table (
  nombre       text,
  telefono     text,
  codigo_corto text,
  fecha        date,
  hora         time,
  estado       text,
  token_qr     text
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_cancelada timestamptz;
begin
  perform exigir_rol(array['admin']);

  select min(i.creada_en) into v_cancelada
    from incidencias i
   where i.fecha = p_fecha and i.tipo = 'cancelada' and i.retirada_en is null;

  return query
  select p.nombre, p.telefono, p.codigo_corto, b.fecha, b.hora, c.estado, c.token_qr
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
   where (b.fecha = p_fecha
          and (c.estado in ('reservada', 'llego')
               or (c.estado = 'cancelada' and v_cancelada is not null and c.cancelada_en >= v_cancelada)))
      or exists (
           select 1
             from movimientos_cita m
             join bloques bo on bo.id = m.de_bloque_id
            where m.cita_id = c.id and m.origen = 'incidencia' and bo.fecha = p_fecha)
   order by b.hora, p.nombre;
end;
$$;

revoke execute on function personas_a_avisar(date) from public, anon;
grant  execute on function personas_a_avisar(date) to authenticated;


-- ============================================================
--  37. LA GUIA DEL PANEL: QUIEN YA LA VIO
-- ============================================================
--  La primera vez que alguien del equipo entra al panel se le abre una guia
--  paso a paso (src/componentes/guia/). Se guarda por CUENTA y no solo en
--  el telefono: el dia de la entrega un mismo telefono o tableta pasa de mano
--  en mano, y el voluntario que llega segundo tambien la necesita.
--
--  version: cuando cambia algo en como se trabaja (como el 24 de septiembre
--  de 2026, cuando escanear paso a entregar de una vez), la guia sube de
--  version y a quien ya la vio se le ensenan solo las novedades.

create table if not exists guias_vistas (
  usuario_id uuid        not null,
  guia       text        not null check (guia in ('admin', 'voluntario')),
  version    int         not null check (version between 1 and 1000),
  vista_en   timestamptz not null default now(),
  primary key (usuario_id, guia)
);

alter table guias_vistas enable row level security;
revoke all on guias_vistas from anon, authenticated;

--  Las guias que ya vio quien pregunta. Nadie ve las de otros.
create or replace function mis_guias_vistas()
returns table (
  guia     text,
  version  int,
  vista_en timestamptz
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  perform exigir_rol(array['admin', 'voluntario']);

  return query
  select g.guia, g.version, g.vista_en
    from guias_vistas g
   where g.usuario_id = auth.uid();
end;
$$;

revoke execute on function mis_guias_vistas() from public, anon;
grant  execute on function mis_guias_vistas() to authenticated;

--  Ya la vio (o la salto). Nunca baja de version: un telefono con la app
--  vieja no le vuelve a ensenar lo que ya vio. Devuelve la version guardada.
create or replace function marcar_guia_vista(p_guia text, p_version int)
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_version int;
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if p_guia is null or p_guia not in ('admin', 'voluntario') then
    raise exception 'GUIA_INVALIDA';
  end if;

  if p_version is null or p_version < 1 or p_version > 1000 then
    raise exception 'VERSION_INVALIDA';
  end if;

  insert into guias_vistas as g (usuario_id, guia, version)
  values (auth.uid(), p_guia, p_version)
  on conflict (usuario_id, guia) do update
     set version  = greatest(g.version, excluded.version),
         vista_en = now()
  returning g.version into v_version;

  return v_version;
end;
$$;

revoke execute on function marcar_guia_vista(text, int) from public, anon;
grant  execute on function marcar_guia_vista(text, int) to authenticated;


-- ============================================================
--  38. LA FILA A PIE POR TURNOS
-- ============================================================
--  Decidido el 27 de septiembre de 2026. La fila a pie no va por horarios
--  de 15 minutos: es una fila con turnos numerados, como en Costco. Un
--  cartel con el QR de la pagina lleva al registro de siempre (los mismos
--  datos que en carro); al terminar, la persona recibe su QR y su turno.
--
--    * Un solo horario a pie por dia: su hora es cuando se empieza a
--      entregar y su cupo es el de todo el dia. "Sin limite" guarda
--      cupo_sin_limite(), un numero, para que reservar_cita() cuente igual.
--    * El registro a pie abre a su propia hora (dias_entrega.a_pie_abre_en),
--      por lo general una hora antes de empezar. Sin esa hora, la fila a pie
--      esta cerrada (A_PIE_CERRADO).
--    * El turno lo pone un disparador al guardar la cita. Lo ordena el
--      mismo candado de reservar_cita() sobre la fila del bloque: cincuenta
--      registros al mismo tiempo reciben los turnos 1 a 50, sin repetir ni
--      saltarse ninguno. reservar_cita() NO se toca.
--    * El turno que va es el menor que sigue esperando. La voluntaria puede
--      marcar "no se presento" (turno_saltado_en): la fila avanza, y si la
--      persona llega despues, su QR sigue sirviendo.
--    * Cada quien del equipo elige cada dia en que fila esta (fila_hoy,
--      seccion 32). Eso manda sobre la fila que le asignaron en Equipo.
--    * Una caja por QR, igual que en carro, y una cita por semana entre las
--      dos filas.

alter table citas        add column if not exists turno            int;
alter table citas        add column if not exists turno_saltado_en timestamptz;
alter table dias_entrega add column if not exists a_pie_abre_en    timestamptz;

--  El cupo que se guarda cuando el administrador elige "sin limite". Las
--  pantallas y los reportes lo reconocen y no lo suman.
create or replace function cupo_sin_limite()
returns int
language sql
immutable
as $$
  select 10000;
$$;

--  Un solo horario a pie por dia: la fila del dia.
create unique index if not exists una_fila_a_pie_por_dia on bloques (fecha) where fila = 'a_pie';

--  Las citas a pie que ya existieran reciben su turno en el orden en que se
--  registraron. Solo en filas que todavia no tienen ninguno: se puede repetir.
update citas c
   set turno = x.n
  from (select c2.id,
               row_number() over (partition by c2.bloque_id order by c2.creada_en, c2.id) as n
          from citas c2
          join bloques b on b.id = c2.bloque_id
         where b.fila = 'a_pie'
           and not exists (select 1 from citas c3 where c3.bloque_id = c2.bloque_id and c3.turno is not null)) x
 where x.id = c.id;

--  Nunca dos personas con el mismo turno en la misma fila. Es la red por
--  debajo del candado.
create unique index if not exists un_turno_por_fila on citas (bloque_id, turno) where turno is not null;

--  Da el turno que sigue. Tambien al moverse la cita a otra fila a pie
--  (cuando se mueve la entrega de un dia completo): alla toma el turno que
--  sigue, en el mismo orden en que llegaron.
--
--  El candado sobre la fila del bloque es el mismo de reservar_cita(), que
--  ya lo tiene tomado cuando esto corre: quien reserve al mismo tiempo
--  espera, y al seguir ya ve el turno que se acaba de dar.
create or replace function dar_turno()
returns trigger
language plpgsql
set search_path = public, extensions, pg_temp
as $$
declare
  v_fila text;
begin
  if tg_op = 'UPDATE' and new.bloque_id is not distinct from old.bloque_id then
    return new;
  end if;

  select b.fila into v_fila from bloques b where b.id = new.bloque_id for update;

  if v_fila = 'a_pie' then
    select coalesce(max(c.turno), 0) + 1 into new.turno
      from citas c
     where c.bloque_id = new.bloque_id;
  else
    new.turno := null;
  end if;

  new.turno_saltado_en := null;
  return new;
end;
$$;

revoke execute on function dar_turno() from public, anon, authenticated;

drop trigger if exists citas_dar_turno on citas;
create trigger citas_dar_turno
  before insert or update of bloque_id on citas
  for each row execute function dar_turno();

--  Ya no hay interruptor general: cada dia se arma su fila a pie.
drop function if exists a_pie_abierto();
delete from configuracion where clave = 'a_pie_abierto';


--  ---------- Horarios: armar la fila a pie de un dia ----------

--  Crea o cambia la fila a pie de un dia: a que hora se empieza a entregar,
--  el cupo del dia (nulo = sin limite) y a que hora abre el registro (nulo =
--  una hora antes de empezar). Horas LOCALES de San Diego, como las demas
--  funciones de Horarios. Solo admin. Devuelve el horario a pie.
--
--  Si ya tiene turnos dados, se pueden cambiar la hora y el cupo; bajar el
--  cupo no le quita el lugar a nadie, solo ya no entran mas.
create or replace function guardar_fila_a_pie(
  p_fecha   date,
  p_hora    time,
  p_cupo    int       default null,
  p_abre_en timestamp default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_dia    dias_entrega;
  v_bloque bloques;
  v_cupo   int := coalesce(p_cupo, cupo_sin_limite());
  v_inicio timestamptz;
  v_abre   timestamptz;
begin
  perform exigir_rol(array['admin']);

  if p_fecha is null or p_fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  select * into v_dia from dias_entrega d where d.fecha = p_fecha for update;
  if not found then
    raise exception 'DIA_NO_EXISTE';
  end if;

  if v_dia.cerrado then
    raise exception 'DIA_CERRADO';
  end if;

  if p_hora is null then
    raise exception 'HORARIO_INVALIDO';
  end if;

  if v_cupo < 1 or v_cupo > cupo_sin_limite() then
    raise exception 'CAPACIDAD_INVALIDA';
  end if;

  v_inicio := (p_fecha + p_hora) at time zone 'America/Los_Angeles';
  v_abre   := coalesce(p_abre_en at time zone 'America/Los_Angeles', v_inicio - interval '1 hour');

  --  La gente tiene que poder sacar su turno antes de que la llamen.
  if v_abre > v_inicio then
    raise exception 'APERTURA_DESPUES_DE_INICIO';
  end if;

  --  El mismo candado que reservar_cita(): quien este sacando turno en este
  --  momento espera, y al seguir ya ve el cupo nuevo.
  select * into v_bloque from bloques b where b.fecha = p_fecha and b.fila = 'a_pie' for update;

  if found then
    update bloques set hora = p_hora, capacidad = v_cupo where id = v_bloque.id;
  else
    insert into bloques (fecha, hora, capacidad, fila)
    values (p_fecha, p_hora, v_cupo, 'a_pie')
    returning * into v_bloque;
  end if;

  update dias_entrega
     set a_pie_abre_en  = v_abre,
         actualizado_en = now()
   where fecha = p_fecha;

  return v_bloque.id;
end;
$$;

revoke execute on function guardar_fila_a_pie(date, time, int, timestamp) from public, anon;
grant  execute on function guardar_fila_a_pie(date, time, int, timestamp) to authenticated;


--  Una fecha de entrega SOLO a pie, desde "Nueva fecha" en Horarios: el dia
--  sin horarios de carro y con su fila a pie ya armada. (Si lleva las dos
--  filas, se crea con crear_dia_entrega() y luego guardar_fila_a_pie().)
--
--  Todo o nada: si la fila a pie no se puede armar (los turnos abren
--  despues de empezar, cupo de cero), el dia tampoco se crea. Sin horarios
--  de carro, lo unico que abre ese dia son los turnos: el dia abre con ellos.
create or replace function crear_dia_a_pie(
  p_fecha   date,
  p_hora    time,
  p_cupo    int       default null,
  p_abre_en timestamp default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin']);

  if p_fecha is null or p_fecha < current_date then
    raise exception 'FECHA_PASADA';
  end if;

  if p_hora is null then
    raise exception 'HORARIO_INVALIDO';
  end if;

  if exists (select 1 from dias_entrega d where d.fecha = p_fecha) then
    raise exception 'DIA_YA_EXISTE';
  end if;

  insert into dias_entrega (fecha, abre_en, codigo_anticipado)
  values (p_fecha,
          coalesce(p_abre_en at time zone 'America/Los_Angeles',
                   (p_fecha + p_hora) at time zone 'America/Los_Angeles' - interval '1 hour'),
          generar_codigo_anticipado());

  return guardar_fila_a_pie(p_fecha, p_hora, p_cupo, p_abre_en);

exception
  --  Dos administradores creando la misma fecha al mismo tiempo.
  when unique_violation then
    raise exception 'DIA_YA_EXISTE';
end;
$$;

revoke execute on function crear_dia_a_pie(date, time, int, timestamp) from public, anon;
grant  execute on function crear_dia_a_pie(date, time, int, timestamp) to authenticated;


--  Quita la fila a pie de un dia, si todavia nadie saco turno. Con turnos
--  dados no se borra: se cierra el registro (actualizar_bloque) y los que
--  ya tienen turno lo conservan.
create or replace function quitar_fila_a_pie(p_fecha date)
returns void
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_bloque bloques;
begin
  perform exigir_rol(array['admin']);

  perform 1 from dias_entrega d where d.fecha = p_fecha for update;
  if not found then
    raise exception 'DIA_NO_EXISTE';
  end if;

  select * into v_bloque from bloques b where b.fecha = p_fecha and b.fila = 'a_pie' for update;
  if not found then
    raise exception 'FILA_A_PIE_NO_EXISTE';
  end if;

  if exists (select 1 from citas c where c.bloque_id = v_bloque.id) then
    raise exception 'BLOQUE_CON_CITAS';
  end if;

  delete from bloques where id = v_bloque.id;

  update dias_entrega
     set a_pie_abre_en  = null,
         actualizado_en = now()
   where fecha = p_fecha;
end;
$$;

revoke execute on function quitar_fila_a_pie(date) from public, anon;
grant  execute on function quitar_fila_a_pie(date) to authenticated;


--  ---------- La persona: su turno en vivo ----------

--  Alimenta /confirmacion/:token en la fila a pie: su turno, el que va y
--  cuantos tiene antes. La pagina lo vuelve a pedir cada pocos segundos.
--  Solo numeros: nada de quien esta antes o despues. Sin filas si la cita
--  no existe o no es de la fila a pie.
--  Le crecio "cerrada" (seccion 43): la fila de ese dia ya termino. Y
--  "anulado" (seccion 46): la voluntaria anulo su turno. Y "repetido" y
--  "se_queda" (seccion 53): se cancelo porque ya tenia otro, y cual. Y
--  "empezada" y "segundos_por_turno" (seccion 57): antes de empezar a
--  entregar no va ningun turno (salia "va el 1" y al del 1 le sonaba "es
--  tu turno"), y cada cuantos segundos sale una caja, para la espera
--  aproximada.
drop function if exists turno_de_cita(text);

create or replace function turno_de_cita(p_token text)
returns table (
  turno     int,
  estado    text,
  saltado   boolean,
  actual    int,
  antes     int,
  atendidos int,
  en_espera int,
  fecha     date,
  hora      time,
  --  La fila se termino (o el dia se cancelo): "la fila de hoy ya
  --  termino". Cerrar los turnos NO cuenta: quien ya tiene turno lo
  --  conserva.
  cerrada   boolean,
  --  La voluntaria anulo su turno (seccion 46): llego tarde. Su pagina le
  --  dice que saque uno nuevo.
  anulado   boolean,
  --  Seccion 53: se cancelo porque ya tenia otro turno (y cual, si se sabe).
  repetido  boolean,
  se_queda  int,
  --  Seccion 57: ya empezo la entrega, y cada cuantos segundos sale una
  --  caja (nulo mientras van menos de 5).
  empezada           boolean,
  segundos_por_turno int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_cita   citas;
  v_bloque bloques;
  v_empezo timestamptz;
begin
  select * into v_cita from citas c where c.token_qr = p_token;
  if not found or v_cita.turno is null then
    return;
  end if;

  select * into v_bloque from bloques b where b.id = v_cita.bloque_id;
  v_empezo := fila_empezo_en(v_bloque.id);

  return query
  with esperando as (
    select c.turno
      from citas c
     where c.bloque_id = v_bloque.id
       and c.estado in ('reservada', 'llego')
       and c.turno_saltado_en is null
  )
  select v_cita.turno,
         v_cita.estado,
         v_cita.turno_saltado_en is not null,
         --  Antes de empezar a entregar no va nadie (seccion 57).
         case when v_empezo is not null then (select min(e.turno) from esperando e) end::int,
         (select count(*) from esperando e where e.turno < v_cita.turno)::int,
         (select count(*) from citas c where c.bloque_id = v_bloque.id and c.estado = 'entregada')::int,
         (select count(*) from esperando e)::int,
         v_bloque.fecha,
         v_bloque.hora,
         v_bloque.terminada_en is not null
           or exists (select 1 from dias_entrega d where d.fecha = v_bloque.fecha and d.cerrado),
         v_cita.turno_anulado_en is not null,
         v_cita.turno_repetido_en is not null,
         v_cita.turno_se_queda,
         v_empezo is not null,
         ritmo_de_la_fila(v_bloque.id);
end;
$$;

revoke execute on function turno_de_cita(text) from public;
grant  execute on function turno_de_cita(text) to anon, authenticated;


--  ---------- La voluntaria: la fila en vivo ----------

--  Lo que ve en su telefono quien llama los turnos: el que va (con nombre y
--  codigo, para gritarlo y cotejar), los que siguen, los que no se
--  presentaron y las cuentas del dia. La pantalla lo vuelve a pedir cada
--  pocos segundos. Null si ese dia no hay fila a pie.
--
--  Un voluntario solo ve la de hoy y solo si esta en la fila a pie: son
--  nombres de personas, y solo los necesita quien las llama.
--
--  Seccion 57: si ya empezo la entrega (a que hora, y si fue con el boton)
--  y cada cuantos segundos sale una caja. "actual" sigue siendo a quien
--  llamar primero, aunque todavia no se empiece.
create or replace function fila_de_turnos(p_fecha date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_fecha  date := coalesce(p_fecha, current_date);
  v_rol    text;
  v_bloque bloques;
  v_abre   timestamptz;
  v_codigo text;
  v_hasta  time;
  v_json   jsonb;
  v_empezo timestamptz;
begin
  v_rol := exigir_rol(array['admin', 'voluntario']);

  if v_rol <> 'admin' then
    if v_fecha <> current_date then
      raise exception 'SOLO_HOY';
    end if;
    if not puede_escanear_fila('a_pie') then
      raise exception 'OTRA_FILA';
    end if;
  end if;

  select * into v_bloque from bloques b where b.fecha = v_fecha and b.fila = 'a_pie';
  if not found then
    return null;
  end if;
  v_empezo := fila_empezo_en(v_bloque.id);

  --  El codigo del dia solo mientras se pide; la hora, si hay codigo (seccion 47).
  select d.a_pie_abre_en, codigo_del_dia_vigente(d.fecha),
         case when d.a_pie_codigo is not null then d.a_pie_codigo_hasta end
    into v_abre, v_codigo, v_hasta
    from dias_entrega d where d.fecha = v_fecha;

  with turnos as (
    --  El codigo de un turno sin datos no se manda: es lo unico que prueba
    --  de quien es el turno (seccion 43). Se comprueba buscandolo.
    select c.turno, c.estado, c.turno_saltado_en, c.usado_en, p.nombre,
           case when p.anonima then null else p.codigo_corto end as codigo_corto
      from citas c
      join personas p on p.id = c.persona_id
     where c.bloque_id = v_bloque.id
       and c.estado <> 'cancelada'
  ),
  esperando as (
    select * from turnos t where t.estado in ('reservada', 'llego') and t.turno_saltado_en is null
  )
  select jsonb_build_object(
    'bloque_id',  v_bloque.id,
    'fecha',      v_bloque.fecha,
    'hora',       v_bloque.hora,
    'capacidad',  v_bloque.capacidad,
    'sin_limite', v_bloque.capacidad >= cupo_sin_limite(),
    'cerrado',    v_bloque.cerrado,
    'terminada',  v_bloque.terminada_en is not null,
    'abre_en',    v_abre at time zone 'America/Los_Angeles',
    --  El codigo del dia (seccion 43), si se pide: para decirlo en la entrada.
    'codigo_dia', v_codigo,
    --  Hasta que hora se pide (seccion 47). Con codigo_dia nulo: ya no se pide.
    'codigo_hasta', v_hasta,
    'actual',     (select jsonb_build_object('turno', e.turno, 'nombre', e.nombre, 'codigo_corto', e.codigo_corto)
                     from esperando e order by e.turno limit 1),
    'siguientes', coalesce((select jsonb_agg(jsonb_build_object('turno', s.turno, 'nombre', s.nombre,
                                                                'codigo_corto', s.codigo_corto) order by s.turno)
                              from (select * from esperando e order by e.turno offset 1 limit 5) s), '[]'::jsonb),
    'saltados',   coalesce((select jsonb_agg(jsonb_build_object('turno', t.turno, 'nombre', t.nombre,
                                                                'codigo_corto', t.codigo_corto,
                                                                'saltado_en', t.turno_saltado_en) order by t.turno)
                              from turnos t
                             where t.estado in ('reservada', 'llego') and t.turno_saltado_en is not null), '[]'::jsonb),
    'ultimo',     (select jsonb_build_object('turno', t.turno, 'nombre', t.nombre, 'codigo_corto', t.codigo_corto)
                     from turnos t where t.estado = 'entregada' order by t.usado_en desc nulls last, t.turno desc limit 1),
    'atendidos',  (select count(*) from turnos t where t.estado = 'entregada'),
    'en_espera',  (select count(*) from esperando),
    'total',      (select count(*) from turnos),
    --  Seccion 57.
    'empezada',           v_empezo is not null,
    'empezo_en',          to_char(v_empezo, 'HH24:MI:SS'),
    'empezada_a_mano',    v_bloque.empezada_en is not null,
    'segundos_por_turno', ritmo_de_la_fila(v_bloque.id)
  ) into v_json;

  return v_json;
end;
$$;

revoke execute on function fila_de_turnos(date) from public, anon;
grant  execute on function fila_de_turnos(date) to authenticated;


--  "No se presento": la fila pasa al siguiente. Desde el 9 de octubre de
--  2026 el turno no se pierde solo (seccion 44); desde el 15, si llega tarde
--  el escaner pregunta y la voluntaria lo entrega o lo anula (seccion 46). Con p_saltado = false regresa a la fila en su mismo turno, cuando
--  sea. Por NUMERO de turno y no "el que va": si dos voluntarias lo tocan
--  al mismo tiempo, se salta uno solo. Solo en la fila a pie de hoy.
create or replace function saltar_turno(p_turno int, p_saltado boolean default true)
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_id  uuid;
  v_rol text;
begin
  v_rol := exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('a_pie') then
    raise exception 'OTRA_FILA';
  end if;

  update citas c
     set turno_saltado_en = case when coalesce(p_saltado, true) then coalesce(c.turno_saltado_en, now()) end
    from bloques b
   where b.id = c.bloque_id
     and b.fecha = current_date
     and b.fila = 'a_pie'
     and c.turno = p_turno
     and c.estado in ('reservada', 'llego')
  returning c.id into v_id;

  if v_id is null then
    raise exception 'TURNO_NO_EXISTE';
  end if;

  return p_turno;
end;
$$;

revoke execute on function saltar_turno(int, boolean) from public, anon;
grant  execute on function saltar_turno(int, boolean) to authenticated;


--  ---------- El escaner: en que fila estoy hoy ----------

--  Cada quien elige al abrir el escaner. Cualquiera del equipo puede
--  cambiarse (la pantalla le pide confirmar); al dia siguiente se vuelve a
--  elegir. Manda sobre la fila asignada en Equipo (seccion 32).
create or replace function elegir_fila(p_fila text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if p_fila is null or p_fila not in ('carro', 'a_pie') then
    raise exception 'FILA_INVALIDA';
  end if;

  update personal
     set fila_hoy       = p_fila,
         fila_hoy_fecha = current_date
   where usuario_id = auth.uid() and activo;

  return p_fila;
end;
$$;

revoke execute on function elegir_fila(text) from public, anon;
grant  execute on function elegir_fila(text) to authenticated;


--  La fila que eligio hoy quien tiene la sesion. Null si todavia no elige.
create or replace function mi_fila_de_hoy()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select case when pe.fila_hoy_fecha = current_date then pe.fila_hoy end
    from personal pe
   where pe.usuario_id = auth.uid() and pe.activo;
$$;

revoke execute on function mi_fila_de_hoy() from public, anon;
grant  execute on function mi_fila_de_hoy() to authenticated;


-- ============================================================
--  39. ACOMPANANTES EN EL CARRO: UN LUGAR ES UN CARRO
-- ============================================================
--  Pedido del 28 de septiembre de 2026 (opcion A de las que se platicaron
--  el 24): el cupo de cada horario es de CARROS, no de personas. Quien
--  trae su carro aparta un lugar; quien viene en el carro de alguien que
--  ya tiene cita se registra como acompanante con el codigo CB de quien
--  maneja: tiene su propio QR y su propia caja (1 QR = 1 caja), pero no
--  ocupa otro lugar.
--
--  El tope: cuantos acompanantes caben en un carro (configuracion
--  acompanantes_por_carro, 3 de arranque). Sin tope, cualquiera se diria
--  acompanante y el cupo dejaria de existir: el bug del Google Form.
--
--  Lo cuidan reservar_cita() (con el mismo candado de siempre), la
--  disponibilidad y los conteos de Horarios. El acompanante va a la hora de
--  quien maneja: no cambia de horario por su cuenta, y si quien maneja
--  cambia el suyo, se mueven juntos.

alter table citas add column if not exists acompana_a uuid references citas (id) on delete set null;

create index if not exists idx_citas_acompana on citas (acompana_a) where acompana_a is not null;

insert into configuracion (clave, valor, nota) values
  ('acompanantes_por_carro', '3',
   'Cuantas personas pueden registrarse como acompanantes de un mismo carro, ' ||
   'ademas de quien maneja. Los acompanantes no ocupan lugar en el horario.')
on conflict (clave) do nothing;


-- ============================================================
--  40. PASES VIP
-- ============================================================
--  Pedido del pastor, 28 de septiembre de 2026: los suscriptores VIP de
--  Facebook no hacen fila, pasan directo. Su pase permanente (seccion 29)
--  se marca VIP: el QR sale dorado y al escanearlo la pantalla dice "VIP,
--  pasa directo". Todo lo demas es igual que cualquier pase: una caja por
--  dia de entrega, no aparta lugar, se renueva o se quita igual.
--
--  Es del pase y no de la cita porque cada registro publico crea un codigo
--  CB nuevo: marcar una cita se perderia la semana siguiente. Solo el
--  administrador lo pone o lo quita; queda quien y desde cuando.

alter table pases add column if not exists vip       boolean not null default false;
alter table pases add column if not exists vip_por   uuid;
alter table pases add column if not exists vip_desde timestamptz;

--  Hacer VIP (o quitarle lo VIP) el pase de alguien, por su codigo CB.
--  Devuelve como quedo.
create or replace function marcar_pase_vip(p_codigo text, p_vip boolean)
returns boolean
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_vip boolean := coalesce(p_vip, false);
  v_id  uuid;
begin
  perform exigir_rol(array['admin']);

  update pases pa
     set vip       = v_vip,
         vip_por   = case when v_vip then auth.uid() end,
         vip_desde = case when v_vip then coalesce(pa.vip_desde, now()) end
    from personas p
   where p.id = pa.persona_id
     and upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
  returning pa.id into v_id;

  if v_id is null then
    raise exception 'PASE_NO_EXISTE';
  end if;

  return v_vip;
end;
$$;

revoke execute on function marcar_pase_vip(text, boolean) from public, anon;
grant  execute on function marcar_pase_vip(text, boolean) to authenticated;


-- ============================================================
--  41. BUSCAR PERSONAS Y LOS DIAS DE ENTREGA
-- ============================================================
--  Pedido del 30 de septiembre de 2026. El pastor da nombres para hacerlos
--  VIP, y para encontrar su codigo CB habia que revisar dia por dia en
--  Reportes y Citas de hoy. Ahora "Personas" busca en todos los registros
--  por nombre, telefono o codigo CB.
--
--  Cada registro publico crea un codigo CB nuevo, asi que la misma persona
--  sale varias veces. La pantalla junta los registros con el MISMO nombre
--  (sin acentos ni mayusculas) y el MISMO telefono (columna "grupo"). El
--  mismo nombre con otro telefono va aparte: puede ser otra persona.
--
--  Para distinguirlas basta lo minimo: los ultimos 4 digitos del telefono,
--  la ciudad y cuando se registro. El domicilio exacto sigue en la ficha
--  (detalle_de_persona), con el mismo permiso.

--  Las citas de una persona: para buscar personas (y su ficha) sin revisar
--  todas las citas una por una.
create index if not exists idx_citas_persona on citas (persona_id);

create or replace function buscar_personas(p_texto text)
returns table (
  codigo_corto   text,
  nombre         text,
  --  El nombre sin acentos ni mayusculas: dos grupos con el mismo son
  --  "mismo nombre, otro telefono".
  nombre_clave   text,
  --  Mismo nombre y mismo telefono = mismo grupo. Va cifrado: no expone
  --  el telefono completo.
  grupo          text,
  telefono_final text,
  ciudad         text,
  registrada_en  timestamptz,
  citas          int,
  --  Con cita y con pase permanente.
  cajas          int,
  ultima_fecha   date,
  pase_activo    boolean,
  vip            boolean
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_texto    text   := trim(coalesce(p_texto, ''));
  --  "cb 4871" o "4871" se buscan como CB-4871 (seccion 33).
  v_codigo   text   := normalizar_codigo_corto(p_texto);
  --  Sin acentos y en cualquier orden: "chavez oscar" encuentra a
  --  "Óscar A. Chávez".
  v_palabras text[] := array_remove(string_to_array(normalizar_texto(p_texto), ' '), '');
  --  Solo numeros (y espacios o guiones): se busca por telefono.
  v_digitos  text   := regexp_replace(coalesce(p_texto, ''), '[^0-9]', '', 'g');
  v_es_telefono boolean;
begin
  perform exigir_permiso('ver_personas');

  if char_length(v_texto) < 2 then
    return;
  end if;

  v_es_telefono := v_texto !~ '[[:alpha:]]' and char_length(v_digitos) >= 4;

  --  Las citas y las cajas con pase se cuentan de una vez para todas las
  --  encontradas (con el indice de citas por persona), no persona por
  --  persona: asi tardaba en cuanto habia cientos de registros.
  return query
  with encontradas as (
    select p.*
      from personas p
     where upper(p.codigo_corto) = v_codigo
        --  Los turnos sin datos (seccion 42) no salen al buscar por nombre:
        --  "Turno 23" no es una persona del padron. Por su codigo, si.
        or (not p.anonima and v_es_telefono
            and regexp_replace(coalesce(p.telefono, ''), '[^0-9]', '', 'g') like '%' || v_digitos || '%')
        or (not p.anonima and not v_es_telefono
            and cardinality(v_palabras) > 0
            and not exists (select 1 from unnest(v_palabras) w
                             where normalizar_texto(p.nombre) not like '%' || w || '%'))
     order by p.creado_en desc
     limit 150
  ),
  de_citas as (
    select c.persona_id,
           count(*) filter (where c.estado <> 'cancelada')::int as n_citas,
           count(*) filter (where c.estado = 'entregada')::int  as n_entregadas,
           max(b.fecha) filter (where c.estado <> 'cancelada')  as ultima
      from citas c
      join bloques b on b.id = c.bloque_id
     where c.persona_id in (select e2.id from encontradas e2)
     group by c.persona_id
  ),
  de_pases as (
    select pa2.persona_id,
           pa2.activo,
           pa2.vip,
           (select count(*)::int from entregas_pase ep where ep.pase_id = pa2.id) as n_cajas,
           (select max(ep.fecha) from entregas_pase ep where ep.pase_id = pa2.id) as ultima
      from pases pa2
     where pa2.persona_id in (select e3.id from encontradas e3)
  )
  select e.codigo_corto,
         e.nombre,
         normalizar_texto(e.nombre),
         md5(normalizar_texto(e.nombre) || '|' || coalesce(e.telefono, '')),
         right(regexp_replace(coalesce(e.telefono, ''), '[^0-9]', '', 'g'), 4),
         coalesce(nullif(trim(e.ciudad), ''), nullif(trim(e.municipio), '')),
         e.creado_en,
         coalesce(dc.n_citas, 0),
         coalesce(dc.n_entregadas, 0) + coalesce(dp.n_cajas, 0),
         greatest(dc.ultima, dp.ultima),
         coalesce(dp.activo, false),
         coalesce(dp.activo and dp.vip, false)
    from encontradas e
    left join de_citas dc on dc.persona_id = e.id
    left join de_pases dp on dp.persona_id = e.id
   order by normalizar_texto(e.nombre), e.creado_en desc;
end;
$$;

revoke execute on function buscar_personas(text) from public, anon;
grant  execute on function buscar_personas(text) to authenticated;


--  Los dias de entrega, de la mas reciente para atras (las que vienen
--  primero). Para escoger el dia en Citas de hoy y en Reportes sin un
--  calendario: solo salen los lunes y jueves que de verdad hubo o habra.
--  Son solo fechas: cualquiera del equipo las puede ver.
create or replace function fechas_de_entrega()
returns table (
  fecha   date,
  --  Dia cancelado o cerrado: se ve, pero se marca.
  cerrado boolean
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin', 'voluntario']);

  return query
  select f.dia, coalesce(d.cerrado, false)
    from (select d2.fecha as dia from dias_entrega d2
           union
          select b.fecha from bloques b) f
    left join dias_entrega d on d.fecha = f.dia
   order by f.dia desc
   limit 400;
end;
$$;

revoke execute on function fechas_de_entrega() from public, anon;
grant  execute on function fechas_de_entrega() to authenticated;


-- ============================================================
--  42. TURNO A PIE SIN DATOS (EL QR GENERAL)
-- ============================================================
--  Decidido con el Pastor David el 6 de octubre de 2026. En la fila a pie la
--  gente no quiere dar ni su nombre (el ambiente con migracion esta muy
--  feo). Un solo QR impreso en la entrada lleva a /turno: la persona toca
--  "Sacar mi turno" y recibe su numero y su QR, SIN dar ningun dato. Los
--  datos se iran pidiendo poco a poco, cuando la gente ya conozca el sistema.
--
--    * La "persona" del turno es anonima (personas.anonima): se llama
--      "Turno 23" y tiene su codigo CB, que es el que dice si el QR no se
--      lee. No guarda nombre, telefono ni domicilio.
--    * Un turno vivo por telefono por dia (citas.dispositivo_id, el mismo
--      identificador del registro publico). Si ya tiene, se le devuelve el
--      suyo. Si "no se presento", ese turno se pierde y el telefono puede
--      volver a escanear el QR general para formarse hasta atras.
--    * "No se presento" = el turno se pierde: su QR ya no entrega
--      (TURNO_PERDIDO). Se puede deshacer en los 2 minutos siguientes, por
--      si se marco al equivocado (el administrador, siempre).
--    * Quien no tiene telefono: una voluntaria le da turno desde el escaner
--      (dar_turno_sin_telefono) y le dice su numero y su codigo.
--    * Cambio de carro a pie: si ese telefono tiene cita de carro hoy, se le
--      advierte; si acepta, su cita de carro se cancela (su QR ya no sirve,
--      no hay doble despensa) y queda marcada para los reportes. No hay
--      regreso. Si ya recibio en carro, no saca turno a pie.
--    * Si es el DUENO del carro, el carro sale de la fila: tambien se cancelan
--      las citas de sus acompanantes (de cualquier telefono), y se le avisa
--      antes cuantos son. Cada acompanante saca su propio turno (con su
--      telefono o con la voluntaria). Un acompanante que se cambia solo no
--      afecta al dueno. (Decidido con Rodolfo el 6 de octubre de 2026.)
--    * El turno lo pone dar_turno() bajo el candado de reservar_cita(), como
--      siempre: cincuenta al mismo tiempo reciben 1 a 50 sin repetir.
--
--  Sin datos no se puede impedir del todo que alguien saque dos turnos (con
--  dos telefonos, o borrando el navegador). La regla de fondo sigue: un QR
--  da una sola caja.

alter table personas add column if not exists anonima boolean not null default false;

--  En la cita de CARRO que se cancelo porque la persona se cambio a pie.
alter table citas add column if not exists se_cambio_a_pie boolean not null default false;

--  Crea el turno anonimo en la fila a pie de hoy. Interna: la llaman
--  sacar_turno_a_pie() (el publico) y dar_turno_sin_telefono() (el equipo).
create or replace function crear_turno_anonimo(p_bloque_id uuid, p_dispositivo text, p_registrado_por uuid)
returns citas
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_persona  personas;
  v_cita     citas;
  v_codigo   text;
  v_intentos int := 0;
begin
  --  El codigo CB, como en el registro (5 numeros): si sale repetido se
  --  vuelve a sacar.
  loop
    v_codigo := 'CB-' || (10000 + floor(random() * 90000))::int::text;
    begin
      insert into personas (codigo_corto, nombre, anonima)
      values (v_codigo, 'Turno', true)
      returning * into v_persona;
      exit;
    exception when unique_violation then
      v_intentos := v_intentos + 1;
      if v_intentos > 50 then
        raise exception 'SIN_CODIGOS_DISPONIBLES';
      end if;
    end;
  end loop;

  --  El mismo candado y el mismo cupo de siempre; el turno lo pone dar_turno().
  v_cita := reservar_cita(v_persona.id, p_bloque_id);

  update citas
     set dispositivo_id = p_dispositivo,
         registrado_por = p_registrado_por
   where id = v_cita.id
  returning * into v_cita;

  --  Su nombre es su turno: asi lo ve la voluntaria que lo llama.
  update personas set nombre = 'Turno ' || v_cita.turno where id = v_persona.id;

  return v_cita;
end;
$$;

revoke execute on function crear_turno_anonimo(uuid, text, uuid) from public, anon, authenticated;


--  El publico, desde el QR general. Responde con un resultado en vez de
--  lanzar error, para que la pagina sepa que decir:
--    NUEVO                turno recien sacado
--    YA_TENIA             ese telefono ya tiene turno hoy: se le devuelve
--    TIENE_CITA_EN_CARRO  tiene cita de carro hoy: se le pregunta si se cambia
--    YA_RECIBIO_EN_CARRO  ya recibio en carro hoy: no hay segunda despensa
--    AUN_NO_ABRE          todavia no es la hora (abre_en dice cuando)
--    NO_HAY_FILA          hoy no hay fila a pie
--    CERRADA              el dia o la fila se cerraron
--    FALTA_CODIGO         ese dia se pide el codigo del dia (seccion 43) y
--                         todavia no es la hora en que se deja de pedir (47)
--    CODIGO_INCORRECTO    el codigo no es el del dia
--    DEMASIADOS_INTENTOS  5 codigos mal en 5 minutos: espera (segundos)
--    CODIGO_CARRO_NO_EXISTE  no hay cita de carro de hoy con ese codigo CB
--                         (seccion 46; cuenta como intento fallido)
--    TURNOS_ANULADOS      a este telefono ya se le anularon dos turnos hoy
--                         (seccion 46): el primero se perdona, el segundo no
--
--  p_codigo_carro (seccion 46): su codigo CB de la cita de carro de hoy. Asi
--  se cambia a pie aunque abra esta pagina en otro navegador (el de la
--  camara, no el de Facebook donde hizo su cita): el telefono no la
--  reconoceria y el cambio no se contaba.
drop function if exists sacar_turno_a_pie(text, boolean);
drop function if exists sacar_turno_a_pie(text, boolean, text);
drop function if exists sacar_turno_a_pie(text, boolean, text, text);

create or replace function sacar_turno_a_pie(
  p_dispositivo   text,
  p_cambiar_carro boolean default false,
  --  El codigo del dia, si ese dia se pide (seccion 43).
  p_codigo        text    default null,
  --  Su codigo CB de carro, para cambiarse a pie (seccion 46).
  p_codigo_carro  text    default null
)
returns table (
  resultado  text,
  token_qr   text,
  codigo     text,
  turno      int,
  fecha      date,
  hora       time,
  abre_en    timestamp,
  citas_carro int,
  hora_carro time,
  --  Si es el dueno del carro: cuantos acompanantes se le cancelan tambien.
  acompanantes int,
  --  Con DEMASIADOS_INTENTOS: cuantos segundos faltan para volver a probar.
  espera     int
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_disp     text := nullif(trim(coalesce(p_dispositivo, '')), '');
  v_bloque   bloques;
  v_abre     timestamptz;
  v_cerrado  boolean;
  v_cita     citas;
  v_carros   int;
  v_hora     time;
  v_duenos   uuid[];
  v_acomp    int := 0;
  v_codigo_dia text;
  v_fallos   int;
  v_primero  timestamptz;
  --  Su codigo CB de carro, como se teclee ("48213", "cb 48213").
  v_codigo_carro text := nullif(normalizar_codigo_corto(p_codigo_carro), '');
  v_carro    citas;
  v_anulados int;
begin
  if v_disp is null or char_length(v_disp) > 100 then
    raise exception 'DISPOSITIVO_INVALIDO';
  end if;

  select * into v_bloque from bloques b where b.fecha = current_date and b.fila = 'a_pie';
  --  El codigo del dia, solo si a esta hora todavia se pide (seccion 47).
  select d.a_pie_abre_en, d.cerrado, codigo_del_dia_vigente(d.fecha) into v_abre, v_cerrado, v_codigo_dia
    from dias_entrega d where d.fecha = current_date;

  if v_bloque.id is null or v_abre is null then
    return query select 'NO_HAY_FILA'::text, null::text, null::text, null::int, current_date, null::time,
                        null::timestamp, 0, null::time, 0, 0;
    return;
  end if;

  if coalesce(v_cerrado, false) or v_bloque.cerrado then
    return query select 'CERRADA'::text, null::text, null::text, null::int, current_date, v_bloque.hora,
                        null::timestamp, 0, null::time, 0, 0;
    return;
  end if;

  if now() < v_abre then
    return query select 'AUN_NO_ABRE'::text, null::text, null::text, null::int, current_date, v_bloque.hora,
                        (v_abre at time zone 'America/Los_Angeles'), 0, null::time, 0, 0;
    return;
  end if;

  --  Un telefono a la vez: dos toques seguidos no sacan dos turnos.
  perform pg_advisory_xact_lock(hashtext('turno-a-pie:' || v_disp || ':' || current_date::text));

  --  Ya tiene turno hoy (esperando, ya recibido, o lo llamaron y no
  --  estaba): se le devuelve el suyo, no uno nuevo hasta atras (seccion 44).
  --  Uno ANULADO ya no cuenta (seccion 46): puede sacar otro.
  select c.* into v_cita
    from citas c
   where c.bloque_id = v_bloque.id
     and c.dispositivo_id = v_disp
     and c.estado in ('reservada', 'llego', 'entregada')
   order by c.creada_en desc
   limit 1;

  if v_cita.id is not null then
    return query select 'YA_TENIA'::text, v_cita.token_qr, p.codigo_corto, v_cita.turno, current_date,
                        v_bloque.hora, null::timestamp, 0, null::time, 0, 0
                   from personas p where p.id = v_cita.persona_id;
    return;
  end if;

  --  Seccion 53: desde este telefono se saco un turno repetido y la
  --  voluntaria lo cancelo. Ya tiene otro: no se le da uno mas.
  if exists (select 1
               from citas c
              where c.bloque_id = v_bloque.id
                and c.dispositivo_id = v_disp
                and c.turno_repetido_en is not null) then
    return query select 'TURNO_REPETIDO'::text, null::text, null::text, null::int, current_date,
                        null::time, null::timestamp, 0, null::time, 0, 0;
    return;
  end if;

  --  Le anularon el turno por llegar tarde (seccion 46): se le da otro, al
  --  final de la fila, una sola vez. Si tambien ese se anula, ya no.
  select count(*)::int into v_anulados
    from citas c
   where c.bloque_id = v_bloque.id
     and c.dispositivo_id = v_disp
     and c.turno_anulado_en is not null;

  if v_anulados >= 2 then
    return query select 'TURNOS_ANULADOS'::text, null::text, null::text, null::int, current_date,
                        null::time, null::timestamp, 0, null::time, 0, 0;
    return;
  end if;

  --  Cinco codigos mal en 5 minutos (el del dia o el CB de carro) frenan
  --  este telefono: no se pueden adivinar probando.
  if v_codigo_dia is not null or v_codigo_carro is not null then
    select count(*)::int, min(i.creado_en) into v_fallos, v_primero
      from intentos_turno i
     where i.dispositivo = v_disp and i.creado_en > now() - interval '5 minutes';

    if v_fallos >= 5 then
      return query select 'DEMASIADOS_INTENTOS'::text, null::text, null::text, null::int, current_date,
                          null::time, null::timestamp, 0, null::time, 0,
                          greatest(1, ceil(extract(epoch from (v_primero + interval '5 minutes' - now())))::int);
      return;
    end if;
  end if;

  --  El codigo del dia (seccion 43): sin el no hay turno, asi no se saca
  --  desde la casa con el enlace.
  if v_codigo_dia is not null then
    if nullif(trim(coalesce(p_codigo, '')), '') is null then
      return query select 'FALTA_CODIGO'::text, null::text, null::text, null::int, current_date,
                          null::time, null::timestamp, 0, null::time, 0, 0;
      return;
    end if;

    --  Se registra y se RESPONDE (no se lanza error): un error desharia el
    --  registro del intento y el freno nunca se activaria.
    if trim(p_codigo) <> v_codigo_dia then
      insert into intentos_turno (dispositivo) values (v_disp);
      return query select 'CODIGO_INCORRECTO'::text, null::text, null::text, null::int, current_date,
                          null::time, null::timestamp, 0, null::time, 0, 0;
      return;
    end if;
  end if;

  --  Ya recibio en carro hoy desde este telefono: no hay segunda despensa.
  if exists (select 1 from citas c join bloques b on b.id = c.bloque_id
              where c.dispositivo_id = v_disp and b.fecha = current_date and b.fila = 'carro'
                and c.estado = 'entregada') then
    return query select 'YA_RECIBIO_EN_CARRO'::text, null::text, null::text, null::int, current_date,
                        null::time, null::timestamp, 0, null::time, 0, 0;
    return;
  end if;

  --  Con su codigo CB (seccion 46): su cita de carro de hoy, la haya hecho
  --  en este telefono o no.
  if v_codigo_carro is not null then
    select c.* into v_carro
      from citas c
      join personas p on p.id = c.persona_id
      join bloques  b on b.id = c.bloque_id
     where upper(p.codigo_corto) = v_codigo_carro
       and b.fecha = current_date
       and b.fila = 'carro'
       and c.estado in ('reservada', 'llego', 'entregada')
     order by c.estado = 'entregada'
     limit 1;

    if v_carro.id is null then
      insert into intentos_turno (dispositivo) values (v_disp);
      return query select 'CODIGO_CARRO_NO_EXISTE'::text, null::text, null::text, null::int, current_date,
                          null::time, null::timestamp, 0, null::time, 0, 0;
      return;
    end if;

    if v_carro.estado = 'entregada' then
      return query select 'YA_RECIBIO_EN_CARRO'::text, null::text, null::text, null::int, current_date,
                          null::time, null::timestamp, 0, null::time, 0, 0;
      return;
    end if;
  end if;

  --  Tiene cita de carro hoy (en este telefono o con su codigo): primero
  --  se le pregunta.
  select count(*)::int, min(b.hora) into v_carros, v_hora
    from citas c join bloques b on b.id = c.bloque_id
   where (c.dispositivo_id = v_disp or c.id = v_carro.id)
     and b.fecha = current_date and b.fila = 'carro'
     and c.estado in ('reservada', 'llego');

  --  Si es el dueno del carro: sus acompanantes, de cualquier telefono.
  select coalesce(array_agg(c.id), '{}') into v_duenos
    from citas c join bloques b on b.id = c.bloque_id
   where (c.dispositivo_id = v_disp or c.id = v_carro.id)
     and b.fecha = current_date and b.fila = 'carro'
     and c.estado in ('reservada', 'llego') and c.acompana_a is null;

  select count(*)::int into v_acomp
    from citas c
   where c.acompana_a = any (v_duenos) and c.estado in ('reservada', 'llego');

  if v_carros > 0 and not coalesce(p_cambiar_carro, false) then
    return query select 'TIENE_CITA_EN_CARRO'::text, null::text, null::text, null::int, current_date,
                        null::time, null::timestamp, v_carros, v_hora, v_acomp, 0;
    return;
  end if;

  --  Se cambia a pie: sus citas de carro de hoy se cancelan (su QR ya no
  --  entrega) y quedan marcadas para los reportes. No hay regreso. Si es el
  --  dueno, el carro sale de la fila: tambien las de sus acompanantes.
  if v_carros > 0 then
    update citas c
       set estado             = 'cancelada',
           cancelada_en       = now(),
           motivo_cancelacion = case when c.dispositivo_id = v_disp or c.id = v_carro.id
                                     then 'Se cambió a la fila a pie'
                                     else 'Su carro se cambió a la fila a pie' end,
           se_cambio_a_pie    = true
      from bloques b
     where b.id = c.bloque_id
       and (c.dispositivo_id = v_disp or c.id = v_carro.id or c.acompana_a = any (v_duenos))
       and b.fecha = current_date
       and b.fila = 'carro'
       and c.estado in ('reservada', 'llego');
  end if;

  v_cita := crear_turno_anonimo(v_bloque.id, v_disp, null);

  return query select 'NUEVO'::text, v_cita.token_qr, p.codigo_corto, v_cita.turno, current_date,
                      v_bloque.hora, null::timestamp, v_carros, v_hora, v_acomp, 0
                 from personas p where p.id = v_cita.persona_id;
end;
$$;

revoke execute on function sacar_turno_a_pie(text, boolean, text, text) from public;
grant  execute on function sacar_turno_a_pie(text, boolean, text, text) to anon, authenticated;


--  Quien no tiene telefono: la voluntaria de la fila a pie le da turno y le
--  dice su numero y su codigo (CB-....). Queda quien lo dio. Tambien antes
--  de la hora de apertura, como el registro desde el panel, y sin el codigo
--  del dia (la voluntaria esta ahi). p_sena, opcional: un nombre o una sena
--  ("Maria, chamarra roja") para reconocerla si dos dicen el mismo turno;
--  de todos modos, el turno es de quien sabe el codigo.
drop function if exists dar_turno_sin_telefono();
drop function if exists dar_turno_sin_telefono(text);

create or replace function dar_turno_sin_telefono(p_sena text default null)
returns table (
  token_qr text,
  codigo   text,
  turno    int,
  nombre   text
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_bloque bloques;
  v_cita   citas;
  v_sena   text;
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('a_pie') then
    raise exception 'OTRA_FILA';
  end if;

  select * into v_bloque from bloques b where b.fecha = current_date and b.fila = 'a_pie';
  if not found then
    raise exception 'FILA_A_PIE_NO_EXISTE';
  end if;

  if v_bloque.cerrado or exists (select 1 from dias_entrega d where d.fecha = current_date and d.cerrado) then
    raise exception 'DIA_CERRADO';
  end if;

  v_cita := crear_turno_anonimo(v_bloque.id, null, auth.uid());

  v_sena := left(regexp_replace(trim(coalesce(p_sena, '')), '\s+', ' ', 'g'), 40);
  if v_sena <> '' then
    update personas pe set nombre = pe.nombre || ' · ' || v_sena where pe.id = v_cita.persona_id;
  end if;

  return query select v_cita.token_qr, p.codigo_corto, v_cita.turno, p.nombre
                 from personas p where p.id = v_cita.persona_id;
end;
$$;

revoke execute on function dar_turno_sin_telefono(text) from public, anon;
grant  execute on function dar_turno_sin_telefono(text) to authenticated;


-- ============================================================
--  43. EL CODIGO DEL DIA Y LA LISTA DEL ESCANER
-- ============================================================
--  Pedido del 6 de octubre de 2026.
--
--  * El codigo del dia (fila a pie): con el enlace del QR general cualquiera
--    sacaria turno desde su casa mientras otros hacen fila desde las 9. Si
--    el administrador lo prende en la Fila a pie de ese dia, se genera un
--    codigo de 4 numeros al azar (distinto cada dia) que se escribe en la
--    entrada; sin el, sacar_turno_a_pie() no da turno. Cinco intentos
--    fallidos desde un telefono lo frenan 5 minutos. Los turnos que da la
--    voluntaria no lo piden.
--  * La lista del escaner de carros: el voluntario ve ahi mismo la gente de
--    hoy de la fila de carros (nombre, codigo, hora y estado; sin telefono
--    ni direccion) para buscarla por nombre sin ir a Citas de hoy.
--  * Terminar la fila a pie: al acabar, la voluntaria la termina y quien
--    todavia espera ve en su telefono "La fila de hoy ya termino". No es
--    lo mismo que "Cerrar los turnos" (Horarios), que solo deja de dar
--    turnos nuevos: ahi quien ya tiene turno lo conserva y sigue esperando.
--  * En el panel de la voluntaria no se ven los codigos de los turnos sin
--    datos: el codigo es lo unico que prueba de quien es el turno.

alter table dias_entrega add column if not exists a_pie_codigo text;
alter table bloques      add column if not exists terminada_en timestamptz;

--  Hasta que hora se pide el codigo del dia (seccion 47). Nula: todo el dia.
alter table dias_entrega add column if not exists a_pie_codigo_hasta time;

--  El codigo del dia que se pide AHORA (seccion 47): el de esa fecha, salvo
--  que hoy ya haya pasado la hora hasta la que se pedia. Nulo si no se
--  pide. Solo la usan las funciones de aqui; nadie la llama de fuera.
create or replace function codigo_del_dia_vigente(p_fecha date)
returns text
language sql
stable
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select case
           when d.a_pie_codigo_hasta is null
             or d.fecha <> current_date
             or localtime < d.a_pie_codigo_hasta
           then d.a_pie_codigo
         end
    from dias_entrega d
   where d.fecha = p_fecha;
$$;

revoke execute on function codigo_del_dia_vigente(date) from public, anon, authenticated;

--  Los intentos fallidos del codigo del dia, por telefono (el freno).
create table if not exists intentos_turno (
  id          bigint generated always as identity primary key,
  dispositivo text not null,
  creado_en   timestamptz not null default now()
);

create index if not exists idx_intentos_turno on intentos_turno (dispositivo, creado_en);
alter table intentos_turno enable row level security;

--  Prender, apagar o cambiar el codigo del dia de una fecha. Con p_activo
--  nulo solo lo lee. Devuelve el codigo (o nulo si no se pide).
create or replace function codigo_turno_a_pie(p_fecha date, p_activo boolean default null, p_nuevo boolean default false)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_codigo text;
begin
  perform exigir_rol(array['admin']);

  if not exists (select 1 from bloques b where b.fecha = p_fecha and b.fila = 'a_pie') then
    raise exception 'FILA_A_PIE_NO_EXISTE';
  end if;

  if p_activo is null then
    select d.a_pie_codigo into v_codigo from dias_entrega d where d.fecha = p_fecha;
    return v_codigo;
  end if;

  update dias_entrega d
     set a_pie_codigo = case
                          when not p_activo then null
                          when coalesce(p_nuevo, false) or d.a_pie_codigo is null
                            then lpad((floor(random() * 10000))::int::text, 4, '0')
                          else d.a_pie_codigo
                        end
   where d.fecha = p_fecha
  returning d.a_pie_codigo into v_codigo;

  return v_codigo;
end;
$$;

revoke execute on function codigo_turno_a_pie(date, boolean, boolean) from public, anon;
grant  execute on function codigo_turno_a_pie(date, boolean, boolean) to authenticated;


--  La fila a pie de hoy, para la pagina /turno: si hay, si ya abrio y si
--  pide el codigo del dia (nunca el codigo). Sin fila, ningun renglon.
--  "cerrada": ya no se dan turnos. "terminada": ademas, la fila acabo.
--  "codigo_hasta" (seccion 47): mientras se pide el codigo, a que hora se
--  deja de pedir, para que la pagina quite el campo a esa hora.
drop function if exists fila_a_pie_hoy();

create or replace function fila_a_pie_hoy()
returns table (
  hora         time,
  abre_en      timestamp,
  abierta      boolean,
  cerrada      boolean,
  pide_codigo  boolean,
  terminada    boolean,
  codigo_hasta timestamp
)
language sql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select b.hora,
         d.a_pie_abre_en at time zone 'America/Los_Angeles',
         now() >= d.a_pie_abre_en,
         b.cerrado or d.cerrado or b.terminada_en is not null,
         codigo_del_dia_vigente(d.fecha) is not null,
         d.cerrado or b.terminada_en is not null,
         case when codigo_del_dia_vigente(d.fecha) is not null then d.fecha + d.a_pie_codigo_hasta end
    from bloques b
    join dias_entrega d on d.fecha = b.fecha
   where b.fecha = current_date
     and b.fila = 'a_pie'
     and d.a_pie_abre_en is not null;
$$;

revoke execute on function fila_a_pie_hoy() from public;
grant  execute on function fila_a_pie_hoy() to anon, authenticated;


--  La gente de hoy de la fila de carros, para el escaner: nombre, codigo,
--  hora y estado. Sin telefono ni direccion. Solo quien escanea en carros.
create or replace function lista_para_escaneo()
returns table (
  nombre       text,
  codigo_corto text,
  fecha        date,
  hora         time,
  estado       text,
  --  Si va de acompanante: el codigo de quien maneja.
  en_carro_de  text
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('carro') then
    raise exception 'OTRA_FILA';
  end if;

  return query
  select p.nombre, p.codigo_corto, b.fecha, b.hora, c.estado, pd.codigo_corto
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
    left join citas    cd on cd.id = c.acompana_a
    left join personas pd on pd.id = cd.persona_id
   where b.fecha = current_date
     and b.fila = 'carro'
     and c.estado <> 'cancelada'
   order by b.hora, p.nombre;
end;
$$;

revoke execute on function lista_para_escaneo() from public, anon;
grant  execute on function lista_para_escaneo() to authenticated;


--  Terminar la fila a pie de hoy, al acabar: ya no se dan turnos y quien
--  todavia espera ve "La fila de hoy ya termino". La voluntaria de la fila
--  a pie o el administrador. Con p_terminada = false se deshace (si se toco
--  por error): la fila sigue y se vuelven a dar turnos.
create or replace function terminar_fila_a_pie(p_terminada boolean default true)
returns boolean
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_terminada boolean := coalesce(p_terminada, true);
  v_id        uuid;
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('a_pie') then
    raise exception 'OTRA_FILA';
  end if;

  update bloques b
     set terminada_en = case when v_terminada then coalesce(b.terminada_en, now()) end,
         cerrado      = v_terminada
   where b.fecha = current_date
     and b.fila = 'a_pie'
  returning b.id into v_id;

  if v_id is null then
    raise exception 'FILA_A_PIE_NO_EXISTE';
  end if;

  return v_terminada;
end;
$$;

revoke execute on function terminar_fila_a_pie(boolean) from public, anon;
grant  execute on function terminar_fila_a_pie(boolean) to authenticated;


-- ============================================================
--  44. LA FILA A PIE, MAS AGIL
-- ============================================================
--  Lo que se vio el jueves 8 de octubre de 2026 en la fila a pie:
--
--  * "No se presento" ya NO pierde el turno. La fila avanza, pero si la
--    persona llega despues su QR entrega igual (registrar_entrega), se le
--    puede regresar a la fila cuando sea (saltar_turno) y, si vuelve a
--    escanear el QR general, le sale su mismo turno (sacar_turno_a_pie).
--    Perderlo hacia que la gente se enojara: si llego, si paso.
--  * Entregar por NUMERO de turno, sin QR (entregar_turno): la persona
--    abrio la pagina en una ventana privada, se le cerro y no supo tomar
--    captura, pero sabe su numero. La voluntaria lo decide.
--  * La busqueda del escaner dice de que fila es cada cita y su turno
--    (buscar_para_escaneo): en la fila a pie solo se ven turnos a pie.

--  Entregar el turno N de la fila a pie de hoy sin escanear su QR. No
--  reimplementa la entrega: busca el token y llama a registrar_entrega(),
--  con su mismo candado. Un QR escaneado y este boton al mismo tiempo
--  entregan una sola vez. TURNO_NO_EXISTE si hoy no hay ese turno;
--  TURNO_ANULADO si la voluntaria lo anulo (seccion 46).
create or replace function entregar_turno(p_turno int)
returns table (
  resultado    text,
  nombre       text,
  codigo_corto text,
  hora         time,
  turno        int
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_token text;
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('a_pie') then
    raise exception 'OTRA_FILA';
  end if;

  select c.token_qr into v_token
    from citas c
    join bloques b on b.id = c.bloque_id
   where b.fecha = current_date
     and b.fila = 'a_pie'
     and c.turno = p_turno
     and c.estado <> 'cancelada'
   limit 1;

  if v_token is null then
    --  Lo anularon por llegar tarde (seccion 46): que saque uno nuevo.
    if exists (select 1 from citas c join bloques b on b.id = c.bloque_id
                where b.fecha = current_date and b.fila = 'a_pie'
                  and c.turno = p_turno and c.turno_anulado_en is not null) then
      return query select 'TURNO_ANULADO'::text, null::text, null::text, null::time, p_turno;
      return;
    end if;
    return query select 'TURNO_NO_EXISTE'::text, null::text, null::text, null::time, p_turno;
    return;
  end if;

  return query
  select r.resultado, r.nombre, r.codigo_corto, r.hora, p_turno
    from registrar_entrega(v_token) r;
end;
$$;

revoke execute on function entregar_turno(int) from public, anon;
grant  execute on function entregar_turno(int) to authenticated;


-- ============================================================
--  46. TURNOS ANULADOS Y TODO DESDE EL ESCANER
-- ============================================================
--  Lo que se vio el jueves 15 de octubre de 2026 en la fila a pie:
--
--  * El turno 1 llego a las 3:40 PM y su turno seguia valiendo. Es injusto
--    para quien si espero. "No se presento" sigue igual (la fila avanza y,
--    si regresa a los pocos minutos, la voluntaria decide), pero ahora la
--    voluntaria puede ANULAR el turno (anular_turno): ya no entrega, la
--    persona lo ve en su telefono y saca uno nuevo, al final de la fila,
--    una sola vez (sacar_turno_a_pie: TURNOS_ANULADOS). Cuenta en los
--    reportes (reporte_por_dias.turnos_anulados).
--  * Todo desde el escaner: la lista de turnos a pie de hoy para buscar en
--    vivo por turno o por codigo (turnos_a_pie_de_hoy) y el QR de un turno
--    para su detalle (qr_de_turno). consultar_cita dice a que hora lo
--    llamaron y si se anulo, para preguntar antes de entregarle.
--  * Cambiarse de carro a pie con su codigo CB (sacar_turno_a_pie,
--    p_codigo_carro): el telefono solo reconocia la cita si se abria en el
--    mismo navegador, y el 8 de octubre no se conto ningun cambio.

alter table citas add column if not exists turno_anulado_en  timestamptz;
alter table citas add column if not exists turno_anulado_por uuid;

--  Anular el turno N de la fila a pie de hoy: lo llamaron, no estaba y
--  llego tarde. Su QR ya no entrega, su pagina se lo dice y puede sacar uno
--  nuevo. Queda quien lo anulo y a que hora. Por NUMERO de turno, con el
--  mismo cuidado que saltar_turno: dos voluntarias al mismo tiempo anulan
--  uno solo, y uno que ya recibio no se anula (TURNO_NO_EXISTE).
create or replace function anular_turno(p_turno int)
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_id uuid;
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('a_pie') then
    raise exception 'OTRA_FILA';
  end if;

  update citas c
     set estado             = 'cancelada',
         cancelada_en       = now(),
         motivo_cancelacion = 'Turno anulado: no estaba cuando lo llamaron',
         turno_anulado_en   = now(),
         turno_anulado_por  = auth.uid()
    from bloques b
   where b.id = c.bloque_id
     and b.fecha = current_date
     and b.fila = 'a_pie'
     and c.turno = p_turno
     and c.estado in ('reservada', 'llego')
  returning c.id into v_id;

  if v_id is null then
    raise exception 'TURNO_NO_EXISTE';
  end if;

  return p_turno;
end;
$$;

revoke execute on function anular_turno(int) from public, anon;
grant  execute on function anular_turno(int) to authenticated;


--  Los turnos a pie de hoy, para buscar en el escaner mientras se teclea:
--  el turno, su codigo (la pantalla solo lo ensena en el detalle, para
--  compararlo con el que dice la persona), la sena, el estado y las horas.
--  Tambien los anulados, marcados. Solo quien escanea en la fila a pie.
--  Sin telefono, correo ni direccion. Seccion 53: tambien los cancelados
--  por repetidos (repetido_en, se_queda). Seccion 59: todos los
--  cancelados (cancelado_en), tambien los que la persona cancelo o cambio
--  por uno nuevo (cambiado_a): antes no salian y la busqueda decia que ese
--  turno no existia.
drop function if exists turnos_a_pie_de_hoy();

create or replace function turnos_a_pie_de_hoy()
returns table (
  turno        int,
  codigo_corto text,
  nombre       text,
  estado       text,
  sacado_en    timestamp,
  saltado_en   timestamp,
  entregado_en timestamp,
  anulado_en   timestamp,
  --  Si se lo dio una voluntaria (sin telefono): su correo.
  dado_por     text,
  repetido_en  timestamp,
  se_queda     int,
  --  Seccion 59: a que hora se cancelo (por lo que sea) y, si la persona
  --  saco uno nuevo, cual.
  cancelado_en timestamp,
  cambiado_a   int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('a_pie') then
    raise exception 'OTRA_FILA';
  end if;

  return query
  select c.turno,
         p.codigo_corto,
         p.nombre,
         c.estado,
         c.creada_en        at time zone 'America/Los_Angeles',
         c.turno_saltado_en at time zone 'America/Los_Angeles',
         c.usado_en         at time zone 'America/Los_Angeles',
         c.turno_anulado_en at time zone 'America/Los_Angeles',
         u.email::text,
         c.turno_repetido_en at time zone 'America/Los_Angeles',
         c.turno_se_queda,
         case when c.estado = 'cancelada' then c.cancelada_en at time zone 'America/Los_Angeles' end,
         c.turno_cambiado_a
    from citas c
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id
    left join auth.users u on u.id = c.registrado_por
   where b.fecha = current_date
     and b.fila = 'a_pie'
     and c.turno is not null
   order by c.turno;
end;
$$;

revoke execute on function turnos_a_pie_de_hoy() from public, anon;
grant  execute on function turnos_a_pie_de_hoy() to authenticated;


--  El QR del turno N de hoy, para el detalle del escaner ("Ver QR"). Quien
--  escanea en la fila a pie ya puede entregar ese turno; el QR no le da mas.
create or replace function qr_de_turno(p_turno int)
returns text
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_token text;
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('a_pie') then
    raise exception 'OTRA_FILA';
  end if;

  select c.token_qr into v_token
    from citas c
    join bloques b on b.id = c.bloque_id
   where b.fecha = current_date
     and b.fila = 'a_pie'
     and c.turno = p_turno
     and c.estado <> 'cancelada'
   limit 1;

  if v_token is null then
    raise exception 'TURNO_NO_EXISTE';
  end if;

  return v_token;
end;
$$;

revoke execute on function qr_de_turno(int) from public, anon;
grant  execute on function qr_de_turno(int) to authenticated;


-- ============================================================
--  PRUEBA OBLIGATORIA ANTES DE SEGUIR
-- ============================================================
--  Antes de programar una sola pantalla, comprobar que estas dos
--  funciones aguantan concurrencia real:
--
--   1. Crear un bloque con capacidad 2.
--   2. Lanzar 50 llamadas simultáneas a reservar_cita() sobre él.
--      Deben quedar exactamente 2 citas. Ni una más.
--
--   3. Tomar un token válido.
--   4. Lanzar 10 llamadas simultáneas a registrar_entrega() con
--      ese mismo token. Debe devolver VALIDO una sola vez y
--      YA_USADO las otras nueve.
--
--  Si esto pasa, el sistema ya vale más que el formulario actual.
--  Si no pasa, ninguna pantalla bonita lo va a salvar.
-- ============================================================


-- ============================================================
--  47. EL CODIGO DEL DIA HASTA CIERTA HORA
-- ============================================================
--  Pedido del 19 de octubre de 2026 (la idea del 16, que el pastor habia
--  dejado para despues): los turnos se abren temprano pidiendo el codigo
--  del dia, que solo sabe quien esta en la entrada, y a cierta hora se deja
--  de pedir. Desde esa hora cualquiera saca turno con el QR del cartel y
--  queda al final de la fila.
--
--  * dias_entrega.a_pie_codigo_hasta (seccion 43): la hora. Nula, todo el dia.
--  * codigo_del_dia_vigente() (seccion 43): el codigo que se pide ahora. La
--    usan sacar_turno_a_pie(), fila_a_pie_hoy() (pide_codigo y
--    codigo_hasta) y fila_de_turnos() (codigo_dia y codigo_hasta).
--  * Pasada la hora tampoco cuentan los codigos mal escritos para el freno.
--  * El administrador sigue viendo el codigo en Horarios: codigo_turno_a_pie()
--    no cambia.

--  Hasta que hora se pide el codigo del dia de una fecha. Sin p_cambiar
--  solo la lee. p_hasta nulo: todo el dia. Devuelve la hora (o nulo).
create or replace function codigo_turno_a_pie_hasta(p_fecha date, p_cambiar boolean default false, p_hasta time default null)
returns time
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_hasta time;
begin
  perform exigir_rol(array['admin']);

  if not exists (select 1 from bloques b where b.fecha = p_fecha and b.fila = 'a_pie') then
    raise exception 'FILA_A_PIE_NO_EXISTE';
  end if;

  if coalesce(p_cambiar, false) then
    update dias_entrega d
       set a_pie_codigo_hasta = p_hasta
     where d.fecha = p_fecha
    returning d.a_pie_codigo_hasta into v_hasta;
  else
    select d.a_pie_codigo_hasta into v_hasta from dias_entrega d where d.fecha = p_fecha;
  end if;

  return v_hasta;
end;
$$;

revoke execute on function codigo_turno_a_pie_hasta(date, boolean, time) from public, anon;
grant  execute on function codigo_turno_a_pie_hasta(date, boolean, time) to authenticated;


-- ============================================================
--  48. VOLUNTARIOS: CREDENCIAL, ENTRADA Y SALIDA
-- ============================================================
--  Pedido del 20 de octubre de 2026 (Pastor David), la fase 3: las horas
--  de servicio de los voluntarios. Cada voluntario tiene una credencial
--  con un QR permanente. Al llegar y al irse se reporta con un
--  administrador, que la escanea en "Voluntarios": si no ha entrado, es su
--  entrada; si ya entro, su salida.
--
--  * No es una cuenta del panel: solo su nombre y, si quiere, un telefono
--    o correo para mandarle su credencial. Las cuentas siguen siendo para
--    quien usa el panel (Equipo y accesos).
--  * El codigo empieza con "vol": el escaner de la despensa sabe que es una
--    credencial y no una cita, y lo dice.
--  * Seccion 52: de arranque se escanea SOLO la entrada; la salida se
--    pone sola a la hora de salida de siempre. Lo de "si ya entro, su
--    salida" es el modo "entrada y salida", que se escoge en Voluntarios.
--  * Solo administradores registran, escanean, corrigen y ven las horas.
--    Desde la seccion 49, quien tiene "atiende voluntarios" (Equipo y
--    accesos) tambien escanea, registra y manda credenciales.
--  * Una sola entrada abierta por voluntario: lo asegura un indice unico
--    parcial, y al escanear se bloquea la fila del voluntario, asi que dos
--    escaneos al mismo tiempo no abren dos entradas.
--  * Leerlo otra vez en los primeros 2 minutos no lo saca ni lo vuelve a
--    meter (YA_ENTRO, YA_SALIO): es el mismo telefono leido dos veces.
--    En ese plazo, "Deshacer" quita la entrada o reabre la salida.
--  * Si se fue sin marcar salida, su entrada queda "sin salida" y no suma
--    horas hasta que el administrador la corrige. Corregir, agregar o
--    anular piden motivo y guardan quien y cuando: no se borra nada.

create table if not exists voluntarios (
  id             uuid primary key default gen_random_uuid(),
  nombre         text not null,
  --  De antes de la seccion 49: telefono o correo, todo junto. Ya no se llena.
  contacto       text,
  --  Seccion 49, por separado: el telefono con lada ("+16195550101", para
  --  WhatsApp) y el correo. Los dos opcionales.
  telefono       text,
  correo         text,
  --  Desde cuando vale la credencial que trae: al cambiarle el QR, lo que se
  --  le mando antes ya no cuenta como enviado.
  credencial_desde timestamptz not null default now(),
  --  Lo que lleva el QR: "vol" y 24 bytes al azar. Sin datos adentro.
  token          text not null unique,
  activo         boolean not null default true,
  creado_por     uuid,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);

create table if not exists asistencias_voluntarios (
  id            bigint generated always as identity primary key,
  voluntario_id uuid not null references voluntarios(id) on delete restrict,
  entrada_en    timestamptz not null default now(),
  salida_en     timestamptz,
  --  dentro: entro y no ha salido. salio: completa, suma horas.
  --  sin_salida: se fue sin marcar, no suma. anulada: fue por error.
  estado        text not null default 'dentro'
                check (estado in ('dentro', 'salio', 'sin_salida', 'anulada')),
  entrada_por   uuid,
  salida_por    uuid,
  corregida_por uuid,
  corregida_en  timestamptz,
  motivo        text,
  check (salida_en is null or salida_en > entrada_en),
  check (estado <> 'salio' or salida_en is not null),
  check (estado not in ('dentro', 'sin_salida') or salida_en is null)
);

--  Una sola entrada abierta por voluntario.
create unique index if not exists idx_asistencia_abierta
  on asistencias_voluntarios (voluntario_id) where estado = 'dentro';
create index if not exists idx_asistencias_entrada on asistencias_voluntarios (entrada_en);

alter table voluntarios             enable row level security;
alter table asistencias_voluntarios enable row level security;


-- ------------------------------------------------------------
--  Registrar, cambiar y dar de baja
-- ------------------------------------------------------------

--  "  Juana   Lopez " -> "Juana Lopez". De 2 a 80 letras.
create or replace function limpiar_nombre_voluntario(p_nombre text)
returns text
language plpgsql
immutable
set search_path = public, extensions, pg_temp
as $$
declare
  v_nombre text := regexp_replace(trim(coalesce(p_nombre, '')), '\s+', ' ', 'g');
begin
  if char_length(v_nombre) not between 2 and 80 then
    raise exception 'NOMBRE_INVALIDO';
  end if;
  return v_nombre;
end;
$$;

--  El contacto (telefono o correo) es opcional: vacio queda nulo.
create or replace function limpiar_contacto_voluntario(p_contacto text)
returns text
language plpgsql
immutable
set search_path = public, extensions, pg_temp
as $$
declare
  v_contacto text := nullif(regexp_replace(trim(coalesce(p_contacto, '')), '\s+', ' ', 'g'), '');
begin
  if char_length(v_contacto) > 120 then
    raise exception 'CONTACTO_INVALIDO';
  end if;
  return v_contacto;
end;
$$;

revoke execute on function limpiar_nombre_voluntario(text) from public, anon, authenticated;
revoke execute on function limpiar_contacto_voluntario(text) from public, anon, authenticated;


drop function if exists registrar_voluntario(text, text);
--  Seccion 52: le crecio la nota. (La de seis parametros fue una version de prueba
--  que no se quedo.)
drop function if exists registrar_voluntario(text, text, text, text);
drop function if exists registrar_voluntario(text, text, text, text, text, text);

create or replace function registrar_voluntario(
  p_nombre   text,
  p_contacto text default null,
  p_telefono text default null,
  p_correo   text default null,
  p_nota     text default null
)
returns table (id uuid, nombre text, token text)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
#variable_conflict use_column
declare
  v_vol voluntarios;
  v_tel text;
  v_cor text;
begin
  perform exigir_atender_voluntarios();

  select c.telefono, c.correo into v_tel, v_cor
    from contacto_de_voluntario(p_contacto, p_telefono, p_correo) c;

  insert into voluntarios (nombre, telefono, correo, nota, token, creado_por)
  values (limpiar_nombre_voluntario(p_nombre),
          v_tel,
          v_cor,
          limpiar_texto_voluntario(p_nota, 300, 'NOTA_MUY_LARGA'),
          'vol' || encode(gen_random_bytes(24), 'hex'),
          auth.uid())
  returning * into v_vol;

  return query select v_vol.id, v_vol.nombre, v_vol.token;
end;
$$;

revoke execute on function registrar_voluntario(text, text, text, text, text) from public, anon;
grant  execute on function registrar_voluntario(text, text, text, text, text) to authenticated;


drop function if exists editar_voluntario(uuid, text, text);
--  Seccion 52: la nota. Nula, se queda como esta; en blanco, se quita. (La
--  de siete parametros fue una version de prueba que no se quedo.)
drop function if exists editar_voluntario(uuid, text, text, text, text);
drop function if exists editar_voluntario(uuid, text, text, text, text, text, text);

create or replace function editar_voluntario(
  p_id       uuid,
  p_nombre   text,
  p_contacto text default null,
  p_telefono text default null,
  p_correo   text default null,
  p_nota     text default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_tel text;
  v_cor text;
begin
  perform exigir_atender_voluntarios();

  select c.telefono, c.correo into v_tel, v_cor
    from contacto_de_voluntario(p_contacto, p_telefono, p_correo) c;

  update voluntarios v
     set nombre         = limpiar_nombre_voluntario(p_nombre),
         telefono       = v_tel,
         correo         = v_cor,
         contacto       = null,
         nota           = case when p_nota is null then v.nota
                               else limpiar_texto_voluntario(p_nota, 300, 'NOTA_MUY_LARGA') end,
         actualizado_en = now()
   where v.id = p_id;

  if not found then
    raise exception 'VOLUNTARIO_NO_EXISTE';
  end if;

  return 'GUARDADO';
end;
$$;

revoke execute on function editar_voluntario(uuid, text, text, text, text, text) from public, anon;
grant  execute on function editar_voluntario(uuid, text, text, text, text, text) to authenticated;


--  Dar de baja (o de alta otra vez). Su credencial deja de marcar entrada,
--  y si estaba adentro, esa entrada queda "sin salida" para corregirla.
create or replace function activar_voluntario(p_id uuid, p_activo boolean)
returns boolean
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  perform exigir_rol(array['admin']);

  update voluntarios v
     set activo = coalesce(p_activo, true), actualizado_en = now()
   where v.id = p_id;

  if not found then
    raise exception 'VOLUNTARIO_NO_EXISTE';
  end if;

  if not coalesce(p_activo, true) then
    update asistencias_voluntarios a
       set estado = 'sin_salida'
     where a.voluntario_id = p_id and a.estado = 'dentro';
  end if;

  return coalesce(p_activo, true);
end;
$$;

revoke execute on function activar_voluntario(uuid, boolean) from public, anon;
grant  execute on function activar_voluntario(uuid, boolean) to authenticated;


--  Otra credencial: la vieja deja de servir al momento (si se perdio o la
--  trae alguien mas).
create or replace function nuevo_qr_voluntario(p_id uuid)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_token text;
begin
  perform exigir_rol(array['admin']);

  update voluntarios v
     set token = 'vol' || encode(gen_random_bytes(24), 'hex'), credencial_desde = now(), actualizado_en = now()
   where v.id = p_id
  returning v.token into v_token;

  if v_token is null then
    raise exception 'VOLUNTARIO_NO_EXISTE';
  end if;

  return v_token;
end;
$$;

revoke execute on function nuevo_qr_voluntario(uuid) from public, anon;
grant  execute on function nuevo_qr_voluntario(uuid) to authenticated;


--  Todos, los activos primero. dentro_desde: si hoy esta adentro, desde
--  cuando. sin_salida: cuantas veces se fue sin marcar y falta corregir.
--  Seccion 49: telefono y correo por separado (contacto_viejo: lo de antes
--  que no se pudo separar), cuando se registro y la ultima vez que se le
--  mando su credencial actual (enviada_en, enviada_medio). Seccion 52: su
--  nota y cuantos dias vino (en total y en los ultimos 30).
drop function if exists listar_voluntarios();

create or replace function listar_voluntarios()
returns table (
  id             uuid,
  nombre         text,
  telefono       text,
  correo         text,
  contacto_viejo text,
  token          text,
  activo         boolean,
  creado_en      timestamp,
  dentro_desde   timestamp,
  ultima_entrada timestamp,
  sin_salida     int,
  enviada_en     timestamp,
  enviada_medio  text,
  nota           text,
  visitas        int,
  visitas_30     int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_atender_voluntarios();

  return query
  select v.id, v.nombre, v.telefono, v.correo,
         case when v.telefono is null and v.correo is null then v.contacto end,
         v.token, v.activo,
         v.creado_en at time zone 'America/Los_Angeles',
         (select a.entrada_en at time zone 'America/Los_Angeles'
            from asistencias_voluntarios a
           where a.voluntario_id = v.id and a.estado = 'dentro'
             and (a.entrada_en at time zone 'America/Los_Angeles')::date = current_date),
         (select max(a.entrada_en) at time zone 'America/Los_Angeles'
            from asistencias_voluntarios a
           where a.voluntario_id = v.id and a.estado <> 'anulada'),
         (select count(*)::int
            from asistencias_voluntarios a
           where a.voluntario_id = v.id
             and (a.estado = 'sin_salida'
                  or (a.estado = 'dentro' and (a.entrada_en at time zone 'America/Los_Angeles')::date < current_date))),
         env.enviada_en at time zone 'America/Los_Angeles',
         env.medio,
         v.nota,
         (select count(distinct (a.entrada_en at time zone 'America/Los_Angeles')::date)::int
            from asistencias_voluntarios a
           where a.voluntario_id = v.id and a.estado <> 'anulada'),
         (select count(distinct (a.entrada_en at time zone 'America/Los_Angeles')::date)::int
            from asistencias_voluntarios a
           where a.voluntario_id = v.id and a.estado <> 'anulada'
             and a.entrada_en >= now() - interval '30 days')
    from voluntarios v
    left join lateral (
      select e.enviada_en, e.medio
        from credenciales_enviadas e
       where e.voluntario_id = v.id and e.enviada_en >= v.credencial_desde
       order by e.enviada_en desc, e.id desc
       limit 1
    ) env on true
   order by v.activo desc, v.nombre;
end;
$$;

revoke execute on function listar_voluntarios() from public, anon;
grant  execute on function listar_voluntarios() to authenticated;


--  Lo que ve el voluntario con el enlace de su credencial: su nombre y, desde
--  la seccion 49, cuantos dias vino y cuantos minutos suma (solo las
--  completas). Quien tiene el enlace es el dueno, como con los pases.
--  Seccion 52: solo_entrada, si solo se escanea al llegar (para decirselo).
drop function if exists credencial_voluntario(text);

create or replace function credencial_voluntario(p_token text)
returns table (nombre text, activo boolean, dias int, minutos int, solo_entrada boolean)
language sql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select v.nombre, v.activo,
         (select count(distinct (a.entrada_en at time zone 'America/Los_Angeles')::date)::int
            from asistencias_voluntarios a where a.voluntario_id = v.id and a.estado = 'salio'),
         (select coalesce(sum(floor(extract(epoch from a.salida_en - a.entrada_en) / 60)), 0)::int
            from asistencias_voluntarios a where a.voluntario_id = v.id and a.estado = 'salio'),
         coalesce((select c.valor from configuracion c where c.clave = 'voluntarios_modo'), '') <> 'entrada_salida'
    from voluntarios v
   where v.token = lower(trim(coalesce(p_token, '')));
$$;

revoke execute on function credencial_voluntario(text) from public;
grant  execute on function credencial_voluntario(text) to anon, authenticated;


-- ------------------------------------------------------------
--  Entrada y salida
-- ------------------------------------------------------------

--  Escanear su credencial (p_token) o, si no la trae, escogerlo de la lista
--  (p_voluntario). Contesta:
--    ENTRADA    no estaba adentro: entra. olvido: la fecha de una entrada
--               vieja que se quedo sin salida (se fue sin marcar).
--    SALIDA     estaba adentro: sale, con sus minutos.
--    YA_ENTRO   entro hace menos de 2 minutos: se leyo dos veces.
--    YA_SALIO   salio hace menos de 2 minutos: igual.
--  Seccion 52, en modo solo la entrada: si ya esta adentro, YA_ENTRO
--  siempre (nunca sale escaneando); si ya vino hoy y su salida ya esta
--  puesta, YA_SALIO (no se le abre otra entrada). Antes de todo, se ponen
--  las salidas que ya tocan.
--    INACTIVO   esta dado de baja.
--    NO_EXISTE  ese QR no es de ningun voluntario.
create or replace function marcar_asistencia(p_token text default null, p_voluntario uuid default null)
returns table (
  resultado     text,
  asistencia_id bigint,
  voluntario_id uuid,
  nombre        text,
  entrada_en    timestamp,
  salida_en     timestamp,
  minutos       int,
  olvido        date
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
#variable_conflict use_column
declare
  v_vol     voluntarios;
  v_abierta asistencias_voluntarios;
  v_ultima  asistencias_voluntarios;
  v_olvido  date;
  v_modo    text;
begin
  perform exigir_atender_voluntarios();

  perform poner_salidas_automaticas();
  v_modo := modo_voluntarios();

  --  Bloquear al voluntario: dos escaneos al mismo tiempo van en fila.
  select * into v_vol
    from voluntarios v
   where (p_voluntario is not null and v.id = p_voluntario)
      or (p_voluntario is null and v.token = lower(trim(coalesce(p_token, ''))))
     for update;

  if v_vol.id is null then
    return query select 'NO_EXISTE'::text, null::bigint, null::uuid, null::text,
                        null::timestamp, null::timestamp, null::int, null::date;
    return;
  end if;

  if not v_vol.activo then
    return query select 'INACTIVO'::text, null::bigint, v_vol.id, v_vol.nombre,
                        null::timestamp, null::timestamp, null::int, null::date;
    return;
  end if;

  select * into v_abierta
    from asistencias_voluntarios a
   where a.voluntario_id = v_vol.id and a.estado = 'dentro';

  --  Una entrada de otro dia: se fue sin marcar salida. Queda para corregir.
  if v_abierta.id is not null and (v_abierta.entrada_en at time zone 'America/Los_Angeles')::date < current_date then
    update asistencias_voluntarios a set estado = 'sin_salida' where a.id = v_abierta.id;
    v_olvido := (v_abierta.entrada_en at time zone 'America/Los_Angeles')::date;
    v_abierta := null;
  end if;

  if v_abierta.id is not null then
    if v_modo = 'solo_entrada' or v_abierta.entrada_en > now() - interval '2 minutes' then
      return query select 'YA_ENTRO'::text, v_abierta.id, v_vol.id, v_vol.nombre,
                          v_abierta.entrada_en at time zone 'America/Los_Angeles',
                          null::timestamp, null::int, null::date;
      return;
    end if;

    update asistencias_voluntarios a
       set salida_en = now(), salida_por = auth.uid(), estado = 'salio'
     where a.id = v_abierta.id
    returning * into v_abierta;

    return query select 'SALIDA'::text, v_abierta.id, v_vol.id, v_vol.nombre,
                        v_abierta.entrada_en at time zone 'America/Los_Angeles',
                        v_abierta.salida_en at time zone 'America/Los_Angeles',
                        floor(extract(epoch from v_abierta.salida_en - v_abierta.entrada_en) / 60)::int,
                        null::date;
    return;
  end if;

  --  Acaba de salir: es el mismo telefono leido otra vez. En modo solo la
  --  entrada, cualquier salida de hoy: por costumbre la escanean al irse.
  select * into v_ultima
    from asistencias_voluntarios a
   where a.voluntario_id = v_vol.id and a.estado = 'salio'
     and (a.salida_en > now() - interval '2 minutes'
          or (v_modo = 'solo_entrada'
              and (a.entrada_en at time zone 'America/Los_Angeles')::date = current_date))
   order by a.salida_en desc
   limit 1;

  if v_ultima.id is not null then
    return query select 'YA_SALIO'::text, v_ultima.id, v_vol.id, v_vol.nombre,
                        v_ultima.entrada_en at time zone 'America/Los_Angeles',
                        v_ultima.salida_en at time zone 'America/Los_Angeles',
                        floor(extract(epoch from v_ultima.salida_en - v_ultima.entrada_en) / 60)::int,
                        null::date;
    return;
  end if;

  insert into asistencias_voluntarios (voluntario_id, entrada_por, origen)
  values (v_vol.id, auth.uid(), case when p_voluntario is not null then 'nombre' else 'qr' end)
  returning * into v_abierta;

  return query select 'ENTRADA'::text, v_abierta.id, v_vol.id, v_vol.nombre,
                      v_abierta.entrada_en at time zone 'America/Los_Angeles',
                      null::timestamp, null::int, v_olvido;
end;
$$;

revoke execute on function marcar_asistencia(text, uuid) from public, anon;
grant  execute on function marcar_asistencia(text, uuid) to authenticated;


--  Deshacer lo recien marcado (2 minutos): una entrada por error se quita;
--  una salida por error se reabre.
create or replace function deshacer_asistencia(p_id bigint)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_a asistencias_voluntarios;
begin
  perform exigir_atender_voluntarios();

  select * into v_a from asistencias_voluntarios a where a.id = p_id for update;

  if v_a.id is null then
    raise exception 'ASISTENCIA_NO_EXISTE';
  end if;

  if v_a.estado = 'salio' and v_a.corregida_en is null and v_a.salida_en > now() - interval '2 minutes'
     and not exists (select 1 from asistencias_voluntarios a
                      where a.voluntario_id = v_a.voluntario_id and a.estado = 'dentro') then
    update asistencias_voluntarios a
       set salida_en = null, salida_por = null, estado = 'dentro'
     where a.id = p_id;
    return 'SALIDA_DESHECHA';
  end if;

  if v_a.estado = 'dentro' and v_a.entrada_en > now() - interval '2 minutes' then
    delete from asistencias_voluntarios a where a.id = p_id;
    return 'ENTRADA_DESHECHA';
  end if;

  raise exception 'FUERA_DE_PLAZO';
end;
$$;

revoke execute on function deshacer_asistencia(bigint) from public, anon;
grant  execute on function deshacer_asistencia(bigint) to authenticated;


--  Lo de un dia (hoy, si no se dice): quien entro, a que hora, y si ya
--  salio. Sin las anuladas. Seccion 52: como se anoto (origen) y si su
--  salida se puso sola.
drop function if exists asistencias_del_dia(date);

create or replace function asistencias_del_dia(p_fecha date default null)
returns table (
  id                bigint,
  voluntario_id     uuid,
  nombre            text,
  entrada           timestamp,
  salida            timestamp,
  minutos           int,
  estado            text,
  origen            text,
  salida_automatica boolean
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_atender_voluntarios();

  return query
  select a.id, v.id, v.nombre,
         a.entrada_en at time zone 'America/Los_Angeles',
         a.salida_en at time zone 'America/Los_Angeles',
         floor(extract(epoch from a.salida_en - a.entrada_en) / 60)::int,
         a.estado,
         a.origen,
         a.salida_automatica
    from asistencias_voluntarios a
    join voluntarios v on v.id = a.voluntario_id
   where (a.entrada_en at time zone 'America/Los_Angeles')::date = coalesce(p_fecha, current_date)
     and a.estado <> 'anulada'
   order by a.entrada_en;
end;
$$;

revoke execute on function asistencias_del_dia(date) from public, anon;
grant  execute on function asistencias_del_dia(date) to authenticated;


-- ------------------------------------------------------------
--  Corregir, agregar y anular (con motivo)
-- ------------------------------------------------------------

--  Que las horas tengan sentido: la salida despues de la entrada, no mas
--  de 16 horas seguidas, nada en el futuro y sin encimarse con otra
--  asistencia del mismo voluntario. p_excepto: la que se esta corrigiendo.
create or replace function revisar_horas_asistencia(
  p_voluntario uuid,
  p_entrada    timestamptz,
  p_salida     timestamptz,
  p_excepto    bigint default null
)
returns void
language plpgsql
stable
set search_path = public, extensions, pg_temp
as $$
begin
  if p_entrada is null or p_salida is null or p_salida <= p_entrada
     or p_salida - p_entrada > interval '16 hours' then
    raise exception 'HORAS_INVALIDAS';
  end if;

  if p_salida > now() then
    raise exception 'HORA_FUTURA';
  end if;

  if exists (
    select 1
      from asistencias_voluntarios a
     where a.voluntario_id = p_voluntario
       and a.id is distinct from p_excepto
       and a.estado <> 'anulada'
       and tstzrange(a.entrada_en,
                     case when a.salida_en is not null then a.salida_en
                          when a.estado = 'dentro' then greatest(now(), a.entrada_en + interval '1 minute')
                          else a.entrada_en + interval '1 minute' end)
           && tstzrange(p_entrada, p_salida)
  ) then
    raise exception 'TRASLAPE';
  end if;
end;
$$;

revoke execute on function revisar_horas_asistencia(uuid, timestamptz, timestamptz, bigint) from public, anon, authenticated;


--  Ponerle la hora correcta (o la salida que falto). Horas en San Diego.
create or replace function corregir_asistencia(p_id bigint, p_entrada timestamp, p_salida timestamp, p_motivo text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_a       asistencias_voluntarios;
  v_motivo  text := nullif(trim(coalesce(p_motivo, '')), '');
  v_entrada timestamptz := p_entrada at time zone 'America/Los_Angeles';
  v_salida  timestamptz := p_salida at time zone 'America/Los_Angeles';
begin
  perform exigir_rol(array['admin']);

  if v_motivo is null then
    raise exception 'MOTIVO_REQUERIDO';
  end if;

  select * into v_a from asistencias_voluntarios a where a.id = p_id for update;

  if v_a.id is null then
    raise exception 'ASISTENCIA_NO_EXISTE';
  end if;

  if v_a.estado = 'anulada' then
    raise exception 'ASISTENCIA_ANULADA';
  end if;

  perform revisar_horas_asistencia(v_a.voluntario_id, v_entrada, v_salida, p_id);

  update asistencias_voluntarios a
     set entrada_en    = v_entrada,
         salida_en     = v_salida,
         salida_por    = coalesce(a.salida_por, auth.uid()),
         estado        = 'salio',
         corregida_por = auth.uid(),
         corregida_en  = now(),
         motivo        = left(v_motivo, 200)
   where a.id = p_id;

  return 'CORREGIDA';
end;
$$;

revoke execute on function corregir_asistencia(bigint, timestamp, timestamp, text) from public, anon;
grant  execute on function corregir_asistencia(bigint, timestamp, timestamp, text) to authenticated;


--  Una asistencia que no se escaneo (olvido su credencial y nadie lo
--  busco). Horas en San Diego.
create or replace function agregar_asistencia(p_voluntario uuid, p_entrada timestamp, p_salida timestamp, p_motivo text)
returns bigint
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_motivo  text := nullif(trim(coalesce(p_motivo, '')), '');
  v_entrada timestamptz := p_entrada at time zone 'America/Los_Angeles';
  v_salida  timestamptz := p_salida at time zone 'America/Los_Angeles';
  v_id      bigint;
begin
  perform exigir_rol(array['admin']);

  if v_motivo is null then
    raise exception 'MOTIVO_REQUERIDO';
  end if;

  --  Bloquear al voluntario, como al escanear.
  perform 1 from voluntarios v where v.id = p_voluntario for update;
  if not found then
    raise exception 'VOLUNTARIO_NO_EXISTE';
  end if;

  perform revisar_horas_asistencia(p_voluntario, v_entrada, v_salida);

  insert into asistencias_voluntarios
    (voluntario_id, entrada_en, salida_en, estado, entrada_por, salida_por, corregida_por, corregida_en, motivo, origen)
  values
    (p_voluntario, v_entrada, v_salida, 'salio', auth.uid(), auth.uid(), auth.uid(), now(), left(v_motivo, 200), 'agregada')
  returning id into v_id;

  return v_id;
end;
$$;

revoke execute on function agregar_asistencia(uuid, timestamp, timestamp, text) from public, anon;
grant  execute on function agregar_asistencia(uuid, timestamp, timestamp, text) to authenticated;


--  Se registro por error (otro voluntario, otro dia): deja de sumar.
create or replace function anular_asistencia(p_id bigint, p_motivo text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_motivo text := nullif(trim(coalesce(p_motivo, '')), '');
begin
  perform exigir_rol(array['admin']);

  if v_motivo is null then
    raise exception 'MOTIVO_REQUERIDO';
  end if;

  update asistencias_voluntarios a
     set estado        = 'anulada',
         corregida_por = auth.uid(),
         corregida_en  = now(),
         motivo        = left(v_motivo, 200)
   where a.id = p_id and a.estado <> 'anulada';

  if not found then
    raise exception 'ASISTENCIA_NO_EXISTE';
  end if;

  return 'ANULADA';
end;
$$;

revoke execute on function anular_asistencia(bigint, text) from public, anon;
grant  execute on function anular_asistencia(bigint, text) to authenticated;


-- ------------------------------------------------------------
--  Las horas
-- ------------------------------------------------------------

--  Por voluntario, entre dos fechas: cuantos dias vino, cuantos minutos
--  (solo las completas) y cuantas se quedaron sin salida.
create or replace function horas_de_voluntarios(p_desde date, p_hasta date)
returns table (
  voluntario_id uuid,
  nombre        text,
  activo        boolean,
  dias          int,
  minutos       int,
  sin_salida    int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin']);

  if p_desde is null or p_hasta is null or p_hasta < p_desde or p_hasta - p_desde > 400 then
    raise exception 'RANGO_INVALIDO';
  end if;

  return query
  select v.id, v.nombre, v.activo,
         (count(distinct (a.entrada_en at time zone 'America/Los_Angeles')::date)
            filter (where a.estado = 'salio'))::int,
         coalesce(sum(floor(extract(epoch from a.salida_en - a.entrada_en) / 60))
            filter (where a.estado = 'salio'), 0)::int,
         (count(*) filter (where a.estado = 'sin_salida'
                             or (a.estado = 'dentro'
                                 and (a.entrada_en at time zone 'America/Los_Angeles')::date < current_date)))::int
    from voluntarios v
    join asistencias_voluntarios a on a.voluntario_id = v.id
   where (a.entrada_en at time zone 'America/Los_Angeles')::date between p_desde and p_hasta
     and a.estado <> 'anulada'
   group by v.id, v.nombre, v.activo
   order by v.nombre;
end;
$$;

revoke execute on function horas_de_voluntarios(date, date) from public, anon;
grant  execute on function horas_de_voluntarios(date, date) to authenticated;


--  Cada asistencia de un voluntario entre dos fechas, la mas nueva primero,
--  anuladas incluidas (para ver que paso). Seccion 52: si su salida se puso
--  sola, y como se anoto.
drop function if exists asistencias_de_voluntario(uuid, date, date);

create or replace function asistencias_de_voluntario(p_voluntario uuid, p_desde date, p_hasta date)
returns table (
  id                bigint,
  fecha             date,
  entrada           timestamp,
  salida            timestamp,
  minutos           int,
  estado            text,
  corregida         boolean,
  motivo            text,
  salida_automatica boolean,
  origen            text
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin']);

  if p_desde is null or p_hasta is null or p_hasta < p_desde or p_hasta - p_desde > 400 then
    raise exception 'RANGO_INVALIDO';
  end if;

  return query
  select a.id,
         (a.entrada_en at time zone 'America/Los_Angeles')::date,
         a.entrada_en at time zone 'America/Los_Angeles',
         a.salida_en at time zone 'America/Los_Angeles',
         floor(extract(epoch from a.salida_en - a.entrada_en) / 60)::int,
         case when a.estado = 'dentro'
                   and (a.entrada_en at time zone 'America/Los_Angeles')::date < current_date
              then 'sin_salida' else a.estado end,
         a.corregida_en is not null,
         a.motivo,
         a.salida_automatica,
         a.origen
    from asistencias_voluntarios a
   where a.voluntario_id = p_voluntario
     and (a.entrada_en at time zone 'America/Los_Angeles')::date between p_desde and p_hasta
   order by a.entrada_en desc;
end;
$$;

revoke execute on function asistencias_de_voluntario(uuid, date, date) from public, anon;
grant  execute on function asistencias_de_voluntario(uuid, date, date) to authenticated;


-- ============================================================
--  49. VOLUNTARIOS: TELEFONO Y CORREO, ENVIO, QUIEN LOS ATIENDE
-- ============================================================
--  Pedido del 23 de octubre de 2026:
--
--  * Telefono y correo por separado (antes, un solo "contacto"). El
--    telefono va con lada ("+16195550101"), listo para WhatsApp.
--  * La credencial se manda uno por uno desde el telefono de quien la
--    manda (WhatsApp o correo, con el mensaje ya escrito), igual que las
--    invitaciones de "sin cita" (WhatsApp, SMS para quien no tiene
--    WhatsApp, o correo): nada se manda solo. Al confirmar que se
--    envio, queda anotado por donde, cuando y quien (credenciales_enviadas).
--    Al cambiarle el QR, lo enviado antes ya no cuenta.
--  * "Atiende voluntarios": un ajuste POR PERSONA en Equipo y accesos (no
--    una palomita de Permisos, que vale para todos los voluntarios a la
--    vez). Quien lo tiene escanea su entrada y salida, los registra, les
--    corrige el nombre o el contacto, les manda su credencial y cierra el
--    dia. Dar de baja, cambiar el QR, ver y corregir horas siguen siendo
--    solo del administrador.
--  * Cerrar el dia: marcar la salida, a una hora, de quienes siguen adentro.
--  * Con el enlace de su credencial, el voluntario ve sus horas.

alter table personal add column if not exists atiende_voluntarios boolean not null default false;

--  Admin, o voluntario con "atiende voluntarios" prendido.
create or replace function exigir_atender_voluntarios()
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_rol     text;
  v_atiende boolean;
begin
  if auth.uid() is null then
    raise exception 'SIN_SESION' using errcode = '42501';
  end if;

  select pe.rol, pe.atiende_voluntarios into v_rol, v_atiende
    from personal pe
   where pe.usuario_id = auth.uid()
     and pe.activo;

  if v_rol = 'admin' or (v_rol = 'voluntario' and v_atiende) then
    return v_rol;
  end if;

  raise exception 'SIN_PERMISO' using errcode = '42501';
end;
$$;

revoke execute on function exigir_atender_voluntarios() from public, anon, authenticated;


--  El telefono y el correo, revisados. p_telefono ya viene con lada desde
--  la pantalla. p_contacto: como se mandaba antes (seccion 48), todo junto;
--  si trae "@" es correo, si no, telefono (10 digitos: +52 si empieza con
--  664 o 665, Tijuana y Tecate; si no, +1).
create or replace function contacto_de_voluntario(p_contacto text, p_telefono text, p_correo text)
returns table (telefono text, correo text)
language plpgsql
immutable
set search_path = public, extensions, pg_temp
as $$
declare
  v_tel text := nullif(regexp_replace(coalesce(p_telefono, ''), '[^0-9+]', '', 'g'), '');
  v_cor text := nullif(lower(trim(coalesce(p_correo, ''))), '');
  v_txt text := nullif(trim(coalesce(p_contacto, '')), '');
  v_dig text;
begin
  if v_tel is null and v_cor is null and v_txt is not null then
    if v_txt like '%@%' then
      v_cor := lower(v_txt);
    else
      v_dig := regexp_replace(v_txt, '\D', '', 'g');
      v_tel := case
                 when char_length(v_dig) = 10 then (case when v_dig ~ '^66[45]' then '+52' else '+1' end) || v_dig
                 when char_length(v_dig) between 11 and 15 then '+' || v_dig
               end;
      if v_tel is null then
        raise exception 'TELEFONO_INVALIDO';
      end if;
    end if;
  end if;

  if v_tel is not null and v_tel !~ '^\+[0-9]{8,15}$' then
    raise exception 'TELEFONO_INVALIDO';
  end if;

  if v_cor is not null and (char_length(v_cor) > 120 or v_cor !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then
    raise exception 'CORREO_INVALIDO';
  end if;

  return query select v_tel, v_cor;
end;
$$;

revoke execute on function contacto_de_voluntario(text, text, text) from public, anon, authenticated;


--  Por donde, cuando y quien le mando su credencial.
create table if not exists credenciales_enviadas (
  id            bigint generated always as identity primary key,
  voluntario_id uuid not null references voluntarios(id) on delete restrict,
  --  whatsapp, sms (quien no tiene WhatsApp) o correo, o impresa (se la
  --  dieron en papel).
  medio         text not null check (medio in ('whatsapp', 'sms', 'correo', 'impresa')),
  enviada_en    timestamptz not null default now(),
  enviada_por   uuid
);

create index if not exists idx_credenciales_enviadas on credenciales_enviadas (voluntario_id, enviada_en);
alter table credenciales_enviadas enable row level security;

--  Por si la tabla ya existia sin "sms" (se agrego el mismo 23 de octubre).
alter table credenciales_enviadas drop constraint if exists credenciales_enviadas_medio_check;
alter table credenciales_enviadas add constraint credenciales_enviadas_medio_check
  check (medio in ('whatsapp', 'sms', 'correo', 'impresa'));

--  Lo anota quien la mando, al confirmar que si se envio. Desde una pagina
--  no se puede saber si el mensaje salio: por eso lo confirma una persona.
create or replace function marcar_credencial_enviada(p_voluntario uuid, p_medio text)
returns timestamp
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_en timestamptz;
begin
  perform exigir_atender_voluntarios();

  if p_medio is null or p_medio not in ('whatsapp', 'sms', 'correo', 'impresa') then
    raise exception 'MEDIO_INVALIDO';
  end if;

  if not exists (select 1 from voluntarios v where v.id = p_voluntario) then
    raise exception 'VOLUNTARIO_NO_EXISTE';
  end if;

  insert into credenciales_enviadas (voluntario_id, medio, enviada_por)
  values (p_voluntario, p_medio, auth.uid())
  returning enviada_en into v_en;

  return v_en at time zone 'America/Los_Angeles';
end;
$$;

revoke execute on function marcar_credencial_enviada(uuid, text) from public, anon;
grant  execute on function marcar_credencial_enviada(uuid, text) to authenticated;


--  Cerrar el dia: la salida, a la hora que se diga (hora de San Diego; sin
--  hora, ahora mismo), de quienes entraron hoy y siguen adentro. Quien
--  entro despues de esa hora se queda adentro. Devuelve cuantos salieron.
create or replace function cerrar_dia_voluntarios(p_hora time default null)
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_salida timestamptz := coalesce((current_date + p_hora) at time zone 'America/Los_Angeles', now());
  v_cuantos int;
begin
  perform exigir_atender_voluntarios();

  if v_salida > now() then
    raise exception 'HORA_FUTURA';
  end if;

  update asistencias_voluntarios a
     set salida_en  = v_salida,
         salida_por = auth.uid(),
         estado     = 'salio'
   where a.estado = 'dentro'
     and (a.entrada_en at time zone 'America/Los_Angeles')::date = current_date
     and a.entrada_en < v_salida;

  get diagnostics v_cuantos = row_count;
  return v_cuantos;
end;
$$;

revoke execute on function cerrar_dia_voluntarios(time) from public, anon;
grant  execute on function cerrar_dia_voluntarios(time) to authenticated;


--  Con el enlace de su credencial, el voluntario ve sus ultimas 30 visitas
--  completas (las que suman horas). Quien tiene el enlace es el dueno.
create or replace function historial_de_credencial(p_token text)
returns table (fecha date, entrada timestamp, salida timestamp, minutos int)
language sql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select (a.entrada_en at time zone 'America/Los_Angeles')::date,
         a.entrada_en at time zone 'America/Los_Angeles',
         a.salida_en at time zone 'America/Los_Angeles',
         floor(extract(epoch from a.salida_en - a.entrada_en) / 60)::int
    from asistencias_voluntarios a
    join voluntarios v on v.id = a.voluntario_id
   where v.token = lower(trim(coalesce(p_token, '')))
     and a.estado = 'salio'
   order by a.entrada_en desc
   limit 30;
$$;

revoke execute on function historial_de_credencial(text) from public;
grant  execute on function historial_de_credencial(text) to anon, authenticated;


--  Prender o apagar "atiende voluntarios" a alguien del equipo. Solo el
--  administrador, como todo lo de Equipo y accesos.
create or replace function guardar_atiende_voluntarios(p_correo text, p_activo boolean)
returns boolean
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_correo  text := lower(trim(coalesce(p_correo, '')));
  v_usuario uuid;
begin
  perform exigir_rol(array['admin']);

  update personal pe
     set atiende_voluntarios = coalesce(p_activo, false),
         actualizado_en      = now()
    from auth.users u
   where u.id = pe.usuario_id
     and lower(u.email) = v_correo
  returning pe.usuario_id into v_usuario;

  if v_usuario is null then
    raise exception 'PERSONAL_NO_EXISTE';
  end if;

  return coalesce(p_activo, false);
end;
$$;

revoke execute on function guardar_atiende_voluntarios(text, boolean) from public, anon;
grant  execute on function guardar_atiende_voluntarios(text, boolean) to authenticated;


-- ============================================================
--  50. PASES PREFERENTES (MOVILIDAD REDUCIDA)
-- ============================================================
--  Pedido del 24 de octubre de 2026: personas de la tercera edad, con
--  andadera o que se les complica moverse. Sacar cita cada semana o hacer
--  fila les cuesta; reciben un pase permanente PREFERENTE.
--
--  * Es un pase como los de la seccion 29: QR permanente, una caja por dia
--    de entrega, no aparta lugar del cupo, y se puede encontrar por su
--    codigo CB si el QR no se lee.
--  * Para darlo basta su nombre (telefono opcional) y una nota para
--    reconocerla ("andadera azul, viene con su nieto Luis"): sin domicilio
--    ni registro completo (crear_pase_preferente). A alguien que ya tiene
--    pase tambien se le puede volver preferente (marcar_pase_preferente).
--  * Al escanearlo NO se entrega solo: el escaner ensena su nombre y su
--    nota, y quien escanea confirma que es la persona (eso es de la
--    pantalla; la base entrega igual que cualquier pase).
--  * La nota solo la ve el equipo, no quien abre el enlace del pase.
--  * En Reportes, sus cajas se cuentan aparte (con_pase_preferente), y
--    tambien dentro de "con pase" y del total, como siempre.

--  Darle su pase preferente con lo minimo: nombre, telefono (con lada,
--  opcional) y la nota. Se le crea su codigo CB.
create or replace function crear_pase_preferente(p_nombre text, p_telefono text default null, p_nota text default null)
returns table (codigo_corto text, nombre text, token text)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
#variable_conflict use_column
declare
  v_nombre   text := regexp_replace(trim(coalesce(p_nombre, '')), '\s+', ' ', 'g');
  v_telefono text := nullif(regexp_replace(coalesce(p_telefono, ''), '[^0-9+]', '', 'g'), '');
  v_nota     text := nullif(regexp_replace(trim(coalesce(p_nota, '')), '\s+', ' ', 'g'), '');
  v_persona  personas;
  v_pase     pases;
  v_codigo   text;
  v_intentos int := 0;
begin
  --  Seccion 61: tambien con la palomita de solo pases preferentes.
  perform exigir_algun_permiso(array['dar_pases', 'dar_pase_preferente']);

  if char_length(v_nombre) not between 2 and 80 then
    raise exception 'NOMBRE_INVALIDO';
  end if;
  if v_telefono is not null and v_telefono !~ '^\+[0-9]{8,15}$' then
    raise exception 'TELEFONO_INVALIDO';
  end if;
  if char_length(v_nota) > 200 then
    raise exception 'NOTA_MUY_LARGA';
  end if;

  --  Su codigo CB, como en el registro (5 numeros): si sale repetido, otro.
  loop
    v_codigo := 'CB-' || (10000 + floor(random() * 90000))::int::text;
    begin
      insert into personas (codigo_corto, nombre, telefono, sin_domicilio)
      values (v_codigo, v_nombre, v_telefono, true)
      returning * into v_persona;
      exit;
    exception when unique_violation then
      v_intentos := v_intentos + 1;
      if v_intentos > 50 then
        raise exception 'SIN_CODIGOS_DISPONIBLES';
      end if;
    end;
  end loop;

  insert into pases (persona_id, token, motivo, creado_por, preferente, nota)
  values (v_persona.id, encode(gen_random_bytes(24), 'hex'), 'Preferente', auth.uid(), true, v_nota)
  returning * into v_pase;

  return query select v_persona.codigo_corto, v_persona.nombre, v_pase.token;
end;
$$;

revoke execute on function crear_pase_preferente(text, text, text) from public, anon;
grant  execute on function crear_pase_preferente(text, text, text) to authenticated;


--  Volver preferente (o ya no) el pase de alguien, y cambiar su nota.
--  p_nota nula deja la que tenia; vacia la quita.
create or replace function marcar_pase_preferente(p_codigo text, p_preferente boolean, p_nota text default null)
returns boolean
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_nota text := regexp_replace(trim(coalesce(p_nota, '')), '\s+', ' ', 'g');
begin
  perform exigir_permiso('dar_pases');

  if char_length(v_nota) > 200 then
    raise exception 'NOTA_MUY_LARGA';
  end if;

  update pases pa
     set preferente = coalesce(p_preferente, false),
         nota       = case when p_nota is null then pa.nota else nullif(v_nota, '') end
    from personas p
   where p.id = pa.persona_id
     and upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo);

  if not found then
    raise exception 'PASE_NO_EXISTE';
  end if;

  return coalesce(p_preferente, false);
end;
$$;

revoke execute on function marcar_pase_preferente(text, boolean, text) from public, anon;
grant  execute on function marcar_pase_preferente(text, boolean, text) to authenticated;


-- ============================================================
--  51. LA FILA A PIE EN VIVO, PARA CUALQUIERA
-- ============================================================
--  Pedido del 26 de octubre de 2026: que cualquiera vea como va la fila a
--  pie de hoy aunque no tenga turno (la pagina /fila, y una tele en la
--  entrada): que turno va, cuantos esperan, cuantos ya recibieron y el
--  ultimo que paso. Solo numeros: nunca nombres, codigos ni senas.

--  Le crecio "empezada" y "segundos_por_turno" (seccion 57): antes de
--  empezar a entregar no va ningun turno, y cada cuantos segundos sale una
--  caja, para la espera aproximada. Pasa a plpgsql porque usa funciones de
--  la seccion 57, que se crean despues.
drop function if exists fila_a_pie_en_vivo();

create or replace function fila_a_pie_en_vivo()
returns table (
  hora       time,
  abre_en    timestamp,
  abierta    boolean,
  cerrada    boolean,
  terminada  boolean,
  --  El turno que va (el mas bajo que espera), o nulo si nadie espera o si
  --  todavia no empiezan a entregar.
  actual     int,
  --  El ultimo que recibio su caja.
  ultimo     int,
  atendidos  int,
  en_espera  int,
  --  Cuantos turnos se han dado hoy (sin los cancelados).
  total      int,
  --  Seccion 57: ya empezo la entrega, y cada cuantos segundos sale una caja
  --  (nulo mientras van menos de 5).
  empezada           boolean,
  segundos_por_turno int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
#variable_conflict use_column
begin
  return query
  with fila as (
    select b.id, b.hora, b.cerrado, b.terminada_en, d.a_pie_abre_en, d.cerrado as dia_cerrado,
           fila_empezo_en(b.id) as empezo
      from bloques b
      join dias_entrega d on d.fecha = b.fecha
     where b.fecha = current_date
       and b.fila = 'a_pie'
       and d.a_pie_abre_en is not null
  ),
  turnos as (
    select c.turno, c.estado, c.turno_saltado_en, c.usado_en
      from citas c
      join fila f on f.id = c.bloque_id
     where c.estado <> 'cancelada'
  )
  select f.hora,
         f.a_pie_abre_en at time zone 'America/Los_Angeles',
         now() >= f.a_pie_abre_en,
         f.cerrado or f.dia_cerrado or f.terminada_en is not null,
         f.dia_cerrado or f.terminada_en is not null,
         case when f.empezo is not null then
           (select min(t.turno) from turnos t
             where t.estado in ('reservada', 'llego') and t.turno_saltado_en is null)
         end::int,
         (select t.turno from turnos t
           where t.estado = 'entregada' order by t.usado_en desc nulls last, t.turno desc limit 1)::int,
         (select count(*) from turnos t where t.estado = 'entregada')::int,
         (select count(*) from turnos t
           where t.estado in ('reservada', 'llego') and t.turno_saltado_en is null)::int,
         (select count(*) from turnos t)::int,
         f.empezo is not null,
         ritmo_de_la_fila(f.id)
    from fila f;
end;
$$;

revoke execute on function fila_a_pie_en_vivo() from public;
grant  execute on function fila_a_pie_en_vivo() to anon, authenticated;


-- ============================================================
--  52. VOLUNTARIOS: SOLO LA ENTRADA, PASAR LISTA Y NOTA
-- ============================================================
--  Pedido del 26 de octubre de 2026: mucha gente no escaneaba su salida,
--  y algunos ni su entrada. Y una mejor forma de llevar a los voluntarios.
--
--  * Modo "solo la entrada" (configuracion voluntarios_modo, el de
--    arranque): al llegar se escanea su credencial y listo. Escanearla
--    otra vez dice que ya esta anotado y nunca lo saca, ni le abre otra
--    entrada ese dia (por costumbre la escanean al irse). La salida se
--    pone sola a la hora de salida de siempre (voluntarios_hora_salida,
--    6:30 PM de arranque), en cuanto pasa esa hora y alguien abre
--    Voluntarios o escanea; o antes, a mano, con "terminar el dia". Quien
--    se va temprano: "se fue temprano" (salida_temprana_voluntario).
--    Quien entro despues de la hora de salida se queda adentro ese dia; al
--    otro dia queda "sin salida", para corregirla.
--  * Modo "entrada y salida": como en la seccion 48.
--  * Pasar lista: la entrada de hoy de varios a la vez, a una hora (los que
--    llegaron y no escanearon). Lo hace quien atiende voluntarios.
--  * Anotar un dia pasado a varios a la vez, con entrada, salida y motivo.
--    Solo el administrador, como agregar una asistencia.
--  * Una nota interna por voluntario. En la lista, cuantos dias vino (en
--    total y en los ultimos 30).
--  * Cada asistencia guarda como se anoto (origen: qr, nombre, lista,
--    agregada o dia_pasado) y si su salida se puso sola.
--
--  El candado de siempre: cada voluntario se bloquea (for update) antes de
--  anotarle algo, asi que pasar lista y escanear al mismo tiempo no le
--  abren dos entradas (y el indice unico parcial de la seccion 48 lo
--  sostiene de todos modos).

alter table voluntarios add column if not exists nota  text;

alter table asistencias_voluntarios add column if not exists origen text;
alter table asistencias_voluntarios add column if not exists salida_automatica boolean not null default false;
alter table asistencias_voluntarios drop constraint if exists asistencias_voluntarios_origen_check;
alter table asistencias_voluntarios add constraint asistencias_voluntarios_origen_check
  check (origen is null or origen in ('qr', 'nombre', 'lista', 'agregada', 'dia_pasado'));

insert into configuracion (clave, valor, nota) values
  ('voluntarios_modo', 'solo_entrada',
   'Como se anota la asistencia de los voluntarios: solo_entrada (se escanea al llegar; ' ||
   'la salida se pone sola a la hora de salida) o entrada_salida (se escanea al llegar ' ||
   'y al irse). Se cambia en Voluntarios.'),
  ('voluntarios_hora_salida', '18:30',
   'Con solo_entrada: a que hora (San Diego, 24 horas) se pone sola la salida de quienes ' ||
   'siguen adentro. Se cambia en Voluntarios.')
on conflict (clave) do nothing;


--  "  Solo   puede los lunes " -> "Solo puede los lunes"; vacio, nulo.
create or replace function limpiar_texto_voluntario(p_texto text, p_maximo int, p_error text)
returns text
language plpgsql
immutable
set search_path = public, extensions, pg_temp
as $$
declare
  v_texto text := nullif(regexp_replace(trim(coalesce(p_texto, '')), '\s+', ' ', 'g'), '');
begin
  if char_length(v_texto) > p_maximo then
    raise exception '%', p_error;
  end if;
  return v_texto;
end;
$$;

revoke execute on function limpiar_texto_voluntario(text, int, text) from public, anon, authenticated;


--  El modo de hoy: solo_entrada (el de arranque) o entrada_salida.
create or replace function modo_voluntarios()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select case when (select c.valor from configuracion c where c.clave = 'voluntarios_modo') = 'entrada_salida'
              then 'entrada_salida' else 'solo_entrada' end;
$$;

--  La hora de salida de siempre (6:30 PM si no se ha escogido).
create or replace function hora_salida_voluntarios()
returns time
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce((select case when c.valor ~ '^([01]?[0-9]|2[0-3]):[0-5][0-9]$' then c.valor::time end
                     from configuracion c where c.clave = 'voluntarios_hora_salida'),
                  time '18:30');
$$;

revoke execute on function modo_voluntarios() from public, anon, authenticated;
revoke execute on function hora_salida_voluntarios() from public, anon, authenticated;


--  La salida que se pone sola (modo solo la entrada): a quien sigue adentro
--  de un dia cuya hora de salida ya paso, esa hora. Quien entro despues de
--  esa hora: si es de hoy sigue adentro; si es de otro dia, queda sin
--  salida. Devuelve cuantas salidas puso. En modo entrada y salida no hace
--  nada (ahi una entrada vieja abierta es un olvido, seccion 48).
create or replace function poner_salidas_automaticas()
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_hora    time := hora_salida_voluntarios();
  v_cuantos int;
begin
  if modo_voluntarios() <> 'solo_entrada' then
    return 0;
  end if;

  with salidas as (
    select a.id, ((a.entrada_en at time zone 'America/Los_Angeles')::date + v_hora)
                   at time zone 'America/Los_Angeles' as salida
      from asistencias_voluntarios a
     where a.estado = 'dentro'
  )
  update asistencias_voluntarios a
     set salida_en         = s.salida,
         estado            = 'salio',
         salida_automatica = true
    from salidas s
   where a.id = s.id
     and s.salida <= now()
     and s.salida > a.entrada_en;

  get diagnostics v_cuantos = row_count;

  update asistencias_voluntarios a
     set estado = 'sin_salida'
   where a.estado = 'dentro'
     and (a.entrada_en at time zone 'America/Los_Angeles')::date < current_date;

  return v_cuantos;
end;
$$;

revoke execute on function poner_salidas_automaticas() from public, anon, authenticated;


--  Al abrir Voluntarios: poner las salidas que ya tocan. Devuelve cuantas.
create or replace function voluntarios_al_dia()
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  perform exigir_atender_voluntarios();
  return poner_salidas_automaticas();
end;
$$;

revoke execute on function voluntarios_al_dia() from public, anon;
grant  execute on function voluntarios_al_dia() to authenticated;


--  Como se anota la asistencia: el modo y la hora de salida de siempre.
create or replace function ajustes_voluntarios()
returns table (modo text, hora_salida time)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  perform exigir_atender_voluntarios();
  return query select modo_voluntarios(), hora_salida_voluntarios();
end;
$$;

revoke execute on function ajustes_voluntarios() from public, anon;
grant  execute on function ajustes_voluntarios() to authenticated;


--  Cambiarlos: solo el administrador.
create or replace function guardar_ajustes_voluntarios(p_modo text, p_hora_salida time)
returns table (modo text, hora_salida time)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
#variable_conflict use_column
begin
  perform exigir_rol(array['admin']);

  if p_modo is null or p_modo not in ('solo_entrada', 'entrada_salida') then
    raise exception 'MODO_INVALIDO';
  end if;

  if p_hora_salida is null then
    raise exception 'HORA_INVALIDA';
  end if;

  insert into configuracion (clave, valor) values ('voluntarios_modo', p_modo)
  on conflict (clave) do update set valor = excluded.valor;

  insert into configuracion (clave, valor) values ('voluntarios_hora_salida', to_char(p_hora_salida, 'HH24:MI'))
  on conflict (clave) do update set valor = excluded.valor;

  return query select p_modo, date_trunc('minute', p_hora_salida::interval)::time;
end;
$$;

revoke execute on function guardar_ajustes_voluntarios(text, time) from public, anon;
grant  execute on function guardar_ajustes_voluntarios(text, time) to authenticated;


--  Se fue temprano: su salida de hoy, a esa hora (o ahora). Devuelve sus
--  minutos. Sirve en los dos modos.
create or replace function salida_temprana_voluntario(p_asistencia bigint, p_hora time default null)
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_a      asistencias_voluntarios;
  v_salida timestamptz := coalesce((current_date + p_hora) at time zone 'America/Los_Angeles', now());
begin
  perform exigir_atender_voluntarios();

  select * into v_a from asistencias_voluntarios a where a.id = p_asistencia for update;

  if v_a.id is null or v_a.estado <> 'dentro'
     or (v_a.entrada_en at time zone 'America/Los_Angeles')::date <> current_date then
    raise exception 'SIN_ENTRADA_ABIERTA';
  end if;

  if v_salida > now() then
    raise exception 'HORA_FUTURA';
  end if;

  if v_salida <= v_a.entrada_en then
    raise exception 'HORAS_INVALIDAS';
  end if;

  update asistencias_voluntarios a
     set salida_en = v_salida, salida_por = auth.uid(), estado = 'salio'
   where a.id = p_asistencia;

  return floor(extract(epoch from v_salida - v_a.entrada_en) / 60)::int;
end;
$$;

revoke execute on function salida_temprana_voluntario(bigint, time) from public, anon;
grant  execute on function salida_temprana_voluntario(bigint, time) to authenticated;


--  Pasar lista: la entrada de hoy, a esa hora (o ahora), de varios a la
--  vez. Por cada uno contesta:
--    ENTRADA    quedo anotado.
--    YA_ENTRO   ya estaba adentro.
--    YA_VINO    ya tiene una asistencia de hoy que termina despues de esa
--               hora (vino y se fue, o se encimaria).
--    INACTIVO   esta dado de baja.
--    NO_EXISTE  ese voluntario no existe.
create or replace function pasar_lista_voluntarios(p_voluntarios uuid[], p_hora time default null)
returns table (voluntario_id uuid, nombre text, resultado text, asistencia_id bigint)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
#variable_conflict use_column
declare
  v_entrada timestamptz := coalesce((current_date + p_hora) at time zone 'America/Los_Angeles', now());
  v_id      uuid;
  v_vol     voluntarios;
  v_asis    bigint;
begin
  perform exigir_atender_voluntarios();

  if coalesce(cardinality(p_voluntarios), 0) = 0 or cardinality(p_voluntarios) > 300 then
    raise exception 'LISTA_INVALIDA';
  end if;

  if v_entrada > now() then
    raise exception 'HORA_FUTURA';
  end if;

  perform poner_salidas_automaticas();

  for v_id in select distinct u from unnest(p_voluntarios) u where u is not null loop
    --  Bloquear al voluntario, como al escanear.
    select * into v_vol from voluntarios v where v.id = v_id for update;

    if v_vol.id is null then
      return query select v_id, null::text, 'NO_EXISTE'::text, null::bigint;
      continue;
    end if;

    if not v_vol.activo then
      return query select v_vol.id, v_vol.nombre, 'INACTIVO'::text, null::bigint;
      continue;
    end if;

    --  Una entrada abierta de otro dia (modo entrada y salida): se fue sin marcar.
    update asistencias_voluntarios a
       set estado = 'sin_salida'
     where a.voluntario_id = v_vol.id and a.estado = 'dentro'
       and (a.entrada_en at time zone 'America/Los_Angeles')::date < current_date;

    if exists (select 1 from asistencias_voluntarios a where a.voluntario_id = v_vol.id and a.estado = 'dentro') then
      return query select v_vol.id, v_vol.nombre, 'YA_ENTRO'::text, null::bigint;
      continue;
    end if;

    if exists (select 1 from asistencias_voluntarios a
                where a.voluntario_id = v_vol.id and a.estado <> 'anulada'
                  and coalesce(a.salida_en, a.entrada_en + interval '1 minute') > v_entrada) then
      return query select v_vol.id, v_vol.nombre, 'YA_VINO'::text, null::bigint;
      continue;
    end if;

    insert into asistencias_voluntarios (voluntario_id, entrada_en, entrada_por, origen)
    values (v_vol.id, v_entrada, auth.uid(), 'lista')
    returning id into v_asis;

    return query select v_vol.id, v_vol.nombre, 'ENTRADA'::text, v_asis;
  end loop;
end;
$$;

revoke execute on function pasar_lista_voluntarios(uuid[], time) from public, anon;
grant  execute on function pasar_lista_voluntarios(uuid[], time) to authenticated;


--  Un dia que no se escaneo (o casi nadie): la asistencia completa de
--  varios a la vez, con entrada, salida y motivo. Solo el administrador.
--  Por cada uno: ANOTADA, YA_VINO (se encima con otra suya) o NO_EXISTE.
--  Los dados de baja si se anotan: ese dia pudieron haber venido.
create or replace function anotar_dia_voluntarios(
  p_voluntarios uuid[],
  p_fecha       date,
  p_entrada     time,
  p_salida      time,
  p_motivo      text
)
returns table (voluntario_id uuid, nombre text, resultado text, asistencia_id bigint)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
#variable_conflict use_column
declare
  v_motivo  text := nullif(trim(coalesce(p_motivo, '')), '');
  v_entrada timestamptz := (p_fecha + p_entrada) at time zone 'America/Los_Angeles';
  v_salida  timestamptz := (p_fecha + p_salida) at time zone 'America/Los_Angeles';
  v_id      uuid;
  v_vol     voluntarios;
  v_asis    bigint;
begin
  perform exigir_rol(array['admin']);

  if v_motivo is null then
    raise exception 'MOTIVO_REQUERIDO';
  end if;

  if coalesce(cardinality(p_voluntarios), 0) = 0 or cardinality(p_voluntarios) > 300 then
    raise exception 'LISTA_INVALIDA';
  end if;

  if p_fecha is null or p_fecha < current_date - 400 then
    raise exception 'RANGO_INVALIDO';
  end if;

  if v_entrada is null or v_salida is null or v_salida <= v_entrada
     or v_salida - v_entrada > interval '16 hours' then
    raise exception 'HORAS_INVALIDAS';
  end if;

  if v_salida > now() then
    raise exception 'HORA_FUTURA';
  end if;

  for v_id in select distinct u from unnest(p_voluntarios) u where u is not null loop
    select * into v_vol from voluntarios v where v.id = v_id for update;

    if v_vol.id is null then
      return query select v_id, null::text, 'NO_EXISTE'::text, null::bigint;
      continue;
    end if;

    if exists (
      select 1
        from asistencias_voluntarios a
       where a.voluntario_id = v_vol.id
         and a.estado <> 'anulada'
         and tstzrange(a.entrada_en,
                       case when a.salida_en is not null then a.salida_en
                            when a.estado = 'dentro' then greatest(now(), a.entrada_en + interval '1 minute')
                            else a.entrada_en + interval '1 minute' end)
             && tstzrange(v_entrada, v_salida)
    ) then
      return query select v_vol.id, v_vol.nombre, 'YA_VINO'::text, null::bigint;
      continue;
    end if;

    insert into asistencias_voluntarios
      (voluntario_id, entrada_en, salida_en, estado, entrada_por, salida_por,
       corregida_por, corregida_en, motivo, origen)
    values
      (v_vol.id, v_entrada, v_salida, 'salio', auth.uid(), auth.uid(),
       auth.uid(), now(), left(v_motivo, 200), 'dia_pasado')
    returning id into v_asis;

    return query select v_vol.id, v_vol.nombre, 'ANOTADA'::text, v_asis;
  end loop;
end;
$$;

revoke execute on function anotar_dia_voluntarios(uuid[], date, time, time, text) from public, anon;
grant  execute on function anotar_dia_voluntarios(uuid[], date, time, time, text) to authenticated;


-- ============================================================
--  53. TURNO REPETIDO Y ENTREGA DE UN PASE A MANO
-- ============================================================
--  Pedido del 27 de octubre de 2026:
--
--  * Turno repetido: alguien saca un segundo turno (otra ventana, otro
--    telefono) y se forma con los dos. Desde el detalle del turno en el
--    escaner, la voluntaria cancela el que sobra (cancelar_turno_repetido)
--    y la persona se queda con el otro. No es "anular" (seccion 46): con
--    un turno anulado se puede sacar otro al final; con uno repetido, no
--    (desde ese telefono, sacar_turno_a_pie dice TURNO_REPETIDO). Su pagina
--    le dice que ese turno se cancelo porque ya tenia otro, y cual, si la
--    voluntaria lo escribio. Se puede regresar el mismo dia, por si se
--    cancelo el equivocado (deshacer_turno_repetido). Queda quien y cuando.
--  * Entrega de un pase a mano: se dieron pases nuevos y nadie escaneo su
--    caja. El administrador la marca, escogiendo el dia de entrega
--    (marcar_entrega_pase), como marcar_entregada_panel() con las citas:
--    con el mismo candado que el escaner, una sola caja por pase por dia,
--    y queda que fue a mano, quien y por que.

alter table citas add column if not exists turno_repetido_en  timestamptz;
alter table citas add column if not exists turno_repetido_por uuid;
--  El turno con el que se queda, si la voluntaria lo escribio.
alter table citas add column if not exists turno_se_queda     int;

alter table entregas_pase add column if not exists a_mano boolean not null default false;
alter table entregas_pase add column if not exists motivo text;


--  Cancelar el turno N de hoy porque la persona ya tiene otro (p_se_queda,
--  opcional: el que conserva). Solo uno que sigue esperando (o que llamaron
--  y no estaba): uno que ya recibio no se cancela (TURNO_NO_EXISTE). Con el
--  mismo cuidado que anular_turno: dos voluntarias al mismo tiempo cancelan
--  uno solo.
create or replace function cancelar_turno_repetido(p_turno int, p_se_queda int default null)
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_id uuid;
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('a_pie') then
    raise exception 'OTRA_FILA';
  end if;

  if p_se_queda is not null then
    if p_se_queda = p_turno then
      raise exception 'MISMO_TURNO';
    end if;

    if not exists (select 1
                     from citas c
                     join bloques b on b.id = c.bloque_id
                    where b.fecha = current_date
                      and b.fila = 'a_pie'
                      and c.turno = p_se_queda
                      and c.estado <> 'cancelada') then
      raise exception 'TURNO_QUE_QUEDA_NO_EXISTE';
    end if;
  end if;

  update citas c
     set estado             = 'cancelada',
         cancelada_en       = now(),
         cancelada_por      = auth.uid(),
         motivo_cancelacion = 'Turno repetido' || coalesce(': se queda con el turno ' || p_se_queda, ''),
         turno_repetido_en  = now(),
         turno_repetido_por = auth.uid(),
         turno_se_queda     = p_se_queda
    from bloques b
   where b.id = c.bloque_id
     and b.fecha = current_date
     and b.fila = 'a_pie'
     and c.turno = p_turno
     and c.estado in ('reservada', 'llego')
  returning c.id into v_id;

  if v_id is null then
    raise exception 'TURNO_NO_EXISTE';
  end if;

  return p_turno;
end;
$$;

revoke execute on function cancelar_turno_repetido(int, int) from public, anon;
grant  execute on function cancelar_turno_repetido(int, int) to authenticated;


--  Se cancelo el equivocado: el turno N de hoy vuelve a la fila, esperando.
create or replace function deshacer_turno_repetido(p_turno int)
returns int
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_id uuid;
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('a_pie') then
    raise exception 'OTRA_FILA';
  end if;

  update citas c
     set estado             = 'reservada',
         cancelada_en       = null,
         cancelada_por      = null,
         motivo_cancelacion = null,
         turno_repetido_en  = null,
         turno_repetido_por = null,
         turno_se_queda     = null
    from bloques b
   where b.id = c.bloque_id
     and b.fecha = current_date
     and b.fila = 'a_pie'
     and c.turno = p_turno
     and c.estado = 'cancelada'
     and c.turno_repetido_en is not null
  returning c.id into v_id;

  if v_id is null then
    raise exception 'TURNO_NO_EXISTE';
  end if;

  return p_turno;
end;
$$;

revoke execute on function deshacer_turno_repetido(int) from public, anon;
grant  execute on function deshacer_turno_repetido(int) to authenticated;


--  La caja de un pase que no se escaneo, en un dia de entrega (hoy o uno
--  pasado). Solo el administrador. p_fila: carro (de arranque) o a_pie.
--  Contesta MARCADA, o: FECHA_FUTURA, FILA_INVALIDA, NO_ES_DIA_DE_ENTREGA
--  (no hubo entrega ese dia, o se cancelo), PASE_NO_EXISTE, PASE_REVOCADO
--  (ya no tenia pase ese dia) o PASE_YA_ENTREGADO (ese dia ya recibio).
create or replace function marcar_entrega_pase(
  p_codigo text,
  p_fecha  date,
  p_fila   text default 'carro',
  p_motivo text default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_pase pases;
  v_fila text := coalesce(nullif(trim(p_fila), ''), 'carro');
begin
  perform exigir_rol(array['admin']);

  if p_fecha is null or p_fecha > current_date then
    raise exception 'FECHA_FUTURA';
  end if;

  if v_fila not in ('carro', 'a_pie') then
    raise exception 'FILA_INVALIDA';
  end if;

  --  Un dia de entrega que no se cancelo (los de antes de dias_entrega
  --  solo tienen horarios).
  if not (exists (select 1 from dias_entrega d where d.fecha = p_fecha and not d.cerrado)
          or (not exists (select 1 from dias_entrega d where d.fecha = p_fecha)
              and exists (select 1 from bloques b where b.fecha = p_fecha))) then
    raise exception 'NO_ES_DIA_DE_ENTREGA';
  end if;

  --  El mismo candado que registrar_entrega(): si justo lo estan
  --  escaneando, uno espera al otro y ya ve la caja dada.
  select pa.* into v_pase
    from pases pa
    join personas p on p.id = pa.persona_id
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
   order by pa.activo desc, pa.creado_en desc
   limit 1
     for update of pa;

  if v_pase.id is null then
    raise exception 'PASE_NO_EXISTE';
  end if;

  --  Ya se lo habian quitado ese dia. (Uno dado despues si se puede: a
  --  veces se le da la caja y el pase se registra al otro dia.)
  if not v_pase.activo and (v_pase.revocado_en at time zone 'America/Los_Angeles')::date <= p_fecha then
    raise exception 'PASE_REVOCADO';
  end if;

  if exists (select 1 from entregas_pase e where e.pase_id = v_pase.id and e.fecha = p_fecha) then
    raise exception 'PASE_YA_ENTREGADO';
  end if;

  insert into entregas_pase (pase_id, fecha, usuario_id, fila, a_mano, motivo)
  values (v_pase.id, p_fecha, auth.uid(), v_fila, true,
          left(nullif(regexp_replace(trim(coalesce(p_motivo, '')), '\s+', ' ', 'g'), ''), 200));

  return 'MARCADA';
end;
$$;

revoke execute on function marcar_entrega_pase(text, date, text, text) from public, anon;
grant  execute on function marcar_entrega_pase(text, date, text, text) to authenticated;


-- ============================================================
--  54. CORREOS: CONFIRMACION, ENTREGA CANCELADA O MOVIDA, Y BOLETIN
-- ============================================================
--  Decision del 28 de octubre de 2026 (el pastor autorizo el gasto de
--  Amazon SES):
--
--    * Cada cita nueva con correo deja anotada su confirmacion, que lleva
--      su QR dentro. Cuando la iglesia cancela o mueve la entrega de un dia
--      (seccion 36), cancelar_entrega() y mover_entrega() anotan el aviso de
--      cada cita que tocaron, ahi mismo.
--    * Se anota en la misma operacion que la cita, en la tabla correos. La
--      funcion enviar-correos (supabase/functions) los toma cada minuto y
--      los manda por Amazon SES. Si Amazon falla, la cita no se pierde ni
--      se traba: el correo se queda pendiente y se reintenta.
--    * Nadie los contesta: el correo dice que no se responda y da el
--      telefono de la iglesia.
--    * El boletin (informacion general) es aparte y solo con permiso: la
--      casilla del registro va sin marcar. Se guarda el correo, el idioma y
--      cuando dio el permiso. Sin la casilla no se anota nada.
--
--  Ni el navegador ni el panel leen estas tablas: solo la funcion que manda
--  los correos (service_role). Guia: docs/correos.md

--  Vietnamita tambien, y desde el 5 de noviembre de 2026 chino, tagalo,
--  coreano, criollo haitiano, ruso, somali y frances: el correo sale en el
--  idioma en que se registro.
alter table personas drop constraint if exists personas_idioma_check;
alter table personas add constraint personas_idioma_check check (idioma in ('es', 'en', 'vi', 'zh', 'tl', 'ko', 'ht', 'ru', 'so', 'fr'));

create table if not exists correos (
  id          uuid primary key default gen_random_uuid(),
  cita_id     uuid not null references citas(id) on delete cascade,
  tipo        text not null check (tipo in ('confirmacion', 'entrega_cancelada', 'entrega_movida')),
  --  pendiente -> enviando -> enviado. fallo: ya no se reintenta. omitido:
  --  ya no tocaba (la cita se cancelo antes de salir, o su fecha ya paso).
  estado      text not null default 'pendiente'
              check (estado in ('pendiente', 'enviando', 'enviado', 'fallo', 'omitido')),
  intentos    int not null default 0,
  creado_en   timestamptz not null default now(),
  tomado_en   timestamptz,
  enviado_en  timestamptz,
  id_mensaje  text,
  error       text,
  --  Un correo de cada tipo por cita: repetir el registro no manda dos.
  unique (cita_id, tipo)
);

create index if not exists idx_correos_por_enviar on correos (creado_en)
  where estado in ('pendiente', 'enviando');

alter table correos enable row level security;
revoke all on correos from anon, authenticated;

create table if not exists boletin (
  id          uuid primary key default gen_random_uuid(),
  --  En minusculas: el mismo correo escrito distinto es la misma persona.
  email       text not null unique,
  idioma      text not null default 'es' check (idioma in ('es', 'en', 'vi', 'zh', 'tl', 'ko', 'ht', 'ru', 'so', 'fr')),
  persona_id  uuid references personas(id) on delete set null,
  aceptado_en timestamptz not null default now(),
  baja_en     timestamptz,
  --  Para el enlace "darme de baja" que llevara cada boletin.
  token_baja  text not null unique default encode(extensions.gen_random_bytes(18), 'hex')
);

alter table boletin enable row level security;
revoke all on boletin from anon, authenticated;


--  La casilla del registro (registrar_y_reservar). Quien se habia dado de
--  baja y vuelve a palomear, da su permiso otra vez.
create or replace function anotar_en_boletin(p_email text, p_idioma text, p_persona uuid)
returns void
language sql
security definer
set search_path = public, extensions, pg_temp
as $$
  insert into boletin (email, idioma, persona_id)
  values (lower(trim(p_email)),
          case when p_idioma in ('es', 'en', 'vi', 'zh', 'tl', 'ko', 'ht', 'ru', 'so', 'fr') then p_idioma else 'es' end,
          p_persona)
  on conflict (email) do update
     set idioma      = excluded.idioma,
         persona_id  = excluded.persona_id,
         aceptado_en = case when boletin.baja_en is not null then now() else boletin.aceptado_en end,
         baja_en     = null;
$$;

revoke execute on function anotar_en_boletin(text, text, uuid) from public, anon, authenticated;


--  Cada cita nueva con correo: su confirmacion. Cubre el registro publico,
--  el del panel y los acompanantes; el turno a pie sin datos no tiene correo.
create or replace function anotar_confirmacion()
returns trigger
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  if new.estado = 'reservada'
     and exists (select 1 from personas p
                  where p.id = new.persona_id and nullif(trim(p.email), '') is not null) then
    insert into correos (cita_id, tipo) values (new.id, 'confirmacion')
    on conflict (cita_id, tipo) do nothing;
  end if;
  return null;
end;
$$;

revoke execute on function anotar_confirmacion() from public, anon, authenticated;

drop trigger if exists citas_anotar_confirmacion on citas;
create trigger citas_anotar_confirmacion
  after insert on citas
  for each row execute function anotar_confirmacion();


--  Para la funcion que los manda: toma hasta p_limite pendientes, los marca
--  "enviando" y devuelve lo necesario para armar cada correo. Dos vueltas
--  al mismo tiempo no toman el mismo (skip locked). Uno que se quedo
--  "enviando" mas de 10 minutos (la funcion se cayo) se vuelve a tomar.
create or replace function correos_por_enviar(p_limite int default 50)
returns table (
  id             uuid,
  tipo           text,
  email          text,
  idioma         text,
  nombre         text,
  fecha          date,
  hora           time,
  fila           text,
  turno          int,
  codigo_corto   text,
  token_qr       text,
  fecha_anterior date,
  mensaje        text
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
#variable_conflict use_column
begin
  --  Lo que ya no toca: la confirmacion de una cita que se cancelo antes de
  --  salir, cualquier aviso de una fecha que ya paso (si SES tardo en estar
  --  listo, no salen correos viejos) o una persona que ya no tiene correo.
  update correos co
     set estado = 'omitido'
    from citas c, personas p, bloques b
   where c.id = co.cita_id
     and p.id = c.persona_id
     and b.id = c.bloque_id
     and co.estado = 'pendiente'
     and ((co.tipo = 'confirmacion' and c.estado not in ('reservada', 'llego'))
          or b.fecha < current_date
          or nullif(trim(p.email), '') is null);

  --  Se quedo "enviando" en su quinto intento: ya no se reintenta.
  update correos co
     set estado = 'fallo',
         error  = coalesce(co.error, 'Sin respuesta de la funcion que los manda')
   where co.estado = 'enviando'
     and co.tomado_en < now() - interval '10 minutes'
     and co.intentos >= 5;

  return query
  with tomados as (
    update correos co
       set estado    = 'enviando',
           intentos  = co.intentos + 1,
           tomado_en = now()
     where co.id in (
             select x.id
               from correos x
              where (x.estado = 'pendiente'
                     or (x.estado = 'enviando' and x.tomado_en < now() - interval '10 minutes'))
                and x.intentos < 5
              order by x.creado_en
              limit greatest(coalesce(p_limite, 50), 1)
                for update skip locked)
    returning co.id, co.cita_id, co.tipo
  )
  select t.id, t.tipo, trim(p.email), p.idioma, coalesce(nullif(p.nombres, ''), p.nombre),
         b.fecha, b.hora, b.fila, c.turno, p.codigo_corto, c.token_qr,
         --  Si se movio: de que fecha venia.
         (select bo.fecha
            from movimientos_cita m
            join bloques bo on bo.id = m.de_bloque_id
           where m.cita_id = c.id and m.origen = 'incidencia'
           order by m.creado_en desc
           limit 1),
         --  Lo que escribio el pastor al cancelar o mover, si escribio algo.
         (select i.mensaje
            from incidencias i
           where i.retirada_en is null
             and ((t.tipo = 'entrega_cancelada' and i.tipo = 'cancelada' and i.fecha = b.fecha)
               or (t.tipo = 'entrega_movida' and i.tipo = 'movida' and i.fecha_nueva = b.fecha))
           order by i.creada_en desc
           limit 1)
    from tomados t
    join citas    c on c.id = t.cita_id
    join personas p on p.id = c.persona_id
    join bloques  b on b.id = c.bloque_id;
end;
$$;

revoke execute on function correos_por_enviar(int) from public, anon, authenticated;
grant  execute on function correos_por_enviar(int) to service_role;


--  Lo que paso con un correo que se tomo. Si Amazon fallo, vuelve a
--  pendiente; al quinto intento, o si Amazon lo rechaza (correo mal
--  escrito), queda en fallo y ya no se reintenta.
create or replace function marcar_correo(
  p_id         uuid,
  p_enviado    boolean,
  p_id_mensaje text    default null,
  p_error      text    default null,
  p_definitivo boolean default false
)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_estado text;
begin
  update correos co
     set estado     = case
                        when p_enviado then 'enviado'
                        when coalesce(p_definitivo, false) or co.intentos >= 5 then 'fallo'
                        else 'pendiente'
                      end,
         enviado_en = case when p_enviado then now() else co.enviado_en end,
         id_mensaje = case when p_enviado then p_id_mensaje else co.id_mensaje end,
         error      = case when p_enviado then null else left(p_error, 500) end
   where co.id = p_id
     and co.estado = 'enviando'
  returning co.estado into v_estado;

  return coalesce(v_estado, 'NO_SE_ESTABA_ENVIANDO');
end;
$$;

revoke execute on function marcar_correo(uuid, boolean, text, text, boolean) from public, anon, authenticated;
grant  execute on function marcar_correo(uuid, boolean, text, text, boolean) to service_role;


-- ============================================================
--  55. EL ESCANER: CUANTAS CAJAS VAN HOY
-- ============================================================
--  Arriba de la camara (5 de noviembre de 2026): cuantas cajas van hoy en
--  todas las filas (lo que se le reporta al banco de alimentos), cuantas en
--  la fila de quien escanea y, en esa fila, cuantas citas faltan por llegar.
--  Es lo que el equipo pregunta todo el dia.
--
--  Solo numeros, nada de nadie: la puede usar cualquiera que escanee, sin
--  la palomita de "Citas de hoy" que pide resumen_del_dia(). Las cajas son
--  las mismas que suma Citas de hoy en "Juntas": citas entregadas, entradas
--  sin cita (sin las anuladas) y pases.

create or replace function cajas_de_hoy(p_fila text default null)
returns table (
  cajas       int,
  cajas_fila  int,
  faltan_fila int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if p_fila is not null and p_fila not in ('carro', 'a_pie') then
    raise exception 'FILA_INVALIDA';
  end if;

  return query
  with de_hoy as (
    select b.fila, c.estado
      from citas c
      join bloques b on b.id = c.bloque_id
     where b.fecha = current_date
  ), entregadas as (
    select d.fila from de_hoy d where d.estado = 'entregada'
    union all
    select s.fila from entradas_sin_cita s where s.fecha = current_date and s.anulada_en is null
    union all
    select e.fila from entregas_pase e where e.fecha = current_date
  )
  select (select count(*)::int from entregadas),
         (select count(*)::int from entregadas x where p_fila is null or x.fila = p_fila),
         (select count(*)::int from de_hoy d
           where d.estado in ('reservada', 'llego') and (p_fila is null or d.fila = p_fila));
end;
$$;

revoke execute on function cajas_de_hoy(text) from public, anon;
grant  execute on function cajas_de_hoy(text) to authenticated;


-- ============================================================
--  56. ¿YA VINISTE ANTES? EL MISMO CODIGO, SIN LLENAR TODO OTRA VEZ
-- ============================================================
--  Pedido del 5 de noviembre de 2026: la gente (muchos adultos mayores)
--  llenaba cada vez nombre, telefono, correo y domicilio completo. Con su
--  codigo CB y su telefono se usa la persona que ya existe: los mismos datos
--  y el MISMO codigo CB (antes cada registro daba uno nuevo). Y la regla de
--  una cita por semana ya la reconoce.
--
--  Privacidad (parte de la comunidad tiene estatus migratorio delicado): sus
--  datos NUNCA llegan a la pantalla. abrir_mis_datos() solo dice su nombre y
--  la inicial del apellido ("Maria P.") para que confirme que es ella, y da
--  una llave de 15 minutos; registrar_y_reservar() usa la persona adentro de
--  la base.
--
--  Adivinar codigos: 5 intentos mal con un mismo telefono lo frenan 15
--  minutos. Se cuentan aqui y no en registrar_y_reservar() porque esa avisa
--  con un error, y un error deshace la cuenta.

create table if not exists llaves_persona (
  llave      text primary key default encode(extensions.gen_random_bytes(24), 'hex'),
  persona_id uuid not null references personas(id) on delete cascade,
  creada_en  timestamptz not null default now(),
  vence_en   timestamptz not null default now() + interval '15 minutes'
);

create index if not exists idx_llaves_persona_vence on llaves_persona (vence_en);

alter table llaves_persona enable row level security;
revoke all on llaves_persona from anon, authenticated;

create table if not exists intentos_mis_datos (
  telefono      text primary key,
  fallidos      int not null default 0,
  primer_fallo  timestamptz,
  frenado_hasta timestamptz
);

alter table intentos_mis_datos enable row level security;
revoke all on intentos_mis_datos from anon, authenticated;


create or replace function abrir_mis_datos(p_codigo text, p_telefono text)
returns table (
  resultado text,   -- LISTO, NO_COINCIDE o DEMASIADOS_INTENTOS
  nombre    text,   -- solo con LISTO: "Maria P."
  llave     text,   -- solo con LISTO: va a registrar_y_reservar()
  segundos  int     -- con DEMASIADOS_INTENTOS: cuanto falta
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
#variable_conflict use_column
declare
  v_tel     text := trim(coalesce(p_telefono, ''));
  v_freno   intentos_mis_datos;
  v_persona personas;
  v_llave   text;
begin
  select * into v_freno from intentos_mis_datos i where i.telefono = v_tel for update;

  if v_freno.frenado_hasta > now() then
    return query select 'DEMASIADOS_INTENTOS'::text, null::text, null::text,
                        ceil(extract(epoch from v_freno.frenado_hasta - now()))::int;
    return;
  end if;

  if v_tel ~ '^\+[1-9][0-9]{6,14}$' then
    select p.* into v_persona
      from personas p
     where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
       and p.telefono = v_tel
       and not p.anonima
     limit 1;
  end if;

  if v_persona.id is null then
    insert into intentos_mis_datos as i (telefono, fallidos, primer_fallo)
    values (v_tel, 1, now())
    on conflict (telefono) do update
       set fallidos     = case when i.primer_fallo is null or i.primer_fallo < now() - interval '15 minutes'
                               then 1 else i.fallidos + 1 end,
           primer_fallo = case when i.primer_fallo is null or i.primer_fallo < now() - interval '15 minutes'
                               then now() else i.primer_fallo end
    returning * into v_freno;

    if v_freno.fallidos >= 5 then
      update intentos_mis_datos i
         set frenado_hasta = now() + interval '15 minutes',
             fallidos      = 0,
             primer_fallo  = null
       where i.telefono = v_tel;
      return query select 'DEMASIADOS_INTENTOS'::text, null::text, null::text, 900;
      return;
    end if;

    return query select 'NO_COINCIDE'::text, null::text, null::text, null::int;
    return;
  end if;

  delete from intentos_mis_datos i where i.telefono = v_tel;
  --  Las llaves viejas no se quedan.
  delete from llaves_persona l where l.vence_en < now() - interval '1 day';

  insert into llaves_persona as l (persona_id) values (v_persona.id) returning l.llave into v_llave;

  return query
    select 'LISTO'::text,
           trim(coalesce(nullif(v_persona.nombres, ''), split_part(v_persona.nombre, ' ', 1))
                || coalesce(' ' || nullif(left(coalesce(v_persona.apellidos, ''), 1), '') || '.', '')),
           v_llave,
           null::int;
end;
$$;

revoke execute on function abrir_mis_datos(text, text) from public;
grant  execute on function abrir_mis_datos(text, text) to anon, authenticated;


-- ============================================================
--  57. LA FILA A PIE: EMPEZAR A ENTREGAR Y LA ESPERA APROXIMADA
-- ============================================================
--  Pedido del 5 de noviembre de 2026:
--
--  * En cuanto alguien sacaba el turno 1, la fila decia "va el 1" (y a
--    quien tenia el 1 le sonaba "es tu turno") aunque todavia no se
--    entregaba nada. Ahora la entrega empieza cuando la voluntaria toca
--    "Empezar a entregar" (empezar_fila_a_pie), o sola con la primera caja
--    que se entrega o el primer "no se presento", si se le olvido. Hasta
--    entonces no va ningun turno: quien espera ve "Todavia no empezamos".
--  * La espera aproximada: el promedio entre una caja y la siguiente (las
--    ultimas 10 de la fila a pie) por cuantos tiene antes. Es un promedio,
--    no una hora, y la pagina lo dice asi.
--
--  Lo usan turno_de_cita(), fila_a_pie_en_vivo() y fila_de_turnos(). No
--  toca registrar_entrega(): la entrega no escribe nada nuevo, todo se
--  calcula al preguntar.

alter table bloques add column if not exists empezada_en timestamptz;

--  Cuando empezo la entrega de una fila: con el boton, o la primera caja
--  entregada o el primer "no se presento". Nulo si todavia no empieza.
create or replace function fila_empezo_en(p_bloque uuid)
returns timestamptz
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
           b.empezada_en,
           (select least(min(c.usado_en) filter (where c.estado = 'entregada'), min(c.turno_saltado_en))
              from citas c
             where c.bloque_id = b.id))
    from bloques b
   where b.id = p_bloque;
$$;

revoke execute on function fila_empezo_en(uuid) from public, anon, authenticated;


--  Cada cuantos segundos sale una caja en esa fila: el promedio entre una
--  entrega y la siguiente, con las ultimas 10. Solo las ultimas, para que
--  siga el paso de ahorita y una pausa de hace rato ya no pese. Nulo
--  mientras van menos de 5: con dos o tres, una familia que pasa junta lo
--  echaria a perder.
create or replace function ritmo_de_la_fila(p_bloque uuid)
returns int
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with ultimas as (
    select c.usado_en
      from citas c
     where c.bloque_id = p_bloque
       and c.estado = 'entregada'
       and c.usado_en is not null
     order by c.usado_en desc
     limit 10
  )
  select case
           when count(*) >= 5
           then round(extract(epoch from (max(u.usado_en) - min(u.usado_en))) / (count(*) - 1))::int
         end
    from ultimas u;
$$;

revoke execute on function ritmo_de_la_fila(uuid) from public, anon, authenticated;


--  "Empezar a entregar" en la fila a pie de hoy: quien espera lo ve en su
--  telefono y el turno 1 pasa a ser el que va. La voluntaria de la fila a
--  pie o el administrador. Con p_empezada = false se deshace (si se toco
--  antes de tiempo); si ya se entrego alguna caja, la fila sigue empezada.
create or replace function empezar_fila_a_pie(p_empezada boolean default true)
returns boolean
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_empezada boolean := coalesce(p_empezada, true);
  v_id       uuid;
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if not puede_escanear_fila('a_pie') then
    raise exception 'OTRA_FILA';
  end if;

  update bloques b
     set empezada_en = case when v_empezada then coalesce(b.empezada_en, now()) end
   where b.fecha = current_date
     and b.fila = 'a_pie'
  returning b.id into v_id;

  if v_id is null then
    raise exception 'FILA_A_PIE_NO_EXISTE';
  end if;

  return v_empezada;
end;
$$;

revoke execute on function empezar_fila_a_pie(boolean) from public, anon;
grant  execute on function empezar_fila_a_pie(boolean) to authenticated;

-- ============================================================
--  58. LA LISTA DE QUIENES RECIBIERON (EXCEL, PDF Y CSV)
-- ============================================================
--  Pedido del 9 de noviembre de 2026: el pastor necesita demostrarle al
--  banco de alimentos y a quienes apoyan que la comida si se entrega: la
--  lista de quienes recibieron (lo que se escaneo), dia por dia, con sus
--  datos. Sale de Reportes, de las fechas que se escojan.
--
--  * Solo administradores: trae nombre, telefono, correo y domicilio.
--    Aunque un voluntario tenga "Ver reportes", esta lista no la baja.
--  * Dos versiones. El aviso de privacidad promete "no la compartimos con
--    nadie": la completa es para uso interno; la de compartir (p_version
--    = 'compartir') sale de aqui SIN telefono, correo ni calle, para que
--    no dependa de que la pantalla los quite.
--  * Queda anotado quien la bajo, cuando, de que fechas, que incluia y
--    que version (descargas_lista).
--  * Recibieron: las citas entregadas (por el dia en que se entregaron) y
--    los pases permanentes. Aparte, si se piden: los que tenian cita en
--    carro y no vinieron (solo dias que ya pasaron) y la fila a pie (casi
--    siempre "Turno 12" y su codigo: ahi no se dan datos). "Entro sin
--    cita" no va: no hay persona registrada.

create table if not exists descargas_lista (
  id            uuid primary key default gen_random_uuid(),
  usuario_id    uuid not null,
  descargada_en timestamptz not null default now(),
  desde         date not null,
  hasta         date not null,
  incluye       text[] not null,
  version       text not null check (version in ('completa', 'compartir')),
  renglones     int not null
);

alter table descargas_lista enable row level security;

create or replace function lista_de_personas(
  p_desde        date,
  p_hasta        date,
  p_recibieron   boolean default true,
  p_no_vinieron  boolean default false,
  p_a_pie        boolean default false,
  p_version      text    default 'completa'
)
returns table (
  fecha            date,
  fila             text,
  situacion        text,
  tipo             text,
  codigo_corto     text,
  nombres          text,
  apellidos        text,
  nombre           text,
  telefono         text,
  email            text,
  calle            text,
  numero_exterior  text,
  numero_interior  text,
  colonia          text,
  direccion        text,
  ciudad           text,
  municipio        text,
  estado_domicilio text,
  codigo_postal    text,
  pais             text,
  hora_cita        time,
  recibio_en       timestamp,
  turno            int,
  en_carro_de      text
)
language plpgsql
volatile
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
#variable_conflict use_column
declare
  v_completa boolean;
  v_n        int;
begin
  perform exigir_rol(array['admin']);

  if p_desde is null or p_hasta is null or p_desde > p_hasta then
    raise exception 'RANGO_INVALIDO';
  end if;

  if p_hasta - p_desde > 366 then
    raise exception 'RANGO_MUY_LARGO';
  end if;

  if p_version is null or p_version not in ('completa', 'compartir') then
    raise exception 'VERSION_INVALIDA';
  end if;

  v_completa := p_version = 'completa';

  --  Con la zona de San Diego puesta, usado_en::date es la fecha de San Diego.
  return query
  with filas as (
    --  Recibieron con su cita (el acompanante tambien: su propio QR, su caja).
    select c.usado_en::date as dia, b.fila as fila_, 'recibio'::text as sit,
           case when c.acompana_a is not null then 'acompanante' else 'cita' end as tip,
           c.persona_id, b.hora, c.usado_en as cuando, c.turno as turno_, c.acompana_a
      from citas c
      join bloques b on b.id = c.bloque_id
     where coalesce(p_recibieron, true)
       and c.estado = 'entregada'
       and c.usado_en::date between p_desde and p_hasta
       and (b.fila = 'carro' or coalesce(p_a_pie, false))
    union all
    --  Recibieron con su pase permanente.
    select e.fecha, e.fila, 'recibio', 'pase', pa.persona_id, null::time, e.entregada_en, null::int, null::uuid
      from entregas_pase e
      join pases pa on pa.id = e.pase_id
     where coalesce(p_recibieron, true)
       and e.fecha between p_desde and p_hasta
       and (e.fila = 'carro' or coalesce(p_a_pie, false))
    union all
    --  Tenian cita en carro y no vinieron (de dias que ya pasaron).
    select b.fecha, b.fila, 'no_vino',
           case when c.acompana_a is not null then 'acompanante' else 'cita' end,
           c.persona_id, b.hora, null::timestamptz, c.turno, c.acompana_a
      from citas c
      join bloques b on b.id = c.bloque_id
     where coalesce(p_no_vinieron, false)
       and b.fila = 'carro'
       and b.fecha between p_desde and p_hasta
       and b.fecha < current_date
       and c.estado in ('no_asistio', 'reservada', 'llego')
  )
  select f.dia,
         f.fila_,
         f.sit,
         f.tip,
         pe.codigo_corto,
         pe.nombres,
         pe.apellidos,
         pe.nombre,
         case when v_completa then pe.telefono end,
         case when v_completa then pe.email end,
         case when v_completa then pe.calle end,
         case when v_completa then pe.numero_exterior end,
         case when v_completa then pe.numero_interior end,
         case when v_completa then pe.colonia end,
         case when v_completa then pe.direccion end,
         pe.ciudad,
         pe.municipio,
         pe.estado,
         pe.codigo_postal,
         pe.pais,
         f.hora,
         f.cuando::timestamp,
         f.turno_,
         (select pd.codigo_corto from citas cd join personas pd on pd.id = cd.persona_id where cd.id = f.acompana_a)
    from filas f
    join personas pe on pe.id = f.persona_id
   order by f.dia, f.sit, f.fila_,
            lower(coalesce(nullif(trim(pe.apellidos), ''), pe.nombre)),
            lower(coalesce(pe.nombres, '')),
            f.turno_;

  get diagnostics v_n = row_count;

  insert into descargas_lista (usuario_id, desde, hasta, incluye, version, renglones)
  values (
    auth.uid(), p_desde, p_hasta,
    array_remove(array[
      case when coalesce(p_recibieron, true) then 'recibieron' end,
      case when coalesce(p_no_vinieron, false) then 'no_vinieron' end,
      case when coalesce(p_a_pie, false) then 'a_pie' end
    ], null),
    p_version, v_n
  );
end;
$$;

revoke execute on function lista_de_personas(date, date, boolean, boolean, boolean, text) from public, anon;
grant  execute on function lista_de_personas(date, date, boolean, boolean, boolean, text) to authenticated;

-- ============================================================
--  59. LA FILA A PIE: LA PERSONA CAMBIA O CANCELA SU TURNO
-- ============================================================
--  Pedido del 10 de noviembre de 2026:
--
--  * Lo llamaron y no estaba, o la voluntaria le anulo el turno: desde su
--    telefono saca uno nuevo, al final de la fila, de un solo toque. Antes
--    eran dos: "Sacar un turno nuevo" lo regresaba al inicio y ahi otra
--    vez "Sacar mi turno" (y, si ese dia se pedia, otra vez el codigo del
--    dia; ya lo habia escrito para su primer turno). Si su turno todavia
--    valia (lo llamaron pero no se ha anulado), el viejo se cancela en el
--    mismo paso: nunca quedan dos turnos vivos. La pagina pregunta antes.
--  * Cancelar su propio turno, como la cita en carro: cancelar_mi_cita()
--    (el token es la prueba de que el turno es suyo). No hace falta otra.
--  * En el escaner, la busqueda de turnos ensena tambien los cancelados y
--    a cual se cambio cada uno (turnos_a_pie_de_hoy, seccion 46), en vez
--    de decir "no hay un turno de hoy con eso".
--
--  Lo de siempre se respeta: un turno vivo por telefono, y si a ese
--  telefono ya se le anularon dos turnos hoy, ya no saca otro (seccion 46).

alter table citas add column if not exists turno_cambiado_en timestamptz;
alter table citas add column if not exists turno_cambiado_a  int;

--  Responde con un resultado, como sacar_turno_a_pie():
--    NUEVO            su turno nuevo, al final (el viejo se cancelo si valia)
--    YA_TENIA         ya tiene otro turno hoy (el doble toque): ese mismo
--    AUN_VALE         todavia no lo llaman: su turno vale, no se cambia
--    YA_RECIBIO       ya recibio con ese turno
--    CANCELADA        el turno se cancelo (lo cancelo la persona, o el dia)
--    TURNO_REPETIDO   se cancelo porque tenia otro turno (seccion 53)
--    TURNOS_ANULADOS  a ese telefono ya se le anularon dos turnos hoy
--    CERRADA          ya no se dan turnos hoy, o la fila termino
--    NO_EXISTE        no es un turno a pie de hoy
create or replace function cambiar_mi_turno(p_token text)
returns table (
  resultado      text,
  token_qr       text,
  codigo         text,
  turno          int,
  turno_anterior int
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
#variable_conflict use_column
declare
  v_vieja    citas;
  v_bloque   bloques;
  v_disp     text;
  v_otra     citas;
  v_nueva    citas;
  v_cerrado  boolean;
  v_anulados int;
begin
  select c.* into v_vieja
    from citas c
    join bloques b on b.id = c.bloque_id
   where c.token_qr = p_token
     and c.turno is not null
     and b.fila = 'a_pie'
     and b.fecha = current_date;

  if v_vieja.id is null then
    return query select 'NO_EXISTE'::text, null::text, null::text, null::int, null::int;
    return;
  end if;

  --  El candado de sacar_turno_a_pie(): dos toques seguidos no sacan dos
  --  turnos. Sin telefono (se lo dio una voluntaria), el de su cita.
  v_disp := coalesce(v_vieja.dispositivo_id, 'cita:' || v_vieja.id::text);
  perform pg_advisory_xact_lock(hashtext('turno-a-pie:' || v_disp || ':' || current_date::text));

  --  Y el de registrar_entrega(): si justo lo estan escaneando, uno espera
  --  al otro. Se vuelve a leer ya con el candado.
  select c.* into v_vieja from citas c where c.id = v_vieja.id for update;
  select b.* into v_bloque from bloques b where b.id = v_vieja.bloque_id;

  --  El doble toque: el primero ya le dio su turno nuevo.
  select c.* into v_otra
    from citas c
   where c.bloque_id = v_bloque.id
     and c.dispositivo_id = v_disp
     and c.id <> v_vieja.id
     and c.estado in ('reservada', 'llego', 'entregada')
   order by c.creada_en desc
   limit 1;

  if v_otra.id is not null then
    return query select 'YA_TENIA'::text, v_otra.token_qr, p.codigo_corto, v_otra.turno, v_vieja.turno
                   from personas p where p.id = v_otra.persona_id;
    return;
  end if;

  if v_vieja.estado = 'entregada' then
    return query select 'YA_RECIBIO'::text, null::text, null::text, null::int, v_vieja.turno;
    return;
  end if;

  if v_vieja.turno_repetido_en is not null then
    return query select 'TURNO_REPETIDO'::text, null::text, null::text, null::int, v_vieja.turno;
    return;
  end if;

  if v_vieja.estado = 'cancelada' and v_vieja.turno_anulado_en is null then
    return query select 'CANCELADA'::text, null::text, null::text, null::int, v_vieja.turno;
    return;
  end if;

  --  Todavia no lo llaman: su turno vale. Cambiarlo seria perder su lugar.
  if v_vieja.estado in ('reservada', 'llego') and v_vieja.turno_saltado_en is null then
    return query select 'AUN_VALE'::text, null::text, null::text, null::int, v_vieja.turno;
    return;
  end if;

  select d.cerrado into v_cerrado from dias_entrega d where d.fecha = current_date;
  if coalesce(v_cerrado, false) or v_bloque.cerrado or v_bloque.terminada_en is not null then
    return query select 'CERRADA'::text, null::text, null::text, null::int, v_vieja.turno;
    return;
  end if;

  --  La regla de la seccion 46: el primer turno anulado se perdona, el segundo no.
  select count(*)::int into v_anulados
    from citas c
   where c.bloque_id = v_bloque.id
     and c.dispositivo_id = v_disp
     and c.turno_anulado_en is not null;

  if v_anulados >= 2 then
    return query select 'TURNOS_ANULADOS'::text, null::text, null::text, null::int, v_vieja.turno;
    return;
  end if;

  --  El viejo se cancela en el mismo paso (si el turno nuevo no se puede
  --  dar, se deshace todo y el viejo sigue como estaba).
  update citas c
     set estado             = 'cancelada',
         cancelada_en       = coalesce(c.cancelada_en, now()),
         motivo_cancelacion = coalesce(c.motivo_cancelacion, 'La persona sacó un turno nuevo al final de la fila'),
         turno_cambiado_en  = now()
   where c.id = v_vieja.id;

  --  El mismo candado y el mismo cupo de siempre; el numero lo pone dar_turno().
  v_nueva := crear_turno_anonimo(v_bloque.id, v_disp, null);

  update citas c set turno_cambiado_a = v_nueva.turno where c.id = v_vieja.id;

  return query select 'NUEVO'::text, v_nueva.token_qr, p.codigo_corto, v_nueva.turno, v_vieja.turno
                 from personas p where p.id = v_nueva.persona_id;
end;
$$;

revoke execute on function cambiar_mi_turno(text) from public;
grant  execute on function cambiar_mi_turno(text) to anon, authenticated;


-- ============================================================
--  60. SUSCRIPTORES DE FACEBOOK: EL INTERRUPTOR GENERAL
-- ============================================================
--  Pedido del pastor, 23 de noviembre de 2026: ya no quiere el registro
--  anticipado con el codigo de Facebook; todos hacen su cita directo. No se
--  borra (la seccion 21 sigue igual): se apaga con un interruptor del panel,
--  en Horarios y cupos, y se puede volver a prender.
--
--  Apagado:
--  * Ninguna fecha guarda hora de acceso anticipado. Al apagarlo se les
--    quita a las fechas de hoy en adelante, y despues el disparador de abajo
--    la deja vacia aunque alguien la mande. Con eso registrar_y_reservar() y
--    validar_codigo_anticipado() ya no dejan entrar a nadie antes de la
--    apertura, sin tocarlas: las dos exigen esa hora.
--  * La pagina ya no ensena el boton de suscriptores: solo sale cuando la
--    fecha tiene acceso anticipado (consultar_disponibilidad lo dice).
--  Prendido: todo como antes; en cada fecha se activa por su lado.
--
--  Sin el renglon en configuracion cuenta como apagado: asi lo decidio el
--  pastor. Las fechas que ya pasaron no se tocan: son historia.

--  La tabla de ajustes no tenia RLS (seccion 14): con la llave publica se
--  podia cambiar por la API. Nadie la lee directo; todo pasa por funciones.
--  Sin politicas, como las demas: "no pasa nadie".
alter table configuracion enable row level security;
revoke all on configuracion from anon, authenticated;

insert into configuracion (clave, valor, nota) values
  ('acceso_suscriptores', 'no',
   'si: cada fecha puede tener registro anticipado con el codigo de Facebook ' ||
   '(se activa en la fecha). no: nadie se registra antes de la apertura y la ' ||
   'pagina no ensena el boton de suscriptores. Se cambia en Horarios y cupos.')
on conflict (clave) do nothing;


--  Si el registro para suscriptores esta prendido.
create or replace function acceso_suscriptores_activo()
returns boolean
language sql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
  select coalesce((select c.valor = 'si' from configuracion c where c.clave = 'acceso_suscriptores'), false);
$$;

revoke execute on function acceso_suscriptores_activo() from public, anon;
grant  execute on function acceso_suscriptores_activo() to authenticated;


--  Prenderlo o apagarlo: solo el administrador. Al apagarlo, las fechas de
--  hoy en adelante se quedan sin acceso anticipado (su codigo se guarda: si
--  se vuelve a prender y se activa en la fecha, es el mismo). Devuelve como
--  quedo.
create or replace function cambiar_acceso_suscriptores(p_activo boolean)
returns boolean
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
begin
  perform exigir_rol(array['admin']);

  if p_activo is null then
    raise exception 'VALOR_INVALIDO';
  end if;

  insert into configuracion (clave, valor)
  values ('acceso_suscriptores', case when p_activo then 'si' else 'no' end)
  on conflict (clave) do update set valor = excluded.valor;

  if not p_activo then
    update dias_entrega d
       set abre_anticipado_en = null,
           actualizado_en     = now()
     where d.fecha >= current_date
       and d.abre_anticipado_en is not null;
  end if;

  return p_activo;
end;
$$;

revoke execute on function cambiar_acceso_suscriptores(boolean) from public, anon;
grant  execute on function cambiar_acceso_suscriptores(boolean) to authenticated;


--  Apagado, ninguna fecha guarda hora de acceso anticipado: ni al crearla,
--  ni al editarla, ni al mover la entrega a otro dia (que copia la de la
--  fecha original). Se deja vacia en vez de dar error: el panel ya no la
--  manda, y esto es solo el candado de la base.
create or replace function sin_anticipado_si_esta_apagado()
returns trigger
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  if new.abre_anticipado_en is not null and not acceso_suscriptores_activo() then
    new.abre_anticipado_en := null;
  end if;
  return new;
end;
$$;

revoke execute on function sin_anticipado_si_esta_apagado() from public, anon, authenticated;

drop trigger if exists dias_entrega_sin_anticipado on dias_entrega;
create trigger dias_entrega_sin_anticipado
  before insert or update of abre_anticipado_en on dias_entrega
  for each row execute function sin_anticipado_si_esta_apagado();


--  Al instalarlo queda apagado: las fechas que vienen pierden su acceso
--  anticipado de una vez (si ya estaba prendido, no se toca nada).
update dias_entrega d
   set abre_anticipado_en = null,
       actualizado_en     = now()
 where not acceso_suscriptores_activo()
   and d.fecha >= (now() at time zone 'America/Los_Angeles')::date
   and d.abre_anticipado_en is not null;


-- ============================================================
--  61. EL PANEL, MAS A LA MANO
-- ============================================================
--  Lo que se reviso con Rodolfo el 3 de diciembre de 2026, despues de
--  ver el panel en las entregas:
--
--  * El escaner encuentra los pases. Para entregarle a alguien con pase
--    preferente habia que salirse a Pases: la busqueda del escaner solo
--    buscaba citas. pases_para_escaneo() los busca por nombre o codigo, y
--    registrar_entrega_pase_por_codigo() los entrega desde ahi, llamando a
--    registrar_entrega() (el mismo candado y el mismo indice unico de
--    entregas_pase: una caja por pase por dia).
--  * Personas: los registros mas recientes, sin tener que buscar
--    (personas_recientes), con su cita y como se registro.
--  * Pases: "Borrar de la lista" en los quitados (borrar_pase). La misma
--    persona registrada dos veces juntaba dos pases. Si el pase nunca
--    recibio caja se borra; si recibio, solo se esconde, para que los
--    reportes sigan cuadrando. Y antes de dar un pase, quien ya tiene uno
--    con el mismo nombre (pases_con_mismo_nombre).
--  * Horarios: plantillas guardadas (plantillas_dia), con nombre y
--    descripcion, para crear una fecha con un toque.
--  * Una palomita aparte, "Dar pase preferente" (dar_pase_preferente): el
--    voluntario de la entrada da pases preferentes sin poder quitar pases
--    ni renovar codigos.
--
--  No toca reservar_cita(), registrar_entrega() ni los cupos. Cambia
--  crear_pase() (devolverle el pase a alguien lo vuelve a ensenar),
--  listar_pases() (sin los escondidos) y crear_pase_preferente() (con la
--  palomita nueva).


-- ------------------------------------------------------------
--  Una de varias palomitas
-- ------------------------------------------------------------
--  Como exigir_permiso(), pero alcanza con cualquiera de la lista. El
--  administrador pasa siempre.
create or replace function exigir_algun_permiso(p_claves text[])
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_rol text;
begin
  if auth.uid() is null then
    raise exception 'SIN_SESION' using errcode = '42501';
  end if;

  select rol into v_rol
    from personal
   where usuario_id = auth.uid()
     and activo;

  if v_rol = 'admin' then
    return v_rol;
  end if;

  if v_rol = 'voluntario'
     and exists (select 1 from permisos p where p.clave = any (p_claves) and p.activo) then
    return v_rol;
  end if;

  raise exception 'SIN_PERMISO' using errcode = '42501';
end;
$$;

revoke execute on function exigir_algun_permiso(text[]) from public, anon, authenticated;


--  La palomita nueva. Arranca apagada, como todas.
insert into permisos (clave) values ('dar_pase_preferente')
on conflict (clave) do nothing;


-- ------------------------------------------------------------
--  El escaner: buscar pases y entregarlos
-- ------------------------------------------------------------
--  Los pases vigentes que se parecen a lo que se escribe: por nombre (sin
--  acentos y en cualquier orden) o por su codigo CB exacto. A lo mucho 10.
--  Con menos de 2 letras no busca nada: no es una lista del padron.
--
--  Lo minimo para reconocer a la persona y entregarle: nombre, codigo, si
--  es VIP o preferente, su nota (la ve el equipo, como en pase_por_token)
--  y si ya recibio hoy. Sin telefono, domicilio ni el token del QR.
create or replace function pases_para_escaneo(p_texto text)
returns table (
  codigo_corto text,
  nombre       text,
  vip          boolean,
  preferente   boolean,
  nota         text,
  recibio_hoy  boolean
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_texto    text   := trim(coalesce(p_texto, ''));
  v_codigo   text   := normalizar_codigo_corto(p_texto);
  v_palabras text[] := array_remove(string_to_array(normalizar_texto(p_texto), ' '), '');
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if char_length(v_texto) < 2 then
    return;
  end if;

  return query
  select p.codigo_corto,
         p.nombre,
         pa.vip,
         pa.preferente,
         pa.nota,
         exists (select 1 from entregas_pase e where e.pase_id = pa.id and e.fecha = current_date)
    from pases pa
    join personas p on p.id = pa.persona_id
   where pa.activo
     and (upper(p.codigo_corto) = v_codigo
          or (cardinality(v_palabras) > 0
              and not exists (select 1 from unnest(v_palabras) w
                               where normalizar_texto(p.nombre) not like '%' || w || '%')))
   order by (upper(p.codigo_corto) = v_codigo) desc, p.nombre
   limit 10;
end;
$$;

revoke execute on function pases_para_escaneo(text) from public, anon;
grant  execute on function pases_para_escaneo(text) to authenticated;


--  Entregar un pase desde la busqueda del escaner, con su codigo CB.
--
--  NO reimplementa nada: busca el token del pase y llama a
--  registrar_entrega(), igual que registrar_entrega_por_codigo() con las
--  citas. Ahi estan el candado, el "no es dia de entrega", el pase quitado
--  y el indice unico de una caja por pase por dia.
create or replace function registrar_entrega_pase_por_codigo(p_codigo text)
returns table (
  resultado    text,
  nombre       text,
  codigo_corto text,
  hora         time
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_token text;
begin
  perform exigir_rol(array['admin', 'voluntario']);

  select pa.token into v_token
    from pases pa
    join personas p on p.id = pa.persona_id
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo)
   limit 1;

  if v_token is null then
    return query select 'NO_EXISTE'::text, null::text, null::text, null::time;
    return;
  end if;

  return query select * from registrar_entrega(v_token);
end;
$$;

revoke execute on function registrar_entrega_pase_por_codigo(text) from public, anon;
grant  execute on function registrar_entrega_pase_por_codigo(text) to authenticated;


-- ------------------------------------------------------------
--  Personas: los registros mas recientes
-- ------------------------------------------------------------
--  Para darle seguimiento a quien se va registrando sin tener que buscar:
--  lo mas nuevo arriba, con su ciudad, su cita (la mas reciente que no se
--  cancelo, o la ultima si todas se cancelaron) y como se registro:
--
--    sola   desde la pagina (su primera cita no la registro nadie del equipo)
--    panel  la registro alguien del equipo (registro_por: su correo)
--    pase   nunca saco cita: se le dio su pase (el preferente, por ejemplo)
--
--  Sin los turnos a pie sin datos (personas.anonima): no son del padron.
--  Mismo permiso que buscar personas. Del telefono, nada: la ficha ya lo
--  tiene con el mismo permiso.
create index if not exists idx_personas_creado_en on personas (creado_en desc);

create or replace function personas_recientes(p_limite int default 200)
returns table (
  codigo_corto  text,
  nombre        text,
  ciudad        text,
  registrada_en timestamptz,
  origen        text,
  registro_por  text,
  cita_fecha    date,
  cita_hora     time,
  cita_fila     text,
  cita_estado   text,
  pase_activo   boolean,
  vip           boolean,
  preferente    boolean
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_limite int := least(greatest(coalesce(p_limite, 200), 1), 500);
begin
  perform exigir_permiso('ver_personas');

  return query
  with recientes as (
    select p.id, p.codigo_corto, p.nombre, coalesce(p.ciudad, p.municipio) as ciudad, p.creado_en
      from personas p
     where not p.anonima
     order by p.creado_en desc
     limit v_limite
  ),
  --  La cita con la que llego: la primera que saco.
  primera as (
    select distinct on (c.persona_id) c.persona_id, c.registrado_por
      from citas c
     where c.persona_id in (select r.id from recientes r)
     order by c.persona_id, c.creada_en
  ),
  --  La que se ensena: la mas reciente que no se cancelo.
  ultima as (
    select distinct on (c.persona_id) c.persona_id, b.fecha, b.hora, b.fila, c.estado
      from citas c
      join bloques b on b.id = c.bloque_id
     where c.persona_id in (select r.id from recientes r)
     order by c.persona_id, (c.estado = 'cancelada'), b.fecha desc, b.hora desc
  )
  select r.codigo_corto,
         r.nombre,
         r.ciudad,
         r.creado_en,
         case
           when pr.persona_id is null then case when pa.id is not null then 'pase' else 'panel' end
           when pr.registrado_por is null then 'sola'
           else 'panel'
         end,
         coalesce(uc.email, up.email)::text,
         u.fecha,
         u.hora,
         u.fila,
         u.estado,
         coalesce(pa.activo, false),
         coalesce(pa.activo and pa.vip, false),
         coalesce(pa.activo and pa.preferente, false)
    from recientes r
    left join primera pr on pr.persona_id = r.id
    left join ultima  u  on u.persona_id  = r.id
    left join pases   pa on pa.persona_id = r.id
    left join auth.users uc on uc.id = pr.registrado_por
    left join auth.users up on up.id = pa.creado_por and pr.persona_id is null
   order by r.creado_en desc;
end;
$$;

revoke execute on function personas_recientes(int) from public, anon;
grant  execute on function personas_recientes(int) to authenticated;


-- ------------------------------------------------------------
--  Pases: borrar de la lista, y el mismo nombre
-- ------------------------------------------------------------
--  Un pase escondido no sale en la lista de Pases. Sus cajas siguen
--  contando en los reportes, como siempre.
alter table pases add column if not exists oculto_en  timestamptz;
alter table pases add column if not exists oculto_por uuid;

--  "Borrar de la lista", en los quitados. Solo el administrador.
--    BORRADO  nunca recibio caja: se borra el pase (la persona se queda)
--    OCULTO   ya recibio cajas: solo se esconde, para no descuadrar nada
--  Uno vigente no se borra (PASE_ACTIVO): primero se quita.
create or replace function borrar_pase(p_codigo text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_id   uuid;
  v_pase pases;
begin
  perform exigir_rol(array['admin']);

  select pa.id into v_id
    from pases pa
    join personas p on p.id = pa.persona_id
   where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo);

  if v_id is null then
    raise exception 'PASE_NO_EXISTE';
  end if;

  --  Con candado: que nadie lo devuelva mientras se borra.
  select * into v_pase from pases where id = v_id for update;

  if v_pase.activo then
    raise exception 'PASE_ACTIVO';
  end if;

  if exists (select 1 from entregas_pase e where e.pase_id = v_id) then
    update pases
       set oculto_en  = coalesce(oculto_en, now()),
           oculto_por = coalesce(oculto_por, auth.uid())
     where id = v_id;
    return 'OCULTO';
  end if;

  delete from pases where id = v_id;
  return 'BORRADO';
end;
$$;

revoke execute on function borrar_pase(text) from public, anon;
grant  execute on function borrar_pase(text) to authenticated;


--  Antes de dar un pase: los pases vigentes de OTRA persona con el mismo
--  nombre (sin acentos ni mayusculas). Asi no se le da un segundo pase a
--  quien se registro dos veces. Con p_codigo se toma el nombre de esa
--  persona; si no, p_nombre (el pase preferente, que crea a la persona).
create or replace function pases_con_mismo_nombre(p_nombre text default null, p_codigo text default null)
returns table (
  codigo_corto text,
  nombre       text,
  vip          boolean,
  preferente   boolean,
  cajas        int
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_persona uuid;
  v_clave   text;
begin
  perform exigir_algun_permiso(array['dar_pases', 'dar_pase_preferente']);

  if nullif(trim(coalesce(p_codigo, '')), '') is not null then
    select p.id, normalizar_texto(p.nombre) into v_persona, v_clave
      from personas p
     where upper(p.codigo_corto) = normalizar_codigo_corto(p_codigo);
  else
    v_clave := normalizar_texto(p_nombre);
  end if;

  if char_length(coalesce(v_clave, '')) < 2 then
    return;
  end if;

  return query
  select p.codigo_corto,
         p.nombre,
         pa.vip,
         pa.preferente,
         (select count(*)::int from entregas_pase e where e.pase_id = pa.id)
    from pases pa
    join personas p on p.id = pa.persona_id
   where pa.activo
     and p.id is distinct from v_persona
     and normalizar_texto(p.nombre) = v_clave
   order by p.codigo_corto
   limit 10;
end;
$$;

revoke execute on function pases_con_mismo_nombre(text, text) from public, anon;
grant  execute on function pases_con_mismo_nombre(text, text) to authenticated;


-- ------------------------------------------------------------
--  Horarios: plantillas guardadas
-- ------------------------------------------------------------
--  Lo de una fecha (horarios, carros por horario, apertura, fila a pie y
--  codigo del dia) con un nombre ("Lunes normal") y una descripcion. El
--  panel arma los datos con datos/plantilla.js y los vuelve a usar al
--  crear una fecha. Aqui solo se guardan: las reglas de cupo las sigue
--  poniendo crear_dia_entrega() al crear la fecha.
create table if not exists plantillas_dia (
  id             uuid primary key default gen_random_uuid(),
  nombre         text not null,
  descripcion    text,
  datos          jsonb not null,
  creada_por     uuid,
  creada_en      timestamptz not null default now(),
  actualizada_en timestamptz not null default now()
);

alter table plantillas_dia enable row level security;

--  Un nombre, una plantilla (sin importar mayusculas).
create unique index if not exists plantillas_dia_nombre on plantillas_dia (lower(nombre));

create or replace function listar_plantillas_dia()
returns table (
  id             uuid,
  nombre         text,
  descripcion    text,
  datos          jsonb,
  actualizada_en timestamptz
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  perform exigir_rol(array['admin']);

  return query
  select pl.id, pl.nombre, pl.descripcion, pl.datos, pl.actualizada_en
    from plantillas_dia pl
   order by lower(pl.nombre);
end;
$$;

revoke execute on function listar_plantillas_dia() from public, anon;
grant  execute on function listar_plantillas_dia() to authenticated;


--  Guardarla. Con un nombre que ya existe, la reemplaza (el panel avisa
--  antes). Devuelve su id.
create or replace function guardar_plantilla_dia(p_nombre text, p_datos jsonb, p_descripcion text default null)
returns uuid
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_nombre      text := regexp_replace(trim(coalesce(p_nombre, '')), '\s+', ' ', 'g');
  v_descripcion text := nullif(regexp_replace(trim(coalesce(p_descripcion, '')), '\s+', ' ', 'g'), '');
  v_id          uuid;
begin
  perform exigir_rol(array['admin']);

  if char_length(v_nombre) not between 2 and 60 then
    raise exception 'NOMBRE_INVALIDO';
  end if;
  if char_length(v_descripcion) > 300 then
    raise exception 'DESCRIPCION_MUY_LARGA';
  end if;
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' or char_length(p_datos::text) > 4000 then
    raise exception 'DATOS_INVALIDOS';
  end if;

  update plantillas_dia pl
     set nombre         = v_nombre,
         descripcion    = v_descripcion,
         datos          = p_datos,
         actualizada_en = now()
   where lower(pl.nombre) = lower(v_nombre)
  returning pl.id into v_id;

  if v_id is not null then
    return v_id;
  end if;

  if (select count(*) from plantillas_dia) >= 30 then
    raise exception 'DEMASIADAS_PLANTILLAS';
  end if;

  insert into plantillas_dia (nombre, descripcion, datos, creada_por)
  values (v_nombre, v_descripcion, p_datos, auth.uid())
  returning id into v_id;

  return v_id;
end;
$$;

revoke execute on function guardar_plantilla_dia(text, jsonb, text) from public, anon;
grant  execute on function guardar_plantilla_dia(text, jsonb, text) to authenticated;


create or replace function borrar_plantilla_dia(p_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  perform exigir_rol(array['admin']);

  delete from plantillas_dia where id = p_id;

  if not found then
    raise exception 'PLANTILLA_NO_EXISTE';
  end if;

  return true;
end;
$$;

revoke execute on function borrar_plantilla_dia(uuid) from public, anon;
grant  execute on function borrar_plantilla_dia(uuid) to authenticated;


-- ============================================================
--  62. EL AVISO DE PRIVACIDAD
-- ============================================================
--  7 de diciembre de 2026. Para que cualquier cuenta de Google del equipo
--  pueda entrar al panel, la aplicacion de Google se tiene que publicar, y
--  Google pide la direccion de un aviso de privacidad. La pagina
--  /privacidad lo ensena, en la seccion 'privacidad' de avisos (se edita en
--  "Textos y reglas" como Preguntas y Quienes somos; guardar_aviso() ya la
--  acepta arriba).
--
--  El primer texto dice lo que el sistema hace de verdad: que se pide, para
--  que, quien lo ve, la lista para compartir (seccion 57, sin telefono,
--  correo ni calle) y lo que se guarda en el telefono. Solo si la seccion
--  esta vacia: si el pastor ya lo cambio, no se toca.
insert into avisos (seccion, orden, titulo_es, titulo_en, titulo_vi, texto_es, texto_en, texto_vi)
select 'privacidad', v.orden, v.titulo_es, v.titulo_en, v.titulo_vi, v.texto_es, v.texto_en, v.texto_vi
  from (values
  (1,
   'Este aviso', 'About this notice', 'Về thông báo này',
   'Cajita de Bendición es el banco de alimentos de la Iglesia Casa de Alabanza, en San Diego, California. Aquí explicamos qué información pide esta página (citas.casadealabanzasd.com), para qué la usamos y quién la ve.',
   'Cajita de Bendición is the food bank of Iglesia Casa de Alabanza, in San Diego, California. Here we explain what information this site (citas.casadealabanzasd.com) asks for, what we use it for and who sees it.',
   'Cajita de Bendición là ngân hàng thực phẩm của Iglesia Casa de Alabanza, ở San Diego, California. Ở đây chúng tôi giải thích trang này (citas.casadealabanzasd.com) hỏi những thông tin gì, dùng để làm gì và ai được xem.'),
  (2,
   'Qué información pedimos', 'What information we ask for', 'Chúng tôi hỏi những thông tin gì',
   'Para tu cita: tu nombre, tu teléfono, tu correo y tu domicilio, o solo tu código postal si no tienes domicilio fijo. También guardamos tu cita, si la cambias o la cancelas, y cuándo recibiste tu caja. No pedimos documentos migratorios.',
   'For your appointment: your name, phone, email and address, or only your ZIP code if you do not have a fixed address. We also keep your appointment, whether you change or cancel it, and when you received your box. We do not ask for immigration documents.',
   'Để đặt lịch hẹn: tên, số điện thoại, email và địa chỉ của bạn, hoặc chỉ mã bưu chính nếu bạn không có địa chỉ cố định. Chúng tôi cũng lưu lịch hẹn của bạn, việc bạn đổi hay hủy lịch, và thời điểm bạn nhận hộp quà. Chúng tôi không hỏi giấy tờ di trú.'),
  (3,
   'Para qué la usamos', 'What we use it for', 'Chúng tôi dùng thông tin để làm gì',
   'Solo para organizar las entregas: apartar tu lugar, mandarte tu código, cuidar que cada persona reciba una caja por semana y contar las cajas que se entregan. Si marcas la casilla de avisos de la iglesia, también te mandamos esos correos, y puedes darte de baja cuando quieras.',
   'Only to organize the deliveries: save your spot, send you your code, make sure each person receives one box per week and count the boxes handed out. If you check the box for church news, we also send you those emails, and you can unsubscribe at any time.',
   'Chỉ để tổ chức việc phát quà: giữ chỗ cho bạn, gửi mã cho bạn, bảo đảm mỗi người nhận một hộp mỗi tuần và đếm số hộp đã phát. Nếu bạn đánh dấu ô nhận tin của nhà thờ, chúng tôi cũng gửi các email đó, và bạn có thể hủy đăng ký bất cứ lúc nào.'),
  (4,
   'Quién la ve', 'Who sees it', 'Ai được xem',
   'El equipo de la iglesia que organiza las entregas. Los voluntarios que escanean solo ven lo necesario para entregarte tu caja.',
   'The church team that organizes the deliveries. Volunteers who scan codes only see what they need to hand you your box.',
   'Nhóm của nhà thờ tổ chức việc phát quà. Tình nguyện viên quét mã chỉ thấy những gì cần để trao hộp quà cho bạn.'),
  (5,
   'Con quién se comparte', 'Who it is shared with', 'Thông tin được chia sẻ với ai',
   'No la vendemos ni la compartimos con las autoridades. Al banco de alimentos que nos da la despensa, y a quienes apoyan la entrega, solo se les puede dar la lista de quién recibió: nombre, ciudad, código postal y hora. Nunca tu teléfono, tu correo ni tu domicilio.',
   'We do not sell it or share it with the authorities. The food bank that supplies the groceries, and those who support the delivery, may only receive the list of who received a box: name, city, ZIP code and time. Never your phone, email or address.',
   'Chúng tôi không bán và không chia sẻ thông tin với nhà chức trách. Ngân hàng thực phẩm cung cấp thực phẩm, và những người hỗ trợ việc phát quà, chỉ có thể nhận danh sách những người đã nhận: tên, thành phố, mã bưu chính và giờ nhận. Không bao giờ có số điện thoại, email hay địa chỉ của bạn.'),
  (6,
   'Si eres del equipo o voluntario', 'If you are on the team or a volunteer', 'Nếu bạn thuộc nhóm hoặc là tình nguyện viên',
   'Para entrar al panel se usa tu cuenta de Google: Google nos da tu nombre, tu correo y tu foto, y solo usamos tu correo para saber qué puedes hacer. Queda anotado lo que haces en el panel, por ejemplo quién escaneó una entrega. De los voluntarios guardamos su nombre, su teléfono o correo si los dan, y sus horas de entrada y salida.',
   'To sign in to the staff panel you use your Google account: Google gives us your name, email and photo, and we only use your email to know what you can do. What you do in the panel is recorded, for example who scanned a delivery. For volunteers we keep their name, their phone or email if they give them, and their check-in and check-out times.',
   'Để vào trang quản lý, bạn dùng tài khoản Google: Google cho chúng tôi biết tên, email và ảnh của bạn, và chúng tôi chỉ dùng email để biết bạn được làm gì. Những việc bạn làm trong trang quản lý được ghi lại, ví dụ ai đã quét một lần phát quà. Với tình nguyện viên, chúng tôi lưu tên, số điện thoại hoặc email nếu họ cung cấp, và giờ vào, giờ ra.'),
  (7,
   'Lo que se guarda en tu teléfono', 'What is saved on your phone', 'Những gì được lưu trên điện thoại của bạn',
   'La página guarda en tu teléfono tu idioma, el tamaño de letra, tu sesión si eres del equipo y un número al azar que evita que se hagan muchos registros desde el mismo teléfono. No hay publicidad ni nada que te siga en otras páginas.',
   'The site saves on your phone your language, your text size, your session if you are on the team and a random number that prevents many registrations from the same phone. There are no ads and nothing that follows you on other sites.',
   'Trang này lưu trên điện thoại của bạn ngôn ngữ, cỡ chữ, phiên đăng nhập nếu bạn thuộc nhóm, và một số ngẫu nhiên để tránh nhiều lượt đăng ký từ cùng một điện thoại. Không có quảng cáo và không có gì theo dõi bạn trên các trang khác.'),
  (8,
   'Dónde se guarda', 'Where it is stored', 'Thông tin được lưu ở đâu',
   'En servicios que la guardan para nosotros: Supabase (donde están los registros), Cloudflare (la página) y Amazon (los correos).',
   'With services that store it for us: Supabase (where the records are kept), Cloudflare (the website) and Amazon (the emails).',
   'Tại các dịch vụ lưu trữ giúp chúng tôi: Supabase (nơi lưu các lượt đăng ký), Cloudflare (trang web) và Amazon (email).'),
  (9,
   'Preguntas', 'Questions', 'Câu hỏi',
   'Si tienes preguntas sobre tu información o quieres corregirla, habla con el equipo en una entrega o contacta a la iglesia en casadealabanzasd.com.',
   'If you have questions about your information or want to correct it, talk to the team at a delivery or contact the church at casadealabanzasd.com.',
   'Nếu bạn có câu hỏi về thông tin của mình hoặc muốn sửa lại, hãy nói với nhóm tại buổi phát quà hoặc liên hệ nhà thờ tại casadealabanzasd.com.')
) as v(orden, titulo_es, titulo_en, titulo_vi, texto_es, texto_en, texto_vi)
 where not exists (select 1 from avisos a where a.seccion = 'privacidad');


-- ============================================================
--  63. CREAR EL MES DE UNA VEZ Y EL CALENDARIO DEL EQUIPO
-- ============================================================
--  Pedido del pastor, diciembre de 2026 (docs/creacion-mensual.md). Cada
--  mes le manda al equipo un calendario: los dias de entrega, los que no
--  hay entrega y por que, el horario y los cupos de los carros, cuando se
--  abren las citas de cada fecha y el codigo a pie de cada dia. Las fechas
--  se creaban una por una con "Nueva fecha".
--
--  * crear_mes(): todas las fechas del mes en una sola llamada, todo o
--    nada. Cada fecha llega ya armada con su plantilla (la de los lunes o
--    la de los jueves) y se crea con las mismas funciones de "Nueva fecha":
--    crear_dia_entrega(), guardar_fila_a_pie(), crear_dia_a_pie(),
--    codigo_turno_a_pie() y codigo_turno_a_pie_hasta(). Si una falla no se
--    crea ninguna, y el error dice cual (hint = la fecha).
--  * El codigo a pie de cada dia sale distinto a los demas del mes.
--  * dias_sin_entrega: los dias que se despalomean (Nochebuena, Fin de
--    ano), con su motivo y sin horarios. No es "Hay un problema este dia":
--    eso cancela un dia que ya tenia citas. Si luego se crea la fecha, la
--    entrega manda y el dia deja de contar como sin entrega.
--  * dias_sin_entrega_publicos(): el aviso al publico, solo de los
--    siguientes 7 dias (fecha y motivo, nada mas).
--  * calendario_del_mes(): lo que lleva la imagen del equipo. Solo admin:
--    junta los codigos a pie de todo el mes.
--
--  No toca reservar_cita(), registrar_entrega() ni los cupos.

create table if not exists dias_sin_entrega (
  fecha      date primary key,
  motivo     text not null,
  creado_por uuid not null,
  creado_en  timestamptz not null default now()
);

alter table dias_sin_entrega enable row level security;
revoke all on dias_sin_entrega from anon, authenticated;


--  Crea el mes. p_dias: [{fecha, filas ('carro' | 'a_pie' | 'ambas'),
--  hora_inicio, hora_fin, capacidad, abre_en ('2026-12-12T05:00', hora de
--  San Diego), a_pie: {hora, cupo (nulo = sin limite), abre_en (nulo = una
--  hora antes), codigo (si pide el codigo del dia), hasta (nulo = todo el
--  dia)}}]. p_sin_entrega: [{fecha, motivo}]. Devuelve cuantas de cada una.
create or replace function crear_mes(p_dias jsonb, p_sin_entrega jsonb default '[]'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_usuario  uuid  := auth.uid();
  v_dias     jsonb := coalesce(p_dias, '[]'::jsonb);
  v_sin      jsonb := coalesce(p_sin_entrega, '[]'::jsonb);
  v_dia      jsonb;
  v_pie      jsonb;
  v_fecha    date;
  v_filas    text;
  v_motivo   text;
  v_codigo   text;
  v_intentos int;
  v_creadas  int := 0;
  v_cerradas int := 0;
begin
  perform exigir_rol(array['admin']);

  if jsonb_typeof(v_dias) <> 'array' or jsonb_typeof(v_sin) <> 'array' then
    raise exception 'DATOS_INVALIDOS';
  end if;
  if jsonb_array_length(v_dias) + jsonb_array_length(v_sin) = 0 then
    raise exception 'SIN_FECHAS';
  end if;
  if jsonb_array_length(v_dias) + jsonb_array_length(v_sin) > 31 then
    raise exception 'DEMASIADAS_FECHAS';
  end if;

  --  Una fecha no viene dos veces, ni con entrega y sin entrega a la vez.
  if (select count(*) <> count(distinct x.f)
        from (select e ->> 'fecha' as f from jsonb_array_elements(v_dias) e
              union all
              select e ->> 'fecha' from jsonb_array_elements(v_sin) e) x) then
    raise exception 'FECHA_REPETIDA';
  end if;

  --  Los dias sin entrega: con su motivo, que tambien lo ve el publico.
  for v_dia in select * from jsonb_array_elements(v_sin) loop
    v_fecha  := (v_dia ->> 'fecha')::date;
    v_motivo := nullif(regexp_replace(trim(coalesce(v_dia ->> 'motivo', '')), '\s+', ' ', 'g'), '');

    if v_fecha is null or v_fecha < current_date then
      raise exception 'FECHA_PASADA' using hint = coalesce(v_fecha::text, '');
    end if;
    if v_motivo is null or char_length(v_motivo) < 2 or char_length(v_motivo) > 80 then
      raise exception 'MOTIVO_INVALIDO' using hint = v_fecha::text;
    end if;
    --  Una fecha que ya tiene entrega se cancela con "Hay un problema este
    --  dia", que avisa a quien ya tiene cita.
    if exists (select 1 from dias_entrega d where d.fecha = v_fecha) then
      raise exception 'DIA_YA_EXISTE' using hint = v_fecha::text;
    end if;

    insert into dias_sin_entrega (fecha, motivo, creado_por)
    values (v_fecha, v_motivo, v_usuario)
    on conflict (fecha) do update
       set motivo = excluded.motivo, creado_por = excluded.creado_por, creado_en = now();
    v_cerradas := v_cerradas + 1;
  end loop;

  --  Las fechas de entrega, cada una como la crearia "Nueva fecha".
  for v_dia in select * from jsonb_array_elements(v_dias) loop
    v_fecha := (v_dia ->> 'fecha')::date;
    v_filas := coalesce(v_dia ->> 'filas', '');
    v_pie   := v_dia -> 'a_pie';

    begin
      if v_filas not in ('carro', 'a_pie', 'ambas') then
        raise exception 'DATOS_INVALIDOS';
      end if;
      if v_filas <> 'carro' and jsonb_typeof(v_pie) is distinct from 'object' then
        raise exception 'DATOS_INVALIDOS';
      end if;

      if v_filas = 'a_pie' then
        perform crear_dia_a_pie(v_fecha, (v_pie ->> 'hora')::time, (v_pie ->> 'cupo')::int,
                                (v_pie ->> 'abre_en')::timestamp);
      else
        perform crear_dia_entrega(v_fecha, (v_dia ->> 'hora_inicio')::time, (v_dia ->> 'hora_fin')::time,
                                  (v_dia ->> 'capacidad')::int, (v_dia ->> 'abre_en')::timestamp, null);
        if v_filas = 'ambas' then
          perform guardar_fila_a_pie(v_fecha, (v_pie ->> 'hora')::time, (v_pie ->> 'cupo')::int,
                                     (v_pie ->> 'abre_en')::timestamp);
        end if;
      end if;

      --  El codigo del dia, distinto a los demas del mes: con el calendario
      --  en la mano, el de un dia no debe servir otro.
      if v_filas <> 'carro' and coalesce((v_pie ->> 'codigo')::boolean, false) then
        v_codigo   := codigo_turno_a_pie(v_fecha, true, false);
        v_intentos := 0;
        while v_intentos < 50 and exists (
                select 1 from dias_entrega d
                 where d.fecha <> v_fecha
                   and date_trunc('month', d.fecha) = date_trunc('month', v_fecha)
                   and d.a_pie_codigo = v_codigo) loop
          v_codigo   := codigo_turno_a_pie(v_fecha, true, true);
          v_intentos := v_intentos + 1;
        end loop;

        if nullif(v_pie ->> 'hasta', '') is not null then
          perform codigo_turno_a_pie_hasta(v_fecha, true, (v_pie ->> 'hasta')::time);
        end if;
      end if;

      --  Si estaba como dia sin entrega, ya no: ahora si hay.
      delete from dias_sin_entrega s where s.fecha = v_fecha;
    exception when others then
      --  Que se sepa cual fecha fallo. Se deshace todo el mes.
      raise exception '%', sqlerrm using hint = coalesce(v_fecha::text, '');
    end;

    v_creadas := v_creadas + 1;
  end loop;

  return jsonb_build_object('creadas', v_creadas, 'sin_entrega', v_cerradas);
end;
$$;

revoke execute on function crear_mes(jsonb, jsonb) from public, anon;
grant  execute on function crear_mes(jsonb, jsonb) to authenticated;


--  El aviso al publico: los dias sin entrega de la semana que viene, para
--  que nadie llegue el jueves de Nochebuena. Solo fecha y motivo.
create or replace function dias_sin_entrega_publicos()
returns table (fecha date, motivo text)
language sql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
  select s.fecha, s.motivo
    from dias_sin_entrega s
   where s.fecha between current_date and current_date + 7
     and not exists (select 1 from dias_entrega d where d.fecha = s.fecha)
   order by s.fecha;
$$;

revoke execute on function dias_sin_entrega_publicos() from public;
grant  execute on function dias_sin_entrega_publicos() to anon, authenticated;


--  Lo que lleva el calendario del mes para el equipo: cada fecha de
--  entrega (con el horario y los cupos de carros, cuando se abren sus
--  citas y su codigo a pie) y cada dia sin entrega. Una fecha cancelada o
--  movida con "Hay un problema este dia" sale como 'cancelada', con su
--  mensaje. Solo admin: junta los codigos de todo el mes.
create or replace function calendario_del_mes(p_mes date)
returns table (
  fecha              date,
  tipo               text,
  motivo             text,
  carros_desde       time,
  carros_hasta       time,
  carros_horarios    int,
  carros_por_horario int,
  carros_cupos       int,
  abre_en            timestamp,
  con_a_pie          boolean,
  a_pie_hora         time,
  codigo_del_dia     text,
  codigo_hasta       time
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_inicio date;
  v_fin    date;
begin
  perform exigir_rol(array['admin']);

  if p_mes is null then
    raise exception 'FECHA_INVALIDA';
  end if;

  v_inicio := date_trunc('month', p_mes)::date;
  v_fin    := (v_inicio + interval '1 month')::date;

  return query
  select d.fecha,
         case when i.tipo is null then 'entrega' else 'cancelada' end,
         i.mensaje,
         c.desde,
         c.hasta,
         c.horarios,
         c.por_horario,
         c.cupos,
         case when c.horarios > 0 then d.abre_en at time zone 'America/Los_Angeles' end,
         p.id is not null,
         p.hora,
         d.a_pie_codigo,
         d.a_pie_codigo_hasta
    from dias_entrega d
    left join lateral (
      --  Los horarios de carro abiertos: los que se cerraron no cuentan.
      select min(b.hora) as desde, max(b.hora) as hasta, count(*)::int as horarios,
             (mode() within group (order by b.capacidad))::int as por_horario,
             coalesce(sum(b.capacidad), 0)::int as cupos
        from bloques b
       where b.fecha = d.fecha and b.fila = 'carro' and not b.cerrado
    ) c on true
    left join lateral (
      select b.id, b.hora from bloques b where b.fecha = d.fecha and b.fila = 'a_pie' limit 1
    ) p on true
    left join lateral (
      select x.tipo, x.mensaje
        from incidencias x
       where x.fecha = d.fecha and x.tipo in ('cancelada', 'movida') and x.retirada_en is null
       order by x.creada_en desc
       limit 1
    ) i on true
   where d.fecha >= v_inicio and d.fecha < v_fin
  union all
  select s.fecha, 'sin_entrega', s.motivo,
         null::time, null::time, null::int, null::int, null::int, null::timestamp,
         false, null::time, null::text, null::time
    from dias_sin_entrega s
   where s.fecha >= v_inicio and s.fecha < v_fin
     and not exists (select 1 from dias_entrega d2 where d2.fecha = s.fecha)
   order by 1;
end;
$$;

revoke execute on function calendario_del_mes(date) from public, anon;
grant  execute on function calendario_del_mes(date) to authenticated;


-- ============================================================
--  Tarjetas impresas con QR (seccion 66, 23 de diciembre de 2026)
-- ============================================================
--
--  El pastor sigue dando tarjetitas enmicadas a quien llega con prisa o con
--  dificultades. Ahora se imprimen desde Pases, con su QR y un codigo corto
--  T-12345 (distinto del CB, que se copia facil), SIN nombre:
--
--    fastpass  pasa directo, como un pase VIP
--    cita      lleva impresa una hora (3:05 p.m.) solo de referencia: la
--              persona hace fila igual
--
--  Se imprimen en blanco. Un ADMINISTRADOR escanea una tarjeta sin asignar y
--  pone solo el nombre (o el codigo CB de quien ya esta registrado): esa
--  tarjeta se vuelve el pase permanente de esa persona.
--
--  Por dentro, una tarjeta asignada ES un pase: el token impreso pasa a ser
--  pases.token. Por eso registrar_entrega() NO cambia: una caja por pase por
--  fecha la sigue garantizando unique (pase_id, fecha) de entregas_pase.
--
--  Cambiar de tarjeta (la perdio, se le da otra) = asignar la nueva a la
--  misma persona: el pase toma el token nuevo y la vieja deja de servir al
--  momento. Una tarjeta que ya no sirve nunca revive.
--
--  No toca reservar_cita(), registrar_entrega() ni los cupos. Solo agrega,
--  y cambia pases_para_escaneo() para encontrar un pase por su T-.
--  Se puede correr a cualquier hora y repetir.
-- ============================================================

create table if not exists tarjetas (
  id               uuid primary key default gen_random_uuid(),
  --  Lo que se teclea si el QR no se deja leer.
  codigo           text not null unique check (codigo ~ '^T-[0-9]{5}$'),
  --  Lo que lleva el QR. 24 bytes al azar, sin datos adentro.
  token            text not null unique,
  tipo             text not null check (tipo in ('fastpass', 'cita')),
  --  La hora impresa (solo la de cita). Es de referencia: no aparta lugar.
  hora             time,
  --  Las que se imprimieron juntas.
  lote             uuid not null,
  creada_por       uuid,
  creada_en        timestamptz not null default now(),

  --  A quien se le dio. on delete set null: si el pase se borra de la
  --  lista, asignada_en sigue diciendo que esta tarjeta ya se uso.
  pase_id          uuid references pases(id) on delete set null,
  asignada_por     uuid,
  asignada_en      timestamptz,

  --  Anular no borra: queda quien, cuando y por que.
  anulada_por      uuid,
  anulada_en       timestamptz,
  motivo_anulacion text,

  constraint tarjetas_hora_de_cita check ((tipo = 'cita') = (hora is not null))
);

alter table tarjetas enable row level security;

create index if not exists idx_tarjetas_pase on tarjetas (pase_id);
create index if not exists idx_tarjetas_creada_en on tarjetas (creada_en desc);


--  'T 4821 9', 't-48219', 'T48219' -> 'T-48219'. Lo demas, null.
create or replace function normalizar_codigo_tarjeta(p_texto text)
returns text
language sql
immutable
parallel safe
set search_path = public, pg_temp
as $$
  select case
           when x ~ '^T[0-9OIL]{5}$' and x ~ '[0-9]'
             then 'T-' || translate(substr(x, 2), 'OIL', '011')
         end
    from (select regexp_replace(upper(coalesce(p_texto, '')), '[^A-Z0-9]', '', 'g') as x) s;
$$;

revoke execute on function normalizar_codigo_tarjeta(text) from public, anon, authenticated;


--  En que esta una tarjeta. Una sola regla, la usan todas las funciones:
--
--    SIN_ASIGNAR    impresa, nadie la tiene
--    ASIGNADA       es el pase vigente de alguien
--    PASE_RETIRADO  es de alguien, pero su pase se quito
--    YA_NO_SIRVE    se anulo, se cambio por otra, se renovo el codigo del
--                   pase o el pase se borro. No revive.
create or replace function estado_tarjeta(p_tarjeta tarjetas)
returns text
language sql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
  select case
           when p_tarjeta.anulada_en is not null then 'YA_NO_SIRVE'
           when p_tarjeta.asignada_en is null then 'SIN_ASIGNAR'
           when pa.id is null or pa.token is distinct from p_tarjeta.token then 'YA_NO_SIRVE'
           when not pa.activo then 'PASE_RETIRADO'
           else 'ASIGNADA'
         end
    from (select 1) uno
    left join pases pa on pa.id = p_tarjeta.pase_id;
$$;

revoke execute on function estado_tarjeta(tarjetas) from public, anon, authenticated;


--  Imprimir: crea las tarjetas en blanco y devuelve sus codigos y tokens
--  para dibujar los QR. Solo admin.
create or replace function crear_tarjetas(p_tipo text, p_hora time default null, p_cantidad int default 8)
returns table (codigo text, token text, tipo text, hora time)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
#variable_conflict use_column
declare
  v_lote     uuid := gen_random_uuid();
  v_hora     time;
  v_tarjeta  tarjetas;
  v_intentos int;
begin
  perform exigir_rol(array['admin']);

  if p_tipo is null or p_tipo not in ('fastpass', 'cita') then
    raise exception 'TIPO_INVALIDO';
  end if;
  if p_tipo = 'cita' and p_hora is null then
    raise exception 'HORA_REQUERIDA';
  end if;
  if p_cantidad is null or p_cantidad not between 1 and 80 then
    raise exception 'CANTIDAD_INVALIDA';
  end if;

  v_hora := case when p_tipo = 'cita' then p_hora end;

  for i in 1 .. p_cantidad loop
    v_intentos := 0;
    loop
      begin
        insert into tarjetas (codigo, token, tipo, hora, lote, creada_por)
        values ('T-' || (10000 + floor(random() * 90000))::int::text,
                encode(gen_random_bytes(24), 'hex'),
                p_tipo, v_hora, v_lote, auth.uid())
        returning * into v_tarjeta;
        exit;
      exception when unique_violation then
        v_intentos := v_intentos + 1;
        if v_intentos > 50 then
          raise exception 'SIN_CODIGOS_DISPONIBLES';
        end if;
      end;
    end loop;

    codigo := v_tarjeta.codigo;
    token  := v_tarjeta.token;
    tipo   := v_tarjeta.tipo;
    hora   := v_tarjeta.hora;
    return next;
  end loop;
end;
$$;

revoke execute on function crear_tarjetas(text, time, int) from public, anon;
grant  execute on function crear_tarjetas(text, time, int) to authenticated;


--  El escaner: que tarjeta es (por su QR o su T-). Admin o voluntario.
--  Devuelve nada si no es una tarjeta.
create or replace function buscar_tarjeta(p_texto text)
returns table (
  codigo       text,
  tipo         text,
  hora         time,
  estado       text,
  nombre       text,
  codigo_corto text,
  vip          boolean
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
#variable_conflict use_column
declare
  v_texto text := trim(coalesce(p_texto, ''));
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if v_texto = '' then
    return;
  end if;

  return query
  select t.codigo,
         t.tipo,
         t.hora,
         e.estado,
         --  De quien es, solo si de verdad es suya todavia.
         case when e.estado in ('ASIGNADA', 'PASE_RETIRADO') then p.nombre end,
         case when e.estado in ('ASIGNADA', 'PASE_RETIRADO') then p.codigo_corto end,
         coalesce(e.estado = 'ASIGNADA' and pa.vip, false)
    from tarjetas t
    cross join lateral (select estado_tarjeta(t) as estado) e
    left join pases pa on pa.id = t.pase_id
    left join personas p on p.id = pa.persona_id
   where t.token = v_texto
      or t.codigo = normalizar_codigo_tarjeta(v_texto)
   limit 1;
end;
$$;

revoke execute on function buscar_tarjeta(text) from public, anon;
grant  execute on function buscar_tarjeta(text) to authenticated;


--  Asignar una tarjeta sin asignar. SOLO ADMIN (decision del 23 de
--  diciembre de 2026).
--
--    Con el nombre (telefono opcional): persona nueva, sin domicilio, con su
--    codigo CB, y su pase con el token de la tarjeta.
--    Con p_codigo_persona (su CB, o el T- de la tarjeta que ya traia): esa
--    persona. Si ya tenia pase, el pase toma el token nuevo y su tarjeta
--    anterior deja de servir al momento.
--
--  Candado: la fila de la tarjeta FOR UPDATE. Dos administradores con la
--  misma tarjeta a la vez: uno la asigna, el otro recibe
--  TARJETA_YA_ASIGNADA.
create or replace function asignar_tarjeta(
  p_tarjeta        text,
  p_nombre         text default null,
  p_telefono       text default null,
  p_codigo_persona text default null
)
returns table (
  codigo        text,
  tipo          text,
  codigo_corto  text,
  nombre        text,
  cambio_de     text
)
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
#variable_conflict use_column
declare
  v_texto    text := trim(coalesce(p_tarjeta, ''));
  v_nombre   text := regexp_replace(trim(coalesce(p_nombre, '')), '\s+', ' ', 'g');
  v_telefono text := nullif(regexp_replace(coalesce(p_telefono, ''), '[^0-9+]', '', 'g'), '');
  v_quien    text := nullif(trim(coalesce(p_codigo_persona, '')), '');
  v_tarjeta  tarjetas;
  v_persona  personas;
  v_pase     pases;
  v_codigo   text;
  v_intentos int := 0;
  v_viejas   text;
begin
  perform exigir_rol(array['admin']);

  select * into v_tarjeta
    from tarjetas t
   where t.token = v_texto
      or t.codigo = normalizar_codigo_tarjeta(v_texto)
   limit 1
     for update;

  if not found then
    raise exception 'TARJETA_NO_EXISTE';
  end if;
  if v_tarjeta.anulada_en is not null then
    raise exception 'TARJETA_ANULADA';
  end if;
  if v_tarjeta.asignada_en is not null then
    raise exception 'TARJETA_YA_ASIGNADA';
  end if;

  if v_quien is not null then
    --  Su CB, o el T- de la tarjeta que ya traia (vigente o retirada).
    if normalizar_codigo_tarjeta(v_quien) is not null then
      select p.* into v_persona
        from tarjetas t
        join pases pa on pa.id = t.pase_id and pa.token = t.token
        join personas p on p.id = pa.persona_id
       where t.codigo = normalizar_codigo_tarjeta(v_quien)
         and t.anulada_en is null;
    else
      select * into v_persona
        from personas p
       where upper(p.codigo_corto) = normalizar_codigo_corto(v_quien);
    end if;

    if v_persona.id is null then
      raise exception 'PERSONA_NO_EXISTE';
    end if;
  else
    if char_length(v_nombre) not between 2 and 80 then
      raise exception 'NOMBRE_INVALIDO';
    end if;
    if v_telefono is not null and v_telefono !~ '^\+[0-9]{8,15}$' then
      raise exception 'TELEFONO_INVALIDO';
    end if;

    --  Su codigo CB, como en el registro (5 numeros).
    loop
      v_codigo := 'CB-' || (10000 + floor(random() * 90000))::int::text;
      begin
        insert into personas (codigo_corto, nombre, telefono, sin_domicilio)
        values (v_codigo, v_nombre, v_telefono, true)
        returning * into v_persona;
        exit;
      exception when unique_violation then
        v_intentos := v_intentos + 1;
        if v_intentos > 50 then
          raise exception 'SIN_CODIGOS_DISPONIBLES';
        end if;
      end;
    end loop;
  end if;

  --  Su pase, con el token de la tarjeta. Uno que ya existia (activo o
  --  retirado) toma el token nuevo: el papel anterior deja de servir.
  insert into pases (persona_id, token, motivo, creado_por, vip, vip_por, vip_desde)
  values (v_persona.id, v_tarjeta.token, 'Tarjeta ' || v_tarjeta.codigo, auth.uid(),
          v_tarjeta.tipo = 'fastpass',
          case when v_tarjeta.tipo = 'fastpass' then auth.uid() end,
          case when v_tarjeta.tipo = 'fastpass' then now() end)
  on conflict (persona_id) do update
     set token             = excluded.token,
         motivo            = excluded.motivo,
         activo            = true,
         revocado_por      = null,
         revocado_en       = null,
         motivo_revocacion = null,
         oculto_en         = null,
         oculto_por        = null,
         --  Un fastpass la hace VIP; una de cita no le quita lo VIP a nadie.
         vip               = pases.vip or excluded.vip,
         vip_por           = case when pases.vip then pases.vip_por else excluded.vip_por end,
         vip_desde         = case when pases.vip then pases.vip_desde else excluded.vip_desde end
  returning * into v_pase;

  --  Las tarjetas que tenia antes quedan anuladas, con su motivo.
  with viejas as (
    update tarjetas t
       set anulada_por      = auth.uid(),
           anulada_en       = now(),
           motivo_anulacion = 'Cambiada por ' || v_tarjeta.codigo
     where t.pase_id = v_pase.id
       and t.id <> v_tarjeta.id
       and t.anulada_en is null
    returning t.codigo
  )
  select string_agg(v.codigo, ', ' order by v.codigo) into v_viejas from viejas v;

  update tarjetas t
     set pase_id      = v_pase.id,
         asignada_por = auth.uid(),
         asignada_en  = now()
   where t.id = v_tarjeta.id;

  return query select v_tarjeta.codigo, v_tarjeta.tipo, v_persona.codigo_corto, v_persona.nombre, v_viejas;
end;
$$;

revoke execute on function asignar_tarjeta(text, text, text, text) from public, anon;
grant  execute on function asignar_tarjeta(text, text, text, text) to authenticated;


--  Anular una tarjeta (se perdio en blanco, o la persona la perdio y no se
--  le da otra todavia). Solo admin, con motivo. Si era el pase vigente de
--  alguien, el pase se queda con un codigo nuevo: la persona sigue teniendo
--  pase, pero esa tarjeta ya no entrega.
create or replace function anular_tarjeta(p_tarjeta text, p_motivo text)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_texto   text := trim(coalesce(p_tarjeta, ''));
  v_motivo  text := nullif(regexp_replace(trim(coalesce(p_motivo, '')), '\s+', ' ', 'g'), '');
  v_tarjeta tarjetas;
begin
  perform exigir_rol(array['admin']);

  if v_motivo is null then
    raise exception 'MOTIVO_REQUERIDO';
  end if;

  select * into v_tarjeta
    from tarjetas t
   where t.token = v_texto
      or t.codigo = normalizar_codigo_tarjeta(v_texto)
   limit 1
     for update;

  if not found then
    raise exception 'TARJETA_NO_EXISTE';
  end if;
  if v_tarjeta.anulada_en is not null then
    raise exception 'TARJETA_ANULADA';
  end if;

  update pases pa
     set token = encode(gen_random_bytes(24), 'hex')
   where pa.id = v_tarjeta.pase_id
     and pa.token = v_tarjeta.token;

  update tarjetas t
     set anulada_por      = auth.uid(),
         anulada_en       = now(),
         motivo_anulacion = left(v_motivo, 200)
   where t.id = v_tarjeta.id;

  return v_tarjeta.codigo;
end;
$$;

revoke execute on function anular_tarjeta(text, text) from public, anon;
grant  execute on function anular_tarjeta(text, text) to authenticated;


--  La lista de Tarjetas en Pases. Solo admin. El token solo de las que
--  siguen en blanco (para volver a imprimirlas).
create or replace function listar_tarjetas()
returns table (
  codigo        text,
  tipo          text,
  hora          time,
  estado        text,
  token         text,
  nombre        text,
  codigo_corto  text,
  creada_en     timestamptz,
  asignada_en   timestamptz,
  motivo_anulacion text
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
#variable_conflict use_column
begin
  perform exigir_rol(array['admin']);

  return query
  select t.codigo,
         t.tipo,
         t.hora,
         e.estado,
         case when e.estado = 'SIN_ASIGNAR' then t.token end,
         p.nombre,
         p.codigo_corto,
         t.creada_en,
         t.asignada_en,
         t.motivo_anulacion
    from tarjetas t
    cross join lateral (select estado_tarjeta(t) as estado) e
    left join pases pa on pa.id = t.pase_id
    left join personas p on p.id = pa.persona_id
   order by t.creada_en desc, t.codigo
   limit 1000;
end;
$$;

revoke execute on function listar_tarjetas() from public, anon;
grant  execute on function listar_tarjetas() to authenticated;


--  El escaner encuentra tambien un pase por el T- de su tarjeta vigente.
create or replace function pases_para_escaneo(p_texto text)
returns table (
  codigo_corto text,
  nombre       text,
  vip          boolean,
  preferente   boolean,
  nota         text,
  recibio_hoy  boolean
)
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_texto    text   := trim(coalesce(p_texto, ''));
  v_codigo   text   := normalizar_codigo_corto(p_texto);
  v_palabras text[] := array_remove(string_to_array(normalizar_texto(p_texto), ' '), '');
  --  Seccion 66: el token de la tarjeta con ese T- (si hay).
  v_token    text   := (select t.token from tarjetas t
                         where t.codigo = normalizar_codigo_tarjeta(p_texto)
                           and t.anulada_en is null);
begin
  perform exigir_rol(array['admin', 'voluntario']);

  if char_length(v_texto) < 2 then
    return;
  end if;

  return query
  select p.codigo_corto,
         p.nombre,
         pa.vip,
         pa.preferente,
         pa.nota,
         exists (select 1 from entregas_pase e where e.pase_id = pa.id and e.fecha = current_date)
    from pases pa
    join personas p on p.id = pa.persona_id
   where pa.activo
     and (upper(p.codigo_corto) = v_codigo
          or pa.token = v_token
          or (v_token is null
              and cardinality(v_palabras) > 0
              and not exists (select 1 from unnest(v_palabras) w
                               where normalizar_texto(p.nombre) not like '%' || w || '%')))
   order by (upper(p.codigo_corto) = v_codigo or pa.token = v_token) desc, p.nombre
   limit 10;
end;
$$;

revoke execute on function pases_para_escaneo(text) from public, anon;
grant  execute on function pases_para_escaneo(text) to authenticated;


-- ============================================================
--  67. "ENTRO SIN CITA": CORREGIR EL TELEFONO
-- ============================================================
--  27 de diciembre de 2026. Para mandar la invitacion a sacar cita, a veces
--  se nota que el telefono quedo mal escrito. Se corrige en la misma
--  entrada: el codigo SC no cambia y sigue contando igual.

create or replace function corregir_telefono_sin_cita(
  p_codigo   text,
  p_telefono text,
  p_fecha    date default null
)
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
set timezone    = 'America/Los_Angeles'
as $$
declare
  v_fecha    date := coalesce(p_fecha, current_date);
  --  Sin espacios, como en registrar_entrada_sin_cita().
  v_telefono text := regexp_replace(coalesce(p_telefono, ''), '\s', '', 'g');
  v_id       uuid;
  v_anulada  timestamptz;
begin
  perform exigir_permiso('anotar_sin_cita');

  if v_telefono !~ '^\+[1-9][0-9]{6,14}$' then
    raise exception 'TELEFONO_INVALIDO';
  end if;

  select s.id, s.anulada_en into v_id, v_anulada
    from entradas_sin_cita s
   where s.fecha = v_fecha
     and upper(s.codigo) = upper(trim(coalesce(p_codigo, '')))
     for update;

  if v_id is null then
    raise exception 'ENTRADA_NO_EXISTE';
  end if;

  if v_anulada is not null then
    raise exception 'ENTRADA_YA_ANULADA';
  end if;

  update entradas_sin_cita
     set telefono = v_telefono
   where id = v_id;

  return v_telefono;
end;
$$;

revoke execute on function corregir_telefono_sin_cita(text, text, date) from public, anon;
grant  execute on function corregir_telefono_sin_cita(text, text, date) to authenticated;
