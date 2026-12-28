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
