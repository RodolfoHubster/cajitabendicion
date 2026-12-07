-- ============================================================
--  El panel, mas a la mano (seccion 61)
-- ============================================================
--  SQL Editor de Supabase -> pegar completo -> Run. Primero en la base de
--  pruebas y luego en la real, ANTES de subir el panel nuevo. Se puede
--  correr a cualquier hora, aunque este la entrega, y dos veces sin romper
--  nada.
--
--  Requiere todas las anteriores, hasta 2026-11-23-suscriptores-apagado.sql.
--
--  No toca reservar_cita(), registrar_entrega() ni los cupos. Agrega:
--  * pases_para_escaneo() y registrar_entrega_pase_por_codigo(): el escaner
--    encuentra y entrega los pases (llama a registrar_entrega()).
--  * personas_recientes(): la tabla de registros recientes en Personas.
--  * borrar_pase() y pases_con_mismo_nombre(): "Borrar de la lista" en los
--    quitados y el aviso de un pase con el mismo nombre. Dos columnas en
--    pases (oculto_en, oculto_por).
--  * plantillas_dia y sus tres funciones: las plantillas de Horarios.
--  * La palomita "dar_pase_preferente" (arranca apagada).
--  Cambia crear_pase(), listar_pases() y crear_pase_preferente().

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


-- ------------------------------------------------------------
--  Lo que cambia de antes
-- ------------------------------------------------------------

--  Devolverle el pase a alguien lo vuelve a ensenar en la lista.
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
