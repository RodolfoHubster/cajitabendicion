-- ============================================================
--  "Entro sin cita": corregir el telefono (seccion 67, 27 de diciembre
--  de 2026)
-- ============================================================
--
--  Para mandar la invitacion a sacar cita, el voluntario a veces nota que
--  escribio mal el telefono. Hasta ahora habia que anular la entrada y
--  anotarla otra vez, con otro comprobante. Ahora se corrige en la misma
--  entrada: el codigo SC no cambia y sigue contando igual.
--
--  Solo cambia el telefono: ni el nombre ni la cuenta de cajas.
--  Se puede correr a cualquier hora y repetir.
-- ============================================================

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
