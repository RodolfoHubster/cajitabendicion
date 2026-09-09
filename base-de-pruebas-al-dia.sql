-- ==================== 2026-11-05-escaner-cajas-de-hoy.sql ====================

-- ============================================================
--  El escaner: cuantas cajas van hoy (seccion 55 de schema.sql)
-- ============================================================
--  Trae cajas_de_hoy(): cuantas cajas van hoy en todas las filas, en una
--  fila, y cuantas citas faltan por llegar. Solo numeros. La usa cualquiera
--  que escanee. Solo lectura: no toca citas, cupos ni registrar_entrega().
--  Correrla antes de subir la pantalla del escaner. Se puede correr dos veces.
-- ============================================================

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


-- ==================== 2026-11-05-ya-viniste-antes.sql ====================

-- ============================================================
--  ¿Ya viniste antes? El mismo codigo, sin llenar todo otra vez
--  (seccion 56 de schema.sql), y los idiomas nuevos
-- ============================================================
--  Que trae:
--    * abrir_mis_datos(codigo, telefono): reconoce a quien ya vino y da una
--      llave de 15 minutos. Solo dice su nombre y la inicial del apellido.
--      5 intentos mal con un telefono lo frenan 15 minutos.
--    * registrar_y_reservar() recibe p_llave_persona: usa la persona que ya
--      existe, con su MISMO codigo CB, sin pedir otra vez sus datos.
--    * Los idiomas de los correos y del boletin: tambien chino (zh), tagalo
--      (tl), coreano (ko), criollo haitiano (ht), ruso (ru), somali (so) y
--      frances (fr).
--
--  No toca reservar_cita() ni registrar_entrega(). Requiere la del 28 de
--  octubre (correos). Correrla ANTES de subir la pagina de registro nueva.
--  Se puede correr dos veces.
-- ============================================================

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


-- ------------------------------------------------------------
--  Los idiomas nuevos
-- ------------------------------------------------------------

alter table personas drop constraint if exists personas_idioma_check;
alter table personas add constraint personas_idioma_check check (idioma in ('es', 'en', 'vi', 'zh', 'tl', 'ko', 'ht', 'ru', 'so', 'fr'));

alter table boletin drop constraint if exists boletin_idioma_check;
alter table boletin add constraint boletin_idioma_check check (idioma in ('es', 'en', 'vi', 'zh', 'tl', 'ko', 'ht', 'ru', 'so', 'fr'));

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


-- ------------------------------------------------------------
--  El registro publico: la llave de "¿Ya viniste antes?"
-- ------------------------------------------------------------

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


-- ==================== 2026-11-05-empezar-y-espera.sql ====================

-- ============================================================
--  La fila a pie: empezar a entregar y la espera aproximada
--  (seccion 57 de schema.sql)
-- ============================================================
--  Hasta que la voluntaria toca "Empezar a entregar" (o se entrega la
--  primera caja, o el primer "no se presento"), no va ningun turno: quien
--  espera ve "Todavia no empezamos". Antes, en cuanto alguien sacaba el 1,
--  la fila decia "va el 1" y al del 1 le sonaba "es tu turno".
--  Y la espera aproximada: el promedio entre una caja y la siguiente (las
--  ultimas 10) por cuantos tiene antes.
--
--  Agrega bloques.empezada_en y las funciones fila_empezo_en(),
--  ritmo_de_la_fila() y empezar_fila_a_pie(). Cambia turno_de_cita(),
--  fila_a_pie_en_vivo() y fila_de_turnos(). No toca registrar_entrega()
--  ni los cupos. Mejor fuera del horario de la fila a pie, y antes de subir
--  las pantallas. Se puede correr dos veces.
-- ============================================================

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
--  Las tres funciones que lo usan (secciones 38 y 51)
-- ============================================================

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


-- ==================== 2026-11-09-lista-de-personas.sql ====================

-- ============================================================
--  La lista de quienes recibieron, para Excel, PDF y CSV
--  (seccion 58 de schema.sql)
-- ============================================================
--  Para demostrarle al banco de alimentos y a quienes apoyan que la comida
--  si se entrega: quienes recibieron (lo que se escaneo), dia por dia, con
--  sus datos. Solo administradores. Dos versiones: la completa (uso
--  interno) y la de compartir, sin telefono, correo ni calle. Cada
--  descarga queda anotada en descargas_lista.
--
--  Agrega la tabla descargas_lista y la funcion lista_de_personas(). No
--  cambia ninguna funcion que ya exista. Se puede correr dos veces y a
--  cualquier hora. Correrla antes de subir la pantalla de Reportes.
-- ============================================================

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


-- ==================== 2026-11-10-cambiar-mi-turno.sql ====================

-- ============================================================
--  La fila a pie: la persona cambia o cancela su turno
--  (seccion 59 de schema.sql)
-- ============================================================
--  * Lo llamaron y no estaba, o se lo anularon: desde su telefono saca uno
--    nuevo al final de la fila de un solo toque (cambiar_mi_turno). Si su
--    turno todavia valia, el viejo se cancela en el mismo paso. Respeta un
--    turno por telefono y el limite de dos turnos anulados por dia.
--  * Cancelar su propio turno usa cancelar_mi_cita(), la de siempre.
--  * La busqueda de turnos del escaner ensena tambien los cancelados y a
--    cual se cambio cada uno (turnos_a_pie_de_hoy: dos columnas mas).
--
--  Agrega dos columnas a citas y la funcion cambiar_mi_turno(). Cambia
--  turnos_a_pie_de_hoy(). No toca reservar_cita(), registrar_entrega() ni
--  los cupos. Se puede correr dos veces. Mejor fuera del horario de la
--  fila a pie. Correrla antes de subir las pantallas.
-- ============================================================

alter table citas add column if not exists turno_cambiado_en timestamptz;
alter table citas add column if not exists turno_cambiado_a  int;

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


-- ==================== 2026-11-23-suscriptores-apagado.sql ====================

-- ============================================================
--  Suscriptores de Facebook: el interruptor general (seccion 60)
-- ============================================================
--  SQL Editor de Supabase -> pegar completo -> Run. Primero en la base de
--  pruebas y luego en la real, ANTES de subir el panel nuevo.
--
--  Al correrla, el registro para suscriptores queda APAGADO: las fechas de
--  hoy en adelante pierden su acceso anticipado y la pagina deja de ensenar
--  el boton de Facebook. Se vuelve a prender en Horarios y cupos.
--
--  Se puede correr dos veces sin romper nada. No toca registrar_y_reservar(),
--  reservar_cita() ni registrar_entrega(), ni los cupos.
--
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


-- ==================== 2026-12-04-panel-mas-a-la-mano.sql ====================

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

