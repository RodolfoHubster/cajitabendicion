-- ============================================================
--  Crear el mes de una vez y el calendario del equipo (seccion 63)
-- ============================================================
--  SQL Editor de Supabase -> pegar completo -> Run. Primero en la base de
--  pruebas y luego en la real, ANTES de subir el panel nuevo. Se puede
--  correr a cualquier hora, aunque este la entrega, y dos veces sin romper
--  nada.
--
--  Requiere todas las anteriores, hasta 2026-12-07-aviso-de-privacidad.sql.
--
--  En Horarios y cupos, "Crear el mes": todas las fechas del mes de una
--  vez (crear_mes), con la plantilla de los lunes y la de los jueves, todo
--  o nada; los dias sin entrega con su motivo (tabla nueva
--  dias_sin_entrega), que el publico ve como aviso la semana anterior
--  (dias_sin_entrega_publicos); y el calendario del mes para el equipo
--  (calendario_del_mes, solo admin: junta los codigos a pie del mes).
--
--  Solo agrega una tabla y tres funciones. No cambia ninguna que ya
--  exista. No toca citas, cupos, reservar_cita() ni registrar_entrega().

begin;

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

commit;
