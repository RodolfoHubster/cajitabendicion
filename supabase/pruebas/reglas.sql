-- ============================================================
--  Cajita de Bendicion - Pruebas de las reglas en la base de datos
-- ============================================================
--  Como usarlo: SQL Editor de Supabase, pestana nueva, pegar TODO y Run.
--
--  AL TERMINAR SIEMPRE SALE UN "ERROR", A PROPOSITO. Ese error trae el
--  resultado ("PRUEBAS: 90 de 90 pasaron" y la lista) y es lo que deshace
--  todo lo que las pruebas crearon: fechas, horarios, personas, citas y
--  escaneos de prueba. No queda nada guardado y no se tocan las fechas
--  reales (las de prueba estan a unos 9 meses de hoy).
--
--  Requiere todas las migraciones, hasta 2026-12-10-crear-el-mes.sql.
--  El catalogo real de codigos postales no hace falta: las pruebas traen los suyos.
--
--  Las pruebas del panel, del escaneo y de roles se hacen "como" la primera
--  cuenta con rol admin de la tabla personal. Si no hay ninguna, se omiten
--  y el resultado lo dice.
--
--  Lo que NO cubre: personas registrandose o escaneando al MISMO tiempo.
--  Eso necesita conexiones simultaneas de verdad y esta en
--  scripts/prueba-concurrencia.mjs y scripts/prueba-escaneo.mjs.
-- ============================================================

do $pruebas$
declare
  v_lunes        date := date_trunc('week', current_date + 280)::date;
  v_jueves       date;
  v_programada   date;
  v_ventana      date;
  v_cerrada      date;
  v_nueva        date;
  v_pasada       date := current_date - 400;
  v_hoy          date := current_date;

  v_b_lunes      uuid;
  v_b_uno        uuid;
  v_b_cerrado    uuid;
  v_b_jueves     uuid;
  v_b_programada uuid;
  v_b_ventana    uuid;
  v_b_cerrada    uuid;
  v_b_pasada     uuid;
  v_b_hoy        uuid;
  v_b_nuevo      uuid;
  v_b_pie        uuid;
  v_b_pie2       uuid;
  v_b_acomp      uuid;
  v_b_acomp2     uuid;
  v_duenio       text;
  v_inc          date;
  v_inc_nueva    date;
  v_inc_cancelar date;
  v_b_inc        uuid;
  v_b_inc2       uuid;
  v_b_inc3       uuid;
  v_token_inc    text;
  v_token_inc2   text;
  v_token_choque text;
  v_b_marcar     uuid;
  v_marcar       date := current_date - 407;

  v_admin        uuid;
  v_persona      uuid;
  v_cita         uuid;
  v_aviso        uuid;
  v_aviso2       uuid;
  v_token        text;
  v_token_otro   text;
  v_token_pie    text;
  v_codigo       text;
  v_codigo2      text;
  v_codigo3      text;
  v_texto        text;
  v_texto2       text;
  v_nombre       text;
  v_nombres      text;
  v_apellidos    text;
  v_telefono     text;
  v_email        text;
  v_numero       int;
  v_si           boolean;
  v_numero2      int;
  i              int;
  v_fila         record;
  v_json         jsonb;

  v_total        int;
  v_pasaron      int;
  v_lista        text;
begin
  v_jueves     := v_lunes + 3;
  v_programada := v_lunes + 7;
  v_ventana    := v_lunes + 10;
  v_cerrada    := v_lunes + 14;
  v_nueva      := v_lunes + 21;

  if exists (select 1 from dias_entrega
              where fecha in (v_lunes, v_jueves, v_programada, v_ventana, v_cerrada, v_nueva, v_pasada)) then
    raise exception 'PRUEBAS: ya hay fechas de entrega reales en las fechas de prueba (desde %). No se corrio nada.', v_lunes;
  end if;

  -- ==========================================================
  --  Herramientas (se borran solas al final)
  -- ==========================================================
  create temp table resultados (n serial, prueba text, paso boolean, detalle text);

  --  Corre p_sql y espera que falle con p_codigo.
  execute $f$
    create function pg_temp.esperar_error(p_prueba text, p_sql text, p_codigo text)
    returns void language plpgsql as $b$
    begin
      begin
        execute p_sql;
      exception when others then
        insert into resultados (prueba, paso, detalle)
        values (p_prueba, sqlerrm like '%' || p_codigo || '%', sqlerrm);
        return;
      end;
      insert into resultados (prueba, paso, detalle)
      values (p_prueba, false, 'no marco error; se esperaba ' || p_codigo);
    end
    $b$
  $f$;

  --  Corre p_sql y devuelve su primer valor como texto, o 'ERROR: ...'.
  --  Para comparar lo que devuelve una funcion sin que un error tumbe
  --  todas las pruebas que siguen. Lo que haga se queda (hasta el final).
  execute $f$
    create function pg_temp.valor(p_sql text)
    returns text language plpgsql as $b$
    declare
      v_valor text;
    begin
      execute p_sql into v_valor;
      return v_valor;
    exception when others then
      return 'ERROR: ' || sqlerrm;
    end
    $b$
  $f$;

  --  Corre p_sql y espera que funcione. Lo que haga se queda (hasta el final).
  execute $f$
    create function pg_temp.esperar_ok(p_prueba text, p_sql text)
    returns void language plpgsql as $b$
    begin
      execute p_sql;
      insert into resultados (prueba, paso, detalle) values (p_prueba, true, null);
    exception when others then
      insert into resultados (prueba, paso, detalle) values (p_prueba, false, sqlerrm);
    end
    $b$
  $f$;

  execute $f$
    create function pg_temp.comprobar(p_prueba text, p_condicion boolean, p_detalle text default null)
    returns void language sql as $b$
      insert into resultados (prueba, paso, detalle)
      values (p_prueba, coalesce(p_condicion, false), p_detalle);
    $b$
  $f$;

  --  Arma la llamada al registro publico con datos correctos por defecto,
  --  domicilio incluido (92105, San Diego) y el aviso de privacidad aceptado.
  execute $f$
    create function pg_temp.registro(
      p_bloque        uuid,
      p_codigo        text    default null,
      p_dispositivo   text    default null,
      p_nombre        text    default 'María',
      p_apellidos     text    default 'Pérez',
      p_telefono      text    default '+16195551234',
      p_email         text    default 'maria@gmail.com',
      p_pais          text    default 'US',
      p_cp            text    default '92105',
      p_colonia       text    default null,
      p_calle         text    default 'El Cajon Blvd',
      p_numero        text    default '4250',
      p_interior      text    default null,
      p_sin_domicilio boolean default false,
      p_acepto        boolean default true,
      p_acompanante   text    default null,
      p_fecha         date    default null,
      p_idioma        text    default null,
      p_boletin       boolean default false
    )
    returns text language sql as $b$
      select format(
        'select * from registrar_y_reservar(p_nombre => %L, p_apellidos => %L, p_telefono => %L, '
        'p_bloque_id => %L::uuid, p_email => %L, p_dispositivo => %L, p_codigo_anticipado => %L, '
        'p_pais => %L, p_codigo_postal => %L, p_colonia => %L, p_calle => %L, p_numero => %L, '
        'p_numero_interior => %L, p_sin_domicilio => %L::boolean, p_acepto_privacidad => %L::boolean, '
        'p_codigo_acompanante => %L, p_fecha => %L::date, p_idioma => %L, p_boletin => %L::boolean)',
        p_nombre, p_apellidos, p_telefono, p_bloque, p_email, p_dispositivo, p_codigo,
        p_pais, p_cp, p_colonia, p_calle, p_numero, p_interior, p_sin_domicilio, p_acepto,
        p_acompanante, p_fecha, p_idioma, p_boletin);
    $b$
  $f$;

  --  Arma la llamada al registro desde el panel (domicilio en Tijuana).
  execute $f$
    create function pg_temp.panel(
      p_bloque    uuid,
      p_nombre    text    default 'José',
      p_apellidos text    default 'Ramírez',
      p_telefono  text    default '+526641234567',
      p_email     text    default null,
      p_pais      text    default 'MX',
      p_cp        text    default '22000',
      p_colonia   text    default 'Zona Centro',
      p_calle     text    default 'Av. Revolución',
      p_numero    text    default '1234',
      p_acepto    boolean default true,
      p_acompanante text  default null,
      p_fecha     date    default null
    )
    returns text language sql as $b$
      select format(
        'select * from registrar_desde_panel(p_nombre => %L, p_apellidos => %L, p_telefono => %L, '
        'p_bloque_id => %L::uuid, p_email => %L, p_pais => %L, p_codigo_postal => %L, p_colonia => %L, '
        'p_calle => %L, p_numero => %L, p_acepto_privacidad => %L::boolean, '
        'p_codigo_acompanante => %L, p_fecha => %L::date)',
        p_nombre, p_apellidos, p_telefono, p_bloque, p_email, p_pais, p_cp, p_colonia, p_calle, p_numero, p_acepto,
        p_acompanante, p_fecha);
    $b$
  $f$;

  --  Arma la llamada para crear una fecha desde el panel.
  execute $f$
    create function pg_temp.crear(
      p_fecha date, p_inicio text, p_fin text, p_capacidad int,
      p_abre timestamptz, p_anticipado timestamptz default null
    )
    returns text language sql as $b$
      select format(
        'select crear_dia_entrega(p_fecha => %L::date, p_hora_inicio => %L::time, p_hora_fin => %L::time, '
        'p_capacidad => %s, p_abre_en => %L::timestamp, p_abre_anticipado_en => %L::timestamp)',
        p_fecha, p_inicio, p_fin, p_capacidad,
        p_abre at time zone 'America/Los_Angeles',
        p_anticipado at time zone 'America/Los_Angeles');
    $b$
  $f$;

  --  El registro para suscriptores se prende para estas pruebas: apagado
  --  (como esta desde el 23 de noviembre de 2026, seccion 60) ninguna fecha
  --  guarda hora de acceso anticipado. Se deshace al final, con todo lo demas.
  insert into configuracion (clave, valor) values ('acceso_suscriptores', 'si')
  on conflict (clave) do update set valor = excluded.valor;

  -- ==========================================================
  --  Datos de prueba
  -- ==========================================================
  insert into dias_entrega (fecha, abre_en, abre_anticipado_en, codigo_anticipado, cerrado) values
    (v_lunes,      now() - interval '1 day',    null,                        'ABCDEF', false),  -- abierta
    (v_jueves,     now() - interval '1 day',    null,                        'ABCDEG', false),  -- abierta, misma semana
    (v_programada, now() + interval '1 day',    now() + interval '12 hours', 'PRUEBA', false),  -- aun no abre
    (v_ventana,    now() + interval '1 day',    now() - interval '1 hour',   'K7MP2Q', false),  -- hora de suscriptores
    (v_cerrada,    now() - interval '1 day',    null,                        'CERRAD', true),   -- cerrada
    (v_pasada,     now() - interval '500 days', null,                        'PASADA', false);  -- ya paso

  insert into bloques (fecha, hora, capacidad) values (v_lunes, '14:00', 50) returning id into v_b_lunes;
  insert into bloques (fecha, hora, capacidad) values (v_lunes, '14:15', 1) returning id into v_b_uno;
  insert into bloques (fecha, hora, capacidad, cerrado) values (v_lunes, '14:30', 50, true) returning id into v_b_cerrado;
  insert into bloques (fecha, hora, capacidad) values (v_jueves, '14:00', 50) returning id into v_b_jueves;
  insert into bloques (fecha, hora, capacidad) values (v_programada, '14:00', 50) returning id into v_b_programada;
  insert into bloques (fecha, hora, capacidad) values (v_ventana, '14:00', 50) returning id into v_b_ventana;
  insert into bloques (fecha, hora, capacidad) values (v_cerrada, '14:00', 50) returning id into v_b_cerrada;
  insert into bloques (fecha, hora, capacidad) values (v_pasada, '14:00', 50) returning id into v_b_pasada;

  --  Codigos postales de prueba, por si el catalogo real todavia no se carga.
  insert into codigos_postales (pais, codigo, colonia, ciudad, municipio, estado) values
    ('US', '92105', null,          'San Diego', 'San Diego', 'California'),
    ('MX', '22000', 'Zona Centro', 'Tijuana',   'Tijuana',   'Baja California'),
    ('MX', '22000', 'Zona Norte',  'Tijuana',   'Tijuana',   'Baja California');

  -- ==========================================================
  --  1. Registro publico: datos de la persona
  -- ==========================================================
  perform pg_temp.esperar_error('Registro: sin nombre',
    pg_temp.registro(v_b_lunes, p_nombre => '  '), 'NOMBRE_REQUERIDO');
  perform pg_temp.esperar_error('Registro: sin apellidos',
    pg_temp.registro(v_b_lunes, p_apellidos => ''), 'APELLIDOS_REQUERIDOS');
  perform pg_temp.esperar_error('Registro: nombre con números',
    pg_temp.registro(v_b_lunes, p_nombre => 'Mar1a'), 'NOMBRE_INVALIDO');
  perform pg_temp.esperar_error('Registro: apellidos con números (el teléfono en la casilla equivocada)',
    pg_temp.registro(v_b_lunes, p_apellidos => '6641234567'), 'NOMBRE_INVALIDO');
  perform pg_temp.esperar_error('Registro: sin teléfono',
    pg_temp.registro(v_b_lunes, p_telefono => ''), 'TELEFONO_REQUERIDO');
  perform pg_temp.esperar_error('Registro: teléfono sin lada (+)',
    pg_temp.registro(v_b_lunes, p_telefono => '6641234567'), 'TELEFONO_INVALIDO');
  perform pg_temp.esperar_error('Registro: teléfono con espacios',
    pg_temp.registro(v_b_lunes, p_telefono => '+52 664 123 4567'), 'TELEFONO_INVALIDO');
  perform pg_temp.esperar_error('Registro: teléfono con letras',
    pg_temp.registro(v_b_lunes, p_telefono => '+52664abc4567'), 'TELEFONO_INVALIDO');
  perform pg_temp.esperar_error('Registro: teléfono con 16 dígitos',
    pg_temp.registro(v_b_lunes, p_telefono => '+1234567890123456'), 'TELEFONO_INVALIDO');
  perform pg_temp.esperar_error('Registro: teléfono demasiado corto',
    pg_temp.registro(v_b_lunes, p_telefono => '+5212'), 'TELEFONO_INVALIDO');
  perform pg_temp.esperar_error('Registro: teléfono con lada que empieza en 0',
    pg_temp.registro(v_b_lunes, p_telefono => '+0526641234567'), 'TELEFONO_INVALIDO');
  perform pg_temp.esperar_error('Registro: sin correo',
    pg_temp.registro(v_b_lunes, p_email => ''), 'EMAIL_REQUERIDO');
  perform pg_temp.esperar_error('Registro: correo sin @',
    pg_temp.registro(v_b_lunes, p_email => 'mariagmail.com'), 'EMAIL_INVALIDO');
  perform pg_temp.esperar_error('Registro: correo sin punto después de la @',
    pg_temp.registro(v_b_lunes, p_email => 'maria@gmail'), 'EMAIL_INVALIDO');
  perform pg_temp.esperar_error('Registro: correo con espacio',
    pg_temp.registro(v_b_lunes, p_email => 'maria @gmail.com'), 'EMAIL_INVALIDO');

  -- ==========================================================
  --  1b. Registro publico: domicilio y aviso de privacidad
  -- ==========================================================
  perform pg_temp.esperar_error('Domicilio: sin aceptar el aviso de privacidad no se registra',
    pg_temp.registro(v_b_lunes, p_acepto => false), 'CONSENTIMIENTO_REQUERIDO');
  perform pg_temp.esperar_error('Domicilio: solo México o Estados Unidos',
    pg_temp.registro(v_b_lunes, p_pais => 'CA'), 'PAIS_INVALIDO');
  perform pg_temp.esperar_error('Domicilio: sin código postal',
    pg_temp.registro(v_b_lunes, p_cp => ' '), 'CODIGO_POSTAL_REQUERIDO');
  perform pg_temp.esperar_error('Domicilio: código postal con letras',
    pg_temp.registro(v_b_lunes, p_cp => '92A05'), 'CODIGO_POSTAL_INVALIDO');
  perform pg_temp.esperar_error('Domicilio: código postal que no está en el catálogo',
    pg_temp.registro(v_b_lunes, p_cp => '00000'), 'CODIGO_POSTAL_NO_EXISTE');
  perform pg_temp.esperar_error('Domicilio: un código de México no sirve como ZIP de Estados Unidos',
    pg_temp.registro(v_b_lunes, p_pais => 'US', p_cp => '22000'), 'CODIGO_POSTAL_NO_EXISTE');
  perform pg_temp.esperar_error('Domicilio: sin calle',
    pg_temp.registro(v_b_lunes, p_calle => '  '), 'CALLE_REQUERIDA');
  perform pg_temp.esperar_error('Domicilio: una calle que es un punto',
    pg_temp.registro(v_b_lunes, p_calle => '.'), 'CALLE_INVALIDA');
  perform pg_temp.esperar_error('Domicilio: una calle de la misma letra repetida',
    pg_temp.registro(v_b_lunes, p_calle => 'aaaaa'), 'CALLE_INVALIDA');
  perform pg_temp.esperar_error('Domicilio: sin número',
    pg_temp.registro(v_b_lunes, p_numero => ''), 'NUMERO_REQUERIDO');
  perform pg_temp.esperar_error('Domicilio: número sin dígitos',
    pg_temp.registro(v_b_lunes, p_numero => 'abc'), 'NUMERO_INVALIDO');
  perform pg_temp.esperar_error('Domicilio: "S/N" solo se acepta en México',
    pg_temp.registro(v_b_lunes, p_numero => 'S/N'), 'NUMERO_INVALIDO');
  perform pg_temp.esperar_error('Domicilio: interior con símbolos',
    pg_temp.registro(v_b_lunes, p_interior => '5; x'), 'NUMERO_INTERIOR_INVALIDO');
  perform pg_temp.esperar_error('Domicilio: en México hay que elegir la colonia',
    pg_temp.registro(v_b_lunes, p_pais => 'MX', p_cp => '22000'), 'COLONIA_REQUERIDA');
  perform pg_temp.esperar_error('Domicilio: una colonia que no es de ese código postal',
    pg_temp.registro(v_b_lunes, p_pais => 'MX', p_cp => '22000', p_colonia => 'Colonia Inventada'),
    'COLONIA_INVALIDA');
  perform pg_temp.esperar_ok('Domicilio: en México, "s/n" como número',
    pg_temp.registro(v_b_lunes, p_pais => 'MX', p_cp => '22000', p_colonia => 'Zona Norte', p_numero => 's/n',
                     p_telefono => '+526641110001'));
  perform pg_temp.esperar_ok('Domicilio: sin domicilio fijo, basta el código postal',
    pg_temp.registro(v_b_lunes, p_sin_domicilio => true, p_calle => null, p_numero => null,
                     p_telefono => '+16195550199'));

  select count(*) into v_numero from personas p
   where p.telefono = '+16195550199' and p.sin_domicilio and p.codigo_postal = '92105'
     and p.ciudad = 'San Diego' and p.calle is null and p.direccion like 'Sin domicilio fijo%'
     and p.acepto_privacidad_en is not null;
  perform pg_temp.comprobar('Domicilio: sin domicilio fijo queda marcado, con su ciudad y cuándo aceptó el aviso',
    v_numero = 1, v_numero::text);

  select count(*) into v_numero from personas p
   where p.telefono = '+526641110001' and p.numero_exterior = 'S/N' and p.colonia = 'Zona Norte';
  perform pg_temp.comprobar('Domicilio: el número "s/n" se guarda como S/N', v_numero = 1, v_numero::text);

  select count(*) into v_numero from buscar_codigo_postal(' mx ', ' 22000 ') b
   where b.colonia = 'Zona Centro' and b.ciudad = 'Tijuana';
  perform pg_temp.comprobar('Domicilio: el formulario encuentra las colonias de un código postal',
    v_numero = 1, v_numero::text);
  select count(*) into v_numero from buscar_codigo_postal('US', '00000');
  perform pg_temp.comprobar('Domicilio: un código que no existe no devuelve nada', v_numero = 0, v_numero::text);

  -- ==========================================================
  --  1c. Quien se registro antes de pedir domicilio
  -- ==========================================================
  --  Asi quedaron los registros de antes: zona en "ciudad", sin pais ni direccion.
  insert into personas (codigo_corto, nombre, nombres, apellidos, telefono, email, ciudad)
  values ('CB-PRA1', 'Prueba Antes Domicilio', 'Prueba', 'Antes Domicilio', '+16195550111', 'antes@gmail.com', 'Chula Vista')
  returning id into v_persona;
  select (reservar_cita(v_persona, v_b_jueves)).token_qr into v_token_otro;

  perform pg_temp.comprobar('Antes del domicilio: la persona sigue igual (su zona, sin país ni dirección)',
    exists (select 1 from personas p
             where p.id = v_persona and p.ciudad = 'Chula Vista' and p.pais is null
               and p.direccion is null and not p.sin_domicilio and p.acepto_privacidad_en is null));

  select nombre into v_texto from consultar_cita(v_token_otro);
  perform pg_temp.comprobar('Antes del domicilio: su enlace de confirmación sigue funcionando',
    v_texto = 'Prueba Antes Domicilio', coalesce(v_texto, 'no encontró la cita'));

  perform pg_temp.esperar_ok('Antes del domicilio: registrar a alguien nuevo (con domicilio) no le cambia nada',
    pg_temp.registro(v_b_jueves, p_telefono => '+16195550113'));
  perform pg_temp.comprobar('Antes del domicilio: después de registros nuevos, su zona sigue ahí',
    (select ciudad from personas where id = v_persona) = 'Chula Vista');

  -- ==========================================================
  --  2. Registro publico: horario y fecha
  -- ==========================================================
  perform pg_temp.esperar_error('Registro: horario que no existe',
    pg_temp.registro(gen_random_uuid()), 'BLOQUE_NO_EXISTE');
  perform pg_temp.esperar_error('Registro: fecha cerrada',
    pg_temp.registro(v_b_cerrada), 'DIA_CERRADO');
  perform pg_temp.esperar_error('Registro: horario cerrado',
    pg_temp.registro(v_b_cerrado), 'BLOQUE_CERRADO');
  perform pg_temp.esperar_error('Registro: fecha que ya pasó',
    pg_temp.registro(v_b_pasada), 'FECHA_PASADA');

  -- ==========================================================
  --  3. Apertura y codigo de suscriptores
  -- ==========================================================
  perform pg_temp.esperar_error('Apertura: antes de abrir, sin código, nadie entra',
    pg_temp.registro(v_b_programada), 'AUN_NO_ABRE');
  perform pg_temp.esperar_error('Apertura: antes de la hora de suscriptores, ni con el código correcto',
    pg_temp.registro(v_b_programada, p_codigo => 'PRUEBA'), 'AUN_NO_ABRE');
  perform pg_temp.esperar_error('Apertura: en hora de suscriptores, sin código no entra',
    pg_temp.registro(v_b_ventana), 'AUN_NO_ABRE');
  perform pg_temp.esperar_error('Apertura: en hora de suscriptores, código equivocado',
    pg_temp.registro(v_b_ventana, p_codigo => 'ZZZZZZ'), 'CODIGO_ANTICIPADO_INVALIDO');
  perform pg_temp.esperar_error('Apertura: el código de otra fecha no sirve',
    pg_temp.registro(v_b_ventana, p_codigo => 'PRUEBA'), 'CODIGO_ANTICIPADO_INVALIDO');
  perform pg_temp.esperar_ok('Apertura: en hora de suscriptores, código correcto en minúsculas y con espacios',
    pg_temp.registro(v_b_ventana, p_codigo => ' k7mp2q '));

  select exists (select 1 from citas where bloque_id = v_b_ventana and con_codigo_anticipado) into v_si;
  perform pg_temp.comprobar('Apertura: la cita queda marcada como "entró con código"', v_si);

  -- ==========================================================
  --  4. Registro correcto: que guarda
  -- ==========================================================
  begin
    select r.token_qr into v_token
      from registrar_y_reservar(p_nombre => '  maría   josé ', p_apellidos => 'Pérez   López',
                                p_telefono => '+526641234567', p_bloque_id => v_b_lunes,
                                p_email => ' maria@gmail.com ', p_pais => 'mx', p_codigo_postal => ' 22000 ',
                                p_colonia => 'zona  centro', p_calle => '  Av.   Revolución ', p_numero => '1234-b',
                                p_numero_interior => '5', p_acepto_privacidad => true) r;
    perform pg_temp.comprobar('Registro: fecha abierta, sin código, entra', v_token is not null);
  exception when others then
    perform pg_temp.comprobar('Registro: fecha abierta, sin código, entra', false, sqlerrm);
  end;

  select p.nombre, p.nombres, p.apellidos, p.telefono, p.email
    into v_nombre, v_nombres, v_apellidos, v_telefono, v_email
    from citas c join personas p on p.id = c.persona_id
   where c.token_qr = v_token;

  perform pg_temp.comprobar('Registro: guarda nombres y apellidos por separado, sin espacios de más',
    v_nombres = 'maría josé' and v_apellidos = 'Pérez López', format('%s | %s', v_nombres, v_apellidos));
  perform pg_temp.comprobar('Registro: guarda el nombre completo (el que sale al escanear)',
    v_nombre = 'maría josé Pérez López', v_nombre);
  perform pg_temp.comprobar('Registro: guarda el teléfono internacional y el correo sin espacios',
    v_telefono = '+526641234567' and v_email = 'maria@gmail.com', format('%s | %s', v_telefono, v_email));

  select p.* into v_fila from citas c join personas p on p.id = c.persona_id where c.token_qr = v_token;
  perform pg_temp.comprobar('Registro: guarda el domicilio con la colonia y la ciudad del catálogo',
    v_fila.pais = 'MX' and v_fila.codigo_postal = '22000' and v_fila.colonia = 'Zona Centro'
    and v_fila.ciudad = 'Tijuana' and v_fila.estado = 'Baja California' and v_fila.calle = 'Av. Revolución'
    and v_fila.numero_exterior = '1234-B' and v_fila.numero_interior = '5' and not v_fila.sin_domicilio,
    format('%s | %s | %s | %s | %s | %s | %s', v_fila.pais, v_fila.codigo_postal, v_fila.colonia,
           v_fila.ciudad, v_fila.calle, v_fila.numero_exterior, v_fila.numero_interior));
  perform pg_temp.comprobar('Registro: arma la dirección completa y guarda cuándo aceptó el aviso',
    v_fila.direccion = 'Av. Revolución 1234-B Int. 5, Zona Centro, 22000 Tijuana, Baja California, México'
    and v_fila.acepto_privacidad_en is not null,
    v_fila.direccion);

  select nombre into v_texto from consultar_cita(v_token);
  perform pg_temp.comprobar('Confirmación: consultar_cita devuelve el nombre completo',
    v_texto = 'maría josé Pérez López', v_texto);

  -- ==========================================================
  --  5. Cupo
  -- ==========================================================
  perform pg_temp.esperar_ok('Cupo: horario de 1 lugar, la primera persona entra',
    pg_temp.registro(v_b_uno));
  perform pg_temp.esperar_error('Cupo: horario de 1 lugar, la segunda ya no',
    pg_temp.registro(v_b_uno, p_nombre => 'Rosa'), 'BLOQUE_LLENO');
  update citas set estado = 'cancelada' where bloque_id = v_b_uno;
  perform pg_temp.esperar_ok('Cupo: si se cancela, el lugar se libera',
    pg_temp.registro(v_b_uno));

  -- ==========================================================
  --  6. Limite por dispositivo (cuenta por fecha de entrega)
  -- ==========================================================
  --  Se pone en 2 solo durante la prueba; en la iglesia suele ser 1.
  insert into configuracion (clave, valor) values ('limite_citas_por_dispositivo', '2')
  on conflict (clave) do update set valor = excluded.valor;

  perform pg_temp.esperar_ok('Dispositivo: 1a cita del lunes',
    pg_temp.registro(v_b_lunes, p_dispositivo => 'prueba-disp-a', p_nombre => 'Lucía'));
  perform pg_temp.esperar_ok('Dispositivo: 2a cita del mismo lunes (el tope es 2)',
    pg_temp.registro(v_b_lunes, p_dispositivo => 'prueba-disp-a', p_nombre => 'Carmen'));
  perform pg_temp.esperar_error('Dispositivo: 3a cita del mismo lunes, ya no',
    pg_temp.registro(v_b_lunes, p_dispositivo => 'prueba-disp-a', p_nombre => 'Elena'), 'LIMITE_DISPOSITIVO');
  perform pg_temp.esperar_ok('Dispositivo: el jueves de esa misma semana es otra entrega, sí puede',
    pg_temp.registro(v_b_jueves, p_dispositivo => 'prueba-disp-a', p_nombre => 'Lucía'));
  perform pg_temp.esperar_ok('Dispositivo: otro teléfono sí puede',
    pg_temp.registro(v_b_lunes, p_dispositivo => 'prueba-disp-b', p_nombre => 'Julia'));
  perform pg_temp.esperar_ok('Dispositivo: otra fecha más adelante también',
    pg_temp.registro(v_b_ventana, p_codigo => 'K7MP2Q', p_dispositivo => 'prueba-disp-a', p_nombre => 'Lucía'));
  perform pg_temp.esperar_ok('Dispositivo: sin identificador (navegador bloqueado) no hay tope',
    pg_temp.registro(v_b_lunes, p_dispositivo => null, p_nombre => 'Sofía'));

  -- ==========================================================
  --  6b. La misma persona, el mismo día (sección 33)
  -- ==========================================================
  --  Con mala señal la gente toca "confirmar" dos veces, o regresa y lo
  --  vuelve a llenar. No debe salir una segunda cita, ni un error que la
  --  haga creer que se quedó sin lugar.
  v_codigo := pg_temp.valor(format('select r.codigo_corto from (%s) r',
    pg_temp.registro(v_b_lunes, p_nombre => 'Ofelia', p_telefono => '+16195557001', p_dispositivo => 'prueba-misma-a')));
  perform pg_temp.comprobar('Misma persona: la primera vez se registra', v_codigo is not null);

  v_texto := pg_temp.valor(format('select r.codigo_corto || ''|'' || r.ya_existia from (%s) r',
    pg_temp.registro(v_b_lunes, p_nombre => 'Ofelia', p_telefono => '+16195557001', p_dispositivo => 'prueba-misma-a')));
  perform pg_temp.comprobar('Misma persona: tocar confirmar otra vez devuelve SU cita, no una segunda',
    v_texto = v_codigo || '|true', v_texto);

  v_texto := pg_temp.valor(format('select r.codigo_corto from (%s) r',
    pg_temp.registro(v_b_lunes, p_nombre => '  OFELIA ', p_apellidos => 'perez', p_telefono => '+16195557001',
                     p_dispositivo => 'prueba-misma-b')));
  perform pg_temp.comprobar('Misma persona: con mayúsculas, sin acento y desde otro teléfono al rato, es la misma',
    v_texto = v_codigo, v_texto);

  select count(*) into v_numero from personas p where p.telefono = '+16195557001';
  perform pg_temp.comprobar('Misma persona: queda UNA persona, no tres', v_numero = 1, v_numero::text);

  --  Pasa el tiempo.
  update citas c set creada_en = now() - interval '2 hours'
    from personas p where p.id = c.persona_id and p.codigo_corto = v_codigo;

  perform pg_temp.esperar_error('Misma persona: horas después y desde otro teléfono, no se revela su código',
    pg_temp.registro(v_b_lunes, p_nombre => 'Ofelia', p_telefono => '+16195557001', p_dispositivo => 'prueba-misma-c'),
    'YA_REGISTRADO_ESE_DIA');

  v_texto := pg_temp.valor(format('select r.codigo_corto from (%s) r',
    pg_temp.registro(v_b_lunes, p_nombre => 'Ofelia', p_telefono => '+16195557001', p_dispositivo => 'prueba-misma-a')));
  perform pg_temp.comprobar('Misma persona: desde su mismo teléfono sí se le devuelve, aunque haya pasado el tiempo',
    v_texto = v_codigo, v_texto);

  v_texto := pg_temp.valor(format('select r.codigo_corto from (%s) r',
    pg_temp.registro(v_b_lunes, p_nombre => 'Ramiro', p_telefono => '+16195557001', p_dispositivo => null)));
  perform pg_temp.comprobar('Misma persona: alguien de la familia con el mismo teléfono sí saca la suya',
    v_texto is not null and v_texto <> v_codigo, v_texto);

  update citas c set estado = 'cancelada'
    from personas p where p.id = c.persona_id and p.codigo_corto = v_codigo;

  v_texto := pg_temp.valor(format('select r.codigo_corto from (%s) r',
    pg_temp.registro(v_b_lunes, p_nombre => 'Ofelia', p_telefono => '+16195557001', p_dispositivo => 'prueba-misma-c')));
  perform pg_temp.comprobar('Misma persona: si canceló, puede volver a sacar cita ese día',
    v_texto is not null and v_texto <> v_codigo, v_texto);
  perform pg_temp.comprobar('Código de 5 números (sección 45): el registro público da CB-10000 a CB-99999',
    v_texto ~ '^CB-[1-9][0-9]{4}$', v_texto);

  --  Cómo se lee lo que teclea la gente.
  perform pg_temp.comprobar('Código: "cb 4871" se lee CB-4871',
    normalizar_codigo_corto('cb 4871') = 'CB-4871', normalizar_codigo_corto('cb 4871'));
  perform pg_temp.comprobar('Código: con los cuatro números basta',
    normalizar_codigo_corto('4871') = 'CB-4871', normalizar_codigo_corto('4871'));
  perform pg_temp.comprobar('Código: la O es cero y la l es uno',
    normalizar_codigo_corto('CBO87l') = 'CB-0871', normalizar_codigo_corto('CBO87l'));
  perform pg_temp.comprobar('Código: un nombre de cuatro letras no se vuelve código',
    normalizar_codigo_corto('Lili') = 'LILI', normalizar_codigo_corto('Lili'));
  perform pg_temp.comprobar('Código de 5 números (sección 45): "cb 48213" y "48213" se leen CB-48213',
    normalizar_codigo_corto('cb 48213') = 'CB-48213' and normalizar_codigo_corto('48213') = 'CB-48213'
    and normalizar_codigo_corto('CBO8213') = 'CB-08213', normalizar_codigo_corto('48213'));
  perform pg_temp.comprobar('Código: 6 números ya no es un código',
    normalizar_codigo_corto('482131') = '482131', normalizar_codigo_corto('482131'));
  perform pg_temp.comprobar('Código: los de prueba y los de "sin cita" se quedan como están',
    normalizar_codigo_corto(' cb-prb2 ') = 'CB-PRB2' and normalizar_codigo_corto('SC-1234') = 'SC-1234');
  perform pg_temp.comprobar('Nombres: sin acentos, mayúsculas, guiones ni espacios de más',
    normalizar_texto('  MARÍA  de-la Luz ') = 'maria de la luz', normalizar_texto('  MARÍA  de-la Luz '));
  perform pg_temp.comprobar('Nombres: el apóstrofo no cuenta', normalizar_texto('O''Brien') = 'obrien');
  perform pg_temp.comprobar('Códigos parecidos: dos números al revés',
    codigos_parecidos('CB-4871', 'CB-4817'));
  perform pg_temp.comprobar('Códigos parecidos: un número distinto',
    codigos_parecidos('CB-4871', 'CB-4881'));
  perform pg_temp.comprobar('Códigos parecidos: revuelto del todo, no',
    not codigos_parecidos('CB-4871', 'CB-1478'));
  perform pg_temp.comprobar('Códigos parecidos: el mismo código no es "parecido"',
    not codigos_parecidos('CB-4871', 'CB-4871'));

  -- ==========================================================
  --  7. Una cita por semana (misma persona)
  -- ==========================================================
  insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
  values ('CB-PRB1', 'Prueba Semana', 'Prueba', 'Semana', '+16195550000')
  returning id into v_persona;

  perform pg_temp.esperar_ok('Semana: reserva el lunes',
    format('select reservar_cita(%L::uuid, %L::uuid)', v_persona, v_b_lunes));
  perform pg_temp.esperar_error('Semana: no puede reservar también el jueves',
    format('select reservar_cita(%L::uuid, %L::uuid)', v_persona, v_b_jueves), 'YA_TIENE_CITA_ESTA_SEMANA');
  update citas set estado = 'cancelada' where persona_id = v_persona;
  perform pg_temp.esperar_ok('Semana: si cancela el lunes, puede reservar el jueves',
    format('select reservar_cita(%L::uuid, %L::uuid)', v_persona, v_b_jueves));
  perform pg_temp.esperar_ok('Semana: la semana siguiente también puede',
    format('select reservar_cita(%L::uuid, %L::uuid)', v_persona, v_b_programada));

  -- ==========================================================
  --  8. Revisar el codigo de suscriptor (lo usa el calendario)
  -- ==========================================================
  perform pg_temp.comprobar('Código: correcto en hora de suscriptores',
    validar_codigo_anticipado(v_ventana, 'K7MP2Q'));
  perform pg_temp.comprobar('Código: acepta minúsculas y espacios',
    validar_codigo_anticipado(v_ventana, ' k7mp2q '));
  perform pg_temp.comprobar('Código: equivocado no sirve',
    not validar_codigo_anticipado(v_ventana, 'ZZZZZZ'));
  perform pg_temp.comprobar('Código: vacío no sirve',
    not validar_codigo_anticipado(v_ventana, null));
  perform pg_temp.comprobar('Código: antes de la hora de suscriptores no sirve',
    not validar_codigo_anticipado(v_programada, 'PRUEBA'));
  perform pg_temp.comprobar('Código: en una fecha ya abierta al público no hace falta (no se pide)',
    not validar_codigo_anticipado(v_lunes, 'ABCDEF'));

  -- ==========================================================
  --  9. Calendario publico
  -- ==========================================================
  select abierto into v_si from consultar_disponibilidad(v_programada, v_programada) limit 1;
  perform pg_temp.comprobar('Calendario: la fecha que aún no abre sale, pero bloqueada', v_si = false);

  select abierto into v_si from consultar_disponibilidad(v_lunes, v_lunes) limit 1;
  perform pg_temp.comprobar('Calendario: la fecha abierta sale abierta', v_si = true);

  select count(*) into v_numero from consultar_disponibilidad(v_cerrada, v_cerrada);
  perform pg_temp.comprobar('Calendario: la fecha cerrada no sale', v_numero = 0, v_numero::text);

  select count(*) into v_numero from consultar_disponibilidad(v_lunes, v_lunes) where bloque_id = v_b_cerrado;
  perform pg_temp.comprobar('Calendario: el horario cerrado no sale', v_numero = 0, v_numero::text);

  select libres into v_numero from consultar_disponibilidad(v_lunes, v_lunes) where bloque_id = v_b_uno;
  perform pg_temp.comprobar('Calendario: cuenta los lugares ocupados sin contar canceladas', v_numero = 0, v_numero::text);

  -- ==========================================================
  --  10. El caso del jueves: una fecha abierta que se vuelve a programar
  -- ==========================================================
  update dias_entrega
     set abre_en = now() + interval '2 hours', abre_anticipado_en = now() + interval '1 hour'
   where fecha = v_jueves;

  select abierto into v_si from consultar_disponibilidad(v_jueves, v_jueves) limit 1;
  perform pg_temp.comprobar('Caso jueves: con la apertura en el futuro, la fecha queda bloqueada', v_si = false);
  perform pg_temp.esperar_error('Caso jueves: antes de la hora de suscriptores nadie entra, ni con código',
    pg_temp.registro(v_b_jueves, p_codigo => 'ABCDEG'), 'AUN_NO_ABRE');

  update dias_entrega set abre_anticipado_en = now() - interval '1 minute' where fecha = v_jueves;
  perform pg_temp.esperar_error('Caso jueves: en hora de suscriptores, sin código no entra',
    pg_temp.registro(v_b_jueves), 'AUN_NO_ABRE');
  perform pg_temp.esperar_ok('Caso jueves: en hora de suscriptores, con código sí entra',
    pg_temp.registro(v_b_jueves, p_codigo => 'ABCDEG', p_nombre => 'Beatriz'));

  update dias_entrega set abre_en = now() - interval '1 minute' where fecha = v_jueves;
  perform pg_temp.esperar_ok('Caso jueves: ya abierta al público, entra sin código',
    pg_temp.registro(v_b_jueves, p_nombre => 'Guadalupe'));

  -- ==========================================================
  --  10b. Cancelar la propia cita (desde el enlace de confirmacion)
  -- ==========================================================
  select token_qr into v_token from citas where bloque_id = v_b_uno and estado <> 'cancelada' limit 1;

  perform pg_temp.esperar_ok('Cancelar: la persona cancela su cita desde su enlace',
    format('select cancelar_mi_cita(%L)', v_token));
  select estado into v_texto from citas where token_qr = v_token;
  perform pg_temp.comprobar('Cancelar: queda cancelada, con la hora y sin "quién" (fue la propia persona)',
    v_texto = 'cancelada'
    and (select cancelada_en is not null and cancelada_por is null from citas where token_qr = v_token),
    v_texto);
  perform pg_temp.esperar_ok('Cancelar: su lugar queda libre para otra persona',
    pg_temp.registro(v_b_uno));
  perform pg_temp.esperar_error('Cancelar: no se cancela dos veces',
    format('select cancelar_mi_cita(%L)', v_token), 'CITA_YA_CANCELADA');
  perform pg_temp.esperar_error('Cancelar: un enlace que no existe',
    'select cancelar_mi_cita(''no-existe'')', 'CITA_NO_EXISTE');

  insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
  values ('CB-PRB6', 'Prueba Entregada', 'Prueba', 'Entregada', '+16195550006') returning id into v_persona;
  insert into citas (persona_id, bloque_id, semana, token_qr, estado)
  values (v_persona, v_b_programada, date_trunc('week', v_programada)::date, 'token-prueba-entregada', 'entregada');
  perform pg_temp.esperar_error('Cancelar: una cita que ya se usó no se cancela',
    'select cancelar_mi_cita(''token-prueba-entregada'')', 'CITA_YA_ENTREGADA');

  insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
  values ('CB-PRB7', 'Prueba Pasada', 'Prueba', 'Pasada', '+16195550007') returning id into v_persona;
  insert into citas (persona_id, bloque_id, semana, token_qr)
  values (v_persona, v_b_pasada, date_trunc('week', v_pasada)::date, 'token-prueba-pasada');
  perform pg_temp.esperar_error('Cancelar: una cita de un día que ya pasó no se cancela',
    'select cancelar_mi_cita(''token-prueba-pasada'')', 'FECHA_PASADA');

  -- ==========================================================
  --  10c. Cambiar el horario (mover la cita)
  -- ==========================================================
  insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
  values ('CB-PRM1', 'Prueba Mover', 'Prueba', 'Mover', '+16195550011') returning id into v_persona;
  insert into citas (persona_id, bloque_id, semana, token_qr)
  values (v_persona, v_b_lunes, date_trunc('week', v_lunes)::date, 'token-prueba-mover')
  returning id into v_cita;

  --  Esta se deja quieta: la mueve el panel en la seccion 11. Va con su
  --  propia persona a proposito: si fuera la misma de arriba, mandarla al
  --  jueves le dejaria dos citas en la misma semana.
  insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
  values ('CB-PRM3', 'Prueba Mover Panel', 'Prueba', 'Mover Panel', '+16195550013') returning id into v_persona;
  insert into citas (persona_id, bloque_id, semana, token_qr)
  values (v_persona, v_b_ventana, date_trunc('week', v_ventana)::date, 'token-prueba-mover-panel');

  perform pg_temp.comprobar('Mover: antes de cambiar, le queda 1 cambio',
    cambios_restantes('token-prueba-mover') = 1, cambios_restantes('token-prueba-mover')::text);

  perform pg_temp.esperar_error('Mover: al mismo horario en el que ya está',
    format('select * from mover_mi_cita(''token-prueba-mover'', %L::uuid)', v_b_lunes), 'MISMO_HORARIO');

  --  v_b_uno tiene un solo lugar y ya esta ocupado desde la prueba de cupo.
  perform pg_temp.esperar_error('Mover: a un horario lleno',
    format('select * from mover_mi_cita(''token-prueba-mover'', %L::uuid)', v_b_uno), 'BLOQUE_LLENO');
  perform pg_temp.comprobar('Mover: si el horario estaba lleno, se queda con la cita que ya tenía',
    (select bloque_id from citas where id = v_cita) = v_b_lunes);

  perform pg_temp.esperar_error('Mover: a un horario cerrado',
    format('select * from mover_mi_cita(''token-prueba-mover'', %L::uuid)', v_b_cerrado), 'BLOQUE_CERRADO');
  perform pg_temp.esperar_error('Mover: a una fecha que todavía no abre',
    format('select * from mover_mi_cita(''token-prueba-mover'', %L::uuid)', v_b_programada), 'AUN_NO_ABRE');
  perform pg_temp.esperar_error('Mover: a una fecha cerrada',
    format('select * from mover_mi_cita(''token-prueba-mover'', %L::uuid)', v_b_cerrada), 'DIA_CERRADO');
  perform pg_temp.esperar_error('Mover: a una fecha que ya pasó',
    format('select * from mover_mi_cita(''token-prueba-mover'', %L::uuid)', v_b_pasada), 'FECHA_PASADA');

  perform pg_temp.esperar_ok('Mover: cambia del lunes al jueves',
    format('select * from mover_mi_cita(''token-prueba-mover'', %L::uuid)', v_b_jueves));
  perform pg_temp.comprobar('Mover: es la misma cita, con su mismo enlace y su misma persona',
    (select count(*) from citas where token_qr = 'token-prueba-mover') = 1
    and (select p.codigo_corto from personas p
          join citas c on c.persona_id = p.id
         where c.id = v_cita) = 'CB-PRM1');
  perform pg_temp.comprobar('Mover: queda en el horario nuevo y con su semana al día',
    (select bloque_id from citas where id = v_cita) = v_b_jueves
    and (select semana from citas where id = v_cita) = date_trunc('week', v_jueves)::date);
  perform pg_temp.comprobar('Mover: el cambio queda guardado en el historial',
    (select count(*) from movimientos_cita where cita_id = v_cita and origen = 'publico') = 1);
  perform pg_temp.comprobar('Mover: ya no le quedan cambios',
    cambios_restantes('token-prueba-mover') = 0);
  perform pg_temp.esperar_error('Mover: una segunda vez, ya no',
    format('select * from mover_mi_cita(''token-prueba-mover'', %L::uuid)', v_b_lunes), 'YA_CAMBIO_HORARIO');

  perform pg_temp.esperar_error('Mover: una cita que ya se usó',
    format('select * from mover_mi_cita(''token-prueba-entregada'', %L::uuid)', v_b_lunes), 'CITA_YA_ENTREGADA');
  perform pg_temp.esperar_error('Mover: una cita cancelada',
    format('select * from mover_mi_cita(%L, %L::uuid)', v_token, v_b_lunes), 'CITA_YA_CANCELADA');
  perform pg_temp.esperar_error('Mover: una cita de un día que ya pasó',
    format('select * from mover_mi_cita(''token-prueba-pasada'', %L::uuid)', v_b_lunes), 'FECHA_PASADA');
  perform pg_temp.esperar_error('Mover: un enlace que no existe',
    format('select * from mover_mi_cita(''no-existe'', %L::uuid)', v_b_lunes), 'CITA_NO_EXISTE');

  --  Quien ya tiene cita el lunes no puede mover la de otra semana al jueves:
  --  serian dos en la misma semana.
  insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
  values ('CB-PRM2', 'Prueba Semana Mover', 'Prueba', 'Semana Mover', '+16195550012') returning id into v_persona;
  insert into citas (persona_id, bloque_id, semana, token_qr)
  values (v_persona, v_b_lunes, date_trunc('week', v_lunes)::date, 'token-prueba-semana-a');
  insert into citas (persona_id, bloque_id, semana, token_qr)
  values (v_persona, v_b_ventana, date_trunc('week', v_ventana)::date, 'token-prueba-semana-b');

  perform pg_temp.esperar_error('Mover: no puede quedarse con dos citas en la misma semana',
    format('select * from mover_mi_cita(''token-prueba-semana-b'', %L::uuid)', v_b_jueves),
    'YA_TIENE_CITA_ESTA_SEMANA');
  perform pg_temp.comprobar('Mover: al no poder, su cita se queda donde estaba',
    (select bloque_id from citas where token_qr = 'token-prueba-semana-b') = v_b_ventana);

  -- ==========================================================
  --  10b. Acompanantes en el carro: un lugar es un carro (seccion 39)
  -- ==========================================================
  --  Un registro por telefono por dia, como en la iglesia.
  update configuracion set valor = '1' where clave = 'limite_citas_por_dispositivo';
  insert into bloques (fecha, hora, capacidad) values (v_jueves, '15:30', 1) returning id into v_b_acomp;
  insert into bloques (fecha, hora, capacidad) values (v_jueves, '15:45', 5) returning id into v_b_acomp2;

  v_duenio := pg_temp.valor(format('select r.codigo_corto from (%s) r',
    pg_temp.registro(v_b_acomp, p_nombre => 'Carlos', p_apellidos => 'Maneja', p_telefono => '+16195557001',
                     p_email => 'carlos.maneja@gmail.com', p_dispositivo => 'tel-carlos')));
  perform pg_temp.comprobar('Acompañantes: quien trae su carro aparta el lugar', v_duenio like 'CB-%', v_duenio);

  perform pg_temp.esperar_error('Acompañantes: con el lugar tomado, otro carro ya no cabe',
    pg_temp.registro(v_b_acomp, p_nombre => 'Otro', p_apellidos => 'Carro', p_telefono => '+16195557002',
                     p_email => 'otro.carro@gmail.com'), 'BLOQUE_LLENO');

  --  Desde el mismo telefono de quien maneja (la familia comparte telefono).
  v_texto := pg_temp.valor(format('select r.codigo_corto from (%s) r',
    pg_temp.registro(v_b_acomp, p_nombre => 'Laura', p_apellidos => 'Acompaña', p_telefono => '+16195557003',
                     p_email => 'laura.acompana@gmail.com', p_dispositivo => 'tel-carlos', p_acompanante => lower(v_duenio))));
  perform pg_temp.comprobar('Acompañantes: con el horario lleno, quien viene en ese carro sí se registra', v_texto like 'CB-%', v_texto);
  select count(*) into v_numero
    from citas c join personas p on p.id = c.persona_id
   where p.codigo_corto = v_texto and c.bloque_id = v_b_acomp
     and c.acompana_a = (select c2.id from citas c2 join personas p2 on p2.id = c2.persona_id where p2.codigo_corto = v_duenio);
  perform pg_temp.comprobar('Acompañantes: queda en el carro y el horario de quien maneja', v_numero = 1, v_numero::text);
  select d.ocupados into v_numero from consultar_disponibilidad(v_jueves, v_jueves) d where d.bloque_id = v_b_acomp;
  perform pg_temp.comprobar('Acompañantes: el horario sigue contando un carro, no dos personas', v_numero = 1, v_numero::text);

  --  Sin escoger horario (el dia ya no tiene lugares): basta la fecha.
  v_texto2 := pg_temp.valor(format('select r.hora::text from (%s) r',
    pg_temp.registro(null, p_nombre => 'Mario', p_apellidos => 'Acompaña', p_telefono => '+16195557004',
                     p_email => 'mario.acompana@gmail.com', p_acompanante => v_duenio, p_fecha => v_jueves)));
  perform pg_temp.comprobar('Acompañantes: sin escoger horario, le toca la hora de quien maneja', v_texto2 = '15:30:00', v_texto2);

  perform pg_temp.esperar_ok('Acompañantes: tercer acompañante',
    pg_temp.registro(v_b_acomp, p_nombre => 'Rosa', p_apellidos => 'Acompaña', p_telefono => '+16195557005',
                     p_email => 'rosa.acompana@gmail.com', p_acompanante => v_duenio));
  perform pg_temp.esperar_error('Acompañantes: el carro tiene tope (3 acompañantes)',
    pg_temp.registro(v_b_acomp, p_nombre => 'Luis', p_apellidos => 'Sobra', p_telefono => '+16195557006',
                     p_email => 'luis.sobra@gmail.com', p_acompanante => v_duenio), 'CARRO_LLENO');

  perform pg_temp.esperar_error('Acompañantes: un código que no existe',
    pg_temp.registro(v_b_acomp, p_nombre => 'Ana', p_apellidos => 'Inventa', p_telefono => '+16195557007',
                     p_email => 'ana.inventa@gmail.com', p_acompanante => 'CB-0000'), 'ACOMPANANTE_SIN_CITA');
  perform pg_temp.esperar_error('Acompañantes: el código de otro acompañante no sirve (no trae carro)',
    pg_temp.registro(v_b_acomp, p_nombre => 'Ana', p_apellidos => 'Inventa', p_telefono => '+16195557007',
                     p_email => 'ana.inventa@gmail.com', p_acompanante => v_texto), 'ACOMPANANTE_SIN_CITA');
  perform pg_temp.esperar_error('Acompañantes: ni pidiéndolo directo, un acompañante no lleva acompañantes',
    format('select reservar_cita(%L::uuid, %L::uuid, (select c.id from citas c join personas p on p.id = c.persona_id where p.codigo_corto = %L))',
           (select id from personas where codigo_corto = v_duenio), v_b_acomp, v_texto),
    'ACOMPANANTE_SIN_CITA');
  perform pg_temp.esperar_error('Acompañantes: quien maneja tiene que tener cita ese mismo día',
    pg_temp.registro(v_b_lunes, p_nombre => 'Ana', p_apellidos => 'Inventa', p_telefono => '+16195557007',
                     p_email => 'ana.inventa@gmail.com', p_acompanante => v_duenio), 'ACOMPANANTE_SIN_CITA');

  --  Cambiar de horario: el acompañante no por su cuenta; con quien maneja, juntos.
  select c.id into v_cita from citas c join personas p on p.id = c.persona_id where p.codigo_corto = v_texto;
  perform pg_temp.esperar_error('Acompañantes: no cambia de horario por su cuenta',
    format('select mover_cita(%L::uuid, %L::uuid, ''panel'')', v_cita, v_b_acomp2), 'ACOMPANANTE_SIN_CAMBIO');
  perform mover_cita((select c.id from citas c join personas p on p.id = c.persona_id where p.codigo_corto = v_duenio),
                     v_b_acomp2, 'panel');
  select count(*) into v_numero from citas c where c.bloque_id = v_b_acomp2;
  perform pg_temp.comprobar('Acompañantes: si quien maneja cambia de horario, su carro completo se mueve', v_numero = 4, v_numero::text);
  select d.ocupados into v_numero from consultar_disponibilidad(v_jueves, v_jueves) d where d.bloque_id = v_b_acomp2;
  perform pg_temp.comprobar('Acompañantes: y en el horario nuevo ocupa un solo lugar', v_numero = 1, v_numero::text);
  select d.ocupados into v_numero from consultar_disponibilidad(v_jueves, v_jueves) d where d.bloque_id = v_b_acomp;
  perform pg_temp.comprobar('Acompañantes: el horario de antes queda libre', v_numero = 0, v_numero::text);

  --  Con 1 carro y 3 acompañantes en un horario de 5, caben otros 4 carros.
  for i in 1 .. 4 loop
    perform pg_temp.esperar_ok(format('Acompañantes: caben los demás carros del horario (%s de 4)', i),
      pg_temp.registro(v_b_acomp2, p_nombre => 'Carro', p_apellidos => 'Numero ' || chr(64 + i),
                       p_telefono => '+1619555710' || i, p_email => format('carro%s@gmail.com', i)));
  end loop;
  perform pg_temp.esperar_error('Acompañantes: y el sexto carro ya no',
    pg_temp.registro(v_b_acomp2, p_nombre => 'Carro', p_apellidos => 'Sobra', p_telefono => '+16195557109',
                     p_email => 'carro.sobra@gmail.com'), 'BLOQUE_LLENO');

  perform pg_temp.comprobar('Acompañantes: nadie aparta lugar llamando a reservar_cita() desde el navegador',
    not has_function_privilege('anon', 'reservar_cita(uuid, uuid, uuid)', 'execute')
    and not has_function_privilege('authenticated', 'reservar_cita(uuid, uuid, uuid)', 'execute'));

  -- ==========================================================
  --  11. Panel, escaneo y roles (como la primera cuenta admin)
  -- ==========================================================
  select usuario_id into v_admin from personal where rol = 'admin' and activo order by creado_en limit 1;

  if v_admin is null then
    perform pg_temp.comprobar('Panel, escaneo y roles: OMITIDAS porque no hay ninguna cuenta admin', true, 'omitidas');
  else
    perform set_config('request.jwt.claim.sub', v_admin::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
    update personal set fila_hoy = null, fila_hoy_fecha = null where usuario_id = v_admin;

    select b.ocupados into v_numero from bloques_del_dia(v_jueves) b where b.bloque_id = v_b_acomp2;
    perform pg_temp.comprobar('Acompañantes: el panel cuenta carros (5), no personas (8)', v_numero = 5, v_numero::text);
    select count(*) into v_numero from citas_del_dia(v_jueves) c
     where c.en_carro_de = v_duenio and c.en_carro_de_nombre = 'Carlos Maneja';
    perform pg_temp.comprobar('Citas del día: cada acompañante dice en el carro de quién va', v_numero = 3, v_numero::text);
    select c.acompanantes into v_numero from citas_del_dia(v_jueves) c where c.codigo_corto = v_duenio;
    perform pg_temp.comprobar('Citas del día: quien maneja dice cuántos acompañantes trae', v_numero = 3, v_numero::text);
    select count(*) into v_numero from citas_del_dia(v_jueves) c
     where c.en_carro_de is null and c.acompanantes = 0 and c.hora = '15:45';
    perform pg_temp.comprobar('Citas del día: los carros sin acompañantes no dicen nada (4)', v_numero = 4, v_numero::text);

    -- ---------- Crear y editar fechas ----------
    perform pg_temp.esperar_error('Panel: no crea fechas que ya pasaron',
      pg_temp.crear(current_date - 1, '14:00', '18:30', 20, now()), 'FECHA_PASADA');
    perform pg_temp.esperar_error('Panel: el último horario no puede ir antes del primero',
      pg_temp.crear(v_nueva, '18:30', '14:00', 20, now()), 'HORARIO_INVALIDO');
    perform pg_temp.esperar_error('Panel: lugares negativos',
      pg_temp.crear(v_nueva, '14:00', '18:30', -1, now()), 'CAPACIDAD_INVALIDA');
    perform pg_temp.esperar_error('Panel: suscriptores no pueden entrar después del público',
      pg_temp.crear(v_nueva, '14:00', '18:30', 20, now() + interval '1 day', now() + interval '2 days'),
      'ANTICIPADO_DESPUES_DE_APERTURA');

    begin
      select crear_dia_entrega(v_nueva, '14:00', '18:30', 20,
                               (now() + interval '1 day') at time zone 'America/Los_Angeles',
                               (now() + interval '23 hours') at time zone 'America/Los_Angeles')
        into v_codigo;
      perform pg_temp.comprobar('Panel: crea la fecha y devuelve su código', v_codigo is not null);
    exception when others then
      perform pg_temp.comprobar('Panel: crea la fecha y devuelve su código', false, sqlerrm);
    end;

    select count(*) into v_numero from bloques where fecha = v_nueva;
    perform pg_temp.comprobar('Panel: crea horarios de 15 en 15 (2:00 a 6:30 PM son 19)', v_numero = 19, v_numero::text);
    perform pg_temp.comprobar('Panel: el código tiene 6 caracteres sin 0, O, 1 ni I',
      v_codigo ~ '^[A-HJ-NP-Z2-9]{6}$', v_codigo);
    perform pg_temp.esperar_error('Panel: no crea la misma fecha dos veces',
      pg_temp.crear(v_nueva, '14:00', '18:30', 20, now() + interval '1 day'), 'DIA_YA_EXISTE');

    select regenerar_codigo_anticipado(v_nueva) into v_texto;
    perform pg_temp.comprobar('Panel: "Generar otro" cambia el código',
      v_texto is distinct from v_codigo
      and v_texto = (select codigo_anticipado from dias_entrega where fecha = v_nueva),
      format('%s -> %s', v_codigo, v_texto));

    perform pg_temp.esperar_error('Panel: al editar, suscriptores no pueden entrar después del público',
      format('select actualizar_dia_entrega(%L::date, %L::timestamp, %L::timestamp, false)', v_nueva,
             (now() + interval '1 day') at time zone 'America/Los_Angeles',
             (now() + interval '2 days') at time zone 'America/Los_Angeles'),
      'ANTICIPADO_DESPUES_DE_APERTURA');

    -- ---------- Horarios ----------
    perform pg_temp.esperar_error('Horarios: no agrega una hora que ya existe',
      format('select agregar_bloque(%L::date, %L::time, 20)', v_nueva, '14:00'), 'BLOQUE_YA_EXISTE');

    begin
      select agregar_bloque(v_nueva, '18:45', 20) into v_b_nuevo;
      perform pg_temp.comprobar('Horarios: agrega una hora nueva', v_b_nuevo is not null);
    exception when others then
      perform pg_temp.comprobar('Horarios: agrega una hora nueva', false, sqlerrm);
    end;

    perform pg_temp.esperar_error('Horarios: lugares negativos',
      format('select actualizar_bloque(%L::uuid, -1, null)', v_b_lunes), 'CAPACIDAD_INVALIDA');
    perform pg_temp.esperar_ok('Horarios: cerrar un horario',
      format('select actualizar_bloque(%L::uuid, null, true)', v_b_lunes));
    perform pg_temp.esperar_error('Horarios: en un horario cerrado ya nadie se registra',
      pg_temp.registro(v_b_lunes, p_nombre => 'Teresa'), 'BLOQUE_CERRADO');
    perform pg_temp.esperar_ok('Horarios: reabrir el horario',
      format('select actualizar_bloque(%L::uuid, null, false)', v_b_lunes));
    perform pg_temp.esperar_error('Horarios: no se elimina un horario con registros',
      format('select eliminar_bloque(%L::uuid)', v_b_lunes), 'BLOQUE_CON_CITAS');
    perform pg_temp.esperar_ok('Horarios: se elimina un horario sin registros',
      format('select eliminar_bloque(%L::uuid)', v_b_nuevo));

    perform pg_temp.esperar_error('Panel: no se elimina una fecha con registros',
      format('select eliminar_dia_entrega(%L::date)', v_lunes), 'DIA_CON_CITAS');
    perform pg_temp.esperar_ok('Panel: se elimina una fecha sin registros',
      format('select eliminar_dia_entrega(%L::date)', v_nueva));
    select count(*) into v_numero from bloques where fecha = v_nueva;
    perform pg_temp.comprobar('Panel: al eliminar la fecha se van sus horarios', v_numero = 0, v_numero::text);

    -- ---------- Registro desde el panel ----------
    perform pg_temp.esperar_ok('Panel: registra sin correo', pg_temp.panel(v_b_lunes));
    v_texto := pg_temp.valor(format('select r.codigo_corto from (%s) r',
      pg_temp.panel(v_b_lunes, p_nombre => 'Cinco', p_telefono => '+16195550461')));
    perform pg_temp.comprobar('Código de 5 números (sección 45): el registro del panel también',
      v_texto ~ '^CB-[1-9][0-9]{4}$', v_texto);
    perform pg_temp.esperar_ok('Panel: registra en una fecha que aún no abre al público',
      pg_temp.panel(v_b_programada));
    perform pg_temp.esperar_error('Panel: no registra en una fecha cerrada',
      pg_temp.panel(v_b_cerrada), 'DIA_CERRADO');
    perform pg_temp.esperar_error('Panel: teléfono inválido',
      pg_temp.panel(v_b_lunes, p_telefono => '664 123 4567'), 'TELEFONO_INVALIDO');
    perform pg_temp.esperar_error('Panel: sin apellidos',
      pg_temp.panel(v_b_lunes, p_apellidos => ''), 'APELLIDOS_REQUERIDOS');
    perform pg_temp.esperar_error('Panel: correo mal escrito',
      pg_temp.panel(v_b_lunes, p_email => 'jose@'), 'EMAIL_INVALIDO');
    perform pg_temp.esperar_error('Panel: también pide que la persona confirme el aviso de privacidad',
      pg_temp.panel(v_b_lunes, p_acepto => false), 'CONSENTIMIENTO_REQUERIDO');
    perform pg_temp.esperar_error('Panel: también revisa el código postal contra el catálogo',
      pg_temp.panel(v_b_lunes, p_cp => '00000'), 'CODIGO_POSTAL_NO_EXISTE');

    -- ---------- Acompañantes desde el panel (sección 39) ----------
    --  El horario de las 3:30 del jueves (1 lugar) quedó libre cuando su
    --  carro se cambió de horario en 10b.
    v_duenio := pg_temp.valor(format('select r.codigo_corto from (%s) r',
      pg_temp.panel(v_b_acomp, p_nombre => 'Pedro', p_apellidos => 'Maneja', p_telefono => '+526641117001')));
    perform pg_temp.comprobar('Panel: registra a quien trae su carro', v_duenio like 'CB-%', v_duenio);
    perform pg_temp.esperar_error('Panel: con ese lugar tomado, otro carro ya no cabe',
      pg_temp.panel(v_b_acomp, p_nombre => 'Otro', p_apellidos => 'Carro', p_telefono => '+526641117002'),
      'BLOQUE_LLENO');

    v_texto := pg_temp.valor(format('select r.hora::text from (%s) r',
      pg_temp.panel(null, p_nombre => 'Lucía', p_apellidos => 'Acompaña', p_telefono => '+526641117003',
                    p_acompanante => lower(v_duenio), p_fecha => v_jueves)));
    perform pg_temp.comprobar('Panel: el acompañante queda a la hora de quien maneja, sin escoger horario',
      v_texto = '15:30:00', v_texto);
    select count(*) into v_numero
      from citas c join personas p on p.id = c.persona_id
     where p.nombres = 'Lucía' and p.apellidos = 'Acompaña' and c.bloque_id = v_b_acomp
       and c.acompana_a = (select c2.id from citas c2 join personas p2 on p2.id = c2.persona_id
                            where p2.codigo_corto = v_duenio);
    perform pg_temp.comprobar('Panel: el acompañante va en el carro de quien maneja', v_numero = 1, v_numero::text);
    select b.ocupados into v_numero from bloques_del_dia(v_jueves) b where b.bloque_id = v_b_acomp;
    perform pg_temp.comprobar('Panel: el horario sigue contando un carro, no dos personas', v_numero = 1, v_numero::text);

    perform pg_temp.esperar_error('Panel: un código de quien maneja que no existe',
      pg_temp.panel(null, p_nombre => 'Ana', p_apellidos => 'Inventa', p_telefono => '+526641117004',
                    p_acompanante => 'CB-0000', p_fecha => v_jueves), 'ACOMPANANTE_SIN_CITA');
    perform pg_temp.esperar_error('Panel: quien maneja tiene que tener cita ese mismo día',
      pg_temp.panel(v_b_lunes, p_nombre => 'Ana', p_apellidos => 'Inventa', p_telefono => '+526641117004',
                    p_acompanante => v_duenio), 'ACOMPANANTE_SIN_CITA');

    perform pg_temp.esperar_ok('Panel: segundo acompañante',
      pg_temp.panel(null, p_nombre => 'Beto', p_apellidos => 'Acompaña', p_telefono => '+526641117005',
                    p_acompanante => v_duenio, p_fecha => v_jueves));
    perform pg_temp.esperar_ok('Panel: tercer acompañante',
      pg_temp.panel(null, p_nombre => 'Chuy', p_apellidos => 'Acompaña', p_telefono => '+526641117006',
                    p_acompanante => v_duenio, p_fecha => v_jueves));
    perform pg_temp.esperar_error('Panel: el tope por carro también vale desde el panel',
      pg_temp.panel(null, p_nombre => 'Dani', p_apellidos => 'Sobra', p_telefono => '+526641117007',
                    p_acompanante => v_duenio, p_fecha => v_jueves), 'CARRO_LLENO');

    perform pg_temp.comprobar('Panel: nadie sin sesión registra desde el panel',
      not has_function_privilege('anon',
        'registrar_desde_panel(text, text, text, uuid, text, text, text, text, text, text, text, boolean, boolean, text, date)',
        'execute'));

    v_codigo := pg_temp.valor(format('select r.codigo_corto from (%s) r',
      pg_temp.panel(v_b_lunes, p_nombre => 'Ignacio', p_telefono => '+526641110000')));
    v_texto := pg_temp.valor(format('select r.codigo_corto || ''|'' || r.ya_existia from (%s) r',
      pg_temp.panel(v_b_lunes, p_nombre => 'IGNACIO', p_telefono => '+526641110000')));
    perform pg_temp.comprobar('Panel: registrar a la misma persona otra vez ese día devuelve la cita que ya tenía',
      v_texto = v_codigo || '|true', v_texto);

    -- ---------- Escaneo ----------
    if not exists (select 1 from dias_entrega where fecha = v_hoy) then
      insert into dias_entrega (fecha, abre_en, codigo_anticipado) values (v_hoy, now() - interval '1 day', 'HOYHOY');
    end if;
    insert into bloques (fecha, hora, capacidad) values (v_hoy, '23:58', 10)
    on conflict (fecha, hora, fila) do update set capacidad = excluded.capacidad
    returning id into v_b_hoy;

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRB2', 'Prueba Escaneo', 'Prueba', 'Escaneo', '+16195550001') returning id into v_persona;
    select (reservar_cita(v_persona, v_b_hoy)).token_qr into v_token;

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRB3', 'Prueba Otra Fecha', 'Prueba', 'Otra Fecha', '+16195550002') returning id into v_persona;
    select (reservar_cita(v_persona, v_b_programada)).token_qr into v_token_otro;

    select resultado into v_texto from registrar_entrega(v_token);
    perform pg_temp.comprobar('Escaneo: la primera vez, VALIDO', v_texto = 'VALIDO', v_texto);
    select resultado into v_texto from registrar_entrega(v_token);
    perform pg_temp.comprobar('Escaneo: el mismo QR otra vez, YA_USADO', v_texto = 'YA_USADO', v_texto);
    select resultado into v_texto from registrar_entrega_por_codigo('cb-prb2');
    perform pg_temp.comprobar('Escaneo: por código corto tampoco entrega dos veces', v_texto = 'YA_USADO', v_texto);
    select resultado into v_texto from registrar_entrega(v_token_otro);
    perform pg_temp.comprobar('Escaneo: QR de otro día, OTRA_FECHA', v_texto = 'OTRA_FECHA', v_texto);
    select resultado into v_texto from registrar_entrega('no-existe');
    perform pg_temp.comprobar('Escaneo: QR que no existe, NO_EXISTE', v_texto = 'NO_EXISTE', v_texto);
    select resultado into v_texto from registrar_entrega_autorizada(v_token_otro, null);
    perform pg_temp.comprobar('Escaneo: el admin autoriza otro día sin código', v_texto = 'VALIDO_AUTORIZADO', v_texto);
    select resultado into v_texto from registrar_entrega_autorizada(v_token_otro, null);
    perform pg_temp.comprobar('Escaneo: autorizado tampoco entrega dos veces', v_texto = 'YA_USADO', v_texto);

    -- ---------- Búsqueda y códigos mal tecleados (sección 33) ----------
    --  Un código libre cuyo "al revés" y cuyo "un número distinto" tampoco
    --  existan: si existieran, la búsqueda los encontraría de verdad y no
    --  como parecidos.
    for i in 1000 .. 9999 loop
      v_codigo  := 'CB-' || i::text;
      v_codigo2 := 'CB-' || ((substr(i::text, 1, 1)::int % 9) + 1)::text || substr(i::text, 2);
      v_codigo3 := 'CB-' || substr(i::text, 1, 2) || substr(i::text, 4, 1) || substr(i::text, 3, 1);
      exit when substr(i::text, 3, 1) <> substr(i::text, 4, 1)
            and not exists (select 1 from personas p where p.codigo_corto in (v_codigo, v_codigo2, v_codigo3));
    end loop;

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values (v_codigo, 'María Ñúñez Prueba', 'María', 'Ñúñez Prueba', '+16195550401') returning id into v_persona;
    select (reservar_cita(v_persona, v_b_hoy)).token_qr into v_token;

    select count(*) into v_numero from buscar_para_escaneo('maria nunez') b where b.codigo_corto = v_codigo;
    perform pg_temp.comprobar('Búsqueda: sin acentos encuentra a "María Ñúñez"', v_numero = 1, v_numero::text);
    select count(*) into v_numero from buscar_para_escaneo('Ñúñez   María') b where b.codigo_corto = v_codigo;
    perform pg_temp.comprobar('Búsqueda: con las palabras en otro orden también', v_numero = 1, v_numero::text);
    select count(*) into v_numero from buscar_para_escaneo(lower(replace(v_codigo, '-', ' '))) b
     where b.codigo_corto = v_codigo and not b.parecido;
    perform pg_temp.comprobar('Búsqueda: "cb 1234" encuentra CB-1234', v_numero = 1, v_numero::text);
    select count(*) into v_numero from buscar_para_escaneo(right(v_codigo, 4)) b where b.codigo_corto = v_codigo;
    perform pg_temp.comprobar('Búsqueda: con los cuatro números basta', v_numero = 1, v_numero::text);
    select count(*) into v_numero from buscar_para_escaneo(v_codigo3) b where b.codigo_corto = v_codigo and b.parecido;
    perform pg_temp.comprobar('Búsqueda: dos números al revés sugiere el código parecido', v_numero = 1, v_numero::text);
    select count(*) into v_numero from buscar_para_escaneo(v_codigo2) b where b.codigo_corto = v_codigo and b.parecido;
    perform pg_temp.comprobar('Búsqueda: un número equivocado también', v_numero = 1, v_numero::text);

    select resultado into v_texto from registrar_entrega_por_codigo(lower(replace(v_codigo, '-', '')));
    perform pg_temp.comprobar('Escaneo: el código tecleado sin guion y en minúsculas también entrega',
      v_texto = 'VALIDO', v_texto);

    -- ---------- Deshacer una entrega marcada por error (sección 33) ----------
    perform pg_temp.esperar_error('Deshacer: sin motivo no se deshace',
      format('select anular_entrega(%L, ''   '')', v_codigo), 'MOTIVO_REQUERIDO');

    v_texto := pg_temp.valor(format('select anular_entrega(%L, %L)', lower(v_codigo), 'Se le entregó a otra persona'));
    perform pg_temp.comprobar('Deshacer: la entrega de hoy se deshace', v_texto = 'ANULADA', v_texto);

    select c.estado into v_texto from citas c where c.token_qr = v_token;
    perform pg_temp.comprobar('Deshacer: la cita vuelve a estar pendiente', v_texto = 'reservada', v_texto);

    select count(*) into v_numero
      from anulaciones_entrega a join citas c on c.id = a.cita_id
     where c.token_qr = v_token and a.motivo = 'Se le entregó a otra persona' and a.anulada_por = v_admin;
    perform pg_temp.comprobar('Deshacer: queda quién, cuándo y por qué', v_numero = 1, v_numero::text);

    perform pg_temp.esperar_error('Deshacer: lo que ya se deshizo no se deshace dos veces',
      format('select anular_entrega(%L, ''Otra vez'')', v_codigo), 'ENTREGA_NO_EXISTE');
    perform pg_temp.esperar_error('Deshacer: un código que no existe',
      'select anular_entrega(''CB-NOEXISTE'', ''Prueba'')', 'ENTREGA_NO_EXISTE');

    select resultado into v_texto from registrar_entrega(v_token);
    perform pg_temp.comprobar('Deshacer: el código vuelve a servir para la persona correcta', v_texto = 'VALIDO', v_texto);
    select resultado into v_texto from registrar_entrega(v_token);
    perform pg_temp.comprobar('Deshacer: y otra vez da una sola caja', v_texto = 'YA_USADO', v_texto);

    -- ---------- Ver el QR desde el panel (sección 34) ----------
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRQ1', 'Prueba Ver QR', 'Prueba', 'Ver QR', '+16195550501') returning id into v_persona;
    select (reservar_cita(v_persona, v_b_hoy)).token_qr into v_token;

    v_texto := pg_temp.valor(format('select token from qr_de_cita(%L, %L::date, %L::time)', 'cb-prq1', v_hoy, '23:58'));
    perform pg_temp.comprobar('Ver QR: el admin ve el QR de una cita de hoy', v_texto = v_token, v_texto);
    select count(*) into v_numero
      from qr_vistos q join citas c on c.id = q.cita_id
     where c.token_qr = v_token and q.visto_por = v_admin;
    perform pg_temp.comprobar('Ver QR: queda quién lo vio y cuándo', v_numero = 1, v_numero::text);

    select resultado into v_texto from registrar_entrega(v_token);
    perform pg_temp.comprobar('Ver QR: el QR que se ve es el que sirve', v_texto = 'VALIDO', v_texto);
    v_texto := pg_temp.valor(format('select estado from qr_de_cita(%L, %L::date, %L::time)', 'CB-PRQ1', v_hoy, '23:58'));
    perform pg_temp.comprobar('Ver QR: el de una cita ya entregada se ve, y dice que ya se entregó',
      v_texto = 'entregada', v_texto);

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRQ2', 'Prueba QR Cancelada', 'Prueba', 'QR Cancelada', '+16195550502') returning id into v_persona;
    perform reservar_cita(v_persona, v_b_hoy);
    perform cancelar_cita_panel('CB-PRQ2', v_hoy, '23:58', 'Prueba');
    perform pg_temp.esperar_error('Ver QR: el de una cita cancelada no se da', format('select * from qr_de_cita(%L, %L::date, %L::time)', 'CB-PRQ2', v_hoy, '23:58'), 'CITA_NO_EXISTE');
    perform pg_temp.esperar_error('Ver QR: un código que no existe', format('select * from qr_de_cita(%L, %L::date, %L::time)', 'CB-NOEXISTE', v_hoy, '23:58'), 'CITA_NO_EXISTE');

    -- ---------- Marcar entregada a mano (sección 35) ----------
    --  Su propio día pasado: los días pasados de los reportes no se tocan.
    insert into dias_entrega (fecha, abre_en, codigo_anticipado) values (v_marcar, now() - interval '500 days', 'MARCAR');
    insert into bloques (fecha, hora, capacidad) values (v_marcar, '14:00', 5) returning id into v_b_marcar;

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRE1', 'Prueba Marcar Mano', 'Prueba', 'Marcar Mano', '+16195550701') returning id into v_persona;
    insert into citas (persona_id, bloque_id, semana, token_qr)
    values (v_persona, v_b_marcar, date_trunc('week', v_marcar)::date, 'token-prueba-marcar-mano') returning id into v_cita;

    v_texto := pg_temp.valor(format('select marcar_entregada_panel(%L, %L::date, %L::time, %L)',
      'cb-pre1', v_marcar, '14:00', 'No se registró al escanear'));
    perform pg_temp.comprobar('Marcar a mano: el admin marca una cita de un día pasado', v_texto = 'MARCADA', v_texto);

    select c.estado, c.usado_en::date::text into v_texto, v_texto2 from citas c where c.id = v_cita;
    perform pg_temp.comprobar('Marcar a mano: queda entregada, con la fecha de su cita (cuenta ese día)',
      v_texto = 'entregada' and v_texto2 = v_marcar::text, v_texto || ' ' || v_texto2);

    select count(*) into v_numero from entregas_marcadas m
     where m.cita_id = v_cita and m.marcada_por = v_admin and m.motivo = 'No se registró al escanear';
    perform pg_temp.comprobar('Marcar a mano: queda quién, cuándo y por qué', v_numero = 1, v_numero::text);

    perform pg_temp.esperar_error('Marcar a mano: no se marca dos veces (una sola caja)',
      format('select marcar_entregada_panel(%L, %L::date, %L::time)', 'CB-PRE1', v_marcar, '14:00'), 'CITA_YA_ENTREGADA');
    perform pg_temp.esperar_error('Marcar a mano: una fecha que no ha llegado',
      format('select marcar_entregada_panel(%L, %L::date, %L::time)', 'CB-PRE1', v_hoy + 3, '14:00'), 'FECHA_FUTURA');
    perform pg_temp.esperar_error('Marcar a mano: un código que no existe',
      format('select marcar_entregada_panel(%L, %L::date, %L::time)', 'CB-NOEXISTE', v_marcar, '14:00'), 'CITA_NO_EXISTE');

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRE2', 'Prueba Marcar Cancelada', 'Prueba', 'Marcar Cancelada', '+16195550702') returning id into v_persona;
    insert into citas (persona_id, bloque_id, semana, token_qr, estado, cancelada_en)
    values (v_persona, v_b_marcar, date_trunc('week', v_marcar)::date, 'token-prueba-marcar-cancelada', 'cancelada', now());
    perform pg_temp.esperar_error('Marcar a mano: una cancelada no se marca',
      format('select marcar_entregada_panel(%L, %L::date, %L::time)', 'CB-PRE2', v_marcar, '14:00'), 'CITA_NO_EXISTE');

    select count(*) into v_numero from citas_del_dia(v_marcar) d
     where d.codigo_corto = 'CB-PRE1' and d.estado = 'entregada' and d.marcada_por is not null;
    perform pg_temp.comprobar('Marcar a mano: la lista del día dice quién la marcó', v_numero = 1, v_numero::text);

    select resultado into v_texto from registrar_entrega('token-prueba-marcar-mano');
    perform pg_temp.comprobar('Marcar a mano: ese QR ya no da otra caja', v_texto in ('YA_USADO', 'OTRA_FECHA'), v_texto);

    -- ---------- Incidencias del día (sección 36) ----------
    --  Tres fechas propias, lejos de las demás pruebas: un lunes (se mueve al
    --  martes de la semana siguiente) y el lunes de esa semana (se cancela).
    v_inc          := v_lunes + 42;
    v_inc_nueva    := v_lunes + 50;
    v_inc_cancelar := v_lunes + 49;
    insert into dias_entrega (fecha, abre_en, codigo_anticipado) values
      (v_inc,          now() - interval '1 day', 'INCID1'),
      (v_inc_cancelar, now() - interval '1 day', 'INCID2');
    insert into bloques (fecha, hora, capacidad) values (v_inc, '15:00', 3) returning id into v_b_inc;
    insert into bloques (fecha, hora, capacidad) values (v_inc, '15:15', 3) returning id into v_b_inc2;
    insert into bloques (fecha, hora, capacidad) values (v_inc_cancelar, '15:00', 3) returning id into v_b_inc3;

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRI1', 'Prueba Incidencia Uno', 'Prueba', 'Incidencia Uno', '+16195550801') returning id into v_persona;
    select (reservar_cita(v_persona, v_b_inc)).token_qr into v_token_inc;
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRI2', 'Prueba Incidencia Dos', 'Prueba', 'Incidencia Dos', '+16195550802') returning id into v_persona;
    select (reservar_cita(v_persona, v_b_inc2)).token_qr into v_token_inc2;
    --  Esta persona ya tiene su cita en la semana a la que se va a mover el día.
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRI3', 'Prueba Incidencia Choque', 'Prueba', 'Incidencia Choque', '+16195550803') returning id into v_persona;
    select (reservar_cita(v_persona, v_b_inc)).token_qr into v_token_choque;
    insert into citas (persona_id, bloque_id, semana, token_qr)
    values (v_persona, v_b_inc3, date_trunc('week', v_inc_cancelar)::date, 'token-prueba-incidencia-cancelar');

    -- Retraso
    v_texto := pg_temp.valor(format('select anunciar_retraso(%L::date, 30, %L)', v_inc, '  El camión   viene tarde '));
    perform pg_temp.comprobar('Incidencia: se avisa un retraso', v_texto = 'AVISADO', v_texto);
    select count(*) into v_numero from incidencia_de_cita(v_token_inc) x where x.tipo = 'retraso' and x.minutos = 30
       and x.mensaje = 'El camión viene tarde';
    perform pg_temp.comprobar('Incidencia: la página de la cita ve el retraso y el mensaje', v_numero = 1, v_numero::text);
    perform anunciar_retraso(v_inc, 45);
    select count(*) into v_numero from incidencias_publicas() x where x.fecha = v_inc and x.tipo = 'retraso';
    select minutos into v_numero2 from incidencias_publicas() x where x.fecha = v_inc and x.tipo = 'retraso';
    perform pg_temp.comprobar('Incidencia: el retraso nuevo reemplaza al anterior', v_numero = 1 and v_numero2 = 45,
      format('%s avisos, %s min', v_numero, v_numero2));
    v_texto := pg_temp.valor(format('select anunciar_retraso(%L::date, 0)', v_inc));
    select count(*) into v_numero from incidencias_publicas() x where x.fecha = v_inc and x.tipo = 'retraso';
    perform pg_temp.comprobar('Incidencia: con 0 minutos el aviso se quita', v_texto = 'RETIRADO' and v_numero = 0, v_texto);
    perform pg_temp.esperar_error('Incidencia: más de 8 horas de retraso no',
      format('select anunciar_retraso(%L::date, 500)', v_inc), 'MINUTOS_INVALIDOS');
    perform pg_temp.esperar_error('Incidencia: un día que ya pasó no',
      format('select anunciar_retraso(%L::date, 30)', v_pasada), 'FECHA_PASADA');
    perform pg_temp.esperar_error('Incidencia: una fecha sin entrega',
      format('select anunciar_retraso(%L::date, 30)', v_lunes + 43), 'DIA_NO_EXISTE');

    -- Mover
    perform pg_temp.esperar_error('Incidencia: no se mueve a una fecha que ya tiene entrega',
      format('select * from mover_entrega(%L::date, %L::date)', v_inc, v_inc_cancelar), 'FECHA_YA_TIENE_ENTREGA');
    perform pg_temp.esperar_error('Incidencia: no se mueve al mismo día',
      format('select * from mover_entrega(%L::date, %L::date)', v_inc, v_inc), 'FECHA_NUEVA_INVALIDA');

    select m.movidas, m.sin_mover into v_numero, v_numero2
      from mover_entrega(v_inc, v_inc_nueva, 'No llegó el camión') m;
    perform pg_temp.comprobar('Incidencia: se mueven las citas; la que choca con su cita de esa semana se queda',
      v_numero = 2 and v_numero2 = 1, format('movidas %s, sin mover %s', v_numero, v_numero2));

    select b.fecha::text || ' ' || b.hora::text into v_texto
      from citas c join bloques b on b.id = c.bloque_id where c.token_qr = v_token_inc2;
    perform pg_temp.comprobar('Incidencia: la cita movida conserva su QR y su hora, en la fecha nueva',
      v_texto = v_inc_nueva::text || ' 15:15:00', v_texto);

    select count(*) into v_numero from bloques b where b.fecha = v_inc_nueva and b.capacidad = 3;
    perform pg_temp.comprobar('Incidencia: la fecha nueva tiene los mismos horarios y cupos', v_numero = 2, v_numero::text);
    perform pg_temp.comprobar('Incidencia: la fecha original queda cerrada',
      (select d.cerrado from dias_entrega d where d.fecha = v_inc)
      and not exists (select 1 from bloques b where b.fecha = v_inc and not b.cerrado));
    perform pg_temp.esperar_error('Incidencia: en la fecha original ya no se reserva',
      pg_temp.registro(v_b_inc2, p_telefono => '+16195550809', p_nombre => 'Prueba', p_apellidos => 'Tarde'), 'CERRADO');

    select count(*) into v_numero from movimientos_cita m
      join citas c on c.id = m.cita_id where c.token_qr = v_token_inc and m.origen = 'incidencia' and m.usuario_id = v_admin;
    perform pg_temp.comprobar('Incidencia: el movimiento queda en el historial de la cita', v_numero = 1, v_numero::text);
    perform pg_temp.comprobar('Incidencia: mover no le gasta a la persona su cambio de horario',
      cambios_restantes(v_token_inc) = 1, cambios_restantes(v_token_inc)::text);

    select count(*) into v_numero from incidencia_de_cita(v_token_inc) x
     where x.tipo = 'movida' and x.fecha = v_inc and x.fecha_nueva = v_inc_nueva and x.mensaje = 'No llegó el camión';
    perform pg_temp.comprobar('Incidencia: la página de la cita dice de qué fecha se movió', v_numero = 1, v_numero::text);

    select count(*) into v_numero from personas_a_avisar(v_inc) x where x.telefono is not null;
    perform pg_temp.comprobar('Incidencia: a quién avisar: las movidas y la que se quedó', v_numero = 3, v_numero::text);
    perform pg_temp.esperar_error('Incidencia: una fecha que ya se movió no se vuelve a mover',
      format('select * from mover_entrega(%L::date, %L::date)', v_inc, v_inc_nueva + 7), 'DIA_YA_RESUELTO');

    -- Cancelar
    v_numero := pg_temp.valor(format('select cancelar_entrega(%L::date, %L)', v_inc_cancelar, 'Día festivo'))::int;
    perform pg_temp.comprobar('Incidencia: se cancela la entrega', v_numero = 1, v_numero::text);
    select c.estado || ' / ' || c.motivo_cancelacion into v_texto from citas c where c.token_qr = 'token-prueba-incidencia-cancelar';
    perform pg_temp.comprobar('Incidencia: la cita queda cancelada con el motivo', v_texto = 'cancelada / Día festivo', v_texto);
    select count(*) into v_numero from incidencia_de_cita('token-prueba-incidencia-cancelar') x where x.tipo = 'cancelada';
    perform pg_temp.comprobar('Incidencia: la página de la cita dice que se canceló la entrega', v_numero = 1, v_numero::text);
    select count(*) into v_numero from personas_a_avisar(v_inc_cancelar);
    perform pg_temp.comprobar('Incidencia: a quién avisar incluye las canceladas por la incidencia', v_numero = 1, v_numero::text);
    perform pg_temp.esperar_error('Incidencia: no se cancela dos veces',
      format('select cancelar_entrega(%L::date)', v_inc_cancelar), 'DIA_YA_RESUELTO');
    select count(*) into v_numero from incidencias_de_fecha(v_inc_cancelar) x where x.tipo = 'cancelada' and x.creada_por is not null and x.afectadas = 1;
    perform pg_temp.comprobar('Incidencia: el historial dice quién, cuándo y a cuántas', v_numero = 1, v_numero::text);

    --  Mover una entrega que tiene fila a pie (sección 38).
    insert into dias_entrega (fecha, abre_en, codigo_anticipado) values (v_lunes + 56, now() - interval '1 day', 'INCID3');
    v_b_pie2 := guardar_fila_a_pie(v_lunes + 56, '16:00', 5, (v_lunes + 56) + time '15:00');
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRI4', 'Prueba Incidencia Pie', 'Prueba', 'Incidencia Pie', '+16195550804') returning id into v_persona;
    perform reservar_cita(v_persona, v_b_pie2);
    perform mover_entrega(v_lunes + 56, v_lunes + 63);
    select (d.a_pie_abre_en at time zone 'America/Los_Angeles') = (v_lunes + 63) + time '15:00' into v_si
      from dias_entrega d where d.fecha = v_lunes + 63;
    perform pg_temp.comprobar('Fila a pie: al mover la entrega, el registro a pie abre a la misma hora en la fecha nueva', v_si);
    select b.fila || ' ' || c.turno into v_texto
      from citas c join bloques b on b.id = c.bloque_id join personas p on p.id = c.persona_id
     where p.codigo_corto = 'CB-PRI4' and b.fecha = v_lunes + 63;
    perform pg_temp.comprobar('Fila a pie: y la persona sigue en la fila a pie, con su turno', v_texto = 'a_pie 1', v_texto);

    -- ---------- La guía del panel (sección 37) ----------
    delete from guias_vistas where usuario_id = v_admin;
    select count(*) into v_numero from mis_guias_vistas();
    perform pg_temp.comprobar('Guía: quien nunca la ha visto no tiene nada guardado', v_numero = 0, v_numero::text);

    v_numero := marcar_guia_vista('admin', 1);
    select count(*) into v_numero2 from mis_guias_vistas() g where g.guia = 'admin' and g.version = 1;
    perform pg_temp.comprobar('Guía: queda que ya la vio, con su versión', v_numero = 1 and v_numero2 = 1,
      format('%s / %s', v_numero, v_numero2));

    perform marcar_guia_vista('admin', 3);
    v_numero := marcar_guia_vista('admin', 2);
    perform pg_temp.comprobar('Guía: nunca baja de versión (un teléfono viejo no la vuelve a enseñar)', v_numero = 3, v_numero::text);
    select count(*) into v_numero from guias_vistas g where g.usuario_id = v_admin;
    perform pg_temp.comprobar('Guía: una sola fila por guía, aunque se marque varias veces', v_numero = 1, v_numero::text);

    insert into guias_vistas (usuario_id, guia, version) values (gen_random_uuid(), 'voluntario', 7);
    select count(*) into v_numero from mis_guias_vistas();
    perform pg_temp.comprobar('Guía: cada quien ve solo las suyas', v_numero = 1, v_numero::text);

    perform pg_temp.esperar_error('Guía: una guía que no existe',
      'select marcar_guia_vista(''publico'', 1)', 'GUIA_INVALIDA');
    perform pg_temp.esperar_error('Guía: una versión que no existe',
      'select marcar_guia_vista(''admin'', 0)', 'VERSION_INVALIDA');

    perform pg_temp.comprobar('Ver QR: la lista del día sigue sin traer los QR',
      pg_get_function_result('citas_del_dia(date)'::regprocedure) not like '%token%',
      pg_get_function_result('citas_del_dia(date)'::regprocedure));

    --  Alguien que se registro antes de pedir domicilio llega hoy a recoger.
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono, ciudad)
    values ('CB-PRA2', 'Prueba Antes Escaneo', 'Prueba', 'Antes Escaneo', '+16195550112', 'San Ysidro')
    returning id into v_persona;
    select (reservar_cita(v_persona, v_b_hoy)).token_qr into v_token;
    select resultado into v_texto from registrar_entrega(v_token);
    perform pg_temp.comprobar('Antes del domicilio: quien se registró sin dirección sí recibe su caja',
      v_texto = 'VALIDO', v_texto);
    select count(*) into v_numero from citas_del_dia(v_hoy) c
     where c.codigo_corto = 'CB-PRA2' and c.ciudad = 'San Ysidro' and c.estado = 'entregada';
    perform pg_temp.comprobar('Antes del domicilio: sale en la lista del día con su zona', v_numero = 1, v_numero::text);

    -- ---------- Entraron sin cita ----------
    select sin_cita into v_numero from resumen_del_dia(null);

    perform pg_temp.esperar_error('Sin cita: sin nombre no se anota',
      'select * from registrar_entrada_sin_cita(''   '')', 'NOMBRE_REQUERIDO');
    perform pg_temp.esperar_error('Sin cita: el nombre no lleva números',
      'select * from registrar_entrada_sin_cita(''Juan 2'')', 'NOMBRE_INVALIDO');

    begin
      select r.codigo into v_codigo from registrar_entrada_sin_cita('  prueba   sincita ') r;
      perform pg_temp.comprobar('Sin cita: se anota con nombre y da un código de comprobante',
        v_codigo ~ '^SC-[0-9]{4}$', v_codigo);
    exception when others then
      perform pg_temp.comprobar('Sin cita: se anota con nombre y da un código de comprobante', false, sqlerrm);
    end;

    perform pg_temp.esperar_ok('Sin cita: se anota otra persona',
      'select * from registrar_entrada_sin_cita(''Prueba Sincitados'')');

    select sin_cita into v_numero2 from resumen_del_dia(null);
    perform pg_temp.comprobar('Sin cita: el resumen del día las cuenta', v_numero2 = v_numero + 2,
      format('%s -> %s', v_numero, v_numero2));

    select count(*) into v_numero2
      from entradas_sin_cita_del_dia(null) e
     where e.codigo = v_codigo
       and e.nombre = 'prueba sincita'
       and e.anotado_por is not null
       and e.registrado_en is not null
       and not e.anulada;
    perform pg_temp.comprobar('Sin cita: la lista del día muestra nombre, código, quién lo anotó y a qué hora',
      v_numero2 = 1, v_numero2::text);

    perform pg_temp.esperar_ok('Sin cita: se anula una anotada por error',
      format('select anular_entrada_sin_cita(%L)', v_codigo));
    select sin_cita into v_numero2 from resumen_del_dia(null);
    perform pg_temp.comprobar('Sin cita: la anulada ya no cuenta', v_numero2 = v_numero + 1,
      format('%s -> %s', v_numero, v_numero2));

    select count(*) into v_numero2
      from entradas_sin_cita_del_dia(null) e
     where e.codigo = v_codigo and e.anulada and e.anulada_por is not null and e.anulada_en is not null;
    perform pg_temp.comprobar('Sin cita: la anulada no se borra, queda quién la anuló y cuándo',
      v_numero2 = 1, v_numero2::text);

    perform pg_temp.esperar_error('Sin cita: no se anula dos veces',
      format('select anular_entrada_sin_cita(%L)', v_codigo), 'ENTRADA_YA_ANULADA');
    perform pg_temp.esperar_error('Sin cita: un código que no existe',
      'select anular_entrada_sin_cita(''SC-XXXX'')', 'ENTRADA_NO_EXISTE');

    --  La misma persona anotada dos veces hoy (sección 33): dos voluntarios
    --  en la puerta, o un doble toque. Sería una caja de más en la cuenta.
    v_texto := pg_temp.valor('select r.codigo from registrar_entrada_sin_cita(''Prueba Repetida'') r');
    perform pg_temp.comprobar('Sin cita repetida: la primera vez se anota', v_texto ~ '^SC-[0-9]{4}$', v_texto);

    perform pg_temp.esperar_error('Sin cita repetida: la misma persona otra vez hoy se avisa, con su comprobante',
      'select * from registrar_entrada_sin_cita(''  PRUEBA  repetida '')', 'NOMBRE_YA_ANOTADO_HOY:' || v_texto);

    select count(*) into v_numero2 from entradas_sin_cita s
     where s.fecha = v_hoy and normalizar_texto(s.nombre) = 'prueba repetida';
    perform pg_temp.comprobar('Sin cita repetida: el aviso no anota una segunda', v_numero2 = 1, v_numero2::text);

    perform pg_temp.esperar_ok('Sin cita repetida: si de verdad es otra persona con el mismo nombre, se confirma y pasa',
      'select * from registrar_entrada_sin_cita(''Prueba Repetida'', null, true)');

    v_codigo2 := pg_temp.valor('select r.codigo from registrar_entrada_sin_cita(''Prueba Anulada'') r');
    perform anular_entrada_sin_cita(v_codigo2);
    perform pg_temp.esperar_ok('Sin cita repetida: si la primera se anuló por error, se vuelve a anotar sin aviso',
      'select * from registrar_entrada_sin_cita(''Prueba Anulada'')');

    -- ---------- Sin cita con teléfono ----------
    v_texto := pg_temp.valor('select r.codigo from registrar_entrada_sin_cita(''Prueba Telefono'', null, false, '' +1 619 555 0601 '') r');
    perform pg_temp.comprobar('Sin cita con teléfono: se anota', v_texto ~ '^SC-[0-9]{4}$', v_texto);

    select e.telefono into v_texto2
      from entradas_sin_cita_del_dia(null) e
     where e.codigo = v_texto;
    perform pg_temp.comprobar('Sin cita con teléfono: la lista del día lo enseña, sin espacios',
      v_texto2 = '+16195550601', v_texto2);

    perform pg_temp.esperar_error('Sin cita con teléfono: sin la lada (+) no se acepta',
      'select * from registrar_entrada_sin_cita(''Prueba Sin Lada'', null, false, ''6195550602'')', 'TELEFONO_INVALIDO');
    perform pg_temp.esperar_error('Sin cita con teléfono: con letras no se acepta',
      'select * from registrar_entrada_sin_cita(''Prueba Con Letras'', null, false, ''+1619555abcd'')', 'TELEFONO_INVALIDO');

    perform pg_temp.esperar_ok('Sin cita con teléfono: vacío es como no darlo',
      'select * from registrar_entrada_sin_cita(''Prueba Sin Telefono'', null, false, ''  '')');
    select count(*) into v_numero2 from entradas_sin_cita s
     where s.fecha = v_hoy and s.nombre = 'Prueba Sin Telefono' and s.telefono is null;
    perform pg_temp.comprobar('Sin cita con teléfono: vacío se guarda como sin teléfono', v_numero2 = 1, v_numero2::text);

    perform pg_temp.esperar_error('Sin cita con teléfono: el mismo teléfono otra vez hoy se avisa, con su comprobante',
      'select * from registrar_entrada_sin_cita(''Otra Persona Telefono'', null, false, ''+16195550601'')',
      'TELEFONO_YA_ANOTADO_HOY:' || v_texto);
    perform pg_temp.esperar_ok('Sin cita con teléfono: si es otra persona de la familia, se confirma y pasa',
      'select * from registrar_entrada_sin_cita(''Otra Persona Telefono'', null, true, ''+16195550601'')');
    select count(*) into v_numero2 from entradas_sin_cita s
     where s.fecha = v_hoy and s.telefono = '+16195550601' and s.anulada_en is null;
    perform pg_temp.comprobar('Sin cita con teléfono: quedan las dos, cada una su caja', v_numero2 = 2, v_numero2::text);

    -- ---------- Corregir el teléfono de una entrada sin cita (sección 67) ----------
    select count(*) into v_numero from entradas_sin_cita s where s.fecha = v_hoy and s.anulada_en is null;
    perform pg_temp.comprobar('Sin cita, corregir teléfono: se guarda el nuevo, sin espacios',
      corregir_telefono_sin_cita(lower(v_texto), ' +1 619 555 0603 ') = '+16195550603');
    select count(*) into v_numero2 from entradas_sin_cita s
     where s.fecha = v_hoy and s.codigo = v_texto and s.telefono = '+16195550603'
       and s.nombre = 'Prueba Telefono' and s.anulada_en is null;
    perform pg_temp.comprobar('Sin cita, corregir teléfono: es la misma entrada, con su comprobante y su nombre',
      v_numero2 = 1, v_numero2::text);
    select count(*) into v_numero2 from entradas_sin_cita s where s.fecha = v_hoy and s.anulada_en is null;
    perform pg_temp.comprobar('Sin cita, corregir teléfono: no cuenta una caja de más', v_numero2 = v_numero,
      format('%s -> %s', v_numero, v_numero2));
    perform pg_temp.esperar_error('Sin cita, corregir teléfono: sin la lada (+) no se acepta',
      format('select corregir_telefono_sin_cita(%L, ''6195550604'')', v_texto), 'TELEFONO_INVALIDO');
    perform pg_temp.esperar_error('Sin cita, corregir teléfono: vacío no se acepta',
      format('select corregir_telefono_sin_cita(%L, null)', v_texto), 'TELEFONO_INVALIDO');
    perform pg_temp.esperar_error('Sin cita, corregir teléfono: un comprobante que no existe',
      'select corregir_telefono_sin_cita(''SC-XXXX'', ''+16195550604'')', 'ENTRADA_NO_EXISTE');
    perform anular_entrada_sin_cita(v_texto);
    perform pg_temp.esperar_error('Sin cita, corregir teléfono: una anulada no se toca',
      format('select corregir_telefono_sin_cita(%L, ''+16195550604'')', v_texto), 'ENTRADA_YA_ANULADA');
    update personal set rol = 'voluntario' where usuario_id = v_admin;
    perform pg_temp.esperar_error('Sin cita, corregir teléfono: sin la palomita de anotar, no',
      format('select corregir_telefono_sin_cita(%L, ''+16195550604'')', v_texto), 'SIN_PERMISO');
    update personal set rol = 'admin' where usuario_id = v_admin;
    perform pg_temp.comprobar('Sin cita, corregir teléfono: nunca al alcance del público',
      not has_function_privilege('anon', 'corregir_telefono_sin_cita(text, text, date)', 'execute'));

    -- ---------- Excepción: segunda cita en la semana ----------
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRB8', 'Prueba Excepcion', 'Prueba', 'Excepcion', '+16195550008') returning id into v_persona;

    perform pg_temp.esperar_error('Excepción: si no tiene cita esa semana, no hace falta',
      format('select * from reservar_con_excepcion(%L, %L::uuid, %L)', 'CB-PRB8', v_b_lunes, 'Enfermedad'),
      'NO_NECESITA_EXCEPCION');

    perform reservar_cita(v_persona, v_b_lunes);

    perform pg_temp.esperar_error('Excepción: sin motivo no se autoriza',
      format('select * from reservar_con_excepcion(%L, %L::uuid, %L)', 'CB-PRB8', v_b_jueves, '  '),
      'MOTIVO_REQUERIDO');
    perform pg_temp.esperar_error('Excepción: un código que no existe',
      format('select * from reservar_con_excepcion(%L, %L::uuid, %L)', 'CB-NOEXISTE', v_b_jueves, 'Enfermedad'),
      'PERSONA_NO_EXISTE');
    perform pg_temp.esperar_error('Excepción: tampoco se pasa del cupo',
      format('select * from reservar_con_excepcion(%L, %L::uuid, %L)', 'CB-PRB8', v_b_uno, 'Enfermedad'),
      'BLOQUE_LLENO');
    perform pg_temp.esperar_ok('Excepción: el pastor autoriza la segunda cita con su motivo',
      format('select * from reservar_con_excepcion(%L, %L::uuid, %L)', 'cb-prb8', v_b_jueves, '  Enfermedad en la familia '));

    select count(*) into v_numero from citas where persona_id = v_persona and estado <> 'cancelada';
    perform pg_temp.comprobar('Excepción: la persona queda con dos citas esa semana', v_numero = 2, v_numero::text);
    select count(*) into v_numero from excepciones
     where persona_id = v_persona and motivo = 'Enfermedad en la familia' and autorizado_por = v_admin;
    perform pg_temp.comprobar('Excepción: queda guardado el motivo y quién la autorizó', v_numero = 1, v_numero::text);

    perform pg_temp.esperar_error('Excepción: no se autoriza una tercera',
      format('select * from reservar_con_excepcion(%L, %L::uuid, %L)', 'CB-PRB8', v_b_jueves, 'Otra vez'),
      'YA_TIENE_EXCEPCION_ESTA_SEMANA');
    perform pg_temp.esperar_error('Excepción: sin autorización sigue sin poder tener otra',
      format('select reservar_cita(%L::uuid, %L::uuid)', v_persona, v_b_jueves), 'YA_TIENE_CITA_ESTA_SEMANA');

    -- ---------- Cancelar desde el panel ----------
    perform pg_temp.esperar_error('Cancelar (panel): una cita que no existe',
      format('select cancelar_cita_panel(%L, %L::date, %L::time, null)', 'CB-PRB8', v_programada, '14:00'),
      'CITA_NO_EXISTE');
    perform pg_temp.esperar_ok('Cancelar (panel): el pastor cancela con motivo',
      format('select cancelar_cita_panel(%L, %L::date, %L::time, %L)', 'cb-prb8', v_jueves, '14:00', 'Avisó que no puede'));

    select count(*) into v_numero from citas
     where persona_id = v_persona and estado = 'cancelada'
       and cancelada_por = v_admin and motivo_cancelacion = 'Avisó que no puede';
    perform pg_temp.comprobar('Cancelar (panel): queda quién canceló y por qué', v_numero = 1, v_numero::text);
    perform pg_temp.esperar_ok('Excepción: si se cancela, se puede autorizar otra',
      format('select * from reservar_con_excepcion(%L, %L::uuid, %L)', 'CB-PRB8', v_b_jueves, 'Nueva fecha'));

    -- ---------- Días pasados y reportes ----------
    --  En la fecha pasada de prueba ya hay una cita que nunca se escaneó (CB-PRB7).
    --  Se agregan una entregada, una cancelada y dos entradas sin cita (una anulada).
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRB9', 'Prueba Recibio', 'Prueba', 'Recibio', '+16195550009') returning id into v_persona;
    insert into citas (persona_id, bloque_id, semana, token_qr, estado, usado_en)
    values (v_persona, v_b_pasada, date_trunc('week', v_pasada)::date, 'token-prueba-recibio', 'entregada',
            (v_pasada + time '14:05') at time zone 'America/Los_Angeles');

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRC1', 'Prueba Cancelo', 'Prueba', 'Cancelo', '+16195550010') returning id into v_persona;
    insert into citas (persona_id, bloque_id, semana, token_qr, estado, cancelada_en, cancelada_por, motivo_cancelacion)
    values (v_persona, v_b_pasada, date_trunc('week', v_pasada)::date, 'token-prueba-cancelo', 'cancelada',
            (v_pasada - 1 + time '10:00') at time zone 'America/Los_Angeles', v_admin, 'Motivo de prueba');

    insert into entradas_sin_cita (fecha, nombre, codigo, registrado_por, registrado_en)
    values (v_pasada, 'Prueba Sin Cita', 'SC-9001', v_admin,
            (v_pasada + time '15:00') at time zone 'America/Los_Angeles');
    insert into entradas_sin_cita (fecha, nombre, codigo, registrado_por, registrado_en, anulada_en, anulada_por)
    values (v_pasada, 'Prueba Anulada', 'SC-9002', v_admin,
            (v_pasada + time '15:10') at time zone 'America/Los_Angeles', now(), v_admin);

    select c.estado into v_texto from citas_del_dia(v_pasada) c where c.codigo_corto = 'CB-PRB7';
    perform pg_temp.comprobar('Días pasados: quien tenía cita y nunca se escaneó sale como "no asistió"',
      v_texto = 'no_asistio', v_texto);
    select count(*) into v_numero from citas_del_dia(v_lunes) c where c.estado = 'no_asistio';
    perform pg_temp.comprobar('Días pasados: en un día que todavía no llega, nadie sale como "no asistió"',
      v_numero = 0, v_numero::text);

    select count(*) into v_numero from citas_del_dia(v_pasada) c
     where c.codigo_corto = 'CB-PRC1' and c.estado = 'cancelada' and c.motivo_cancelacion = 'Motivo de prueba'
       and c.cancelada_por is not null and c.cancelada_en is not null;
    perform pg_temp.comprobar('Días pasados: las canceladas salen en la lista, con quién, cuándo y por qué',
      v_numero = 1, v_numero::text);

    select * into v_fila from resumen_del_dia(v_pasada);
    perform pg_temp.comprobar('Días pasados: el resumen cuenta no asistieron y canceladas, y ya no "faltan por llegar"',
      v_fila.con_cita = 2 and v_fila.ya_recibieron = 1 and v_fila.no_asistieron = 1
      and v_fila.faltan_por_llegar = 0 and v_fila.canceladas = 1 and v_fila.sin_cita = 1,
      format('con cita %s, recibieron %s, no asistieron %s, faltan %s, canceladas %s, sin cita %s',
             v_fila.con_cita, v_fila.ya_recibieron, v_fila.no_asistieron,
             v_fila.faltan_por_llegar, v_fila.canceladas, v_fila.sin_cita));

    select * into v_fila from reporte_por_dias(v_pasada, v_pasada);
    perform pg_temp.comprobar('Reportes: cajas = recibieron + sin cita (sin contar las anuladas)',
      v_fila.recibieron = 1 and v_fila.sin_cita = 1 and v_fila.cajas = 2,
      format('recibieron %s, sin cita %s, cajas %s', v_fila.recibieron, v_fila.sin_cita, v_fila.cajas));
    perform pg_temp.comprobar('Reportes: cupo, con cita, no asistieron y canceladas del día',
      v_fila.capacidad = 50 and v_fila.con_cita = 2 and v_fila.no_asistieron = 1
      and v_fila.canceladas = 1 and v_fila.pendientes = 0,
      format('cupo %s, con cita %s, no asistieron %s, canceladas %s, por venir %s',
             v_fila.capacidad, v_fila.con_cita, v_fila.no_asistieron, v_fila.canceladas, v_fila.pendientes));

    select count(*) into v_numero from reporte_por_dias(v_pasada - 3, v_pasada + 3);
    perform pg_temp.comprobar('Reportes: solo salen los días con entrega', v_numero = 1, v_numero::text);

    select * into v_fila from reporte_por_dias(v_lunes, v_lunes);
    perform pg_temp.comprobar('Reportes: en un día que todavía no llega, las citas son "por venir"',
      v_fila.pendientes > 0 and v_fila.no_asistieron = 0,
      format('por venir %s, no asistieron %s', v_fila.pendientes, v_fila.no_asistieron));

    perform pg_temp.esperar_error('Reportes: "desde" después de "hasta"',
      format('select * from reporte_por_dias(%L::date, %L::date)', v_hoy, v_hoy - 1), 'RANGO_INVALIDO');
    perform pg_temp.esperar_error('Reportes: más de un año de una sola vez',
      format('select * from reporte_por_dias(%L::date, %L::date)', v_hoy - 400, v_hoy), 'RANGO_MUY_LARGO');

    -- ---------- Equipo y accesos desde el panel ----------
    select count(*) into v_numero from listar_personal() l where l.es_yo and l.rol = 'admin' and l.estado = 'activo';
    perform pg_temp.comprobar('Equipo: el pastor se ve a sí mismo en la lista, como admin activo', v_numero = 1, v_numero::text);

    perform pg_temp.esperar_error('Equipo: correo mal escrito',
      'select guardar_personal(''sin-arroba'', ''voluntario'')', 'CORREO_INVALIDO');
    perform pg_temp.esperar_error('Equipo: rol que no existe',
      'select guardar_personal(''alguien@gmail.com'', ''supervisor'')', 'ROL_INVALIDO');
    perform pg_temp.esperar_error('Equipo: nadie se quita a sí mismo el rol de admin',
      format('select guardar_personal((select email from auth.users where id = %L::uuid), ''voluntario'')', v_admin),
      'NO_PUEDES_QUITARTE_ADMIN');
    perform pg_temp.esperar_error('Equipo: nadie se quita a sí mismo el acceso',
      format('select quitar_acceso_personal((select email from auth.users where id = %L::uuid))', v_admin),
      'NO_PUEDES_QUITARTE_ADMIN');

    select guardar_personal('Nuevo.Voluntario.CB@gmail.com', 'voluntario') into v_texto;
    perform pg_temp.comprobar('Equipo: da acceso a alguien que todavía no ha entrado (queda pendiente)',
      v_texto like 'PENDIENTE%', v_texto);
    select count(*) into v_numero from listar_personal() l
     where l.correo = 'nuevo.voluntario.cb@gmail.com' and l.estado = 'pendiente' and l.rol = 'voluntario';
    perform pg_temp.comprobar('Equipo: aparece en la lista como pendiente de entrar', v_numero = 1, v_numero::text);

    select quitar_acceso_personal('nuevo.voluntario.cb@gmail.com') into v_texto;
    perform pg_temp.comprobar('Equipo: se le quita la autorización antes de que entre',
      v_texto = 'AUTORIZACION_QUITADA'
      and not exists (select 1 from listar_personal() l where l.correo = 'nuevo.voluntario.cb@gmail.com'),
      v_texto);
    perform pg_temp.esperar_error('Equipo: quitar a alguien que no está en el equipo',
      'select quitar_acceso_personal(''nadie.cb@gmail.com'')', 'PERSONAL_NO_EXISTE');

    begin
      select guardar_personal('otro.admin.cb@gmail.com', 'admin') into v_texto;
      insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at,
                              raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
      values ('00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated', 'authenticated',
              'otro.admin.cb@gmail.com', now(),
              '{"provider":"google","providers":["google"]}', '{}', now(), now())
      returning id into v_persona;
      insert into autorizadores (usuario_id, codigo_hash) values (v_persona, crypt('codigo-otro-admin', gen_salt('bf')));

      select count(*) into v_numero from listar_personal() l
       where l.correo = 'otro.admin.cb@gmail.com' and l.estado = 'activo' and l.rol = 'admin';
      perform pg_temp.comprobar('Equipo: al entrar con Google queda activo con su rol', v_numero = 1, v_numero::text);

      select quitar_acceso_personal('otro.admin.cb@gmail.com') into v_texto;
      perform pg_temp.comprobar('Equipo: se le quita el acceso a otro admin (no se borra, queda sin acceso)',
        v_texto = 'ACCESO_QUITADO'
        and exists (select 1 from listar_personal() l where l.correo = 'otro.admin.cb@gmail.com' and l.estado = 'sin_acceso'),
        v_texto);
      perform pg_temp.comprobar('Equipo: al quitarle el acceso, su código de autorización deja de servir',
        not exists (select 1 from autorizadores a where a.usuario_id = v_persona and a.activo));

      select guardar_personal('otro.admin.cb@gmail.com', 'voluntario') into v_texto;
      perform pg_temp.comprobar('Equipo: se le devuelve el acceso, ahora como voluntario',
        exists (select 1 from listar_personal() l
                 where l.correo = 'otro.admin.cb@gmail.com' and l.estado = 'activo' and l.rol = 'voluntario'),
        v_texto);
    exception when others then
      perform pg_temp.comprobar('Equipo: cuenta de prueba de otro admin', false, sqlerrm);
    end;

    perform pg_temp.esperar_error('Equipo: el código de autorización necesita al menos 6 caracteres',
      'select definir_mi_codigo_autorizacion(''123'')', 'CODIGO_MUY_CORTO');
    perform pg_temp.esperar_ok('Equipo: el pastor pone su propio código de autorización',
      'select definir_mi_codigo_autorizacion(''codigo-prueba-cb'')');
    select count(*) into v_numero from listar_personal() l where l.es_yo and l.tiene_codigo;
    perform pg_temp.comprobar('Equipo: la lista indica que ya tiene código', v_numero = 1, v_numero::text);

    -- ---------- Textos y reglas editables ----------
    perform pg_temp.esperar_error('Avisos: sin texto no se guarda',
      'select guardar_aviso(''inicio'', ''   '')', 'TEXTO_REQUERIDO');
    perform pg_temp.esperar_error('Avisos: una sección que no existe',
      'select guardar_aviso(''portada'', ''Hola'')', 'SECCION_INVALIDA');
    perform pg_temp.esperar_error('Avisos: una pregunta frecuente sin pregunta',
      'select guardar_aviso(''preguntas'', ''Una respuesta suelta'')', 'TITULO_REQUERIDO');

    select count(*) into v_numero from avisos_publicos('registro_a_pie');
    perform pg_temp.comprobar('Avisos: la fila a pie tiene sus propias reglas', v_numero >= 1, v_numero::text);
    select count(*) into v_numero from avisos_publicos('registro_a_pie') a
     where a.texto_es ilike '%cajuela%' or a.texto_es ilike '%cambiar tu horario%';
    perform pg_temp.comprobar('Avisos: y no traen las de carros (cajuela, cambiar horario)', v_numero = 0, v_numero::text);
    perform pg_temp.esperar_ok('Avisos: se agregan reglas a la fila a pie',
      'select guardar_aviso(''registro_a_pie'', ''Regla de prueba a pie'')');

    select guardar_aviso('inicio', 'Aviso de prueba') into v_aviso;
    perform pg_temp.comprobar('Avisos: se crea y devuelve su id', v_aviso is not null);

    select count(*) into v_numero from avisos_publicos('inicio') a where a.id = v_aviso;
    perform pg_temp.comprobar('Avisos: sale en lo que ve la gente', v_numero = 1, v_numero::text);

    perform pg_temp.esperar_ok('Avisos: se apaga sin borrarlo',
      format('select guardar_aviso(''inicio'', ''Aviso de prueba'', %L::uuid, null, null, false)', v_aviso));

    select count(*) into v_numero from avisos_publicos('inicio') a where a.id = v_aviso;
    perform pg_temp.comprobar('Avisos: apagado ya no sale al público', v_numero = 0, v_numero::text);

    select count(*) into v_numero from listar_avisos() l where l.id = v_aviso;
    perform pg_temp.comprobar('Avisos: apagado sí sigue en el panel', v_numero = 1, v_numero::text);

    --  El orden: el nuevo se va al final y las flechitas lo mueven.
    select guardar_aviso('quienes', 'Parrafo de prueba A', null, null, null, true, 'Encabezado A') into v_aviso;
    select guardar_aviso('quienes', 'Parrafo de prueba B', null, null, null, true, 'Encabezado B') into v_aviso2;

    select string_agg(a.texto_es, ' | ' order by a.orden) into v_texto from avisos_publicos('quienes') a;
    perform pg_temp.comprobar('Avisos: el nuevo entra al final de su sección',
      v_texto like '%Parrafo de prueba A | Parrafo de prueba B%', v_texto);

    perform pg_temp.esperar_ok('Avisos: se sube uno de lugar',
      format('select mover_aviso(%L::uuid, ''arriba'')', v_aviso2));

    select string_agg(a.texto_es, ' | ' order by a.orden) into v_texto from avisos_publicos('quienes') a;
    perform pg_temp.comprobar('Avisos: al subirlo se intercambia con el de arriba',
      v_texto like '%Parrafo de prueba B | Parrafo de prueba A%', v_texto);

    select a.id into v_aviso from avisos_publicos('quienes') a order by a.orden limit 1;
    select mover_aviso(v_aviso, 'arriba') into v_texto;
    perform pg_temp.comprobar('Avisos: el primero ya no sube más', v_texto = 'SIN_CAMBIO', v_texto);

    perform pg_temp.esperar_error('Avisos: una dirección que no existe',
      format('select mover_aviso(%L::uuid, ''al lado'')', v_aviso), 'DIRECCION_INVALIDA');

    perform pg_temp.esperar_ok('Avisos: se quita uno',
      format('select eliminar_aviso(%L::uuid)', v_aviso2));
    perform pg_temp.esperar_error('Avisos: quitar uno que ya no está',
      format('select eliminar_aviso(%L::uuid)', v_aviso2), 'AVISO_NO_EXISTE');

    --  El aviso de privacidad (seccion 62): trae su primer texto, con
    --  encabezados, y se edita como los demas.
    select count(*) into v_numero from avisos_publicos('privacidad') a where a.titulo_es is not null;
    perform pg_temp.comprobar('Avisos: el aviso de privacidad ya trae su texto', v_numero >= 5, v_numero::text);
    select count(*) into v_numero from avisos_publicos('privacidad') a
     where a.texto_es ilike '%autoridades%' and a.texto_en is not null and a.texto_vi is not null;
    perform pg_temp.comprobar('Avisos: y dice que no se comparte con las autoridades, en los tres idiomas',
      v_numero = 1, v_numero::text);
    perform pg_temp.esperar_ok('Avisos: se agrega un párrafo al aviso de privacidad',
      'select guardar_aviso(''privacidad'', ''Parrafo de prueba'', null, null, null, true, ''Encabezado de prueba'')');

    -- ---------- Pases permanentes ----------
    --  Un pase solo sirve en un dia de entrega abierto. Hoy ya existe
    --  como fecha (lo hizo la parte del escaneo); aqui se asegura de que
    --  no este cerrada. Todo esto se deshace al final, como el resto.
    update dias_entrega set cerrado = false where fecha = v_hoy;

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRP1', 'Prueba Pase', 'Prueba', 'Pase', '+16195550021') returning id into v_persona;

    perform pg_temp.esperar_error('Pase: no se le da a un código que no existe',
      'select * from crear_pase(''CB-NOEXISTE'', ''Prueba'')', 'PERSONA_NO_EXISTE');

    select p.token into v_token from crear_pase('CB-PRP1', 'Adulto mayor') p;
    perform pg_temp.comprobar('Pase: se crea y devuelve su código', v_token is not null);

    select count(*) into v_numero from listar_pases() l
     where l.codigo_corto = 'CB-PRP1' and l.activo;
    perform pg_temp.comprobar('Pase: aparece en la lista, activo', v_numero = 1, v_numero::text);

    --  VIP (sección 40): pasa directo, sin fila.
    perform pg_temp.comprobar('Pase VIP: un pase nuevo no es VIP',
      not (select pa.vip from pase_por_token(v_token) pa));
    perform pg_temp.esperar_error('Pase VIP: solo a quien ya tiene pase',
      'select marcar_pase_vip(''CB-NOEXISTE'', true)', 'PASE_NO_EXISTE');
    perform pg_temp.comprobar('Pase VIP: el administrador lo hace VIP', marcar_pase_vip('cb-prp1', true));
    perform pg_temp.comprobar('Pase VIP: la persona lo ve en su pase',
      (select pa.vip from pase_por_token(v_token) pa));
    perform pg_temp.comprobar('Pase VIP: y la lista de pases lo dice',
      (select l.vip from listar_pases() l where l.codigo_corto = 'CB-PRP1'));
    perform pg_temp.comprobar('Pase VIP: queda quién y desde cuándo',
      exists (select 1 from pases pa join personas p on p.id = pa.persona_id
               where p.codigo_corto = 'CB-PRP1' and pa.vip_por = v_admin and pa.vip_desde is not null));
    perform pg_temp.comprobar('Pase VIP: se le quita', not marcar_pase_vip('CB-PRP1', false));
    perform pg_temp.comprobar('Pase VIP: y deja de verse dorado', not (select pa.vip from pase_por_token(v_token) pa));
    perform marcar_pase_vip('CB-PRP1', true);

    select r.resultado into v_texto from registrar_entrega(v_token) r;
    perform pg_temp.comprobar('Pase: al escanearlo entrega la caja', v_texto = 'VALIDO_PASE', v_texto);

    select r.resultado into v_texto from registrar_entrega(v_token) r;
    perform pg_temp.comprobar('Pase: el mismo día no da una segunda caja (una copia tampoco)',
      v_texto = 'YA_USADO', v_texto);

    perform pg_temp.esperar_ok('Deshacer: la caja de hoy de un pase también se deshace',
      'select anular_entrega(''cb-prp1'', ''Se escaneó el pase de otra persona'')');
    select r.resultado into v_texto from registrar_entrega(v_token) r;
    perform pg_temp.comprobar('Deshacer: el pase vuelve a servir hoy, una vez', v_texto = 'VALIDO_PASE', v_texto);

    select s.con_pase into v_numero from resumen_del_dia(v_hoy) s;
    perform pg_temp.comprobar('Pase: su caja cuenta en el resumen del día', v_numero = 1, v_numero::text);

    select count(*) into v_numero from entregas_pase_del_dia(v_hoy) e where e.codigo_corto = 'CB-PRP1';
    perform pg_temp.comprobar('Pase: sale en la lista de pases del día', v_numero = 1, v_numero::text);

    select r.cajas into v_numero from reporte_por_dias(v_hoy, v_hoy) r;
    perform pg_temp.comprobar('Pase: su caja suma en el total de cajas del reporte', v_numero >= 1, v_numero::text);

    --  Lo que pidio el pastor: el pase NO aparta lugar. No le crea cita.
    select count(*) into v_numero
      from citas c
      join bloques b on b.id = c.bloque_id
      join personas p on p.id = c.persona_id
     where b.fecha = v_hoy and p.codigo_corto = 'CB-PRP1';
    perform pg_temp.comprobar('Pase: no aparta lugar del cupo', v_numero = 0, v_numero::text);

    --  La caja de un pase a mano (sección 53): se dio el pase y nadie escaneó.
    perform pg_temp.esperar_error('Pase a mano: no un día que no ha llegado',
      format('select marcar_entrega_pase(''CB-PRP1'', %L::date)', v_hoy + 1), 'FECHA_FUTURA');
    perform pg_temp.esperar_error('Pase a mano: solo carro o a pie',
      format('select marcar_entrega_pase(''CB-PRP1'', %L::date, ''bici'')', v_pasada), 'FILA_INVALIDA');
    perform pg_temp.esperar_error('Pase a mano: solo en un día que hubo entrega',
      format('select marcar_entrega_pase(''CB-PRP1'', %L::date)', v_hoy - 403), 'NO_ES_DIA_DE_ENTREGA');
    perform pg_temp.esperar_error('Pase a mano: un código sin pase no',
      format('select marcar_entrega_pase(''CB-NOEXISTE'', %L::date)', v_pasada), 'PASE_NO_EXISTE');
    perform pg_temp.esperar_error('Pase a mano: si ese día ya recibió (lo escanearon), no otra caja',
      format('select marcar_entrega_pase(''CB-PRP1'', %L::date)', v_hoy), 'PASE_YA_ENTREGADO');
    perform pg_temp.comprobar('Pase a mano: el administrador marca la caja de un día pasado',
      marcar_entrega_pase('cb-prp1', v_pasada, 'a_pie', '  Se le dio   sin escanear ') = 'MARCADA');
    perform pg_temp.comprobar('Pase a mano: queda que fue a mano, en qué fila, quién y por qué',
      exists (select 1 from entregas_pase e join pases pa on pa.id = e.pase_id join personas p on p.id = pa.persona_id
               where p.codigo_corto = 'CB-PRP1' and e.fecha = v_pasada and e.a_mano and e.fila = 'a_pie'
                 and e.usuario_id = v_admin and e.motivo = 'Se le dio sin escanear'));
    perform pg_temp.comprobar('Pase a mano: la lista de pases la cuenta',
      (select l.cajas_entregadas = 2 from listar_pases() l where l.codigo_corto = 'CB-PRP1'));
    perform pg_temp.esperar_error('Pase a mano: el mismo día, una sola caja',
      format('select marcar_entrega_pase(''CB-PRP1'', %L::date)', v_pasada), 'PASE_YA_ENTREGADO');
    update personal set rol = 'voluntario' where usuario_id = v_admin;
    perform pg_temp.esperar_error('Pase a mano: un voluntario no la marca',
      format('select marcar_entrega_pase(''CB-PRP1'', %L::date)', v_pasada - 1), 'SIN_PERMISO');
    update personal set rol = 'admin' where usuario_id = v_admin;
    perform pg_temp.comprobar('Pase a mano: desde el navegador sin cuenta no',
      not has_function_privilege('anon', 'marcar_entrega_pase(text, date, text, text)', 'execute'));

    --  Renovar: al pase le sale otro codigo y el viejo muere, sin
    --  revocar nada. Es lo que se usa cuando el codigo anda circulando.
    select p.token into v_token_otro from renovar_pase('CB-PRP1') p;
    perform pg_temp.comprobar('Pase: renovarlo le da un código distinto',
      v_token_otro is distinct from v_token, coalesce(v_token_otro, 'sin código'));

    select r.resultado into v_texto from registrar_entrega(v_token) r;
    perform pg_temp.comprobar('Pase: el código viejo ya no sirve después de renovar',
      v_texto = 'NO_EXISTE', v_texto);

    select count(*) into v_numero from listar_pases() l where l.codigo_corto = 'CB-PRP1' and l.activo;
    perform pg_temp.comprobar('Pase: al renovarlo el pase sigue activo', v_numero = 1, v_numero::text);

    --  De aqui en adelante, el codigo bueno es el nuevo.
    v_token := v_token_otro;

    perform pg_temp.esperar_ok('Pase: se revoca', 'select revocar_pase(''CB-PRP1'', ''Ya no lo necesita'')');
    perform pg_temp.esperar_error('Pase: renovar uno revocado no lo revive',
      'select * from renovar_pase(''CB-PRP1'')', 'PASE_YA_REVOCADO');
    perform pg_temp.esperar_error('Pase: no se revoca dos veces',
      'select revocar_pase(''CB-PRP1'', null)', 'PASE_YA_REVOCADO');

    select r.resultado into v_texto from registrar_entrega(v_token) r;
    perform pg_temp.comprobar('Pase: revocado ya no sirve', v_texto = 'PASE_REVOCADO', v_texto);

    select p.token into v_texto from crear_pase('CB-PRP1', 'Se le devuelve') p;
    perform pg_temp.comprobar('Pase: al devolvérselo se le da un código nuevo y el viejo ya no sirve',
      v_texto is distinct from v_token, coalesce(v_texto, 'sin código'));

    perform pg_temp.esperar_error('Pase: revocar uno que no existe',
      'select revocar_pase(''CB-PRB3'', null)', 'PASE_NO_EXISTE');

    -- ---------- Pases preferentes (sección 50) ----------
    declare
      v_pref  record;
      v_tok   text;
      v_cod   text;
    begin
      perform pg_temp.esperar_error('Preferente: sin nombre no',
        'select * from crear_pase_preferente('' '')', 'NOMBRE_INVALIDO');
      perform pg_temp.esperar_error('Preferente: un teléfono a medias no',
        'select * from crear_pase_preferente(''Doña Prueba'', ''123'')', 'TELEFONO_INVALIDO');
      perform pg_temp.esperar_error('Preferente: una nota larguísima no',
        format('select * from crear_pase_preferente(''Doña Prueba'', null, %L)', repeat('x', 201)), 'NOTA_MUY_LARGA');

      select * into v_pref from crear_pase_preferente('  Doña   Prueba Andadera ', '+16195550177', ' Andadera azul,  viene con su nieto ');
      v_tok := v_pref.token;
      v_cod := v_pref.codigo_corto;
      perform pg_temp.comprobar('Preferente: con solo su nombre se le da su pase y su código CB',
        v_cod ~ '^CB-\d{5}$' and v_pref.nombre = 'Doña Prueba Andadera' and v_tok is not null, v_cod);
      perform pg_temp.comprobar('Preferente: sin domicilio, y con su teléfono',
        exists (select 1 from personas p where p.codigo_corto = v_cod and p.sin_domicilio and p.telefono = '+16195550177'));
      perform pg_temp.comprobar('Preferente: el escáner la ve preferente y con su nota',
        (select pa.preferente and pa.nota = 'Andadera azul, viene con su nieto' and pa.activo from pase_por_token(v_tok) pa));
      perform pg_temp.comprobar('Preferente: la lista de Pases lo dice',
        (select l.preferente and l.nota is not null and l.motivo = 'Preferente' from listar_pases() l where l.codigo_corto = v_cod));

      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.comprobar('Preferente: quien abre el enlace ve su pase, pero no la nota',
        (select pa.preferente and pa.nota is null from pase_por_token(v_tok) pa));
      perform pg_temp.esperar_error('Preferente: sin sesión no se da',
        'select * from crear_pase_preferente(''Otra Prueba'')', 'SIN_SESION');
      perform set_config('request.jwt.claim.sub', v_admin::text, true);

      select r.resultado into v_texto from registrar_entrega(v_tok) r;
      perform pg_temp.comprobar('Preferente: se le entrega como a cualquier pase', v_texto = 'VALIDO_PASE', v_texto);
      perform pg_temp.comprobar('Preferente: en Reportes se cuenta aparte, y también dentro de "con pase"',
        (select r.con_pase_preferente >= 1 and r.con_pase >= r.con_pase_preferente
           from reporte_por_dias(v_hoy, v_hoy) r));
      perform pg_temp.comprobar('Preferente: no le crea cita ni aparta lugar',
        not exists (select 1 from citas c join personas p on p.id = c.persona_id where p.codigo_corto = v_cod));

      --  A alguien que ya tenía pase se le vuelve preferente (y se le quita).
      perform pg_temp.comprobar('Preferente: un pase de antes se vuelve preferente con su nota',
        marcar_pase_preferente('cb-prp1', true, 'Silla de ruedas'));
      perform pg_temp.comprobar('Preferente: y queda la nota',
        (select l.preferente and l.nota = 'Silla de ruedas' from listar_pases() l where l.codigo_corto = 'CB-PRP1'));
      perform pg_temp.comprobar('Preferente: se le quita', not marcar_pase_preferente('CB-PRP1', false));
      perform pg_temp.comprobar('Preferente: quitarlo sin tocar la nota la conserva',
        (select not l.preferente and l.nota = 'Silla de ruedas' from listar_pases() l where l.codigo_corto = 'CB-PRP1'));
      perform marcar_pase_preferente('CB-PRP1', false, '');
      perform pg_temp.comprobar('Preferente: con la nota vacía se quita',
        (select l.nota is null from listar_pases() l where l.codigo_corto = 'CB-PRP1'));
      perform pg_temp.esperar_error('Preferente: a quien no tiene pase no',
        'select marcar_pase_preferente(''CB-NOEXISTE'', true)', 'PASE_NO_EXISTE');

      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform pg_temp.esperar_error('Preferente: un voluntario sin la palomita de pases no lo da',
        'select * from crear_pase_preferente(''Otra Prueba'')', 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;
      perform pg_temp.comprobar('Preferente: desde el navegador sin cuenta no se da ni se cambia',
        not has_function_privilege('anon', 'crear_pase_preferente(text, text, text)', 'execute')
        and not has_function_privilege('anon', 'marcar_pase_preferente(text, boolean, text)', 'execute'));
    exception when others then
      update personal set rol = 'admin' where usuario_id = v_admin;
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform pg_temp.comprobar('Preferente: las pruebas no terminaron', false, sqlerrm);
    end;

    -- ---------- Tarjetas impresas con QR (sección 66) ----------
    declare
      v_fp    record;
      v_ct    record;
      v_otra  record;
      v_asig  record;
      v_tar   record;
      v_cb    text;
    begin
      perform pg_temp.esperar_error('Tarjetas: tipo que no existe no',
        'select * from crear_tarjetas(''oro'', null, 8)', 'TIPO_INVALIDO');
      perform pg_temp.esperar_error('Tarjetas: la de cita sin hora no',
        'select * from crear_tarjetas(''cita'', null, 8)', 'HORA_REQUERIDA');
      perform pg_temp.esperar_error('Tarjetas: cero no',
        'select * from crear_tarjetas(''fastpass'', null, 0)', 'CANTIDAD_INVALIDA');
      perform pg_temp.esperar_error('Tarjetas: más de 80 de un jalón no',
        'select * from crear_tarjetas(''fastpass'', null, 81)', 'CANTIDAD_INVALIDA');

      perform pg_temp.comprobar('Tarjetas: se imprimen 8 fastpass con código T- de 5 números y sin hora',
        (select count(*) = 8 and bool_and(c.codigo ~ '^T-\d{5}$' and c.hora is null and length(c.token) = 48)
           from crear_tarjetas('fastpass', '15:05', 8) c));
      select * into v_fp from crear_tarjetas('fastpass', null, 1);
      select * into v_ct from crear_tarjetas('cita', '15:05', 1);
      select * into v_otra from crear_tarjetas('cita', '16:00', 1);
      perform pg_temp.comprobar('Tarjetas: la de cita guarda su hora', v_ct.hora = '15:05'::time);

      perform pg_temp.comprobar('Tarjetas: en blanco, el escáner la ve sin asignar y sin nombre',
        (select b.estado = 'SIN_ASIGNAR' and b.nombre is null and b.tipo = 'fastpass' from buscar_tarjeta(v_fp.token) b));
      perform pg_temp.comprobar('Tarjetas: también por su T- tecleado de cualquier forma',
        (select b.codigo = v_fp.codigo from buscar_tarjeta(lower(replace(v_fp.codigo, '-', ' '))) b));
      select r.resultado into v_texto from registrar_entrega(v_fp.token) r;
      perform pg_temp.comprobar('Tarjetas: en blanco no entrega caja', v_texto = 'NO_EXISTE', v_texto);
      perform pg_temp.comprobar('Tarjetas: algo que no es tarjeta no sale',
        not exists (select 1 from buscar_tarjeta('T-00000')) and not exists (select 1 from buscar_tarjeta('cb-1234')));

      perform pg_temp.esperar_error('Tarjetas: asignar sin nombre no',
        format('select * from asignar_tarjeta(%L, '' '')', v_fp.token), 'NOMBRE_INVALIDO');
      perform pg_temp.esperar_error('Tarjetas: un teléfono a medias no',
        format('select * from asignar_tarjeta(%L, ''Don Tarjeta'', ''123'')', v_fp.token), 'TELEFONO_INVALIDO');
      perform pg_temp.esperar_error('Tarjetas: una que no existe no se asigna',
        'select * from asignar_tarjeta(''T-00000'', ''Don Tarjeta'')', 'TARJETA_NO_EXISTE');

      select * into v_asig from asignar_tarjeta(v_fp.token, '  Don   Tarjeta Rápida ');
      v_cb := v_asig.codigo_corto;
      perform pg_temp.comprobar('Tarjetas: con solo el nombre queda su persona con código CB, sin domicilio',
        v_cb ~ '^CB-\d{5}$' and v_asig.nombre = 'Don Tarjeta Rápida'
        and exists (select 1 from personas p where p.codigo_corto = v_cb and p.sin_domicilio), v_cb);
      perform pg_temp.comprobar('Tarjetas: el fastpass la hace VIP y la tarjeta ya dice de quién es',
        (select b.estado = 'ASIGNADA' and b.vip and b.codigo_corto = v_cb from buscar_tarjeta(v_fp.codigo) b));
      perform pg_temp.comprobar('Tarjetas: el escáner la reconoce como pase VIP',
        (select pa.vip and pa.activo from pase_por_token(v_fp.token) pa));
      perform pg_temp.esperar_error('Tarjetas: una ya asignada no se vuelve a asignar',
        format('select * from asignar_tarjeta(%L, ''Otra Persona'')', v_fp.codigo), 'TARJETA_YA_ASIGNADA');

      select r.resultado into v_texto from registrar_entrega(v_fp.token) r;
      perform pg_temp.comprobar('Tarjetas: asignada entrega como pase', v_texto = 'VALIDO_PASE', v_texto);
      select r.resultado into v_texto from registrar_entrega(v_fp.token) r;
      perform pg_temp.comprobar('Tarjetas: una caja por fecha, aunque se escanee otra vez', v_texto <> 'VALIDO_PASE', v_texto);
      perform pg_temp.comprobar('Tarjetas: no le crea cita ni aparta lugar',
        not exists (select 1 from citas c join personas p on p.id = c.persona_id where p.codigo_corto = v_cb));
      perform pg_temp.comprobar('Tarjetas: el escáner la encuentra por su T-',
        (select l.codigo_corto = v_cb from pases_para_escaneo(v_fp.codigo) l limit 1));

      --  Cambiar de tarjeta: la nueva con el T- de la vieja.
      select * into v_asig from asignar_tarjeta(v_ct.token, null, null, v_fp.codigo);
      perform pg_temp.comprobar('Tarjetas: cambiar de tarjeta deja a la misma persona y dice cuál cambió',
        v_asig.codigo_corto = v_cb and v_asig.cambio_de = v_fp.codigo, coalesce(v_asig.cambio_de, 'sin cambio'));
      perform pg_temp.comprobar('Tarjetas: la vieja ya no sirve, ni sale de quién era',
        (select b.estado = 'YA_NO_SIRVE' and b.nombre is null from buscar_tarjeta(v_fp.token) b));
      select r.resultado into v_texto from registrar_entrega(v_fp.token) r;
      perform pg_temp.comprobar('Tarjetas: la vieja ya no entrega', v_texto = 'NO_EXISTE', v_texto);
      perform pg_temp.comprobar('Tarjetas: una de cita no le quita lo VIP',
        (select pa.vip from pase_por_token(v_ct.token) pa));
      perform pg_temp.esperar_error('Tarjetas: la que ya no sirve no revive',
        format('select * from asignar_tarjeta(%L, ''Otra Persona'')', v_fp.token), 'TARJETA_ANULADA');
      perform pg_temp.comprobar('Tarjetas: la lista dice que la vieja se cambió por la nueva',
        (select l.estado = 'YA_NO_SIRVE' and l.motivo_anulacion = 'Cambiada por ' || v_ct.codigo and l.token is null
           from listar_tarjetas() l where l.codigo = v_fp.codigo));

      --  A quien ya está registrado, con su código CB.
      perform pg_temp.esperar_error('Tarjetas: con un código CB que no existe no',
        format('select * from asignar_tarjeta(%L, null, null, ''CB-NOEXISTE'')', v_otra.token), 'PERSONA_NO_EXISTE');

      --  Retirar el pase: la tarjeta lo dice. Anular: ya no entrega.
      perform revocar_pase(v_cb, 'Prueba');
      perform pg_temp.comprobar('Tarjetas: con el pase retirado, la tarjeta lo dice',
        (select b.estado = 'PASE_RETIRADO' from buscar_tarjeta(v_ct.codigo) b));
      perform pg_temp.esperar_error('Tarjetas: anular sin motivo no',
        format('select anular_tarjeta(%L, '' '')', v_otra.codigo), 'MOTIVO_REQUERIDO');
      perform pg_temp.comprobar('Tarjetas: una en blanco perdida se anula',
        anular_tarjeta(v_otra.codigo, 'Se perdió') = v_otra.codigo);
      perform pg_temp.esperar_error('Tarjetas: anulada no se asigna',
        format('select * from asignar_tarjeta(%L, ''Otra Persona'')', v_otra.token), 'TARJETA_ANULADA');
      perform pg_temp.esperar_error('Tarjetas: no se anula dos veces',
        format('select anular_tarjeta(%L, ''Otra vez'')', v_otra.codigo), 'TARJETA_ANULADA');

      select * into v_tar from crear_tarjetas('cita', '17:30', 1);
      perform asignar_tarjeta(v_tar.codigo, 'Doña Anulada');
      perform anular_tarjeta(v_tar.codigo, 'La perdió');
      select r.resultado into v_texto from registrar_entrega(v_tar.token) r;
      perform pg_temp.comprobar('Tarjetas: anular una asignada la deja sin entregar', v_texto = 'NO_EXISTE', v_texto);
      perform pg_temp.comprobar('Tarjetas: pero la persona sigue con su pase',
        exists (select 1 from pases pa join personas p on p.id = pa.persona_id where p.nombre = 'Doña Anulada' and pa.activo));

      --  Permisos.
      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform pg_temp.comprobar('Tarjetas: un voluntario ve qué tarjeta es al escanear',
        exists (select 1 from buscar_tarjeta(v_ct.codigo)));
      perform pg_temp.esperar_error('Tarjetas: un voluntario no las asigna',
        format('select * from asignar_tarjeta(%L, ''Otra Persona'')', v_tar.token), 'SIN_PERMISO');
      perform pg_temp.esperar_error('Tarjetas: un voluntario no las imprime',
        'select * from crear_tarjetas(''fastpass'', null, 8)', 'SIN_PERMISO');
      perform pg_temp.esperar_error('Tarjetas: un voluntario no las anula',
        format('select anular_tarjeta(%L, ''x'')', v_ct.codigo), 'SIN_PERMISO');
      perform pg_temp.esperar_error('Tarjetas: un voluntario no ve la lista',
        'select * from listar_tarjetas()', 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;

      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.esperar_error('Tarjetas: sin sesión no se ve qué tarjeta es',
        format('select * from buscar_tarjeta(%L)', v_ct.token), 'SIN_SESION');
      perform pg_temp.esperar_error('Tarjetas: sin sesión no se asigna',
        format('select * from asignar_tarjeta(%L, ''X Y'')', v_ct.token), 'SIN_SESION');
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform pg_temp.comprobar('Tarjetas: desde el navegador sin cuenta nada',
        not has_function_privilege('anon', 'crear_tarjetas(text, time, integer)', 'execute')
        and not has_function_privilege('anon', 'asignar_tarjeta(text, text, text, text)', 'execute')
        and not has_function_privilege('anon', 'buscar_tarjeta(text)', 'execute')
        and not has_function_privilege('anon', 'anular_tarjeta(text, text)', 'execute')
        and not has_function_privilege('anon', 'listar_tarjetas()', 'execute'));
      perform pg_temp.comprobar('Tarjetas: la tabla nace con RLS y sin policies',
        (select c.relrowsecurity from pg_class c where c.relname = 'tarjetas')
        and not exists (select 1 from pg_policies where tablename = 'tarjetas'));
    exception when others then
      update personal set rol = 'admin' where usuario_id = v_admin;
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform pg_temp.comprobar('Tarjetas: las pruebas no terminaron', false, sqlerrm);
    end;

    -- ---------- La ficha completa de una persona ----------
    --  Se toma a alguien registrado desde el panel, con domicilio de Tijuana.
    select p.codigo_corto into v_texto
      from personas p
     where p.codigo_postal = '22000' and p.calle is not null
     order by p.creado_en desc
     limit 1;

    if v_texto is null then
      perform pg_temp.comprobar('Ficha: OMITIDAS, no hay nadie con domicilio de prueba', true, 'omitidas');
    else
      select count(*) into v_numero from detalle_de_persona(v_texto) d
       where d.calle is not null and d.codigo_postal = '22000' and d.pais = 'MX';
      perform pg_temp.comprobar('Ficha: trae el domicilio exacto, no solo la ciudad', v_numero = 1, v_numero::text);

      select count(*) into v_numero from detalle_de_persona(lower(v_texto));
      perform pg_temp.comprobar('Ficha: el código funciona en minúsculas', v_numero = 1, v_numero::text);

      select count(*) into v_numero from citas_de_persona(v_texto);
      perform pg_temp.comprobar('Ficha: trae sus citas anteriores', v_numero >= 1, v_numero::text);
    end if;

    perform pg_temp.esperar_error('Ficha: un código que no existe',
      'select * from detalle_de_persona(''CB-NOEXISTE'')', 'PERSONA_NO_EXISTE');
    perform pg_temp.esperar_error('Ficha: sin código',
      'select * from detalle_de_persona('' '')', 'PERSONA_NO_EXISTE');

    select count(*) into v_numero from citas_de_persona('CB-PRB7') c where c.estado = 'no_asistio';
    perform pg_temp.comprobar('Ficha: una cita de un día que ya pasó y nunca se escaneó sale como no asistió',
      v_numero = 1, v_numero::text);

    -- ---------- Buscar personas (sección 41) ----------
    --  La misma persona registrada dos veces (mismo nombre y teléfono) y
    --  otra con el mismo nombre y otro teléfono.
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono, ciudad, creado_en) values
      ('CB-BP01', 'Óscar Búsqueda Prueba', 'Óscar', 'Búsqueda Prueba', '+16195558801', 'San Diego', now() - interval '20 days'),
      ('CB-BP02', 'oscar busqueda  prueba', 'oscar', 'busqueda prueba', '+16195558801', 'San Diego', now() - interval '2 days'),
      ('CB-BP03', 'Oscar Busqueda Prueba', 'Oscar', 'Busqueda Prueba', '+16195558802', 'Chula Vista', now() - interval '5 days');

    select count(*) into v_numero from buscar_personas('busqueda OSCAR');
    perform pg_temp.comprobar('Personas: por nombre, sin acentos y en cualquier orden', v_numero = 3, v_numero::text);
    select count(distinct grupo) into v_numero from buscar_personas('oscar busqueda prueba');
    perform pg_temp.comprobar('Personas: mismo nombre y teléfono se juntan; con otro teléfono va aparte',
      v_numero = 2, v_numero::text);
    perform pg_temp.comprobar('Personas: los dos registros de la misma persona quedan en el mismo grupo',
      (select count(distinct grupo) from buscar_personas('oscar busqueda') where codigo_corto in ('CB-BP01', 'CB-BP02')) = 1);
    perform pg_temp.comprobar('Personas: dos grupos con el mismo nombre se reconocen',
      (select count(distinct nombre_clave) from buscar_personas('oscar busqueda')) = 1);
    select b.telefono_final || ' ' || b.ciudad into v_texto from buscar_personas('CB-BP03') b;
    perform pg_temp.comprobar('Personas: del teléfono solo los últimos 4 dígitos, y la ciudad', v_texto = '8802 Chula Vista', v_texto);
    select string_agg(b.codigo_corto, ',') into v_texto from buscar_personas('619 555 8802') b;
    perform pg_temp.comprobar('Personas: por teléfono, con espacios', v_texto = 'CB-BP03', v_texto);
    select string_agg(b.codigo_corto, ',') into v_texto from buscar_personas('cb-bp02') b;
    perform pg_temp.comprobar('Personas: por código CB, en minúsculas', v_texto = 'CB-BP02', v_texto);
    select count(*) into v_numero from buscar_personas('o');
    perform pg_temp.comprobar('Personas: con una sola letra no busca', v_numero = 0, v_numero::text);
    select string_agg(b.codigo_corto, ',' order by b.registrada_en desc) into v_texto from buscar_personas('oscar busqueda') b;
    perform pg_temp.comprobar('Personas: los registros más recientes primero', v_texto = 'CB-BP02,CB-BP03,CB-BP01', v_texto);

    --  Una cita entregada y una cancelada de CB-BP03: cuenta la entregada.
    insert into citas (persona_id, bloque_id, semana, token_qr, estado)
      select p.id, v_b_programada, date_trunc('week', v_programada)::date, 'token-busqueda-entregada', 'entregada'
        from personas p where p.codigo_corto = 'CB-BP03';
    insert into citas (persona_id, bloque_id, semana, token_qr, estado)
      select p.id, v_b_jueves, date_trunc('week', v_jueves)::date, 'token-busqueda-cancelada', 'cancelada'
        from personas p where p.codigo_corto = 'CB-BP03';
    select b.citas || ' ' || b.cajas || ' ' || (b.ultima_fecha = v_programada)::text into v_texto
      from buscar_personas('CB-BP03') b;
    perform pg_temp.comprobar('Personas: cuenta sus citas y cajas, sin las canceladas, y su última fecha',
      v_texto = '1 1 true', v_texto);

    perform crear_pase('CB-BP02', 'Suscriptor');
    perform marcar_pase_vip('CB-BP02', true);
    insert into entregas_pase (pase_id, fecha, usuario_id)
      select pa.id, current_date - 3, v_admin from pases pa join personas p on p.id = pa.persona_id
       where p.codigo_corto = 'CB-BP02';
    select b.pase_activo::text || ' ' || b.vip::text || ' ' || b.cajas || ' ' || (b.ultima_fecha = current_date - 3)::text
      into v_texto from buscar_personas('CB-BP02') b;
    perform pg_temp.comprobar('Personas: dice si tiene pase y si es VIP, y cuenta las cajas con pase',
      v_texto = 'true true 1 true', v_texto);
    select b.pase_activo::text || ' ' || b.vip::text into v_texto from buscar_personas('CB-BP01') b;
    perform pg_temp.comprobar('Personas: el otro registro de la misma persona no trae pase', v_texto = 'false false', v_texto);

    -- ---------- Días de entrega (sección 41) ----------
    select count(*) into v_numero from fechas_de_entrega() f where f.fecha in (v_lunes, v_jueves);
    perform pg_temp.comprobar('Días de entrega: salen las fechas con entrega', v_numero = 2, v_numero::text);
    perform pg_temp.comprobar('Días de entrega: de la más reciente para atrás',
      (select array_agg(f.fecha) from fechas_de_entrega() f)
        = (select array_agg(f.fecha order by f.fecha desc) from fechas_de_entrega() f));
    select count(*) into v_numero from fechas_de_entrega() f where extract(dow from f.fecha) not in (1, 4)
      and f.fecha not in (select fecha from bloques union select fecha from dias_entrega);
    perform pg_temp.comprobar('Días de entrega: no se inventa días sin entrega', v_numero = 0, v_numero::text);

    -- ---------- Mover una cita desde el panel ----------
    select id into v_cita from citas where token_qr = 'token-prueba-mover-panel';

    perform pg_temp.esperar_ok('Panel: mueve la cita de alguien a otro horario',
      format('select * from mover_cita_panel(%L::uuid, %L::uuid)', v_cita, v_b_jueves));
    perform pg_temp.comprobar('Panel: el movimiento guarda quién lo hizo',
      (select count(*) from movimientos_cita
        where cita_id = v_cita and origen = 'panel' and usuario_id = v_admin) = 1);
    perform pg_temp.comprobar('Panel: moverla desde el panel no le gasta el cambio a la persona',
      cambios_restantes('token-prueba-mover-panel') = 1,
      cambios_restantes('token-prueba-mover-panel')::text);
    perform pg_temp.esperar_ok('Panel: el historial de la cita se puede consultar',
      format('select * from historial_de_cita(%L::uuid)', v_cita));
    perform pg_temp.comprobar('Panel: el historial dice de qué horario a cuál',
      (select count(*) from historial_de_cita(v_cita)
        where de_fecha = v_ventana and a_fecha = v_jueves and origen = 'panel') = 1);
    perform pg_temp.esperar_error('Panel: tampoco desde el panel se mete gente en un horario lleno',
      format('select * from mover_cita_panel(%L::uuid, %L::uuid)', v_cita, v_b_uno), 'BLOQUE_LLENO');

    -- ---------- Voluntarios: credencial, entrada y salida (sección 48) ----------
    --  Si algo truena a medias, se ve como una sola prueba fallida con su
    --  error, en vez de tumbar todas las que siguen.
    declare
      v_vol   uuid;
      v_cred  text;
      v_cred2 text;
      v_m     record;
      v_asis  bigint;
      v_asis2 bigint;
      v_asis3 bigint;
      --  Cuanto duro su primera visita: 195 minutos, o menos si es de
      --  madrugada, para que su entrada siga siendo de hoy.
      v_min   int := greatest(3, least(195,
                 floor(extract(epoch from (now() at time zone 'America/Los_Angeles')::time) / 60)::int - 8));
    begin
      --  Estas son las de "entrada y salida" (seccion 48); las de "solo la
      --  entrada", en la seccion 52.
      insert into configuracion (clave, valor) values ('voluntarios_modo', 'entrada_salida')
      on conflict (clave) do update set valor = excluded.valor;
      perform pg_temp.esperar_error('Voluntarios: sin nombre no se registra',
        'select * from registrar_voluntario(''  '')', 'NOMBRE_INVALIDO');
      select r.id, r.token into v_vol, v_cred from registrar_voluntario('  Juana   Prueba  ', ' 619 555 0101 ') r;
      perform pg_temp.comprobar('Voluntarios: se registra y su credencial empieza con "vol"',
        v_cred ~ '^vol[0-9a-f]{48}$', v_cred);
      perform pg_temp.comprobar('Voluntarios: el nombre y el contacto quedan limpios',
        exists (select 1 from listar_voluntarios() l
                 where l.id = v_vol and l.nombre = 'Juana Prueba' and l.telefono = '+16195550101' and l.correo is null and l.activo));
      perform pg_temp.comprobar('Voluntarios: con el enlace de su credencial solo se ve su nombre',
        (select c.nombre = 'Juana Prueba' and c.activo from credencial_voluntario(v_cred) c));

      --  Entrada.
      select * into v_m from marcar_asistencia(v_cred);
      perform pg_temp.comprobar('Entrada: el primer escaneo es su entrada',
        v_m.resultado = 'ENTRADA' and v_m.nombre = 'Juana Prueba' and v_m.olvido is null, v_m.resultado);
      v_asis := v_m.asistencia_id;
      select * into v_m from marcar_asistencia(upper(v_cred));
      perform pg_temp.comprobar('Entrada: leída otra vez enseguida no lo saca', v_m.resultado = 'YA_ENTRO', v_m.resultado);
      perform pg_temp.comprobar('Entrada: sale en la lista de hoy, adentro',
        exists (select 1 from asistencias_del_dia(null) d where d.id = v_asis and d.estado = 'dentro'));
      perform pg_temp.comprobar('Entrada: la lista de voluntarios dice desde cuándo está',
        (select l.dentro_desde is not null from listar_voluntarios() l where l.id = v_vol));
      perform pg_temp.esperar_error('Entrada: no puede haber dos entradas abiertas',
        format('insert into asistencias_voluntarios (voluntario_id) values (%L)', v_vol), 'idx_asistencia_abierta');

      --  Salida.
      update asistencias_voluntarios set entrada_en = now() - make_interval(mins => v_min) where id = v_asis;
      select * into v_m from marcar_asistencia(v_cred);
      perform pg_temp.comprobar('Salida: el siguiente escaneo es su salida, con sus horas',
        v_m.resultado = 'SALIDA' and v_m.minutos = v_min and v_m.asistencia_id = v_asis,
        format('%s %s', v_m.resultado, v_m.minutos));
      select * into v_m from marcar_asistencia(v_cred);
      perform pg_temp.comprobar('Salida: leída otra vez enseguida no lo vuelve a meter', v_m.resultado = 'YA_SALIO', v_m.resultado);
      perform pg_temp.comprobar('Deshacer: la salida recién marcada se reabre', deshacer_asistencia(v_asis) = 'SALIDA_DESHECHA');
      perform pg_temp.comprobar('Deshacer: vuelve a estar adentro',
        (select a.estado = 'dentro' and a.salida_en is null from asistencias_voluntarios a where a.id = v_asis));
      select * into v_m from marcar_asistencia(null, v_vol);
      perform pg_temp.comprobar('Sin credencial: el administrador lo busca y le marca la salida', v_m.resultado = 'SALIDA', v_m.resultado);
      update asistencias_voluntarios
         set entrada_en = now() - make_interval(mins => v_min + 3), salida_en = now() - interval '3 minutes'
       where id = v_asis;
      perform pg_temp.esperar_error('Deshacer: pasado el plazo ya no',
        format('select deshacer_asistencia(%s)', v_asis), 'FUERA_DE_PLAZO');

      select * into v_m from marcar_asistencia(v_cred);
      perform pg_temp.comprobar('Entrada: después de salir puede volver a entrar', v_m.resultado = 'ENTRADA', v_m.resultado);
      perform pg_temp.comprobar('Deshacer: una entrada por error se quita', deshacer_asistencia(v_m.asistencia_id) = 'ENTRADA_DESHECHA');
      perform pg_temp.comprobar('Deshacer: y ya no está adentro',
        not exists (select 1 from asistencias_voluntarios a where a.voluntario_id = v_vol and a.estado = 'dentro'));

      --  Se fue sin marcar salida.
      select * into v_m from marcar_asistencia(v_cred);
      v_asis2 := v_m.asistencia_id;
      update asistencias_voluntarios set entrada_en = now() - interval '2 days' where id = v_asis2;
      perform pg_temp.comprobar('Sin salida: la lista avisa que se fue sin marcar',
        (select l.sin_salida = 1 and l.dentro_desde is null from listar_voluntarios() l where l.id = v_vol));
      select * into v_m from marcar_asistencia(v_cred);
      perform pg_temp.comprobar('Sin salida: otro día, el escaneo es su entrada y avisa del olvido',
        v_m.resultado = 'ENTRADA' and v_m.olvido = v_hoy - 2, format('%s %s', v_m.resultado, v_m.olvido));
      perform pg_temp.comprobar('Sin salida: la entrada vieja queda sin salida',
        (select a.estado = 'sin_salida' from asistencias_voluntarios a where a.id = v_asis2));
      update asistencias_voluntarios set entrada_en = now() - interval '5 minutes' where id = v_m.asistencia_id;
      perform pg_temp.esperar_error('Deshacer: una entrada de hace más de 2 minutos ya no se quita',
        format('select deshacer_asistencia(%s)', v_m.asistencia_id), 'FUERA_DE_PLAZO');
      select * into v_m from horas_de_voluntarios(v_hoy - 7, v_hoy) h where h.voluntario_id = v_vol;
      perform pg_temp.comprobar('Horas: solo suman las completas; la de hoy y la sin salida no',
        v_m.minutos = v_min and v_m.dias = 1 and v_m.sin_salida = 1,
        format('%s min, %s días, %s sin salida', v_m.minutos, v_m.dias, v_m.sin_salida));

      --  Corregir.
      perform pg_temp.esperar_error('Corregir: sin motivo no',
        format('select corregir_asistencia(%s, %L::timestamp, %L::timestamp, '' '')',
               v_asis2, (v_hoy - 2) + time '09:00', (v_hoy - 2) + time '13:30'), 'MOTIVO_REQUERIDO');
      perform pg_temp.esperar_error('Corregir: la salida antes de la entrada no',
        format('select corregir_asistencia(%s, %L::timestamp, %L::timestamp, ''x'')',
               v_asis2, (v_hoy - 2) + time '13:30', (v_hoy - 2) + time '09:00'), 'HORAS_INVALIDAS');
      perform pg_temp.esperar_error('Corregir: más de 16 horas seguidas no',
        format('select corregir_asistencia(%s, %L::timestamp, %L::timestamp, ''x'')',
               v_asis2, (v_hoy - 3) + time '06:00', (v_hoy - 2) + time '00:00'), 'HORAS_INVALIDAS');
      perform pg_temp.comprobar('Corregir: se le pone su salida',
        corregir_asistencia(v_asis2, (v_hoy - 2) + time '09:00', (v_hoy - 2) + time '13:30', 'Se fue sin marcar') = 'CORREGIDA');
      select * into v_m from horas_de_voluntarios(v_hoy - 7, v_hoy) h where h.voluntario_id = v_vol;
      perform pg_temp.comprobar('Corregir: ya suma sus horas',
        v_m.minutos = v_min + 270 and v_m.dias = 2 and v_m.sin_salida = 0,
        format('%s min, %s días, %s sin salida', v_m.minutos, v_m.dias, v_m.sin_salida));
      perform pg_temp.comprobar('Corregir: queda quién, cuándo y por qué',
        exists (select 1 from asistencias_voluntarios a
                 where a.id = v_asis2 and a.corregida_por = v_admin and a.corregida_en is not null
                   and a.motivo = 'Se fue sin marcar'));
      perform pg_temp.comprobar('Corregir: el detalle la marca como corregida',
        (select d.corregida and d.minutos = 270 and d.estado = 'salio'
           from asistencias_de_voluntario(v_vol, v_hoy - 7, v_hoy) d where d.id = v_asis2));

      --  Agregar una que no se escaneó, y anularla.
      perform pg_temp.esperar_error('Agregar: no se puede encimar con otra',
        format('select agregar_asistencia(%L::uuid, %L::timestamp, %L::timestamp, ''Olvidó escanear'')',
               v_vol, (v_hoy - 2) + time '12:00', (v_hoy - 2) + time '15:00'), 'TRASLAPE');
      perform pg_temp.esperar_error('Agregar: no en el futuro',
        format('select agregar_asistencia(%L::uuid, %L::timestamp, %L::timestamp, ''x'')',
               v_vol, (v_hoy + 1) + time '09:00', (v_hoy + 1) + time '10:00'), 'HORA_FUTURA');
      perform pg_temp.esperar_error('Agregar: sin motivo no',
        format('select agregar_asistencia(%L::uuid, %L::timestamp, %L::timestamp, null)',
               v_vol, (v_hoy - 3) + time '10:00', (v_hoy - 3) + time '12:00'), 'MOTIVO_REQUERIDO');
      v_asis3 := agregar_asistencia(v_vol, (v_hoy - 3) + time '10:00', (v_hoy - 3) + time '12:00', 'Olvidó su credencial');
      perform pg_temp.comprobar('Agregar: suma sus horas',
        (select h.minutos = v_min + 270 + 120 and h.dias = 3 from horas_de_voluntarios(v_hoy - 7, v_hoy) h where h.voluntario_id = v_vol));
      perform pg_temp.esperar_error('Anular: sin motivo no', format('select anular_asistencia(%s, '''')', v_asis3), 'MOTIVO_REQUERIDO');
      perform pg_temp.comprobar('Anular: con motivo se anula', anular_asistencia(v_asis3, 'Fue por error') = 'ANULADA');
      perform pg_temp.comprobar('Anular: una asistencia equivocada deja de sumar',
        (select h.minutos = v_min + 270 from horas_de_voluntarios(v_hoy - 7, v_hoy) h where h.voluntario_id = v_vol));
      perform pg_temp.comprobar('Anular: en el detalle sigue, como anulada',
        (select d.estado = 'anulada' from asistencias_de_voluntario(v_vol, v_hoy - 7, v_hoy) d where d.id = v_asis3));
      perform pg_temp.esperar_error('Horas: un rango al revés no',
        format('select * from horas_de_voluntarios(%L::date, %L::date)', v_hoy, v_hoy - 7), 'RANGO_INVALIDO');

      --  Otra credencial, baja y alta, editar.
      v_cred2 := nuevo_qr_voluntario(v_vol);
      perform pg_temp.comprobar('Credencial nueva: cambia el código', v_cred2 <> v_cred and v_cred2 ~ '^vol[0-9a-f]{48}$');
      select * into v_m from marcar_asistencia(v_cred);
      perform pg_temp.comprobar('Credencial nueva: la vieja ya no sirve', v_m.resultado = 'NO_EXISTE', v_m.resultado);
      perform pg_temp.comprobar('Credencial nueva: el enlace viejo ya no la enseña',
        not exists (select 1 from credencial_voluntario(v_cred)));
      perform pg_temp.comprobar('Baja: se da de baja', not activar_voluntario(v_vol, false));
      perform pg_temp.comprobar('Baja: si estaba adentro, su entrada queda sin salida',
        not exists (select 1 from asistencias_voluntarios a where a.voluntario_id = v_vol and a.estado = 'dentro'));
      select * into v_m from marcar_asistencia(v_cred2);
      perform pg_temp.comprobar('Baja: su credencial ya no marca entrada', v_m.resultado = 'INACTIVO', v_m.resultado);
      perform pg_temp.comprobar('Baja: su enlace dice que ya no está activa',
        not (select c.activo from credencial_voluntario(v_cred2) c));
      perform pg_temp.comprobar('Alta: se vuelve a activar', activar_voluntario(v_vol, true));
      perform pg_temp.comprobar('Editar: se guarda', editar_voluntario(v_vol, 'Juana  Prueba López', ' ') = 'GUARDADO');
      perform pg_temp.comprobar('Editar: cambia el nombre, y el contacto vacío se quita',
        exists (select 1 from listar_voluntarios() l
                 where l.id = v_vol and l.nombre = 'Juana Prueba López' and l.telefono is null and l.correo is null));
      perform pg_temp.comprobar('Escáner de la despensa: una credencial no es una cita',
        not exists (select 1 from consultar_cita(v_cred2)));

      --  Un voluntario (rol) no puede nada de esto.
      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform pg_temp.esperar_error('Voluntarios: quien tiene rol de voluntario no registra',
        'select * from registrar_voluntario(''Otra Persona'')', 'SIN_PERMISO');
      perform pg_temp.esperar_error('Voluntarios: quien tiene rol de voluntario no marca entradas',
        format('select * from marcar_asistencia(%L)', v_cred2), 'SIN_PERMISO');
      perform pg_temp.esperar_error('Voluntarios: quien tiene rol de voluntario no ve las horas',
        format('select * from horas_de_voluntarios(%L::date, %L::date)', v_hoy - 7, v_hoy), 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;

      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.esperar_error('Voluntarios: sin sesión no se marca nada',
        format('select * from marcar_asistencia(%L)', v_cred2), 'SIN_SESION');
      perform pg_temp.esperar_error('Voluntarios: sin sesión no se ve la lista',
        'select * from listar_voluntarios()', 'SIN_SESION');
      perform pg_temp.comprobar('Voluntarios: sin sesión su credencial sí se ve (es su enlace)',
        exists (select 1 from credencial_voluntario(v_cred2)));
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform pg_temp.comprobar('Voluntarios: desde el navegador sin cuenta solo se ve la credencial',
        has_function_privilege('anon', 'credencial_voluntario(text)', 'execute')
        and not has_function_privilege('anon', 'marcar_asistencia(text, uuid)', 'execute')
        and not has_function_privilege('anon', 'listar_voluntarios()', 'execute')
        and not has_function_privilege('anon', 'registrar_voluntario(text, text, text, text, text)', 'execute')
        and not has_function_privilege('anon', 'horas_de_voluntarios(date, date)', 'execute')
        and not has_function_privilege('anon', 'corregir_asistencia(bigint, timestamp, timestamp, text)', 'execute')
        and not has_function_privilege('authenticated', 'revisar_horas_asistencia(uuid, timestamptz, timestamptz, bigint)', 'execute'));
      -- ---------- Teléfono, correo, envío y quien atiende (sección 49) ----------
      declare
        v_ana  uuid;
        v_p    uuid;
        v_q    uuid;
        v_n    int;
        v_yo   text := (select u.email from auth.users u where u.id = v_admin);
      begin
        select r.id into v_ana
          from registrar_voluntario(p_nombre => 'Ana Prueba', p_telefono => '+1 (619) 555-0199', p_correo => '  ANA.Prueba@Ejemplo.com ') r;
        perform pg_temp.comprobar('Contacto: teléfono y correo quedan por separado y limpios',
          exists (select 1 from listar_voluntarios() l
                   where l.id = v_ana and l.telefono = '+16195550199' and l.correo = 'ana.prueba@ejemplo.com'
                     and l.contacto_viejo is null));
        perform pg_temp.comprobar('Contacto: como antes, todo junto, un 664 de 10 dígitos es de Tijuana',
          (select c.telefono = '+526641234567' and c.correo is null from contacto_de_voluntario('664 123 4567', null, null) c));
        perform pg_temp.comprobar('Contacto: como antes, con arroba es correo',
          (select c.correo = 'x@y.com' and c.telefono is null from contacto_de_voluntario(' X@Y.com ', null, null) c));
        perform pg_temp.esperar_error('Contacto: un teléfono corto no',
          'select * from registrar_voluntario(p_nombre => ''Otra Persona'', p_telefono => ''123'')', 'TELEFONO_INVALIDO');
        perform pg_temp.esperar_error('Contacto: un correo sin arroba no',
          'select * from registrar_voluntario(p_nombre => ''Otra Persona'', p_correo => ''nada.com'')', 'CORREO_INVALIDO');
        perform pg_temp.esperar_error('Contacto: como antes, algo que no es teléfono ni correo no',
          'select * from registrar_voluntario(''Otra Persona'', ''pregúntale a Juana'')', 'TELEFONO_INVALIDO');

        --  Mandarle su credencial.
        perform pg_temp.comprobar('Envío: recién registrada, su credencial no se ha mandado',
          (select l.enviada_en is null from listar_voluntarios() l where l.id = v_ana));
        perform pg_temp.esperar_error('Envío: por un medio que no existe no',
          format('select marcar_credencial_enviada(%L::uuid, ''paloma'')', v_ana), 'MEDIO_INVALIDO');
        perform pg_temp.esperar_ok('Envío: se anota que se mandó por WhatsApp',
          format('select marcar_credencial_enviada(%L::uuid, ''whatsapp'')', v_ana));
        perform pg_temp.comprobar('Envío: la lista dice por dónde',
          (select l.enviada_medio = 'whatsapp' and l.enviada_en is not null from listar_voluntarios() l where l.id = v_ana));
        perform pg_temp.esperar_ok('Envío: también por SMS, para quien no tiene WhatsApp',
          format('select marcar_credencial_enviada(%L::uuid, ''sms'')', v_ana));
        perform pg_temp.comprobar('Envío: la lista dice la última vez, por SMS',
          (select l.enviada_medio = 'sms' from listar_voluntarios() l where l.id = v_ana));
        perform pg_temp.comprobar('Envío: queda quién la mandó',
          exists (select 1 from credenciales_enviadas e where e.voluntario_id = v_ana and e.enviada_por = v_admin));
        --  Como si se hubiera registrado y mandado hace rato: sigue contando...
        update voluntarios set credencial_desde = now() - interval '2 minutes' where id = v_ana;
        update credenciales_enviadas set enviada_en = now() - interval '1 minute' where voluntario_id = v_ana;
        perform pg_temp.comprobar('Envío: lo mandado sigue contando mientras no cambie su QR',
          (select l.enviada_en is not null from listar_voluntarios() l where l.id = v_ana));
        --  ...hasta que se le cambia el QR.
        perform nuevo_qr_voluntario(v_ana);
        perform pg_temp.comprobar('Envío: con QR nuevo, lo que se mandó antes ya no cuenta',
          (select l.enviada_en is null from listar_voluntarios() l where l.id = v_ana));

        --  Sus horas con su enlace (Juana: v_min + 270 min, en 2 días; la anulada y la abierta no).
        perform pg_temp.comprobar('Credencial: con su enlace ve sus días y sus horas',
          (select c.dias = 2 and c.minutos = v_min + 270 from credencial_voluntario(v_cred2) c),
          (select format('%s días, %s min', c.dias, c.minutos) from credencial_voluntario(v_cred2) c));
        perform pg_temp.comprobar('Credencial: y cada visita completa, sin las anuladas ni las abiertas',
          (select count(*) = 2 and sum(h.minutos) = v_min + 270 from historial_de_credencial(v_cred2) h));

        --  Cerrar el día (no se prueba de madrugada: "hace 50 minutos" seria ayer).
        if (now() at time zone 'America/Los_Angeles')::time >= time '01:00' then
          select r.id into v_p from registrar_voluntario('Pablo Prueba') r;
          select r.id into v_q from registrar_voluntario('Quique Prueba') r;
          perform marcar_asistencia(null, v_p);
          perform marcar_asistencia(null, v_q);
          update asistencias_voluntarios set entrada_en = now() - interval '50 minutes' where voluntario_id = v_p;
          update asistencias_voluntarios set entrada_en = now() - interval '10 minutes' where voluntario_id = v_q;
          perform pg_temp.esperar_error('Cerrar el día: no a una hora que todavía no llega',
            'select cerrar_dia_voluntarios(''23:59:59'')', 'HORA_FUTURA');
          v_n := cerrar_dia_voluntarios(((now() at time zone 'America/Los_Angeles') - interval '30 minutes')::time);
          perform pg_temp.comprobar('Cerrar el día: sale quien entró antes de esa hora, a esa hora',
            v_n = 1 and (select a.estado = 'salio' and a.salida_en > now() - interval '31 minutes'
                                                      and a.salida_en < now() - interval '29 minutes'
                           from asistencias_voluntarios a where a.voluntario_id = v_p), v_n::text);
          perform pg_temp.comprobar('Cerrar el día: quien entró después se queda adentro',
            (select a.estado = 'dentro' from asistencias_voluntarios a where a.voluntario_id = v_q));
          v_n := cerrar_dia_voluntarios();
          perform pg_temp.comprobar('Cerrar el día: sin hora, salen ahora los que siguen adentro',
            v_n = 1 and (select a.estado = 'salio' from asistencias_voluntarios a where a.voluntario_id = v_q), v_n::text);
        end if;

        --  "Atiende voluntarios": por persona, en Equipo y accesos.
        perform pg_temp.esperar_error('Atiende: a quien no es del equipo no se le prende',
          'select guardar_atiende_voluntarios(''nadie.cb@gmail.com'', true)', 'PERSONAL_NO_EXISTE');
        perform pg_temp.comprobar('Atiende: el administrador se lo prende a alguien del equipo',
          guardar_atiende_voluntarios(v_yo, true));
        perform pg_temp.comprobar('Atiende: Equipo y accesos lo dice',
          (select l.atiende_voluntarios from listar_personal() l where l.correo = v_yo));
        update personal set rol = 'voluntario' where usuario_id = v_admin;
        perform pg_temp.comprobar('Atiende: el panel lo sabe',
          exists (select 1 from mis_permisos() p where p.clave = 'atender_voluntarios' and p.activo));
        perform pg_temp.esperar_ok('Atiende: escanea entradas y salidas',
          format('select * from marcar_asistencia(null, %L::uuid)', v_ana));
        perform pg_temp.esperar_ok('Atiende: registra voluntarios',
          'select * from registrar_voluntario(''Rita Prueba'', null, ''+16195550111'')');
        perform pg_temp.esperar_ok('Atiende: manda credenciales',
          format('select marcar_credencial_enviada(%L::uuid, ''correo'')', v_ana));
        perform pg_temp.esperar_ok('Atiende: corrige el nombre o el contacto',
          format('select editar_voluntario(%L::uuid, ''Ana Prueba Ruiz'', null, ''+16195550199'', null)', v_ana));
        perform pg_temp.esperar_ok('Atiende: ve la lista de hoy', 'select * from asistencias_del_dia(null)');
        perform pg_temp.esperar_error('Atiende: no ve las horas',
          format('select * from horas_de_voluntarios(%L::date, %L::date)', v_hoy - 7, v_hoy), 'SIN_PERMISO');
        perform pg_temp.esperar_error('Atiende: no da de baja',
          format('select activar_voluntario(%L::uuid, false)', v_ana), 'SIN_PERMISO');
        perform pg_temp.esperar_error('Atiende: no cambia el QR',
          format('select nuevo_qr_voluntario(%L::uuid)', v_ana), 'SIN_PERMISO');
        perform pg_temp.esperar_error('Atiende: no corrige ni anula asistencias',
          'select anular_asistencia(1, ''Prueba'')', 'SIN_PERMISO');
        perform pg_temp.esperar_error('Atiende: no se lo prende a nadie',
          format('select guardar_atiende_voluntarios(%L, true)', v_yo), 'SIN_PERMISO');
        update personal set atiende_voluntarios = false where usuario_id = v_admin;
        perform pg_temp.esperar_error('Atiende: apagado, ya no escanea',
          format('select * from marcar_asistencia(null, %L::uuid)', v_ana), 'SIN_PERMISO');
        perform pg_temp.comprobar('Atiende: apagado, el panel ya no lo enseña',
          not exists (select 1 from mis_permisos() p where p.clave = 'atender_voluntarios' and p.activo));
        update personal set rol = 'admin' where usuario_id = v_admin;

        perform set_config('request.jwt.claim.sub', '', true);
        perform pg_temp.esperar_error('Envío: sin sesión no se anota nada',
          format('select marcar_credencial_enviada(%L::uuid, ''correo'')', v_ana), 'SIN_SESION');
        perform pg_temp.comprobar('Credencial: sin sesión sus horas sí se ven (es su enlace)',
          exists (select 1 from historial_de_credencial(v_cred2)));
        perform set_config('request.jwt.claim.sub', v_admin::text, true);
        perform pg_temp.comprobar('Sección 49: desde el navegador sin cuenta solo se ven la credencial y sus horas',
          has_function_privilege('anon', 'historial_de_credencial(text)', 'execute')
          and not has_function_privilege('anon', 'marcar_credencial_enviada(uuid, text)', 'execute')
          and not has_function_privilege('anon', 'cerrar_dia_voluntarios(time)', 'execute')
          and not has_function_privilege('anon', 'guardar_atiende_voluntarios(text, boolean)', 'execute')
          and not has_function_privilege('anon', 'editar_voluntario(uuid, text, text, text, text, text)', 'execute')
          and not has_function_privilege('authenticated', 'contacto_de_voluntario(text, text, text)', 'execute')
          and not has_function_privilege('authenticated', 'exigir_atender_voluntarios()', 'execute'));
      end;
    exception when others then
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      update personal set rol = 'admin', atiende_voluntarios = false where usuario_id = v_admin;
      perform pg_temp.comprobar('Voluntarios: las pruebas no terminaron', false, sqlerrm);
    end;

    -- ---------- Voluntarios: solo la entrada, pasar lista y nota (sección 52) ----------
    declare
      v_dia   date := (now() at time zone 'America/Los_Angeles')::date;
      v_ahora time := (now() at time zone 'America/Los_Angeles')::time;
      v_alma  uuid;
      v_beto  uuid;
      v_ceci  uuid;
      v_dani  uuid;
      v_eva   uuid;
      v_fito  uuid;
      v_gina  uuid;
      v_cred  text;
      v_m     record;
      v_n     int;
      v_asis  bigint;
      v_hora  time;
    begin
      --  De arranque: solo la entrada (la migracion lo deja asi).
      delete from configuracion where clave in ('voluntarios_modo', 'voluntarios_hora_salida');
      perform pg_temp.comprobar('Solo entrada: sin escoger nada, se escanea solo la entrada y la salida es a las 6:30 PM',
        (select a.modo = 'solo_entrada' and a.hora_salida = time '18:30' from ajustes_voluntarios() a));
      perform pg_temp.esperar_error('Ajustes: un modo que no existe no',
        'select * from guardar_ajustes_voluntarios(''a_veces'', ''18:30'')', 'MODO_INVALIDO');
      perform pg_temp.esperar_error('Ajustes: sin hora de salida no',
        'select * from guardar_ajustes_voluntarios(''solo_entrada'', null)', 'HORA_INVALIDA');
      perform guardar_ajustes_voluntarios('solo_entrada', '23:59');
      perform pg_temp.comprobar('Ajustes: se guarda la hora de salida',
        (select a.hora_salida = time '23:59' from ajustes_voluntarios() a));

      --  La nota.
      select r.id, r.token into v_alma, v_cred
        from registrar_voluntario(p_nombre => 'Alma Prueba', p_nota => '  Solo viene   los lunes ') r;
      perform pg_temp.comprobar('Nota: se guarda limpia',
        exists (select 1 from listar_voluntarios() l
                 where l.id = v_alma and l.nota = 'Solo viene los lunes'
                   and l.visitas = 0 and l.visitas_30 = 0));
      perform pg_temp.esperar_error('Nota: más de 300 letras no',
        format('select * from registrar_voluntario(p_nombre => ''Otra Persona'', p_nota => %L)', repeat('x', 301)), 'NOTA_MUY_LARGA');
      perform editar_voluntario(v_alma, 'Alma Prueba');
      perform pg_temp.comprobar('Editar: sin nota, se queda como estaba',
        exists (select 1 from listar_voluntarios() l where l.id = v_alma and l.nota = 'Solo viene los lunes'));
      perform editar_voluntario(p_id => v_alma, p_nombre => 'Alma Prueba', p_nota => 'Habla inglés');
      perform pg_temp.comprobar('Editar: la nota cambia',
        exists (select 1 from listar_voluntarios() l where l.id = v_alma and l.nota = 'Habla inglés'));
      perform editar_voluntario(p_id => v_alma, p_nombre => 'Alma Prueba', p_nota => ' ');
      perform pg_temp.comprobar('Editar: la nota en blanco se quita',
        exists (select 1 from listar_voluntarios() l where l.id = v_alma and l.nota is null));

      --  Escanear: solo la entrada.
      if v_ahora >= time '01:00' and v_ahora < time '23:50' then
        select * into v_m from marcar_asistencia(v_cred);
        perform pg_temp.comprobar('Solo entrada: el escaneo es su entrada', v_m.resultado = 'ENTRADA', v_m.resultado);
        v_asis := v_m.asistencia_id;
        perform pg_temp.comprobar('Solo entrada: queda que fue con su QR',
          (select a.origen = 'qr' from asistencias_voluntarios a where a.id = v_asis));
        update asistencias_voluntarios set entrada_en = now() - interval '30 minutes' where id = v_asis;
        select * into v_m from marcar_asistencia(v_cred);
        perform pg_temp.comprobar('Solo entrada: escanearla otra vez, mucho después, no lo saca',
          v_m.resultado = 'YA_ENTRO' and v_m.asistencia_id = v_asis, v_m.resultado);
        perform pg_temp.comprobar('Solo entrada: sigue adentro',
          (select a.estado = 'dentro' from asistencias_voluntarios a where a.id = v_asis));

        --  Se fue temprano.
        perform pg_temp.esperar_error('Se fue temprano: no a una hora que todavía no llega',
          format('select salida_temprana_voluntario(%s, ''23:59:59'')', v_asis), 'HORA_FUTURA');
        perform pg_temp.esperar_error('Se fue temprano: no antes de su entrada',
          format('select salida_temprana_voluntario(%s, %L::time)', v_asis,
                 ((now() - interval '40 minutes') at time zone 'America/Los_Angeles')::time), 'HORAS_INVALIDAS');
        v_n := salida_temprana_voluntario(v_asis);
        perform pg_temp.comprobar('Se fue temprano: se le pone su salida, con sus minutos',
          v_n = 30 and (select a.estado = 'salio' and not a.salida_automatica from asistencias_voluntarios a where a.id = v_asis),
          v_n::text);
        perform pg_temp.esperar_error('Se fue temprano: a quien ya tiene su salida no',
          format('select salida_temprana_voluntario(%s)', v_asis), 'SIN_ENTRADA_ABIERTA');
        update asistencias_voluntarios set salida_en = now() - interval '10 minutes' where id = v_asis;
        select * into v_m from marcar_asistencia(v_cred);
        perform pg_temp.comprobar('Solo entrada: si ya vino hoy y se fue, escanearla no le abre otra entrada',
          v_m.resultado = 'YA_SALIO'
          and (select count(*) = 1 from asistencias_voluntarios a where a.voluntario_id = v_alma), v_m.resultado);

        --  La salida que se pone sola.
        select r.id into v_beto from registrar_voluntario('Beto Prueba') r;
        select * into v_m from marcar_asistencia(null, v_beto);
        perform pg_temp.comprobar('Por nombre: queda que se anotó por su nombre',
          (select a.origen = 'nombre' from asistencias_voluntarios a where a.id = v_m.asistencia_id));
        --  Su hora de salida: hace unos 10 minutos; entro 10 minutos antes de esa hora.
        v_hora := date_trunc('minute', ((now() - interval '10 minutes') at time zone 'America/Los_Angeles'))::time;
        update asistencias_voluntarios
           set entrada_en = ((v_dia + v_hora) at time zone 'America/Los_Angeles') - interval '10 minutes'
         where id = v_m.asistencia_id;
        perform voluntarios_al_dia();
        perform pg_temp.comprobar('Salida sola: antes de la hora de salida sigue adentro',
          (select a.estado = 'dentro' from asistencias_voluntarios a where a.id = v_m.asistencia_id));
        perform guardar_ajustes_voluntarios('solo_entrada', v_hora);
        v_n := voluntarios_al_dia();
        perform pg_temp.comprobar('Salida sola: pasada la hora de salida, se le pone esa hora',
          v_n >= 1 and (select a.estado = 'salio' and a.salida_automatica
                               and a.salida_en = (v_dia + v_hora) at time zone 'America/Los_Angeles'
                          from asistencias_voluntarios a where a.id = v_m.asistencia_id), v_n::text);
        perform pg_temp.comprobar('Salida sola: la lista de hoy lo dice',
          exists (select 1 from asistencias_del_dia(null) d
                   where d.id = v_m.asistencia_id and d.salida_automatica and d.origen = 'nombre' and d.minutos = 10));
        select * into v_m from marcar_asistencia(null, v_beto);
        perform pg_temp.comprobar('Salida sola: si la escanea al irse, no se le abre otra entrada',
          v_m.resultado = 'YA_SALIO', v_m.resultado);
        perform guardar_ajustes_voluntarios('solo_entrada', '23:59');
      end if;

      --  Dias pasados que se quedaron abiertos.
      select r.id into v_ceci from registrar_voluntario('Ceci Prueba') r;
      select r.id into v_dani from registrar_voluntario('Dani Prueba') r;
      insert into asistencias_voluntarios (voluntario_id, entrada_en)
      values (v_ceci, ((v_dia - 2) + time '14:00') at time zone 'America/Los_Angeles'),
             (v_dani, ((v_dia - 2) + time '23:59:30') at time zone 'America/Los_Angeles');
      perform guardar_ajustes_voluntarios('entrada_salida', '18:30');
      perform pg_temp.comprobar('Entrada y salida: no se pone ninguna salida sola',
        voluntarios_al_dia() = 0
        and (select count(*) = 2 from asistencias_voluntarios a where a.voluntario_id in (v_ceci, v_dani) and a.estado = 'dentro'));
      perform pg_temp.comprobar('Entrada y salida: su credencial dice que se escanea también al irse',
        not (select c.solo_entrada from credencial_voluntario(v_cred) c));
      perform guardar_ajustes_voluntarios('solo_entrada', '18:30');
      perform voluntarios_al_dia();
      perform pg_temp.comprobar('Salida sola: un día pasado se cierra a su hora de salida',
        (select a.estado = 'salio' and a.salida_automatica
                and a.salida_en = ((v_dia - 2) + time '18:30') at time zone 'America/Los_Angeles'
           from asistencias_voluntarios a where a.voluntario_id = v_ceci));
      perform pg_temp.comprobar('Salida sola: quien entró después de la hora de salida queda sin salida',
        (select a.estado = 'sin_salida' from asistencias_voluntarios a where a.voluntario_id = v_dani));
      perform pg_temp.comprobar('Solo entrada: su credencial lo dice',
        (select c.solo_entrada from credencial_voluntario(v_cred) c));
      perform guardar_ajustes_voluntarios('solo_entrada', '23:59');

      --  Pasar lista.
      select r.id into v_eva from registrar_voluntario('Eva Prueba') r;
      select r.id into v_fito from registrar_voluntario('Fito Prueba') r;
      select r.id into v_gina from registrar_voluntario('Gina Prueba') r;
      perform activar_voluntario(v_gina, false);
      perform pg_temp.esperar_error('Pasar lista: sin nadie no',
        'select * from pasar_lista_voluntarios(array[]::uuid[])', 'LISTA_INVALIDA');
      perform pg_temp.esperar_error('Pasar lista: no a una hora que todavía no llega',
        format('select * from pasar_lista_voluntarios(array[%L::uuid], ''23:59:59'')', v_eva), 'HORA_FUTURA');
      if v_ahora >= time '01:00' and v_ahora < time '23:50' then
        v_hora := date_trunc('minute', ((now() - interval '40 minutes') at time zone 'America/Los_Angeles'))::time;
        create temp table pg_temp.lista_52 on commit drop as
          select * from pasar_lista_voluntarios(array[v_eva, v_fito, v_alma, v_gina, gen_random_uuid(), v_eva], v_hora);
        perform pg_temp.comprobar('Pasar lista: uno por cada quien, sin repetir',
          (select count(*) = 5 from pg_temp.lista_52), (select count(*)::text from pg_temp.lista_52));
        perform pg_temp.comprobar('Pasar lista: a los que llegaron se les anota la entrada a esa hora',
          (select count(*) = 2 from pg_temp.lista_52 l
             join asistencias_voluntarios a on a.id = l.asistencia_id
            where l.resultado = 'ENTRADA' and a.origen = 'lista' and a.estado = 'dentro'
              and a.entrada_en = (v_dia + v_hora) at time zone 'America/Los_Angeles'));
        perform pg_temp.comprobar('Pasar lista: quien ya vino y se fue después de esa hora no se repite',
          (select l.resultado = 'YA_VINO' from pg_temp.lista_52 l where l.voluntario_id = v_alma));
        perform pg_temp.comprobar('Pasar lista: al dado de baja no',
          (select l.resultado = 'INACTIVO' from pg_temp.lista_52 l where l.voluntario_id = v_gina));
        perform pg_temp.comprobar('Pasar lista: uno que no existe lo dice',
          exists (select 1 from pg_temp.lista_52 l where l.resultado = 'NO_EXISTE'));
        perform pg_temp.comprobar('Pasar lista: otra vez, ya estaba adentro',
          (select p.resultado = 'YA_ENTRO' from pasar_lista_voluntarios(array[v_eva]) p));
        select * into v_m from marcar_asistencia(null, v_fito);
        perform pg_temp.comprobar('Pasar lista: si después escanea, ya está anotado', v_m.resultado = 'YA_ENTRO', v_m.resultado);
        perform pg_temp.comprobar('Pasar lista: nunca dos entradas abiertas',
          (select count(*) = 1 from asistencias_voluntarios a where a.voluntario_id = v_eva and a.estado = 'dentro'));
      end if;

      --  Anotar un día pasado a varios.
      perform pg_temp.esperar_error('Día pasado: sin motivo no',
        format('select * from anotar_dia_voluntarios(array[%L::uuid], %L::date, ''14:00'', ''18:30'', '' '')', v_eva, v_dia - 5),
        'MOTIVO_REQUERIDO');
      perform pg_temp.esperar_error('Día pasado: la salida antes de la entrada no',
        format('select * from anotar_dia_voluntarios(array[%L::uuid], %L::date, ''18:30'', ''14:00'', ''x'')', v_eva, v_dia - 5),
        'HORAS_INVALIDAS');
      perform pg_temp.esperar_error('Día pasado: no un día que no ha llegado',
        format('select * from anotar_dia_voluntarios(array[%L::uuid], %L::date, ''14:00'', ''18:30'', ''x'')', v_eva, v_dia + 1),
        'HORA_FUTURA');
      perform pg_temp.esperar_error('Día pasado: no de hace más de un año',
        format('select * from anotar_dia_voluntarios(array[%L::uuid], %L::date, ''14:00'', ''18:30'', ''x'')', v_eva, v_dia - 401),
        'RANGO_INVALIDO');
      perform pg_temp.esperar_error('Día pasado: sin nadie no',
        format('select * from anotar_dia_voluntarios(array[]::uuid[], %L::date, ''14:00'', ''18:30'', ''x'')', v_dia - 5),
        'LISTA_INVALIDA');
      create temp table pg_temp.dia_52 on commit drop as
        select * from anotar_dia_voluntarios(array[v_eva, v_gina, gen_random_uuid()], v_dia - 5, '14:00', '18:30', 'No escanearon');
      perform pg_temp.comprobar('Día pasado: se anotan, también quien hoy está de baja',
        (select count(*) = 2 from pg_temp.dia_52 d where d.resultado = 'ANOTADA')
        and exists (select 1 from pg_temp.dia_52 d where d.resultado = 'NO_EXISTE'));
      perform pg_temp.comprobar('Día pasado: suman sus horas, con quién, cuándo y por qué',
        (select h.minutos = 270 and h.dias = 1 from horas_de_voluntarios(v_dia - 7, v_dia - 3) h where h.voluntario_id = v_eva)
        and (select a.origen = 'dia_pasado' and a.corregida_por = v_admin and a.motivo = 'No escanearon'
               from asistencias_voluntarios a
              where a.voluntario_id = v_eva and (a.entrada_en at time zone 'America/Los_Angeles')::date = v_dia - 5));
      perform pg_temp.comprobar('Día pasado: otra vez el mismo día, no se repite',
        (select d.resultado = 'YA_VINO' from anotar_dia_voluntarios(array[v_eva], v_dia - 5, '15:00', '16:00', 'x') d));
      perform pg_temp.comprobar('Lista: cuántos días vino',
        (select l.visitas >= 1 and l.visitas_30 = l.visitas from listar_voluntarios() l where l.id = v_eva));

      --  Quién puede qué.
      update personal set rol = 'voluntario', atiende_voluntarios = true where usuario_id = v_admin;
      perform pg_temp.esperar_ok('Atiende: pasa lista', format('select * from pasar_lista_voluntarios(array[%L::uuid])', v_fito));
      perform pg_temp.esperar_ok('Atiende: pone las salidas que tocan', 'select voluntarios_al_dia()');
      perform pg_temp.esperar_ok('Atiende: ve cómo se anota la asistencia', 'select * from ajustes_voluntarios()');
      perform pg_temp.esperar_error('Atiende: no cambia el modo',
        'select * from guardar_ajustes_voluntarios(''entrada_salida'', ''18:30'')', 'SIN_PERMISO');
      perform pg_temp.esperar_error('Atiende: no anota días pasados',
        format('select * from anotar_dia_voluntarios(array[%L::uuid], %L::date, ''14:00'', ''18:30'', ''x'')', v_fito, v_dia - 6),
        'SIN_PERMISO');
      update personal set atiende_voluntarios = false where usuario_id = v_admin;
      perform pg_temp.esperar_error('Rol voluntario sin "atiende": no pasa lista',
        format('select * from pasar_lista_voluntarios(array[%L::uuid])', v_fito), 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;

      perform pg_temp.comprobar('Sección 52: nada de esto desde el navegador sin cuenta',
        not has_function_privilege('anon', 'pasar_lista_voluntarios(uuid[], time)', 'execute')
        and not has_function_privilege('anon', 'anotar_dia_voluntarios(uuid[], date, time, time, text)', 'execute')
        and not has_function_privilege('anon', 'salida_temprana_voluntario(bigint, time)', 'execute')
        and not has_function_privilege('anon', 'voluntarios_al_dia()', 'execute')
        and not has_function_privilege('anon', 'ajustes_voluntarios()', 'execute')
        and not has_function_privilege('anon', 'guardar_ajustes_voluntarios(text, time)', 'execute')
        and not has_function_privilege('authenticated', 'poner_salidas_automaticas()', 'execute')
        and not has_function_privilege('authenticated', 'modo_voluntarios()', 'execute')
        and not has_function_privilege('authenticated', 'limpiar_texto_voluntario(text, int, text)', 'execute'));
    exception when others then
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      update personal set rol = 'admin', atiende_voluntarios = false where usuario_id = v_admin;
      perform pg_temp.comprobar('Sección 52: las pruebas no terminaron', false, sqlerrm);
    end;

    -- ---------- Roles: voluntario ----------
    update personal set rol = 'voluntario' where usuario_id = v_admin;

    perform pg_temp.esperar_error('Roles: un voluntario no crea fechas',
      pg_temp.crear(v_nueva, '14:00', '18:30', 20, now() + interval '1 day'), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no ve la lista de personas',
      'select * from citas_del_dia(null)', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no ve la ficha de una persona',
      'select * from detalle_de_persona(''CB-PRB2'')', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario sin la palomita no busca personas',
      'select * from buscar_personas(''oscar'')', 'SIN_PERMISO');
    perform pg_temp.esperar_ok('Roles: un voluntario sí ve los días de entrega (solo son fechas)',
      'select * from fechas_de_entrega()');
    perform pg_temp.esperar_error('Roles: un voluntario no da pases permanentes',
      'select * from crear_pase(''CB-PRP1'', null)', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no hace VIP a nadie',
      'select marcar_pase_vip(''CB-PRP1'', true)', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no revoca pases',
      'select revocar_pase(''CB-PRP1'', null)', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no ve la lista de pases',
      'select * from listar_pases()', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no edita los textos',
      'select guardar_aviso(''inicio'', ''Texto'')', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no ve la lista de textos',
      'select * from listar_avisos()', 'SIN_PERMISO');
    perform pg_temp.esperar_ok('Roles: los textos públicos sí los ve cualquiera',
      'select * from avisos_publicos(''inicio'')');
    perform pg_temp.esperar_error('Roles: un voluntario no registra desde el panel',
      pg_temp.panel(v_b_lunes), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no anota "entró sin cita"',
      'select * from registrar_entrada_sin_cita(''Nombre Prueba'')', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no ve quién entró sin cita',
      'select * from entradas_sin_cita_del_dia(null)', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no ve el equipo',
      'select * from listar_personal()', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no ve reportes',
      format('select * from reporte_por_dias(%L::date, %L::date)', v_hoy - 7, v_hoy), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no da accesos',
      'select guardar_personal(''alguien.cb@gmail.com'', ''admin'')', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no pone código de autorización',
      'select definir_mi_codigo_autorizacion(''codigo-voluntario'')', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no autoriza excepciones',
      format('select * from reservar_con_excepcion(%L, %L::uuid, %L)', 'CB-PRB8', v_b_jueves, 'Motivo'), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no cancela citas',
      format('select cancelar_cita_panel(%L, %L::date, %L::time, null)', 'CB-PRB8', v_lunes, '14:00'), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no mueve citas de horario',
      format('select * from mover_cita_panel(%L::uuid, %L::uuid)', v_cita, v_b_lunes), 'SIN_PERMISO');
    --  Una entrega de hoy que hizo OTRA persona del equipo.
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRE4', 'Prueba Entrega Ajena', 'Prueba', 'Entrega Ajena', '+16195550704') returning id into v_persona;
    insert into citas (persona_id, bloque_id, semana, token_qr, estado, usado_en)
    values (v_persona, v_b_hoy, date_trunc('week', v_hoy)::date, 'token-prueba-entrega-ajena', 'entregada', now()) returning id into v_cita;
    insert into escaneos (cita_id, usuario_id, resultado) values (v_cita, gen_random_uuid(), 'VALIDO');
    perform pg_temp.esperar_error('Roles: un voluntario no deshace entregas ajenas sin su palomita',
      'select anular_entrega(''CB-PRE4'', ''Prueba'')', 'FUERA_DE_PLAZO');
    v_texto := pg_temp.valor('select marcar_guia_vista(''voluntario'', 1)');
    perform pg_temp.comprobar('Guía: un voluntario también marca que ya la vio', v_texto = '1', v_texto);

    perform pg_temp.esperar_error('Roles: un voluntario no arma la fila a pie',
      format('select guardar_fila_a_pie(%L::date, ''15:00'')', v_jueves), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: ni crea fechas solo a pie',
      format('select crear_dia_a_pie(%L::date, ''15:00'')', v_lunes + 71), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: ni la quita',
      format('select quitar_fila_a_pie(%L::date)', v_jueves), 'SIN_PERMISO');

    perform pg_temp.esperar_error('Roles: un voluntario no avisa retrasos',
      format('select anunciar_retraso(%L::date, 30)', v_inc_nueva), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no mueve la entrega',
      format('select * from mover_entrega(%L::date, %L::date)', v_inc_nueva, v_inc_nueva + 7), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no cancela la entrega',
      format('select cancelar_entrega(%L::date)', v_inc_nueva), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no ve a quién avisar (teléfonos)',
      format('select * from personas_a_avisar(%L::date)', v_inc), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Roles: un voluntario no marca entregas a mano',
      format('select marcar_entregada_panel(%L, %L::date, %L::time)', 'CB-PRE1', v_marcar, '14:00'), 'SIN_PERMISO');

    -- ---------- Deshacer la propia entrega, el primer minuto (sección 35) ----------
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRE3', 'Prueba Deshacer Propia', 'Prueba', 'Deshacer Propia', '+16195550703') returning id into v_persona;
    select (reservar_cita(v_persona, v_b_hoy)).token_qr into v_token;
    select resultado into v_texto from registrar_entrega(v_token);
    perform pg_temp.comprobar('Deshacer propia: el voluntario escanea y entrega', v_texto = 'VALIDO', v_texto);

    v_texto := pg_temp.valor('select anular_entrega(''CB-PRE3'', ''Era otro teléfono'')');
    perform pg_temp.comprobar('Deshacer propia: en el primer minuto la deshace sin la palomita', v_texto = 'ANULADA', v_texto);
    select c.estado into v_texto from citas c where c.token_qr = v_token;
    perform pg_temp.comprobar('Deshacer propia: el código vuelve a servir', v_texto = 'reservada', v_texto);

    select resultado into v_texto from registrar_entrega(v_token);
    update escaneos set escaneado_en = now() - interval '2 minutes'
     where cita_id = (select id from citas where token_qr = v_token);
    perform pg_temp.esperar_error('Deshacer propia: pasado el minuto ya no, sin la palomita',
      'select anular_entrega(''CB-PRE3'', ''Tarde'')', 'FUERA_DE_PLAZO');
    select c.estado into v_texto from citas c where c.token_qr = v_token;
    perform pg_temp.comprobar('Deshacer propia: fuera de plazo la entrega se queda', v_texto = 'entregada', v_texto);

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRB4', 'Prueba Voluntario', 'Prueba', 'Voluntario', '+16195550003') returning id into v_persona;
    select (reservar_cita(v_persona, v_b_hoy)).token_qr into v_token;
    select resultado into v_texto from registrar_entrega(v_token);
    perform pg_temp.comprobar('Roles: un voluntario sí escanea', v_texto = 'VALIDO', v_texto);

    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-PRB5', 'Prueba Autorizar', 'Prueba', 'Autorizar', '+16195550004') returning id into v_persona;
    select (reservar_cita(v_persona, v_b_ventana)).token_qr into v_token_otro;
    select resultado into v_texto from registrar_entrega_autorizada(v_token_otro, 'codigo-equivocado');
    perform pg_temp.comprobar('Roles: un voluntario no autoriza otro día sin el código del admin',
      v_texto = 'CODIGO_INVALIDO', v_texto);

    -- ---------- Permisos del voluntario ----------
    --  Todo lo de arriba le falló porque las palomitas arrancan apagadas.
    --  Aquí se prenden y se apagan, para ver que de verdad mandan ellas.
    perform pg_temp.esperar_error('Permisos: un voluntario no ve la lista de permisos',
      'select * from listar_permisos()', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Permisos: un voluntario no se prende una palomita',
      'select guardar_permiso(''ver_citas_del_dia'', true)', 'SIN_PERMISO');

    select count(*) into v_numero from mis_permisos() p where p.activo;
    perform pg_temp.comprobar('Permisos: un voluntario empieza sin ninguna', v_numero = 0, v_numero::text);

    --  El administrador le abre dos.
    update personal set rol = 'admin' where usuario_id = v_admin;

    perform pg_temp.esperar_ok('Permisos: el administrador prende una palomita',
      'select guardar_permiso(''ver_citas_del_dia'', true)');
    perform guardar_permiso('dar_pases', true);

    select count(*) into v_numero from mis_permisos() p where p.activo;
    select count(*) into v_numero2 from permisos;
    --  Más "atender_voluntarios", que es por persona y no está en la tabla (sección 49).
    perform pg_temp.comprobar('Permisos: el administrador siempre las tiene todas',
      v_numero = v_numero2 + 1, format('%s de %s', v_numero, v_numero2 + 1));

    update personal set rol = 'voluntario' where usuario_id = v_admin;

    perform pg_temp.esperar_ok('Permisos: con la palomita, el voluntario ya ve las citas del día',
      'select * from citas_del_dia(null)');
    perform pg_temp.esperar_ok('Permisos: con la palomita, el voluntario ya ve los pases',
      'select * from listar_pases()');
    perform pg_temp.esperar_error('Permisos: lo que no se le dio sigue cerrado',
      format('select * from reporte_por_dias(%L::date, %L::date)', v_hoy - 7, v_hoy), 'SIN_PERMISO');

    select count(*) into v_numero from mis_permisos() p where p.activo;
    perform pg_temp.comprobar('Permisos: el voluntario ve exactamente las suyas', v_numero = 2, v_numero::text);

    --  Y ahora lo que de verdad importa: con TODAS prendidas, lo que nunca
    --  se da sigue sin darse. Si un voluntario pudiera entrar a Equipo y
    --  accesos se haría administrador solo, y la lista no serviría de nada.
    update personal set rol = 'admin' where usuario_id = v_admin;
    update permisos set activo = true;
    update personal set rol = 'voluntario' where usuario_id = v_admin;

    perform pg_temp.esperar_error('Permisos: ni con todas, un voluntario ve el equipo',
      'select * from listar_personal()', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Permisos: ni con todas, un voluntario se hace administrador',
      'select guardar_personal(''alguien.cb@gmail.com'', ''admin'')', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Permisos: ni con todas, un voluntario le quita el acceso a alguien',
      'select quitar_acceso_personal(''alguien.cb@gmail.com'')', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Permisos: ni con todas, un voluntario crea fechas',
      pg_temp.crear(v_nueva, '14:00', '18:30', 20, now() + interval '1 day'), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Permisos: ni con todas, un voluntario autoriza una segunda caja',
      format('select * from reservar_con_excepcion(%L, %L::uuid, %L)', 'CB-PRB8', v_b_jueves, 'Motivo'), 'SIN_PERMISO');
    perform pg_temp.esperar_error('Permisos: ni con todas, un voluntario reparte permisos',
      'select guardar_permiso(''ver_reportes'', false)', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Permisos: ni con todas, un voluntario pone código de autorización',
      'select definir_mi_codigo_autorizacion(''codigo-voluntario'')', 'SIN_PERMISO');
    perform pg_temp.esperar_error('Permisos: ni con todas, un voluntario ve el QR de alguien',
      format('select * from qr_de_cita(%L, %L::date, %L::time)', 'CB-PRQ1', v_hoy, '23:58'), 'SIN_PERMISO');

    --  Lo que se abre también se cierra.
    update personal set rol = 'admin' where usuario_id = v_admin;

    perform pg_temp.esperar_error('Permisos: no se inventa una palomita que no existe',
      'select guardar_permiso(''ser_pastor'', true)', 'PERMISO_NO_EXISTE');

    select count(*) into v_numero from listar_permisos();
    perform pg_temp.comprobar('Permisos: la lista del panel trae todas las palomitas',
      v_numero = v_numero2, format('%s de %s', v_numero, v_numero2));

    update permisos set activo = false;
    update personal set rol = 'voluntario' where usuario_id = v_admin;

    perform pg_temp.esperar_error('Permisos: al apagarla, la pantalla se vuelve a cerrar',
      'select * from citas_del_dia(null)', 'SIN_PERMISO');

    -- ---------- Dos filas: carro y a pie ----------
    update personal set rol = 'admin' where usuario_id = v_admin;
    select u.email into v_email from auth.users u where u.id = v_admin;

    --  La fila a pie va por turnos (sección 38). Se arma sobre hoy: escanear
    --  solo sirve el mismo día. Si hoy ya hay una fila a pie de verdad, no se
    --  toca y estas pruebas se omiten.
    if exists (select 1 from bloques b where b.fecha = v_hoy and b.fila = 'a_pie') then
      perform pg_temp.comprobar('Fila a pie: OMITIDAS porque hoy hay una fila a pie de verdad', true, 'omitidas');
    else
      --  Sin armar (sin hora de apertura), la fila a pie está cerrada.
      insert into bloques (fecha, hora, capacidad, fila) values (v_hoy, '23:58', 3, 'a_pie')
      returning id into v_b_pie;
      perform pg_temp.comprobar('Filas: a la misma hora caben un horario de carro y uno a pie', v_b_pie is not null);

      perform pg_temp.esperar_error('Fila a pie: un solo horario a pie por día',
        format('insert into bloques (fecha, hora, capacidad, fila) values (%L::date, ''23:57'', 3, ''a_pie'')', v_hoy),
        'una_fila_a_pie_por_dia');
      perform pg_temp.esperar_error('Filas: una fila que no existe, no',
        format('insert into bloques (fecha, hora, capacidad, fila) values (%L::date, ''23:57'', 3, ''bici'')', v_hoy),
        'bloques_fila_valida');

      select count(*) into v_numero from consultar_disponibilidad(v_hoy, v_hoy, 'a_pie') d where d.bloque_id = v_b_pie;
      perform pg_temp.comprobar('Fila a pie: sin hora de apertura no sale al público', v_numero = 0, v_numero::text);
      select count(*) into v_numero from consultar_disponibilidad(v_hoy, v_hoy) d where d.bloque_id = v_b_hoy;
      perform pg_temp.comprobar('Filas: los de carro siguen saliendo igual', v_numero = 1, v_numero::text);
      perform pg_temp.esperar_error('Fila a pie: sin hora de apertura nadie saca turno',
        pg_temp.registro(v_b_pie), 'A_PIE_CERRADO');
      perform pg_temp.esperar_error('Fila a pie: tampoco desde el panel',
        pg_temp.panel(v_b_pie), 'A_PIE_CERRADO');

      --  Armar la fila del día.
      perform pg_temp.esperar_error('Fila a pie: no en una fecha pasada',
        format('select guardar_fila_a_pie(%L::date, ''15:00'')', v_hoy - 1), 'FECHA_PASADA');
      perform pg_temp.esperar_error('Fila a pie: solo en un día de entrega',
        format('select guardar_fila_a_pie(%L::date, ''15:00'')', v_lunes + 1), 'DIA_NO_EXISTE');
      perform pg_temp.esperar_error('Fila a pie: no en un día cerrado',
        format('select guardar_fila_a_pie(%L::date, ''15:00'')', v_cerrada), 'DIA_CERRADO');
      perform pg_temp.esperar_error('Fila a pie: sin hora de inicio, no',
        format('select guardar_fila_a_pie(%L::date, null)', v_hoy), 'HORARIO_INVALIDO');
      perform pg_temp.esperar_error('Fila a pie: cupo de cero, no',
        format('select guardar_fila_a_pie(%L::date, ''23:58'', 0)', v_hoy), 'CAPACIDAD_INVALIDA');
      perform pg_temp.esperar_error('Fila a pie: el registro no abre después de empezar a entregar',
        format('select guardar_fila_a_pie(%L::date, ''23:58'', 3, %L::timestamp)', v_hoy, v_hoy + time '23:59'),
        'APERTURA_DESPUES_DE_INICIO');

      v_texto := pg_temp.valor(format('select guardar_fila_a_pie(%L::date, ''23:58'', 3)', v_hoy));
      perform pg_temp.comprobar('Fila a pie: se arma sobre el horario a pie del día', v_texto = v_b_pie::text, v_texto);
      select (d.a_pie_abre_en at time zone 'America/Los_Angeles') = v_hoy + time '22:58' into v_si
        from dias_entrega d where d.fecha = v_hoy;
      perform pg_temp.comprobar('Fila a pie: si no se dice, el registro abre una hora antes de empezar', v_si);

      --  Todavía no abre.
      update dias_entrega set a_pie_abre_en = now() + interval '1 hour' where fecha = v_hoy;
      select count(*) into v_numero from consultar_disponibilidad(v_hoy, v_hoy, 'a_pie') d
       where d.bloque_id = v_b_pie and not d.abierto and d.abre_en is not null and d.abre_anticipado_en is null;
      perform pg_temp.comprobar('Fila a pie: antes de abrir sale al público con su hora de apertura', v_numero = 1, v_numero::text);
      select d.codigo_anticipado into v_texto2 from dias_entrega d where d.fecha = v_hoy;
      perform pg_temp.esperar_error('Fila a pie: antes de abrir nadie saca turno',
        pg_temp.registro(v_b_pie, p_nombre => 'Ana', p_apellidos => 'Temprano', p_telefono => '+16195552201'), 'AUN_NO_ABRE');
      perform pg_temp.esperar_error('Fila a pie: ni con el código de suscriptores (el turno es por llegada)',
        pg_temp.registro(v_b_pie, v_texto2, p_nombre => 'Ana', p_apellidos => 'Temprano', p_telefono => '+16195552201'), 'AUN_NO_ABRE');

      v_texto := pg_temp.valor(format('select r.codigo_corto from (%s) r',
        pg_temp.panel(v_b_pie, p_nombre => 'Pedro', p_apellidos => 'Turno Uno', p_telefono => '+526641112201')));
      perform pg_temp.comprobar('Fila a pie: el equipo sí registra antes de que abra', v_texto like 'CB-%', v_texto);

      --  Abre.
      update dias_entrega set a_pie_abre_en = now() - interval '1 minute' where fecha = v_hoy;
      select count(*) into v_numero from consultar_disponibilidad(v_hoy, v_hoy, 'a_pie') d where d.bloque_id = v_b_pie and d.abierto;
      perform pg_temp.comprobar('Fila a pie: ya abierta, sale al público', v_numero = 1, v_numero::text);
      select count(*) into v_numero from consultar_disponibilidad(v_hoy, v_hoy) d where d.bloque_id = v_b_pie;
      perform pg_temp.comprobar('Filas: y no se revuelve con los de carro', v_numero = 0, v_numero::text);

      v_token_pie := pg_temp.valor(format('select r.token_qr from (%s) r',
        pg_temp.registro(v_b_pie, p_nombre => 'Ana', p_apellidos => 'Turno Dos', p_telefono => '+16195552202',
                         p_email => 'ana.turno@gmail.com')));
      select c.turno into v_numero from citas c where c.token_qr = v_token_pie;
      perform pg_temp.comprobar('Fila a pie: cada quien recibe el turno que sigue', v_numero = 2, coalesce(v_numero::text, v_token_pie));
      select c.turno, c.fila into v_numero, v_texto from consultar_cita(v_token_pie) c;
      perform pg_temp.comprobar('Fila a pie: su página dice su turno y su fila', v_numero = 2 and v_texto = 'a_pie',
        format('%s %s', v_numero, v_texto));

      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values ('CB-PRF1', 'Prueba A Pie', 'Prueba', 'A Pie', '+16195550301') returning id into v_persona;
      select (reservar_cita(v_persona, v_b_pie)).token_qr into v_texto2;
      select c.turno into v_numero from citas c where c.token_qr = v_texto2;
      perform pg_temp.comprobar('Fila a pie: el tercero, turno 3', v_numero = 3, v_numero::text);

      perform pg_temp.esperar_error('Fila a pie: con el cupo del día lleno, ya no hay turnos',
        pg_temp.registro(v_b_pie, p_nombre => 'Beto', p_apellidos => 'Sin Lugar', p_telefono => '+16195552204',
                         p_email => 'beto.turno@gmail.com'),
        'BLOQUE_LLENO');

      perform guardar_fila_a_pie(v_hoy, '23:58', null, (now() - interval '1 minute') at time zone 'America/Los_Angeles');
      select b.capacidad = cupo_sin_limite() into v_si from bloques b where b.id = v_b_pie;
      perform pg_temp.comprobar('Fila a pie: "sin límite" guarda el cupo sin límite', v_si);

      --  Una cita por semana entre las dos filas.
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values ('CB-PRF2', 'Prueba Carro Mover', 'Prueba', 'Carro Mover', '+16195550302') returning id into v_persona;
      select (reservar_cita(v_persona, v_b_hoy)).id into v_cita;
      perform pg_temp.esperar_error('Filas: una cita de carro no se mueve a un horario a pie',
        format('select * from mover_cita_panel(%L::uuid, %L::uuid)', v_cita, v_b_pie), 'OTRA_FILA');
      perform pg_temp.esperar_error('Fila a pie: quien ya tiene su cita de carro esta semana no saca turno a pie',
        format('select reservar_cita(%L::uuid, %L::uuid)', v_persona, v_b_pie), 'YA_TIENE_CITA_ESTA_SEMANA');

      --  Su lugar es su turno: no se cambia a otro día.
      insert into bloques (fecha, hora, capacidad, fila) values (v_lunes, '15:00', 5, 'a_pie') returning id into v_b_pie2;
      select c.id into v_cita from citas c where c.token_qr = v_token_pie;
      perform pg_temp.esperar_error('Fila a pie: un turno no se cambia a otro día',
        format('select * from mover_cita_panel(%L::uuid, %L::uuid)', v_cita, v_b_pie2), 'A_PIE_SIN_CAMBIO');

      --  Si una cita pasa a otra fila a pie (mover la entrega de un día), allá
      --  toma el turno que sigue, desde cero.
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values ('CB-PRF5', 'Prueba Turno Movido', 'Prueba', 'Turno Movido', '+16195550305') returning id into v_persona;
      select (reservar_cita(v_persona, v_b_pie)).id into v_cita;
      update citas set turno_saltado_en = now() where id = v_cita;
      update citas set bloque_id = v_b_pie2, semana = date_trunc('week', v_lunes)::date where id = v_cita;
      select c.turno::text || ' ' || (c.turno_saltado_en is null)::text into v_texto from citas c where c.id = v_cita;
      perform pg_temp.comprobar('Fila a pie: al pasar a otra fila a pie toma el turno que sigue allá', v_texto = '1 true', v_texto);

      --  Lo que ve la persona. Antes de empezar a entregar no va ningún
      --  turno (sección 57): salía "va el 1" y al del 1 le sonaba.
      select * into v_fila from turno_de_cita(v_token_pie);
      perform pg_temp.comprobar('Empezar a entregar: antes de empezar no va ningún turno, pero sabe cuántos tiene antes',
        v_fila.turno = 2 and v_fila.actual is null and v_fila.antes = 1 and not v_fila.empezada,
        format('turno %s, va %s, antes %s, empezada %s', v_fila.turno, v_fila.actual, v_fila.antes, v_fila.empezada));
      perform pg_temp.comprobar('Empezar a entregar: la fila en vivo tampoco dice que va el 1',
        (select f.actual is null and not f.empezada and f.en_espera = 3 from fila_a_pie_en_vivo() f));
      perform pg_temp.comprobar('Empezar a entregar: la voluntaria sí ve a quién llamar primero, y que no ha empezado',
        (fila_de_turnos(v_hoy)->'actual'->>'turno')::int = 1 and not (fila_de_turnos(v_hoy)->>'empezada')::boolean);
      perform pg_temp.comprobar('Empezar a entregar: la voluntaria toca el botón', empezar_fila_a_pie());
      select * into v_fila from turno_de_cita(v_token_pie);
      perform pg_temp.comprobar('Fila a pie: la persona ve qué turno va y cuántos tiene antes',
        v_fila.turno = 2 and v_fila.actual = 1 and v_fila.antes = 1 and v_fila.en_espera = 3 and not v_fila.saltado
        and v_fila.empezada,
        format('turno %s, va %s, antes %s, esperando %s', v_fila.turno, v_fila.actual, v_fila.antes, v_fila.en_espera));
      perform pg_temp.comprobar('Empezar a entregar: la voluntaria ve a qué hora empezó, y que fue con el botón',
        (fila_de_turnos(v_hoy)->>'empezada')::boolean and fila_de_turnos(v_hoy)->>'empezo_en' ~ '^\d\d:\d\d:\d\d$'
        and (fila_de_turnos(v_hoy)->>'empezada_a_mano')::boolean,
        fila_de_turnos(v_hoy)->>'empezo_en');
      perform pg_temp.comprobar('Empezar a entregar: se deshace si se tocó antes de tiempo', not empezar_fila_a_pie(false));
      perform pg_temp.comprobar('Empezar a entregar: deshecho, otra vez no va nadie',
        (select t.actual is null and not t.empezada from turno_de_cita(v_token_pie) t));
      perform empezar_fila_a_pie();
      select count(*) into v_numero from turno_de_cita('no-existe');
      perform pg_temp.comprobar('Fila a pie: un código que no existe no dice nada', v_numero = 0, v_numero::text);
      select count(*) into v_numero from turno_de_cita((select c.token_qr from citas c join personas p on p.id = c.persona_id
                                                          where p.codigo_corto = 'CB-PRF2' and c.bloque_id = v_b_hoy));
      perform pg_temp.comprobar('Fila a pie: una cita de carro no tiene turno', v_numero = 0, v_numero::text);

      --  Lo que ve la voluntaria.
      v_json := fila_de_turnos(v_hoy);
      perform pg_temp.comprobar('Fila a pie: la voluntaria ve el turno que va, con nombre y código',
        (v_json->'actual'->>'turno')::int = 1 and v_json->'actual'->>'nombre' = 'Pedro Turno Uno'
        and v_json->'actual'->>'codigo_corto' like 'CB-%',
        v_json->>'actual');
      perform pg_temp.comprobar('Fila a pie: y los que siguen, en orden',
        jsonb_array_length(v_json->'siguientes') = 2
        and (v_json->'siguientes'->0->>'turno')::int = 2 and (v_json->'siguientes'->1->>'turno')::int = 3,
        v_json->>'siguientes');
      perform pg_temp.comprobar('Fila a pie: con las cuentas del día',
        (v_json->>'en_espera')::int = 3 and (v_json->>'atendidos')::int = 0 and (v_json->>'total')::int = 3
        and (v_json->>'sin_limite')::boolean,
        format('esperando %s, atendidos %s, total %s', v_json->>'en_espera', v_json->>'atendidos', v_json->>'total'));
      perform pg_temp.comprobar('Fila a pie: un día sin fila a pie no trae nada', fila_de_turnos(v_jueves) is null);

      --  "No se presentó".
      perform saltar_turno(1);
      select * into v_fila from turno_de_cita(v_token_pie);
      perform pg_temp.comprobar('Fila a pie: "no se presentó" pasa al siguiente', v_fila.actual = 2 and v_fila.antes = 0,
        format('va %s, antes %s', v_fila.actual, v_fila.antes));
      v_json := fila_de_turnos(v_hoy);
      perform pg_temp.comprobar('Fila a pie: quien no se presentó queda aparte',
        jsonb_array_length(v_json->'saltados') = 1 and (v_json->>'en_espera')::int = 2, v_json->>'saltados');
      perform pg_temp.esperar_error('Fila a pie: no se salta un turno que no existe',
        'select saltar_turno(999)', 'TURNO_NO_EXISTE');
      perform saltar_turno(1, false);
      select * into v_fila from turno_de_cita(v_token_pie);
      perform pg_temp.comprobar('Fila a pie: y se le puede regresar a la fila', v_fila.actual = 1, v_fila.actual::text);
      perform saltar_turno(1);
      select * into v_fila from turno_de_cita((select c.token_qr from citas c where c.bloque_id = v_b_pie and c.turno = 1));
      perform pg_temp.comprobar('Fila a pie: la persona ve que ya la llamaron', v_fila.saltado);

      --  En qué fila escanea cada quien.
      perform pg_temp.esperar_error('Filas: una fila que no existe no se le asigna a nadie',
        format('select guardar_fila_personal(%L, ''bici'')', v_email), 'FILA_INVALIDA');
      perform pg_temp.esperar_error('Filas: a alguien que no es del equipo, no',
        'select guardar_fila_personal(''nadie.cb@gmail.com'', ''carro'')', 'PERSONAL_NO_EXISTE');
      perform pg_temp.esperar_ok('Filas: el administrador asigna la fila',
        format('select guardar_fila_personal(%L, ''carro'')', v_email));
      perform pg_temp.comprobar('Filas: el administrador escanea en las dos, diga lo que diga', mi_fila() = 'ambas', mi_fila());
      perform pg_temp.esperar_error('Fila a pie: una fila que no existe no se elige',
        'select elegir_fila(''bici'')', 'FILA_INVALIDA');
      perform pg_temp.comprobar('Fila a pie: sin elegir, no hay fila de hoy', mi_fila_de_hoy() is null, mi_fila_de_hoy());

      update personal set rol = 'voluntario' where usuario_id = v_admin;

      perform pg_temp.comprobar('Filas: el voluntario ve su fila', mi_fila() = 'carro', mi_fila());
      perform pg_temp.esperar_error('Filas: un voluntario no se cambia de fila solo',
        format('select guardar_fila_personal(%L, ''ambas'')', v_email), 'SIN_PERMISO');

      select resultado into v_texto from registrar_entrega(v_token_pie);
      perform pg_temp.comprobar('Filas: el de la fila de carros no entrega un código a pie', v_texto = 'OTRA_FILA', v_texto);
      select c.estado into v_texto from citas c where c.token_qr = v_token_pie;
      perform pg_temp.comprobar('Filas: y el código no se quema', v_texto = 'reservada', v_texto);
      select resultado into v_texto from registrar_entrega_por_codigo('CB-PRF1');
      perform pg_temp.comprobar('Filas: tampoco por código corto', v_texto = 'OTRA_FILA', v_texto);
      perform pg_temp.esperar_error('Fila a pie: quien está en carros no ve la lista de turnos',
        format('select fila_de_turnos(%L::date)', v_hoy), 'OTRA_FILA');
      perform pg_temp.esperar_error('Fila a pie: ni salta turnos',
        'select saltar_turno(2)', 'OTRA_FILA');

      perform elegir_fila('a_pie');
      perform pg_temp.comprobar('Fila a pie: cada quien elige en qué fila está hoy', mi_fila_de_hoy() = 'a_pie', mi_fila_de_hoy());
      perform pg_temp.esperar_error('Fila a pie: el voluntario ve solo la fila de hoy',
        format('select fila_de_turnos(%L::date)', v_hoy + 1), 'SOLO_HOY');
      v_json := fila_de_turnos(null);
      perform pg_temp.comprobar('Fila a pie: ya en a pie, ve la lista de turnos', (v_json->'actual'->>'turno')::int = 2, v_json->>'actual');

      select resultado into v_texto from registrar_entrega(v_texto2);
      perform pg_temp.comprobar('Fila a pie: la fila elegida hoy manda sobre la asignada', v_texto = 'VALIDO', v_texto);
      perform pg_temp.comprobar('Fila a pie: un turno adelantado sí pasa (el aviso lo da la pantalla)',
        (select c.estado from citas c where c.token_qr = v_texto2) = 'entregada');
      select resultado into v_texto from registrar_entrega(v_texto2);
      perform pg_temp.comprobar('Filas: y una sola vez, como siempre', v_texto = 'YA_USADO', v_texto);
      select resultado into v_texto from registrar_entrega((select c.token_qr from citas c where c.bloque_id = v_b_pie and c.turno = 1));
      perform pg_temp.comprobar('Fila a pie: quien no se presentó y llega después, recibe igual (sección 44)',
        v_texto = 'VALIDO', v_texto);
      select resultado into v_texto from registrar_entrega((select c.token_qr from citas c join personas p on p.id = c.persona_id
                                                              where p.codigo_corto = 'CB-PRF2' and c.bloque_id = v_b_hoy));
      perform pg_temp.comprobar('Fila a pie: estando en a pie, un código de carro se manda a su fila', v_texto = 'OTRA_FILA', v_texto);

      v_json := fila_de_turnos(null);
      perform pg_temp.comprobar('Fila a pie: la lista cuenta cada entrega',
        (v_json->>'atendidos')::int = 2 and (v_json->'actual'->>'turno')::int = 2 and jsonb_typeof(v_json->'ultimo') = 'object',
        format('atendidos %s, va %s', v_json->>'atendidos', v_json->'actual'->>'turno'));

      perform elegir_fila('carro');
      select resultado into v_texto from registrar_entrega(v_token_pie);
      perform pg_temp.comprobar('Fila a pie: al cambiarse a carros, ya no entrega a pie', v_texto = 'OTRA_FILA', v_texto);
      perform elegir_fila('a_pie');
      select resultado into v_texto from registrar_entrega(v_token_pie);
      perform pg_temp.comprobar('Fila a pie: y al regresar, sí', v_texto = 'VALIDO', v_texto);
      select * into v_fila from turno_de_cita(v_token_pie);
      perform pg_temp.comprobar('Fila a pie: la persona ve que ya recibió', v_fila.estado = 'entregada', v_fila.estado);

      --  Se escaneó a la persona equivocada: quien escaneó lo deshace en el
      --  primer minuto. Regresa a la fila con su mismo turno y su QR vuelve a servir.
      select p.codigo_corto into v_codigo2 from citas c join personas p on p.id = c.persona_id where c.token_qr = v_token_pie;
      v_texto := pg_temp.valor(format('select anular_entrega(%L, %L)', v_codigo2, 'Prueba: se escaneó a la persona equivocada'));
      perform pg_temp.comprobar('Fila a pie: quien escaneó deshace su propia entrega a pie', v_texto = 'ANULADA', v_texto);
      select * into v_fila from turno_de_cita(v_token_pie);
      perform pg_temp.comprobar('Fila a pie: al deshacerla, la persona regresa a la fila con su mismo turno',
        v_fila.estado = 'reservada' and v_fila.turno = 2 and v_fila.actual = 2,
        format('%s, turno %s, va %s', v_fila.estado, v_fila.turno, v_fila.actual));
      v_json := fila_de_turnos(null);
      perform pg_temp.comprobar('Fila a pie: y la voluntaria la ve otra vez como el turno que va',
        (v_json->'actual'->>'turno')::int = 2 and (v_json->>'atendidos')::int = 2, v_json->>'actual');
      select resultado into v_texto from registrar_entrega(v_token_pie);
      perform pg_temp.comprobar('Fila a pie: y su QR vuelve a servir', v_texto = 'VALIDO', v_texto);

      -- ---------- Turno a pie sin datos: el QR general (sección 42) ----------
      --  El público no tiene sesión.
      perform set_config('request.jwt.claim.sub', '', true);

      select * into v_fila from sacar_turno_a_pie('tel-anonimo-1');
      perform pg_temp.comprobar('Turno sin datos: sin sesión y sin dar nada, saca su turno',
        v_fila.resultado = 'NUEVO' and v_fila.turno > 0 and v_fila.codigo like 'CB-%' and v_fila.token_qr is not null,
        v_fila.resultado);
      perform pg_temp.comprobar('Código de 5 números (sección 45): los nuevos van de CB-10000 a CB-99999',
        v_fila.codigo ~ '^CB-[1-9][0-9]{4}$', v_fila.codigo);
      v_numero := v_fila.turno;
      v_token := v_fila.token_qr;
      select p.anonima::text || '|' || p.nombre || '|' || coalesce(p.telefono, 'sin teléfono') into v_texto
        from citas c join personas p on p.id = c.persona_id where c.token_qr = v_token;
      perform pg_temp.comprobar('Turno sin datos: no guarda nombre ni teléfono; se llama como su turno',
        v_texto = format('true|Turno %s|sin teléfono', v_numero), v_texto);

      select * into v_fila from sacar_turno_a_pie('tel-anonimo-1');
      perform pg_temp.comprobar('Turno sin datos: el mismo teléfono recibe el mismo turno, no otro',
        v_fila.resultado = 'YA_TENIA' and v_fila.token_qr = v_token and v_fila.turno = v_numero, v_fila.resultado);
      select * into v_fila from sacar_turno_a_pie('tel-anonimo-2');
      perform pg_temp.comprobar('Turno sin datos: otro teléfono, el turno que sigue',
        v_fila.resultado = 'NUEVO' and v_fila.turno = v_numero + 1, format('%s %s', v_fila.resultado, v_fila.turno));
      perform pg_temp.esperar_error('Turno sin datos: sin identificador del teléfono no da turno',
        'select * from sacar_turno_a_pie(''  '')', 'DISPOSITIVO_INVALIDO');

      update dias_entrega set a_pie_abre_en = now() + interval '1 hour' where fecha = v_hoy;
      select * into v_fila from sacar_turno_a_pie('tel-temprano');
      perform pg_temp.comprobar('Turno sin datos: antes de la hora dice a qué hora abre',
        v_fila.resultado = 'AUN_NO_ABRE' and v_fila.abre_en is not null and v_fila.token_qr is null, v_fila.resultado);
      update dias_entrega set a_pie_abre_en = now() - interval '1 minute' where fecha = v_hoy;

      --  Cambio de carro a pie, desde el mismo teléfono.
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values ('CB-PTA1', 'Prueba Se Cambia', 'Prueba', 'Se Cambia', '+16195550311') returning id into v_persona;
      select (reservar_cita(v_persona, v_b_hoy)).id into v_cita;
      update citas set dispositivo_id = 'tel-con-carro' where id = v_cita;
      select * into v_fila from sacar_turno_a_pie('tel-con-carro');
      perform pg_temp.comprobar('Cambio a pie: con cita de carro hoy, primero se le pregunta',
        v_fila.resultado = 'TIENE_CITA_EN_CARRO' and v_fila.citas_carro = 1 and v_fila.hora_carro is not null
        and v_fila.token_qr is null, v_fila.resultado);
      perform pg_temp.comprobar('Cambio a pie: preguntar no le cancela nada',
        (select c.estado from citas c where c.id = v_cita) = 'reservada');
      select * into v_fila from sacar_turno_a_pie('tel-con-carro', true);
      perform pg_temp.comprobar('Cambio a pie: al aceptar, recibe su turno', v_fila.resultado = 'NUEVO', v_fila.resultado);
      select c.estado || '|' || c.se_cambio_a_pie::text into v_texto from citas c where c.id = v_cita;
      perform pg_temp.comprobar('Cambio a pie: y su cita de carro se cancela (no hay doble despensa)',
        v_texto = 'cancelada|true', v_texto);
      select * into v_fila from sacar_turno_a_pie('tel-con-carro');
      perform pg_temp.comprobar('Cambio a pie: ya no se le vuelve a preguntar', v_fila.resultado = 'YA_TENIA', v_fila.resultado);

      --  El dueño del carro se cambia a pie: su carro sale de la fila.
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values ('CB-PTA3', 'Prueba Dueño Carro', 'Prueba', 'Dueño Carro', '+16195550313') returning id into v_persona;
      select (reservar_cita(v_persona, v_b_hoy)).id into v_cita;
      update citas set dispositivo_id = 'tel-dueno' where id = v_cita;
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values ('CB-PTA4', 'Prueba Acompaña Mismo Tel', 'Prueba', 'Acompaña Mismo', '+16195550314') returning id into v_persona;
      select (reservar_cita(v_persona, v_b_hoy, v_cita)).id into v_texto2;
      update citas set dispositivo_id = 'tel-dueno' where id = v_texto2::uuid;
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values ('CB-PTA5', 'Prueba Acompaña Su Tel', 'Prueba', 'Acompaña Su Tel', '+16195550315') returning id into v_persona;
      select (reservar_cita(v_persona, v_b_hoy, v_cita)).id into v_texto2;
      update citas set dispositivo_id = 'tel-acompana' where id = v_texto2::uuid;
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values ('CB-PTA6', 'Prueba Acompaña Se Queda', 'Prueba', 'Acompaña Queda', '+16195550316') returning id into v_persona;
      select (reservar_cita(v_persona, v_b_hoy, v_cita)).id into v_texto2;
      update citas set dispositivo_id = 'tel-acompana-solo' where id = v_texto2::uuid;

      --  Un acompañante se cambia solo: no afecta al dueño ni a los demás.
      perform set_config('request.jwt.claim.sub', '', true);
      select * into v_fila from sacar_turno_a_pie('tel-acompana-solo');
      perform pg_temp.comprobar('Cambio a pie: al acompañante se le pregunta como a cualquiera (sin acompañantes que cancelar)',
        v_fila.resultado = 'TIENE_CITA_EN_CARRO' and v_fila.acompanantes = 0, format('%s %s', v_fila.resultado, v_fila.acompanantes));
      select * into v_fila from sacar_turno_a_pie('tel-acompana-solo', true);
      perform pg_temp.comprobar('Cambio a pie: el acompañante que se cambia solo recibe su turno', v_fila.resultado = 'NUEVO', v_fila.resultado);
      select string_agg(p.codigo_corto || '=' || c.estado, ',' order by p.codigo_corto) into v_texto
        from citas c join personas p on p.id = c.persona_id
       where p.codigo_corto in ('CB-PTA3', 'CB-PTA4', 'CB-PTA5', 'CB-PTA6') and c.bloque_id = v_b_hoy;
      perform pg_temp.comprobar('Cambio a pie: y el dueño y los otros acompañantes siguen en carro',
        v_texto = 'CB-PTA3=reservada,CB-PTA4=reservada,CB-PTA5=reservada,CB-PTA6=cancelada', v_texto);

      --  Ahora el dueño: se le avisa cuántos acompañantes se le cancelan.
      select * into v_fila from sacar_turno_a_pie('tel-dueno');
      perform pg_temp.comprobar('Cambio a pie: al dueño se le avisa cuántos acompañantes se cancelan también',
        v_fila.resultado = 'TIENE_CITA_EN_CARRO' and v_fila.acompanantes = 2 and v_fila.citas_carro = 2,
        format('%s, %s acompañantes, %s citas en este teléfono', v_fila.resultado, v_fila.acompanantes, v_fila.citas_carro));
      select * into v_fila from sacar_turno_a_pie('tel-dueno', true);
      perform pg_temp.comprobar('Cambio a pie: el dueño recibe un solo turno, el suyo', v_fila.resultado = 'NUEVO', v_fila.resultado);
      select string_agg(p.codigo_corto || '=' || c.estado, ',' order by p.codigo_corto) into v_texto
        from citas c join personas p on p.id = c.persona_id
       where p.codigo_corto in ('CB-PTA3', 'CB-PTA4', 'CB-PTA5') and c.bloque_id = v_b_hoy;
      perform pg_temp.comprobar('Cambio a pie: el carro completo sale de la fila (también el acompañante con su propio teléfono)',
        v_texto = 'CB-PTA3=cancelada,CB-PTA4=cancelada,CB-PTA5=cancelada', v_texto);
      select * into v_fila from sacar_turno_a_pie('tel-acompana');
      perform pg_temp.comprobar('Cambio a pie: el acompañante con su teléfono saca su turno sin que le pregunten',
        v_fila.resultado = 'NUEVO', v_fila.resultado);
      perform set_config('request.jwt.claim.sub', v_admin::text, true);

      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values ('CB-PTA2', 'Prueba Ya Recibio', 'Prueba', 'Ya Recibio', '+16195550312') returning id into v_persona;
      select (reservar_cita(v_persona, v_b_hoy)).id into v_cita;
      update citas set dispositivo_id = 'tel-ya-recibio', estado = 'entregada', usado_en = now() where id = v_cita;
      select * into v_fila from sacar_turno_a_pie('tel-ya-recibio', true);
      perform pg_temp.comprobar('Cambio a pie: quien ya recibió en carro no saca turno a pie',
        v_fila.resultado = 'YA_RECIBIO_EN_CARRO' and v_fila.token_qr is null, v_fila.resultado);

      --  Cambio a pie con su código CB (sección 46): abre la página en otro
      --  navegador (el de la cámara) y el teléfono no reconoce su cita.
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values ('CB-PTA7', 'Prueba Con Su Código', 'Prueba', 'Con Su Código', '+16195550317') returning id into v_persona;
      select (reservar_cita(v_persona, v_b_hoy)).id into v_cita;
      update citas set dispositivo_id = 'tel-donde-hizo-su-cita' where id = v_cita;
      perform set_config('request.jwt.claim.sub', '', true);
      select * into v_fila from sacar_turno_a_pie('tel-otro-navegador', false, null, ' cb-pta7 ');
      perform pg_temp.comprobar('Cambio con código: con su código CB, desde otro navegador, se le pregunta',
        v_fila.resultado = 'TIENE_CITA_EN_CARRO' and v_fila.citas_carro = 1 and v_fila.token_qr is null,
        format('%s %s', v_fila.resultado, v_fila.citas_carro));
      perform pg_temp.comprobar('Cambio con código: preguntar no le cancela nada',
        (select c.estado from citas c where c.id = v_cita) = 'reservada');
      select * into v_fila from sacar_turno_a_pie('tel-otro-navegador', true, null, 'CB-PTA7');
      perform pg_temp.comprobar('Cambio con código: al aceptar, recibe su turno', v_fila.resultado = 'NUEVO', v_fila.resultado);
      select c.estado || '|' || c.se_cambio_a_pie::text into v_texto from citas c where c.id = v_cita;
      perform pg_temp.comprobar('Cambio con código: su cita de carro se cancela y se cuenta como cambio a pie',
        v_texto = 'cancelada|true', v_texto);
      select * into v_fila from sacar_turno_a_pie('tel-codigo-carro-malo', false, null, 'CB-99999');
      perform pg_temp.comprobar('Cambio con código: un código sin cita de carro hoy lo dice, y cuenta como intento',
        v_fila.resultado = 'CODIGO_CARRO_NO_EXISTE' and v_fila.token_qr is null
        and (select count(*) from intentos_turno it where it.dispositivo = 'tel-codigo-carro-malo') = 1,
        v_fila.resultado);
      select * into v_fila from sacar_turno_a_pie('tel-codigo-carro-ya', false, null, 'CB-PTA2');
      perform pg_temp.comprobar('Cambio con código: si esa cita ya recibió en carro, no hay turno a pie',
        v_fila.resultado = 'YA_RECIBIO_EN_CARRO' and v_fila.token_qr is null, v_fila.resultado);
      for i in 1 .. 5 loop
        select * into v_fila from sacar_turno_a_pie('tel-adivina', false, null, format('CB-%s', 90000 + i));
      end loop;
      select * into v_fila from sacar_turno_a_pie('tel-adivina', false, null, 'CB-PTA7');
      perform pg_temp.comprobar('Cambio con código: 5 códigos mal frenan ese teléfono (no se adivinan probando)',
        v_fila.resultado = 'DEMASIADOS_INTENTOS', v_fila.resultado);
      perform set_config('request.jwt.claim.sub', v_admin::text, true);

      perform set_config('request.jwt.claim.sub', v_admin::text, true);

      --  "No se presentó": la fila avanza, pero desde el 9 de octubre el
      --  turno NO se pierde (sección 44).
      perform saltar_turno(v_numero);
      select * into v_fila from turno_de_cita(v_token);
      perform pg_temp.comprobar('No se presentó: la persona ve que ya la llamaron', v_fila.saltado);
      update citas set turno_saltado_en = now() - interval '30 minutes' where token_qr = v_token;
      perform pg_temp.esperar_ok('No se presentó: se le regresa a la fila cuando sea (media hora después)',
        format('select saltar_turno(%s, false)', v_numero));
      perform saltar_turno(v_numero);
      select resultado into v_texto from registrar_entrega(v_token);
      perform pg_temp.comprobar('No se presentó y llegó después: su QR entrega igual', v_texto = 'VALIDO', v_texto);

      select * into v_fila from sacar_turno_a_pie('tel-anonimo-2');
      v_numero := v_fila.turno;
      v_token := v_fila.token_qr;
      perform saltar_turno(v_numero);
      perform set_config('request.jwt.claim.sub', '', true);
      select * into v_fila from sacar_turno_a_pie('tel-anonimo-2');
      perform pg_temp.comprobar('No se presentó: si vuelve a escanear, le sale su mismo turno (no uno nuevo hasta atrás)',
        v_fila.resultado = 'YA_TENIA' and v_fila.turno = v_numero and v_fila.token_qr = v_token,
        format('%s %s', v_fila.resultado, v_fila.turno));
      perform set_config('request.jwt.claim.sub', v_admin::text, true);

      --  Sin QR, por número de turno (sección 44): perdió su página pero sabe su número.
      select * into v_fila from entregar_turno(v_numero);
      perform pg_temp.comprobar('Sin QR: la voluntaria entrega por número de turno',
        v_fila.resultado = 'VALIDO' and v_fila.turno = v_numero, v_fila.resultado);
      select * into v_fila from entregar_turno(v_numero);
      perform pg_temp.comprobar('Sin QR: y una sola vez, como con el QR', v_fila.resultado = 'YA_USADO', v_fila.resultado);
      select resultado into v_texto from registrar_entrega(v_token);
      perform pg_temp.comprobar('Sin QR: ya entregado así, su QR no da otra caja', v_texto = 'YA_USADO', v_texto);
      select * into v_fila from entregar_turno(99999);
      perform pg_temp.comprobar('Sin QR: un turno que hoy no existe lo dice', v_fila.resultado = 'TURNO_NO_EXISTE', v_fila.resultado);

      -- ---------- Turnos anulados y todo desde el escáner (sección 46) ----------
      --  El jueves 15 de octubre el turno 1 llegó a las 3:40 PM.
      perform pg_temp.esperar_error('Anular: un turno que ya recibió no se anula',
        format('select anular_turno(%s)', v_numero), 'TURNO_NO_EXISTE');
      perform set_config('request.jwt.claim.sub', '', true);
      select * into v_fila from sacar_turno_a_pie('tel-llega-tarde');
      v_numero := v_fila.turno;
      v_token := v_fila.token_qr;
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform saltar_turno(v_numero);
      update citas set turno_saltado_en = now() - interval '40 minutes' where token_qr = v_token;
      select * into v_fila from consultar_cita(v_token);
      perform pg_temp.comprobar('Llega tarde: el escáner sabe a qué hora lo llamaron, y que no está anulado',
        v_fila.saltado_en is not null and not v_fila.anulado, coalesce(v_fila.saltado_en::text, 'sin hora'));
      select * into v_fila from turnos_a_pie_de_hoy() t where t.turno = v_numero;
      perform pg_temp.comprobar('Lista a pie: el escáner tiene el turno con su código, sus horas y su estado',
        v_fila.codigo_corto like 'CB-%' and v_fila.sacado_en is not null and v_fila.saltado_en is not null
        and v_fila.estado = 'reservada' and v_fila.anulado_en is null, coalesce(v_fila.estado, 'no salió'));
      perform pg_temp.comprobar('Ver QR: el detalle del turno trae su QR', qr_de_turno(v_numero) = v_token);

      perform pg_temp.comprobar('Anular: la voluntaria anula el turno de quien llegó tarde', anular_turno(v_numero) = v_numero);
      select c.estado || '|' || (c.turno_anulado_por = v_admin)::text || '|' || (c.turno_anulado_en is not null)::text
        into v_texto from citas c where c.token_qr = v_token;
      perform pg_temp.comprobar('Anular: queda anulado, con quién lo anuló y a qué hora', v_texto = 'cancelada|true|true', v_texto);
      select resultado into v_texto from registrar_entrega(v_token);
      perform pg_temp.comprobar('Anular: su QR ya no entrega', v_texto = 'CANCELADA', v_texto);
      select * into v_fila from entregar_turno(v_numero);
      perform pg_temp.comprobar('Anular: por número dice que se anuló', v_fila.resultado = 'TURNO_ANULADO', v_fila.resultado);
      perform pg_temp.comprobar('Anular: el escáner lo sabe al leer su QR',
        (select c.anulado from consultar_cita(v_token) c));
      perform pg_temp.esperar_error('Anular: uno ya anulado no se anula otra vez',
        format('select anular_turno(%s)', v_numero), 'TURNO_NO_EXISTE');
      perform pg_temp.esperar_error('Anular: de uno anulado ya no se ve el QR',
        format('select qr_de_turno(%s)', v_numero), 'TURNO_NO_EXISTE');
      perform pg_temp.esperar_error('Anular: un turno que hoy no existe', 'select anular_turno(99999)', 'TURNO_NO_EXISTE');
      select count(*) into v_numero2 from turnos_a_pie_de_hoy() t where t.turno = v_numero and t.anulado_en is not null;
      perform pg_temp.comprobar('Lista a pie: los anulados salen, marcados', v_numero2 = 1, v_numero2::text);
      select count(*) into v_numero2 from turnos_a_pie_de_hoy() t where t.estado = 'cancelada' and t.cancelado_en is null;
      perform pg_temp.comprobar('Lista a pie: todo turno cancelado trae a qué hora se canceló (sección 59)', v_numero2 = 0, v_numero2::text);

      perform set_config('request.jwt.claim.sub', '', true);
      select * into v_fila from turno_de_cita(v_token);
      perform pg_temp.comprobar('Anular: la persona ve en su teléfono que se anuló', v_fila.anulado,
        coalesce(v_fila.anulado::text, 'sin turno'));
      select * into v_fila from sacar_turno_a_pie('tel-llega-tarde');
      perform pg_temp.comprobar('Anular: con su turno anulado saca uno nuevo, al final de la fila',
        v_fila.resultado = 'NUEVO' and v_fila.turno > v_numero, format('%s %s', v_fila.resultado, v_fila.turno));
      v_numero2 := v_fila.turno;
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform pg_temp.esperar_ok('Anular: también el turno nuevo se puede anular',
        format('select anular_turno(%s)', coalesce(v_numero2, -1)));
      perform set_config('request.jwt.claim.sub', '', true);
      select * into v_fila from sacar_turno_a_pie('tel-llega-tarde');
      perform pg_temp.comprobar('Anular: si también el nuevo se anula, ese día ya no saca otro',
        v_fila.resultado = 'TURNOS_ANULADOS' and v_fila.token_qr is null, v_fila.resultado);
      perform set_config('request.jwt.claim.sub', v_admin::text, true);

      update personal set rol = 'admin' where usuario_id = v_admin;
      select r.turnos_anulados into v_numero2 from reporte_por_dias(v_hoy, v_hoy, 'a_pie') r;
      perform pg_temp.comprobar('Reportes: se cuentan los turnos anulados del día (los dos de arriba)', v_numero2 = 2,
        coalesce(v_numero2::text, 'sin fila'));
      select r.turnos_anulados into v_numero2 from reporte_por_dias(v_hoy, v_hoy, 'carro') r;
      perform pg_temp.comprobar('Reportes: en la fila de carros no hay turnos anulados', coalesce(v_numero2, 0) = 0,
        coalesce(v_numero2::text, 'sin fila'));
      update personal set rol = 'voluntario' where usuario_id = v_admin;

      -- ---------- Turno repetido (sección 53) ----------
      --  Alguien sacó dos turnos (dos ventanas): se cancela el que sobra.
      declare
        v_uno  int;
        v_dos  int;
        v_tok1 text;
        v_tok2 text;
        v_r    record;
      begin
        perform set_config('request.jwt.claim.sub', '', true);
        select * into v_r from sacar_turno_a_pie('tel-repetido-1');
        v_uno := v_r.turno;
        v_tok1 := v_r.token_qr;
        select * into v_r from sacar_turno_a_pie('tel-repetido-2');
        v_dos := v_r.turno;
        v_tok2 := v_r.token_qr;
        perform set_config('request.jwt.claim.sub', v_admin::text, true);

        perform pg_temp.esperar_error('Turno repetido: no se queda con el mismo que se cancela',
          format('select cancelar_turno_repetido(%s, %s)', v_dos, v_dos), 'MISMO_TURNO');
        perform pg_temp.esperar_error('Turno repetido: el que conserva tiene que existir hoy',
          format('select cancelar_turno_repetido(%s, 99999)', v_dos), 'TURNO_QUE_QUEDA_NO_EXISTE');
        perform pg_temp.comprobar('Turno repetido: la voluntaria cancela el que sobra',
          cancelar_turno_repetido(v_dos, v_uno) = v_dos);
        select c.estado || '|' || (c.turno_repetido_por = v_admin)::text || '|' || c.turno_se_queda::text
               || '|' || (c.turno_anulado_en is null)::text || '|' || (c.cancelada_por = v_admin)::text
          into v_texto from citas c where c.token_qr = v_tok2;
        perform pg_temp.comprobar('Turno repetido: queda cancelado, con quién, cuándo y con cuál se queda (no es "anulado")',
          v_texto = format('cancelada|true|%s|true|true', v_uno), v_texto);
        select resultado into v_texto from registrar_entrega(v_tok2);
        perform pg_temp.comprobar('Turno repetido: su QR ya no entrega', v_texto = 'CANCELADA', v_texto);
        perform pg_temp.esperar_error('Turno repetido: no se cancela dos veces',
          format('select cancelar_turno_repetido(%s)', v_dos), 'TURNO_NO_EXISTE');
        perform pg_temp.comprobar('Turno repetido: la lista del escáner lo enseña, marcado',
          exists (select 1 from turnos_a_pie_de_hoy() t
                   where t.turno = v_dos and t.repetido_en is not null and t.se_queda = v_uno and t.anulado_en is null));
        perform pg_temp.comprobar('Turno repetido: no cuenta en la fila en vivo',
          (select f.en_espera from fila_a_pie_en_vivo() f)
            = (select count(*)::int from turnos_a_pie_de_hoy() t where t.estado in ('reservada', 'llego') and t.saltado_en is null));

        perform set_config('request.jwt.claim.sub', '', true);
        select * into v_r from turno_de_cita(v_tok2);
        perform pg_temp.comprobar('Turno repetido: su página le dice que ya tenía otro, y cuál',
          v_r.repetido and v_r.se_queda = v_uno and not v_r.anulado, format('%s %s', v_r.repetido, v_r.se_queda));
        select * into v_r from sacar_turno_a_pie('tel-repetido-2');
        perform pg_temp.comprobar('Turno repetido: desde ese teléfono ya no saca otro hoy',
          v_r.resultado = 'TURNO_REPETIDO' and v_r.token_qr is null, v_r.resultado);
        select * into v_r from sacar_turno_a_pie('tel-repetido-1');
        perform pg_temp.comprobar('Turno repetido: el que conserva sigue igual',
          v_r.resultado = 'YA_TENIA' and v_r.turno = v_uno and v_r.token_qr = v_tok1, v_r.resultado);
        perform set_config('request.jwt.claim.sub', v_admin::text, true);

        --  (En dos pasos: lo que se acaba de cambiar no se ve en la misma instrucción.)
        perform pg_temp.comprobar('Turno repetido: si se canceló el equivocado, se regresa', deshacer_turno_repetido(v_dos) = v_dos);
        perform pg_temp.comprobar('Turno repetido: regresa esperando, sin rastro de la cancelación',
          (select c.estado = 'reservada' and c.turno_repetido_en is null and c.cancelada_en is null
             from citas c where c.token_qr = v_tok2));
        perform pg_temp.esperar_error('Turno repetido: regresar uno que no está cancelado no',
          format('select deshacer_turno_repetido(%s)', v_dos), 'TURNO_NO_EXISTE');
        perform pg_temp.esperar_error('Turno repetido: uno anulado por llegar tarde no se regresa así',
          format('select deshacer_turno_repetido(%s)', v_numero), 'TURNO_NO_EXISTE');
        perform pg_temp.comprobar('Turno repetido: sin decir con cuál se queda también se cancela', cancelar_turno_repetido(v_dos) = v_dos);
        perform pg_temp.comprobar('Turno repetido: y el motivo lo dice',
          (select c.motivo_cancelacion = 'Turno repetido' and c.turno_se_queda is null from citas c where c.token_qr = v_tok2));
        perform pg_temp.comprobar('Turno repetido: nada de esto desde el navegador sin cuenta',
          not has_function_privilege('anon', 'cancelar_turno_repetido(int, int)', 'execute')
          and not has_function_privilege('anon', 'deshacer_turno_repetido(int)', 'execute'));
      exception when others then
        perform set_config('request.jwt.claim.sub', v_admin::text, true);
        perform pg_temp.comprobar('Turno repetido: las pruebas no terminaron', false, sqlerrm);
      end;

      perform elegir_fila('carro');
      perform pg_temp.esperar_error('Anular: quien escanea en carros no anula turnos a pie', 'select anular_turno(1)', 'OTRA_FILA');
      perform pg_temp.esperar_error('Lista a pie: quien escanea en carros no la ve', 'select * from turnos_a_pie_de_hoy()', 'OTRA_FILA');
      perform pg_temp.esperar_error('Ver QR: quien escanea en carros no lo ve', 'select qr_de_turno(1)', 'OTRA_FILA');
      perform pg_temp.esperar_error('Turno repetido: quien escanea en carros no lo cancela',
        'select cancelar_turno_repetido(1)', 'OTRA_FILA');
      perform elegir_fila('a_pie');
      perform pg_temp.comprobar('Anular: desde el navegador sin cuenta no se anula, ni se ve la lista, ni el QR',
        not has_function_privilege('anon', 'anular_turno(int)', 'execute')
        and not has_function_privilege('anon', 'turnos_a_pie_de_hoy()', 'execute')
        and not has_function_privilege('anon', 'qr_de_turno(int)', 'execute'));

      --  Quien no tiene teléfono: la voluntaria de a pie le da turno.
      select * into v_fila from dar_turno_sin_telefono();
      perform pg_temp.comprobar('Sin teléfono: la voluntaria le da turno con su código',
        v_fila.turno > 0 and v_fila.codigo like 'CB-%', format('%s %s', v_fila.turno, v_fila.codigo));
      perform pg_temp.comprobar('Sin teléfono: queda quién lo dio, y sin teléfono',
        (select c.registrado_por = v_admin and c.dispositivo_id is null from citas c where c.token_qr = v_fila.token_qr));
      v_codigo3 := v_fila.codigo;
      perform elegir_fila('carro');
      perform pg_temp.esperar_error('Sin teléfono: quien está en carros no da turnos a pie',
        'select * from dar_turno_sin_telefono()', 'OTRA_FILA');
      perform elegir_fila('a_pie');

      perform pg_temp.comprobar('Turno sin datos: el público puede sacar turno, pero no darlo ni crearlo a mano',
        has_function_privilege('anon', 'sacar_turno_a_pie(text, boolean, text, text)', 'execute')
        and not has_function_privilege('anon', 'dar_turno_sin_telefono(text)', 'execute')
        and not has_function_privilege('anon', 'crear_turno_anonimo(uuid, text, uuid)', 'execute')
        and not has_function_privilege('authenticated', 'crear_turno_anonimo(uuid, text, uuid)', 'execute'));

      -- ---------- El código del día y la lista del escáner (sección 43) ----------
      perform pg_temp.esperar_error('Código del día: un voluntario no lo prende',
        format('select codigo_turno_a_pie(%L::date, true)', v_hoy), 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;
      v_codigo := codigo_turno_a_pie(v_hoy, true);
      perform pg_temp.comprobar('Código del día: al prenderlo se crean 4 números', v_codigo ~ '^[0-9]{4}$', v_codigo);
      perform pg_temp.comprobar('Código del día: prenderlo otra vez no lo cambia', codigo_turno_a_pie(v_hoy, true) = v_codigo);
      perform pg_temp.comprobar('Código del día: se puede leer sin cambiarlo', codigo_turno_a_pie(v_hoy) = v_codigo);
      perform pg_temp.comprobar('Código del día: la voluntaria lo ve en su fila', fila_de_turnos(null)->>'codigo_dia' = v_codigo);
      update personal set rol = 'voluntario' where usuario_id = v_admin;

      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.comprobar('Código del día: la página sabe que se pide (sin decir cuál)',
        (select f.pide_codigo and f.abierta and not f.cerrada from fila_a_pie_hoy() f));
      select * into v_fila from sacar_turno_a_pie('tel-codigo-1');
      perform pg_temp.comprobar('Código del día: sin código no da turno', v_fila.resultado = 'FALTA_CODIGO' and v_fila.token_qr is null, v_fila.resultado);
      for i in 1 .. 5 loop
        select * into v_fila from sacar_turno_a_pie('tel-codigo-1', false, case when v_codigo = '0000' then '1111' else '0000' end);
      end loop;
      perform pg_temp.comprobar('Código del día: con el código mal no da turno', v_fila.resultado = 'CODIGO_INCORRECTO', v_fila.resultado);
      select * into v_fila from sacar_turno_a_pie('tel-codigo-1', false, v_codigo);
      perform pg_temp.comprobar('Código del día: 5 intentos mal frenan ese teléfono 5 minutos, aunque ya traiga el bueno',
        v_fila.resultado = 'DEMASIADOS_INTENTOS' and v_fila.espera between 1 and 300, format('%s %s', v_fila.resultado, v_fila.espera));
      select * into v_fila from sacar_turno_a_pie('tel-codigo-2', false, ' ' || v_codigo || ' ');
      perform pg_temp.comprobar('Código del día: con el código bueno, otro teléfono saca su turno', v_fila.resultado = 'NUEVO', v_fila.resultado);
      select * into v_fila from sacar_turno_a_pie('tel-codigo-2');
      perform pg_temp.comprobar('Código del día: quien ya tiene turno no lo vuelve a necesitar', v_fila.resultado = 'YA_TENIA', v_fila.resultado);
      update intentos_turno set creado_en = now() - interval '6 minutes' where dispositivo = 'tel-codigo-1';
      select * into v_fila from sacar_turno_a_pie('tel-codigo-1', false, v_codigo);
      perform pg_temp.comprobar('Código del día: pasados los 5 minutos ya puede', v_fila.resultado = 'NUEVO', v_fila.resultado);
      --  Hasta cierta hora (sección 47).
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform pg_temp.esperar_error('Código hasta cierta hora: un voluntario no la cambia',
        format('select codigo_turno_a_pie_hasta(%L::date, true, %L::time)', v_hoy, '13:00'), 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;
      perform pg_temp.comprobar('Código hasta cierta hora: al prenderlo se pide todo el día', codigo_turno_a_pie_hasta(v_hoy) is null);
      perform pg_temp.comprobar('Código hasta cierta hora: se guarda la hora',
        codigo_turno_a_pie_hasta(v_hoy, true, '23:59:59') = '23:59:59'::time
        and codigo_turno_a_pie_hasta(v_hoy) = '23:59:59'::time);
      perform pg_temp.comprobar('Código hasta cierta hora: antes de la hora, la voluntaria lo ve y sabe hasta cuándo',
        fila_de_turnos(null)->>'codigo_dia' = v_codigo and fila_de_turnos(null)->>'codigo_hasta' = '23:59:59',
        fila_de_turnos(null)->>'codigo_hasta');
      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.comprobar('Código hasta cierta hora: antes de la hora, la página lo pide y sabe hasta cuándo',
        (select f.pide_codigo and f.codigo_hasta = v_hoy + '23:59:59'::time from fila_a_pie_hoy() f));
      select * into v_fila from sacar_turno_a_pie('tel-codigo-hora');
      perform pg_temp.comprobar('Código hasta cierta hora: antes de la hora, sin código no da turno',
        v_fila.resultado = 'FALTA_CODIGO', v_fila.resultado);

      --  Ya pasó la hora: a las 00:00 siempre ya pasó.
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform codigo_turno_a_pie_hasta(v_hoy, true, '00:00');
      perform pg_temp.comprobar('Código hasta cierta hora: pasada la hora, la voluntaria ve que ya no se pide',
        fila_de_turnos(null)->>'codigo_dia' is null and fila_de_turnos(null)->>'codigo_hasta' = '00:00:00');
      perform pg_temp.comprobar('Código hasta cierta hora: el administrador sigue viendo el código', codigo_turno_a_pie(v_hoy) = v_codigo);
      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.comprobar('Código hasta cierta hora: pasada la hora, la página ya no lo pide',
        (select not f.pide_codigo and f.codigo_hasta is null and f.abierta from fila_a_pie_hoy() f));
      select * into v_fila from sacar_turno_a_pie('tel-codigo-hora', false, case when v_codigo = '0000' then '1111' else '0000' end);
      perform pg_temp.comprobar('Código hasta cierta hora: pasada la hora, da turno aunque escriba otro código',
        v_fila.resultado = 'NUEVO', v_fila.resultado);
      perform pg_temp.comprobar('Código hasta cierta hora: pasada la hora, un código mal no cuenta para el freno',
        not exists (select 1 from intentos_turno i where i.dispositivo = 'tel-codigo-hora'));

      --  Otra vez todo el día.
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform pg_temp.comprobar('Código hasta cierta hora: se regresa a todo el día', codigo_turno_a_pie_hasta(v_hoy, true, null) is null);
      perform pg_temp.comprobar('Código hasta cierta hora: todo el día, la voluntaria lo vuelve a ver',
        fila_de_turnos(null)->>'codigo_dia' = v_codigo and fila_de_turnos(null)->'codigo_hasta' = 'null'::jsonb);
      perform pg_temp.esperar_error('Código hasta cierta hora: sin fila a pie ese día no se puede',
        format('select codigo_turno_a_pie_hasta(%L::date, true, %L::time)', v_pasada, '13:00'), 'FILA_A_PIE_NO_EXISTE');
      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.comprobar('Código hasta cierta hora: la página lo vuelve a pedir',
        (select f.pide_codigo and f.codigo_hasta is null from fila_a_pie_hoy() f));
      select * into v_fila from sacar_turno_a_pie('tel-codigo-hora-2');
      perform pg_temp.comprobar('Código hasta cierta hora: todo el día, sin código no da turno',
        v_fila.resultado = 'FALTA_CODIGO', v_fila.resultado);
      perform set_config('request.jwt.claim.sub', v_admin::text, true);

      select * into v_fila from dar_turno_sin_telefono('  María   chamarra roja ');
      perform pg_temp.comprobar('Sin teléfono: no le pide el código del día, y guarda su seña',
        v_fila.turno > 0 and v_fila.nombre = format('Turno %s · María chamarra roja', v_fila.turno), v_fila.nombre);

      update personal set rol = 'admin' where usuario_id = v_admin;
      perform pg_temp.comprobar('Código del día: al apagarlo ya no se pide', codigo_turno_a_pie(v_hoy, false) is null);
      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform set_config('request.jwt.claim.sub', '', true);
      select * into v_fila from sacar_turno_a_pie('tel-codigo-3');
      perform pg_temp.comprobar('Código del día: apagado, se saca turno sin código', v_fila.resultado = 'NUEVO', v_fila.resultado);
      v_token := v_fila.token_qr;

      --  Cerrar los turnos NO termina la fila: quien ya tiene turno lo conserva.
      update bloques set cerrado = true where id = v_b_pie;
      perform pg_temp.comprobar('Turnos cerrados: quien ya tiene turno sigue esperando (no le dice que terminó)',
        not (select t.cerrada from turno_de_cita(v_token) t));
      perform pg_temp.comprobar('Turnos cerrados: la página ya no da turnos, pero la fila no ha terminado',
        (select f.cerrada and not f.terminada from fila_a_pie_hoy() f));
      update bloques set cerrado = false where id = v_b_pie;
      perform pg_temp.comprobar('Fila abierta: no dice que terminó', not (select t.cerrada from turno_de_cita(v_token) t));

      --  Terminar la fila: quien todavía espera lo ve.
      perform pg_temp.esperar_error('Terminar la fila: sin sesión no se puede', 'select terminar_fila_a_pie()', 'SIN_SESION');
      perform pg_temp.esperar_error('Empezar a entregar: sin sesión no se puede', 'select empezar_fila_a_pie()', 'SIN_SESION');
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform elegir_fila('a_pie');
      perform pg_temp.comprobar('Terminar la fila: la voluntaria de la fila a pie la termina', terminar_fila_a_pie());
      perform pg_temp.comprobar('Terminar la fila: su panel lo sabe', (fila_de_turnos(null)->>'terminada')::boolean);
      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.comprobar('Fila terminada: quien todavía espera ve que la fila de hoy ya terminó',
        (select t.cerrada from turno_de_cita(v_token) t));
      perform pg_temp.comprobar('Fila terminada: la página del turno lo sabe',
        (select f.cerrada and f.terminada from fila_a_pie_hoy() f));
      select * into v_fila from sacar_turno_a_pie('tel-codigo-4');
      perform pg_temp.comprobar('Fila terminada: ya no se saca turno', v_fila.resultado = 'CERRADA', v_fila.resultado);
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform pg_temp.comprobar('Terminar la fila: se deshace si se tocó por error', not terminar_fila_a_pie(false));
      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.comprobar('Fila reabierta: ya no dice que terminó, y vuelve a dar turnos',
        not (select t.cerrada from turno_de_cita(v_token) t)
        and (select not f.cerrada and not f.terminada from fila_a_pie_hoy() f));
      perform set_config('request.jwt.claim.sub', v_admin::text, true);

      --  El panel de la voluntaria no enseña los códigos de los turnos sin datos.
      v_json := fila_de_turnos(null);
      select count(*) filter (where x->>'nombre' like 'Turno %'),
             count(*) filter (where x->>'nombre' like 'Turno %' and x->>'codigo_corto' is not null)
        into v_numero, i
        from (select v_json->'actual' as x
              union all select jsonb_array_elements(v_json->'siguientes')
              union all select jsonb_array_elements(v_json->'saltados')) s
       where x is not null and jsonb_typeof(x) = 'object';
      perform pg_temp.comprobar('Panel de turnos: los turnos sin datos salen sin su código',
        v_numero > 0 and i = 0, format('%s turnos sin datos, %s con código', v_numero, i));

      --  La fila en vivo (sección 51): los mismos números que ve la voluntaria.
      perform pg_temp.comprobar('Fila en vivo: el turno que va, los que esperan, los que recibieron y el total',
        (select f.actual is not distinct from (v_json->'actual'->>'turno')::int
            and f.ultimo is not distinct from (v_json->'ultimo'->>'turno')::int
            and f.en_espera = (v_json->>'en_espera')::int
            and f.atendidos = (v_json->>'atendidos')::int
            and f.total = (v_json->>'total')::int
           from fila_a_pie_en_vivo() f),
        (select format('va %s, último %s, esperan %s, recibieron %s, total %s', f.actual, f.ultimo, f.en_espera, f.atendidos, f.total)
           from fila_a_pie_en_vivo() f));
      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.comprobar('Fila en vivo: se ve sin cuenta',
        exists (select 1 from fila_a_pie_en_vivo() f where f.total > 0));
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform pg_temp.comprobar('Fila en vivo: el navegador sin cuenta la puede pedir',
        has_function_privilege('anon', 'fila_a_pie_en_vivo()', 'execute'));

      --  La lista del escáner de carros.
      perform pg_temp.esperar_error('Lista del escáner: en la fila a pie no se ve la gente de carros',
        'select * from lista_para_escaneo()', 'OTRA_FILA');
      perform elegir_fila('carro');
      perform pg_temp.esperar_error('Sin QR: quien escanea en carros no entrega turnos a pie',
        'select * from entregar_turno(1)', 'OTRA_FILA');
      perform pg_temp.esperar_error('Terminar la fila: quien escanea en carros no la termina',
        'select terminar_fila_a_pie()', 'OTRA_FILA');
      perform pg_temp.esperar_error('Empezar a entregar: quien escanea en carros no la empieza',
        'select empezar_fila_a_pie()', 'OTRA_FILA');
      select count(*) into v_numero from lista_para_escaneo() l where l.fecha <> v_hoy;
      perform pg_temp.comprobar('Lista del escáner: solo la gente de hoy', v_numero = 0, v_numero::text);
      select count(*) into v_numero from lista_para_escaneo() l where l.estado = 'cancelada';
      perform pg_temp.comprobar('Lista del escáner: sin las canceladas', v_numero = 0, v_numero::text);
      select count(*) into v_numero from lista_para_escaneo() l
        join personas p on p.codigo_corto = l.codigo_corto where p.anonima;
      perform pg_temp.comprobar('Lista del escáner: sin los turnos a pie', v_numero = 0, v_numero::text);
      select count(*) into v_numero from lista_para_escaneo() l
       where l.codigo_corto in (select p.codigo_corto from citas c join personas p on p.id = c.persona_id
                                 where c.bloque_id = v_b_hoy and c.estado <> 'cancelada');
      perform pg_temp.comprobar('Lista del escáner: trae a la gente de carros de hoy',
        v_numero = (select count(*) from citas c where c.bloque_id = v_b_hoy and c.estado <> 'cancelada'), v_numero::text);
      perform elegir_fila('a_pie');
      perform pg_temp.comprobar('Lista del escáner: nadie sin sesión la ve, y la fila a pie de hoy sí es pública',
        not has_function_privilege('anon', 'lista_para_escaneo()', 'execute')
        and has_function_privilege('anon', 'fila_a_pie_hoy()', 'execute')
        and not has_function_privilege('anon', 'codigo_turno_a_pie(date, boolean, boolean)', 'execute')
        and not has_function_privilege('anon', 'codigo_turno_a_pie_hasta(date, boolean, time)', 'execute')
        and not has_function_privilege('anon', 'codigo_del_dia_vigente(date)', 'execute')
        and not has_function_privilege('authenticated', 'codigo_del_dia_vigente(date)', 'execute')
        and not has_function_privilege('anon', 'terminar_fila_a_pie(boolean)', 'execute')
        and not has_function_privilege('anon', 'entregar_turno(integer)', 'execute'));

      --  Buscar en el escáner no enseña los códigos de los turnos sin datos.
      declare
        --  El turno sin datos de 'tel-codigo-3' (su token es v_token).
        v_anon  text := (select p.codigo_corto from citas c join personas p on p.id = c.persona_id where c.token_qr = v_token);
        v_cerca text;
      begin
        --  Otro primer número, del mismo largo (4 o 5).
        v_cerca := 'CB-' || ((substr(v_anon, 4, 1)::int % 9) + 1)::text || substr(v_anon, 5);
        select count(*) into v_numero from buscar_para_escaneo('turno') b
          join personas p on p.codigo_corto = b.codigo_corto where p.anonima;
        perform pg_temp.comprobar('Búsqueda: escribir "turno" no enseña los códigos de los turnos sin datos', v_numero = 0, v_numero::text);
        select count(*) into v_numero from buscar_para_escaneo(substr(right(v_anon, 4), 1, 3)) b where b.codigo_corto = v_anon;
        perform pg_temp.comprobar('Búsqueda: un turno sin datos no sale con un pedazo de su código', v_numero = 0, v_numero::text);
        select count(*) into v_numero from buscar_para_escaneo(v_cerca) b where b.codigo_corto = v_anon;
        perform pg_temp.comprobar('Búsqueda: un turno sin datos no sale como "código parecido"', v_numero = 0, v_numero::text);
        select count(*) into v_numero from buscar_para_escaneo(lower(replace(v_anon, '-', ' '))) b where b.codigo_corto = v_anon;
        perform pg_temp.comprobar('Búsqueda: con su código exacto sí sale', v_numero = 1, v_numero::text);
        select count(*) into v_numero from buscar_para_escaneo(v_anon) b
         where b.codigo_corto = v_anon and b.fila = 'a_pie' and b.turno is not null;
        perform pg_temp.comprobar('Búsqueda: dice que es un turno a pie, y su número (sección 44)', v_numero = 1, v_numero::text);
      end;

      --  Un código de 5 números con un número mal escrito sugiere el parecido (sección 45).
      declare
        v_cinco text;
        v_mal   text;
      begin
        for i in 10000 .. 99998 loop
          v_cinco := 'CB-' || i::text;
          v_mal := 'CB-' || (i + 1)::text;
          exit when right(v_cinco, 1) <> '9'
                and not exists (select 1 from personas p where p.codigo_corto in (v_cinco, v_mal));
        end loop;
        insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
        values (v_cinco, 'Prueba Cinco Números', 'Prueba', 'Cinco Números', '+16195550451') returning id into v_persona;
        perform reservar_cita(v_persona, v_b_hoy);
        select count(*) into v_numero from buscar_para_escaneo(right(v_cinco, 5)) b where b.codigo_corto = v_cinco and not b.parecido;
        perform pg_temp.comprobar('Código de 5 números: con los 5 números se encuentra', v_numero = 1, v_numero::text);
        select count(*) into v_numero from buscar_para_escaneo(v_mal) b where b.codigo_corto = v_cinco and b.parecido;
        perform pg_temp.comprobar('Código de 5 números: un número mal escrito sugiere el parecido', v_numero = 1, v_numero::text);
      end;

      --  "Entró sin cita" se anota en la fila en que está hoy.
      update permisos set activo = true where clave = 'anotar_sin_cita';

      select s.codigo into v_codigo from registrar_entrada_sin_cita('Prueba Fila Pie') s;
      select s.fila into v_texto from entradas_sin_cita s where s.codigo = v_codigo and s.fecha = v_hoy;
      perform pg_temp.comprobar('Filas: el de a pie anota "sin cita" en su fila', v_texto = 'a_pie', v_texto);
      perform pg_temp.esperar_error('Filas: y no en la fila de otros',
        'select * from registrar_entrada_sin_cita(''Otra Persona'', ''carro'')', 'OTRA_FILA');

      update permisos set activo = false where clave = 'anotar_sin_cita';

      update personal set fila_hoy_fecha = current_date - 1 where usuario_id = v_admin;
      perform pg_temp.comprobar('Fila a pie: lo que eligió ayer ya no cuenta hoy', mi_fila_de_hoy() is null, mi_fila_de_hoy());
      perform pg_temp.comprobar('Fila a pie: y vuelve a la fila que le asignaron',
        puede_escanear_fila('carro') and not puede_escanear_fila('a_pie'));

      --  Las cuentas: cada fila por su lado, y juntas es la suma.
      update personal set rol = 'admin', fila = 'ambas', fila_hoy = null, fila_hoy_fecha = null where usuario_id = v_admin;

      select r.ya_recibieron into v_numero from resumen_del_dia(v_hoy, 'a_pie') r;
      perform pg_temp.comprobar('Filas: el resumen a pie cuenta solo las cajas a pie (también el que no se presentó y llegó después, y el entregado sin QR)', v_numero = 5, v_numero::text);
      select r.sin_cita into v_numero from resumen_del_dia(v_hoy, 'a_pie') r;
      perform pg_temp.comprobar('Filas: y solo los "sin cita" a pie', v_numero = 1, v_numero::text);

      select (select r.ya_recibieron + r.sin_cita + r.con_pase from resumen_del_dia(v_hoy) r)
           = (select r.ya_recibieron + r.sin_cita + r.con_pase from resumen_del_dia(v_hoy, 'carro') r)
           + (select r.ya_recibieron + r.sin_cita + r.con_pase from resumen_del_dia(v_hoy, 'a_pie') r)
        into v_si;
      perform pg_temp.comprobar('Filas: en el resumen del día, juntas = carro + a pie', v_si);

      select coalesce((select sum(r.cajas) from reporte_por_dias(v_hoy, v_hoy) r), 0)
           = coalesce((select sum(r.cajas) from reporte_por_dias(v_hoy, v_hoy, 'carro') r), 0)
           + coalesce((select sum(r.cajas) from reporte_por_dias(v_hoy, v_hoy, 'a_pie') r), 0)
        into v_si;
      perform pg_temp.comprobar('Filas: en los reportes, juntas = carro + a pie', v_si);

      select coalesce(sum(r.cajas), 0) into v_numero from reporte_por_dias(v_hoy, v_hoy, 'a_pie') r;
      perform pg_temp.comprobar('Filas: las cajas a pie del día (5 con turno + 1 sin cita)', v_numero = 6, v_numero::text);
      select r.cambios_a_pie into v_numero from reporte_por_dias(v_hoy, v_hoy, null) r;
      --  5 desde el teléfono (con los acompañantes del dueño) + 1 con su código CB (sección 46).
      perform pg_temp.comprobar('Reportes: cuenta quién se cambió de carro a pie (personas, con los acompañantes del dueño)',
        v_numero = 6, v_numero::text);
      select r.cambios_a_pie into v_numero from reporte_por_dias(v_hoy, v_hoy, 'a_pie') r;
      perform pg_temp.comprobar('Reportes: el cambio se cuenta en carros, no en a pie', v_numero = 0, v_numero::text);
      select count(*) into v_numero from buscar_personas('turno') b where b.codigo_corto = v_codigo3;
      perform pg_temp.comprobar('Personas: los turnos sin datos no salen al buscar por nombre', v_numero = 0, v_numero::text);
      select count(*) into v_numero from buscar_personas(v_codigo3);
      perform pg_temp.comprobar('Personas: por su código, sí', v_numero = 1, v_numero::text);
      select r.capacidad into v_numero from reporte_por_dias(v_hoy, v_hoy, 'a_pie') r;
      perform pg_temp.comprobar('Fila a pie: "sin límite" no se suma al cupo del reporte', v_numero = 0, v_numero::text);

      select * into v_fila from listar_dias_entrega(v_hoy) l where l.fecha = v_hoy;
      perform pg_temp.comprobar('Fila a pie: la lista de fechas trae la fila a pie aparte de los horarios de carro',
        --  3 con datos + los 11 turnos sin datos de las secciones 42 y 43 (el que
        --  vuelve a escanear ya no saca otro: sección 44) + el de quien se cambió
        --  con su código CB. Los dos anulados ya no ocupan lugar (sección 46).
        --  Más el que se sacó pasada la hora del código del día (sección 47).
        --  Más el que conservó su turno (sección 53); el repetido ya no ocupa.
        v_fila.a_pie_bloque_id = v_b_pie and v_fila.a_pie_ocupados = 17 and v_fila.a_pie_abre_en is not null
        and v_fila.capacidad_total < cupo_sin_limite(),
        format('ocupados %s, cupo de carro %s', v_fila.a_pie_ocupados, v_fila.capacidad_total));

      perform pg_temp.esperar_error('Filas: el resumen no acepta una fila inventada',
        format('select * from resumen_del_dia(%L::date, ''bici'')', v_hoy), 'FILA_INVALIDA');
      perform pg_temp.esperar_error('Filas: los reportes tampoco',
        format('select * from reporte_por_dias(%L::date, %L::date, ''bici'')', v_hoy, v_hoy), 'FILA_INVALIDA');

      select count(*) into v_numero from citas_del_dia(v_hoy) c where c.codigo_corto = 'CB-PRF1' and c.fila = 'a_pie';
      perform pg_temp.comprobar('Filas: la lista del día dice la fila de cada cita', v_numero = 1, v_numero::text);
      select count(*) into v_numero from bloques_del_dia(v_hoy) b where b.bloque_id = v_b_pie and b.fila = 'a_pie';
      perform pg_temp.comprobar('Filas: el cupo del día dice la fila de cada horario', v_numero = 1, v_numero::text);
      select count(*) into v_numero from listar_personal() l where l.es_yo and l.fila = 'ambas';
      perform pg_temp.comprobar('Filas: la lista del equipo dice la fila de cada quien', v_numero = 1, v_numero::text);

      --  Una fecha solo a pie, desde "Nueva fecha".
      perform pg_temp.esperar_error('Fila a pie: una fecha que ya existe no se vuelve a crear',
        format('select crear_dia_a_pie(%L::date, ''16:00'')', v_jueves), 'DIA_YA_EXISTE');
      perform pg_temp.esperar_error('Fila a pie: si los turnos abren después de empezar, no se crea nada',
        format('select crear_dia_a_pie(%L::date, ''16:00'', null, %L::timestamp)', v_lunes + 70, (v_lunes + 70) + time '17:00'),
        'APERTURA_DESPUES_DE_INICIO');
      perform pg_temp.comprobar('Fila a pie: y la fecha no quedó a medias',
        not exists (select 1 from dias_entrega d where d.fecha = v_lunes + 70));

      v_texto := pg_temp.valor(format('select crear_dia_a_pie(%L::date, ''16:00'', 40)', v_lunes + 70));
      select count(*) filter (where b.fila = 'carro'), count(*) filter (where b.fila = 'a_pie' and b.capacidad = 40 and b.id::text = v_texto)
        into v_numero, v_numero2
        from bloques b where b.fecha = v_lunes + 70;
      perform pg_temp.comprobar('Fila a pie: la fecha solo a pie se crea sin horarios de carro y con su fila',
        v_numero = 0 and v_numero2 = 1, format('carro %s, a pie %s (%s)', v_numero, v_numero2, v_texto));
      select (d.a_pie_abre_en at time zone 'America/Los_Angeles') = (v_lunes + 70) + time '15:00'
             and d.abre_en = d.a_pie_abre_en
        into v_si
        from dias_entrega d where d.fecha = v_lunes + 70;
      perform pg_temp.comprobar('Fila a pie: sus turnos (y el día) abren una hora antes de empezar', v_si);

      --  Quitar la fila a pie de un día.
      perform pg_temp.esperar_error('Fila a pie: con turnos dados no se quita (se cierra el registro)',
        format('select quitar_fila_a_pie(%L::date)', v_hoy), 'BLOQUE_CON_CITAS');
      perform guardar_fila_a_pie(v_jueves, '15:00', 20);
      perform quitar_fila_a_pie(v_jueves);
      perform pg_temp.comprobar('Fila a pie: sin turnos dados, se quita',
        not exists (select 1 from bloques b where b.fecha = v_jueves and b.fila = 'a_pie')
        and (select d.a_pie_abre_en from dias_entrega d where d.fecha = v_jueves) is null);
      perform pg_temp.esperar_error('Fila a pie: no se quita lo que no hay',
        format('select quitar_fila_a_pie(%L::date)', v_jueves), 'FILA_A_PIE_NO_EXISTE');

      -- ---------- La persona cambia o cancela su turno (sección 59) ----------
      declare
        v_r     record;
        v_tok   text;
        v_num   int;
        v_tok2  text;
        v_num2  int;
        v_tok3  text;
        v_num3  int;
        v_tokc  text;
        v_numc  int;
      begin
        perform set_config('request.jwt.claim.sub', '', true);
        select * into v_r from sacar_turno_a_pie('tel-cambia');
        v_tok := v_r.token_qr;
        v_num := v_r.turno;

        select * into v_r from cambiar_mi_turno(v_tok);
        perform pg_temp.comprobar('Cambiar mi turno: si todavía no lo llaman, su turno vale y no se cambia',
          v_r.resultado = 'AUN_VALE' and v_r.token_qr is null, v_r.resultado);

        perform set_config('request.jwt.claim.sub', v_admin::text, true);
        perform saltar_turno(v_num);
        perform set_config('request.jwt.claim.sub', '', true);

        --  Aunque ese día se pida el código del día: ya lo escribió para su primer turno.
        update dias_entrega set a_pie_codigo = '4321', a_pie_codigo_hasta = null where fecha = v_hoy;
        select * into v_r from cambiar_mi_turno(v_tok);
        perform pg_temp.comprobar('Cambiar mi turno: lo llamaron y no estaba: un solo toque le da uno nuevo al final, sin pedirle otra vez el código del día',
          v_r.resultado = 'NUEVO' and v_r.turno > v_num and v_r.turno_anterior = v_num and v_r.codigo like 'CB-%'
          and v_r.token_qr is not null and v_r.token_qr <> v_tok,
          format('%s %s (antes %s)', v_r.resultado, v_r.turno, v_num));
        v_tok2 := v_r.token_qr;
        v_num2 := v_r.turno;
        perform pg_temp.comprobar('Cambiar mi turno: el viejo se cancela en el mismo paso y dice a cuál se cambió (no queda como "anulado")',
          (select c.estado = 'cancelada' and c.turno_cambiado_en is not null and c.turno_cambiado_a = v_num2
                  and c.turno_anulado_en is null
             from citas c where c.token_qr = v_tok));

        select * into v_r from cambiar_mi_turno(v_tok);
        perform pg_temp.comprobar('Cambiar mi turno: el doble toque no saca dos: le devuelve el mismo turno nuevo',
          v_r.resultado = 'YA_TENIA' and v_r.turno = v_num2 and v_r.token_qr = v_tok2, format('%s %s', v_r.resultado, v_r.turno));
        select * into v_r from sacar_turno_a_pie('tel-cambia', false, '4321');
        perform pg_temp.comprobar('Cambiar mi turno: y si escanea el QR de la entrada, le sale el nuevo',
          v_r.resultado = 'YA_TENIA' and v_r.turno = v_num2, format('%s %s', v_r.resultado, v_r.turno));
        update dias_entrega set a_pie_codigo = null where fecha = v_hoy;

        perform set_config('request.jwt.claim.sub', v_admin::text, true);
        select resultado into v_texto from registrar_entrega(v_tok);
        perform pg_temp.comprobar('Cambiar mi turno: el QR viejo ya no entrega', v_texto = 'CANCELADA', v_texto);
        select * into v_r from turnos_a_pie_de_hoy() t where t.turno = v_num;
        perform pg_temp.comprobar('Cambiar mi turno: en el escáner, el viejo sale cancelado y dice el turno nuevo',
          v_r.estado = 'cancelada' and v_r.cambiado_a = v_num2 and v_r.cancelado_en is not null and v_r.anulado_en is null,
          coalesce(v_r.estado, 'no salió'));

        --  Anulado: el turno ya no vale, se le da otro sin preguntar.
        perform saltar_turno(v_num2);
        perform anular_turno(v_num2);
        perform set_config('request.jwt.claim.sub', '', true);
        select * into v_r from cambiar_mi_turno(v_tok2);
        perform pg_temp.comprobar('Cambiar mi turno: con su turno anulado, un solo toque le da uno nuevo',
          v_r.resultado = 'NUEVO' and v_r.turno > v_num2, format('%s %s', v_r.resultado, v_r.turno));
        v_tok3 := v_r.token_qr;
        v_num3 := v_r.turno;
        perform pg_temp.comprobar('Cambiar mi turno: el anulado sigue contando como anulado',
          (select c.turno_anulado_en is not null and c.turno_cambiado_a = v_num3 from citas c where c.token_qr = v_tok2));

        perform set_config('request.jwt.claim.sub', v_admin::text, true);
        perform saltar_turno(v_num3);
        perform anular_turno(v_num3);
        perform set_config('request.jwt.claim.sub', '', true);
        select * into v_r from cambiar_mi_turno(v_tok3);
        perform pg_temp.comprobar('Cambiar mi turno: si también ese se anula, ese día ya no saca otro (sección 46)',
          v_r.resultado = 'TURNOS_ANULADOS' and v_r.token_qr is null, v_r.resultado);

        --  Ya recibió: no hay turno que cambiar.
        select * into v_r from sacar_turno_a_pie('tel-cambia-recibio');
        v_tokc := v_r.token_qr;
        v_numc := v_r.turno;
        perform set_config('request.jwt.claim.sub', v_admin::text, true);
        perform saltar_turno(v_numc);
        perform registrar_entrega(v_tokc);
        perform set_config('request.jwt.claim.sub', '', true);
        select * into v_r from cambiar_mi_turno(v_tokc);
        perform pg_temp.comprobar('Cambiar mi turno: si ya recibió, no', v_r.resultado = 'YA_RECIBIO' and v_r.token_qr is null, v_r.resultado);

        --  Cancelar su propio turno: la misma de la cita en carro.
        select * into v_r from sacar_turno_a_pie('tel-cancela');
        v_tokc := v_r.token_qr;
        v_numc := v_r.turno;
        perform pg_temp.comprobar('Cancelar mi turno: la persona lo cancela desde su teléfono', cancelar_mi_cita(v_tokc) = 'CANCELADA');
        select * into v_r from turno_de_cita(v_tokc);
        perform pg_temp.comprobar('Cancelar mi turno: su página lo sabe', v_r.estado = 'cancelada' and not v_r.anulado, v_r.estado);
        perform pg_temp.esperar_error('Cancelar mi turno: no se cancela dos veces',
          format('select cancelar_mi_cita(%L)', v_tokc), 'CITA_YA_CANCELADA');
        select * into v_r from cambiar_mi_turno(v_tokc);
        perform pg_temp.comprobar('Cancelar mi turno: ya cancelado, no se "cambia" (saca uno nuevo desde el inicio)',
          v_r.resultado = 'CANCELADA', v_r.resultado);
        select * into v_r from sacar_turno_a_pie('tel-cancela');
        perform pg_temp.comprobar('Cancelar mi turno: si cambia de opinión, saca uno nuevo al final',
          v_r.resultado = 'NUEVO' and v_r.turno > v_numc, format('%s %s', v_r.resultado, v_r.turno));
        perform set_config('request.jwt.claim.sub', v_admin::text, true);
        select resultado into v_texto from registrar_entrega(v_tokc);
        perform pg_temp.comprobar('Cancelar mi turno: su QR ya no entrega', v_texto = 'CANCELADA', v_texto);
        perform pg_temp.comprobar('Cancelar mi turno: en el escáner sale cancelado, con la hora',
          exists (select 1 from turnos_a_pie_de_hoy() t
                   where t.turno = v_numc and t.estado = 'cancelada' and t.cancelado_en is not null and t.cambiado_a is null));

        --  Con los turnos cerrados ya no se dan nuevos; su turno de antes sigue valiendo.
        perform set_config('request.jwt.claim.sub', '', true);
        select * into v_r from sacar_turno_a_pie('tel-cambia-cerrada');
        v_tokc := v_r.token_qr;
        v_numc := v_r.turno;
        perform set_config('request.jwt.claim.sub', v_admin::text, true);
        perform saltar_turno(v_numc);
        update bloques set cerrado = true where id = v_b_pie;
        perform set_config('request.jwt.claim.sub', '', true);
        select * into v_r from cambiar_mi_turno(v_tokc);
        perform pg_temp.comprobar('Cambiar mi turno: con los turnos cerrados no se da otro, y el suyo sigue valiendo',
          v_r.resultado = 'CERRADA'
          and (select c.estado = 'reservada' and c.turno_cambiado_en is null from citas c where c.token_qr = v_tokc),
          v_r.resultado);
        update bloques set cerrado = false where id = v_b_pie;

        select * into v_r from cambiar_mi_turno('no-es-un-token');
        perform pg_temp.comprobar('Cambiar mi turno: un QR que no es de un turno a pie de hoy', v_r.resultado = 'NO_EXISTE', v_r.resultado);
        perform pg_temp.comprobar('Cambiar mi turno: desde el teléfono sin cuenta se puede (el QR es la prueba)',
          has_function_privilege('anon', 'cambiar_mi_turno(text)', 'execute'));
        perform set_config('request.jwt.claim.sub', v_admin::text, true);
      exception when others then
        perform set_config('request.jwt.claim.sub', v_admin::text, true);
        perform pg_temp.comprobar('Cambiar o cancelar mi turno: las pruebas no terminaron', false, sqlerrm);
      end;
    end if;

    update personal set rol = 'voluntario' where usuario_id = v_admin;

    -- ---------- Roles: sin sesion ----------
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '', true);

    perform pg_temp.esperar_error('Roles: sin sesión no se crean fechas',
      pg_temp.crear(v_nueva, '14:00', '18:30', 20, now() + interval '1 day'), 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se escanea',
      'select * from registrar_entrega(''x'')', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se anota "entró sin cita"',
      'select * from registrar_entrada_sin_cita(''Nombre Prueba'')', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se ve el equipo',
      'select * from listar_personal()', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se mueven citas desde el panel',
      format('select * from mover_cita_panel(%L::uuid, %L::uuid)', v_cita, v_b_lunes), 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se editan los textos',
      'select guardar_aviso(''inicio'', ''Texto'')', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se dan pases permanentes',
      'select * from crear_pase(''CB-PRP1'', null)', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se ve la ficha de una persona',
      'select * from detalle_de_persona(''CB-PRB2'')', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se buscan personas',
      'select * from buscar_personas(''oscar'')', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se ven los días de entrega',
      'select * from fechas_de_entrega()', 'SIN_SESION');
    perform pg_temp.comprobar('Roles: desde el navegador sin cuenta no se llama a buscar personas',
      not has_function_privilege('anon', 'buscar_personas(text)', 'execute')
      and not has_function_privilege('anon', 'fechas_de_entrega()', 'execute'));
    perform pg_temp.esperar_error('Roles: sin sesión no se ven los permisos',
      'select * from listar_permisos()', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se cambian los permisos',
      'select guardar_permiso(''dar_pases'', true)', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se pregunta qué se puede hacer',
      'select * from mis_permisos()', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se asignan filas',
      'select guardar_fila_personal(''alguien.cb@gmail.com'', ''carro'')', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se deshacen entregas',
      'select anular_entrega(''CB-PRB2'', ''Prueba'')', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se elige fila',
      'select elegir_fila(''a_pie'')', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se ve la fila de turnos',
      'select fila_de_turnos(null)', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se saltan turnos',
      'select saltar_turno(1)', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se anulan turnos',
      'select anular_turno(1)', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se ve la lista de turnos a pie',
      'select * from turnos_a_pie_de_hoy()', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se ve el QR de un turno',
      'select qr_de_turno(1)', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se crean fechas solo a pie',
      format('select crear_dia_a_pie(%L::date, ''15:00'')', v_lunes + 71), 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se arma la fila a pie',
      format('select guardar_fila_a_pie(%L::date, ''15:00'')', v_jueves), 'SIN_SESION');
    perform pg_temp.comprobar('Roles: sin sesión no hay fila de hoy', mi_fila_de_hoy() is null, mi_fila_de_hoy());
    if v_token_pie is not null then
      select count(*) into v_numero from turno_de_cita(v_token_pie);
      perform pg_temp.comprobar('Fila a pie: la persona ve su turno sin cuenta', v_numero = 1, v_numero::text);
    end if;
    perform pg_temp.esperar_error('Roles: sin sesión no se hace VIP a nadie',
      'select marcar_pase_vip(''CB-PRP1'', true)', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se marca la guía',
      'select marcar_guia_vista(''admin'', 1)', 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se cancela una entrega',
      format('select cancelar_entrega(%L::date)', v_inc_nueva), 'SIN_SESION');
    perform pg_temp.esperar_error('Roles: sin sesión no se ve el QR de nadie',
      format('select * from qr_de_cita(%L, %L::date, %L::time)', 'CB-PRQ1', v_hoy, '23:58'), 'SIN_SESION');
    perform pg_temp.comprobar('Roles: sin sesión no hay fila', mi_fila() is null, mi_fila());
    perform pg_temp.esperar_error('Roles: sin sesión no se ven reportes',
      format('select * from reporte_por_dias(%L::date, %L::date)', v_hoy - 7, v_hoy), 'SIN_SESION');
  end if;

  -- ==========================================================
  --  12. Personal autorizado antes de entrar con Google
  -- ==========================================================
  select definir_personal('  Pastor.Prueba.CB@Gmail.com ', 'admin') into v_texto;
  perform pg_temp.comprobar('Google: se autoriza un correo que todavía no tiene cuenta',
    v_texto like 'PENDIENTE%'
    and exists (select 1 from personal_pendiente where correo = 'pastor.prueba.cb@gmail.com' and rol = 'admin'),
    v_texto);
  perform pg_temp.esperar_error('Google: un correo mal escrito no se autoriza',
    'select definir_personal(''pastor@'', ''admin'')', 'CORREO_INVALIDO');
  perform pg_temp.esperar_error('Google: un rol que no existe',
    'select definir_personal(''otro@gmail.com'', ''supervisor'')', 'ROL_INVALIDO');

  begin
    --  Alguien crea una cuenta de correo y contrasena con el correo del pastor.
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at,
                            raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated', 'authenticated',
            'pastor.prueba.cb@gmail.com', now(),
            '{"provider":"email","providers":["email"]}', '{}', now(), now())
    returning id into v_persona;

    perform pg_temp.comprobar('Google: una cuenta con contraseña y ese mismo correo NO recibe el rol',
      not exists (select 1 from personal where usuario_id = v_persona));

    delete from auth.users where id = v_persona;

    --  El pastor entra por primera vez con Google.
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at,
                            raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated', 'authenticated',
            'pastor.prueba.cb@gmail.com', now(),
            '{"provider":"google","providers":["google"]}', '{}', now(), now())
    returning id into v_persona;

    select rol into v_texto from personal where usuario_id = v_persona and activo;
    perform pg_temp.comprobar('Google: al entrar por primera vez con Google ya tiene su rol',
      v_texto = 'admin', coalesce(v_texto, 'sin rol'));
    perform pg_temp.comprobar('Google: la autorización pendiente se usa una sola vez',
      not exists (select 1 from personal_pendiente where correo = 'pastor.prueba.cb@gmail.com'));

    select definir_personal('pastor.prueba.cb@gmail.com', 'voluntario') into v_texto;
    perform pg_temp.comprobar('Google: con la cuenta ya creada, definir_personal cambia el rol al momento',
      v_texto like 'PERSONAL_LISTO%'
      and (select rol from personal where usuario_id = v_persona) = 'voluntario',
      v_texto);
  exception when others then
    perform pg_temp.comprobar('Google: cuentas de prueba en auth.users', false, sqlerrm);
  end;

  -- ==========================================================
  --  54. Correos: confirmación, entrega cancelada o movida, y boletín
  -- ==========================================================
  declare
    v_c_dia     date := v_lunes + 84;
    v_c_mover   date := v_lunes + 91;
    v_c_nueva   date := v_lunes + 98;
    v_c_bloque  uuid;
    v_c_bloque2 uuid;
    v_c_persona uuid;
    v_c_cita    citas;
    v_c_id      uuid;
    v_c_uno     text;
    v_c_dos     text;
    v_c_tres    text;
    v_c_cuatro  text;
    v_c_cinco   text;
    v_c_donde   text;
  begin
    insert into dias_entrega (fecha, abre_en, codigo_anticipado) values
      (v_c_dia,   now() - interval '1 day', 'CORREO'),
      (v_c_mover, now() - interval '1 day', 'CORRE2');
    insert into bloques (fecha, hora, capacidad) values (v_c_dia, '15:15', 20) returning id into v_c_bloque;
    insert into bloques (fecha, hora, capacidad) values (v_c_mover, '15:30', 20) returning id into v_c_bloque2;

    --  Se registra en vietnamita y palomea el boletín.
    v_c_uno := pg_temp.valor(format('select r.token_qr from (%s) r',
      pg_temp.registro(v_c_bloque, p_nombre => 'Correo', p_apellidos => 'Prueba Uno', p_telefono => '+16195550961',
                       p_email => '  Correo.Uno.CB@Gmail.com ', p_idioma => 'vi', p_boletin => true)));
    perform pg_temp.comprobar('Correos: al hacer la cita se anota su confirmación, una sola',
      (select count(*) from correos co join citas c on c.id = co.cita_id
        where c.token_qr = v_c_uno and co.tipo = 'confirmacion' and co.estado = 'pendiente') = 1, v_c_uno);
    perform pg_temp.comprobar('Correos: se guarda el idioma en que se registró',
      (select p.idioma from personas p join citas c on c.persona_id = p.id where c.token_qr = v_c_uno) = 'vi');
    perform pg_temp.comprobar('Boletín: con la casilla, su correo queda anotado en minúsculas y en su idioma',
      exists (select 1 from boletin b where b.email = 'correo.uno.cb@gmail.com' and b.baja_en is null and b.idioma = 'vi'));

    --  Con mala señal toca "confirmar" otra vez: misma cita, nada de más.
    v_texto := pg_temp.valor(format('select r.ya_existia from (%s) r',
      pg_temp.registro(v_c_bloque, p_nombre => 'Correo', p_apellidos => 'Prueba Uno', p_telefono => '+16195550961',
                       p_email => 'correo.uno.cb@gmail.com', p_idioma => 'vi', p_boletin => true)));
    perform pg_temp.comprobar('Correos: repetir el registro no manda otra confirmación',
      v_texto = 'true'
      and (select count(*) from correos co join citas c on c.id = co.cita_id where c.token_qr = v_c_uno) = 1, v_texto);
    perform pg_temp.comprobar('Boletín: el mismo correo no se anota dos veces',
      (select count(*) from boletin b where b.email = 'correo.uno.cb@gmail.com') = 1);

    --  Sin la casilla y sin idioma.
    v_c_dos := pg_temp.valor(format('select r.token_qr from (%s) r',
      pg_temp.registro(v_c_bloque, p_nombre => 'Correo', p_apellidos => 'Prueba Dos', p_telefono => '+16195550962',
                       p_email => 'correo.dos.cb@gmail.com')));
    perform pg_temp.comprobar('Boletín: sin la casilla, no se anota',
      not exists (select 1 from boletin b where b.email = 'correo.dos.cb@gmail.com'));
    perform pg_temp.comprobar('Correos: sin idioma, la persona queda en español',
      (select p.idioma from personas p join citas c on c.persona_id = p.id where c.token_qr = v_c_dos) = 'es');

    --  Sin correo (como desde el panel para un adulto mayor): nada pendiente.
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
    values ('CB-CORR0', 'Correo Sin', 'Correo', 'Sin', '+16195550963') returning id into v_c_persona;
    v_c_cita := reservar_cita(v_c_persona, v_c_bloque);
    perform pg_temp.comprobar('Correos: sin correo no se anota confirmación',
      not exists (select 1 from correos co where co.cita_id = v_c_cita.id));

    v_c_tres := pg_temp.valor(format('select r.token_qr from (%s) r',
      pg_temp.registro(v_c_bloque, p_nombre => 'Correo', p_apellidos => 'Prueba Tres', p_telefono => '+16195550964',
                       p_email => 'correo.tres.cb@gmail.com')));
    v_c_cuatro := pg_temp.valor(format('select r.token_qr from (%s) r',
      pg_temp.registro(v_c_bloque, p_nombre => 'Correo', p_apellidos => 'Prueba Cuatro', p_telefono => '+16195550965',
                       p_email => 'correo.cuatro.cb@gmail.com')));

    --  Cancela su cita antes de que salga la confirmación.
    perform cancelar_mi_cita(v_c_tres);

    --  Una cita de una fecha que ya pasó (si SES tardó en estar listo).
    insert into personas (codigo_corto, nombre, nombres, apellidos, telefono, email)
    values ('CB-CORR9', 'Correo Viejo', 'Correo', 'Viejo', '+16195550969', 'correo.viejo.cb@gmail.com')
    returning id into v_c_persona;
    insert into citas (persona_id, bloque_id, semana, token_qr)
    values (v_c_persona, v_b_pasada, date_trunc('week', v_pasada)::date, 'token-prueba-correo-viejo')
    returning id into v_c_id;

    --  Lo toma la función que los manda (service_role).
    create temp table c_tomados on commit drop as select * from correos_por_enviar(5000);
    perform pg_temp.comprobar('Correos: quien los manda recibe correo, idioma, nombre, fecha, código y QR',
      exists (select 1 from c_tomados x
               where x.token_qr = v_c_uno and x.tipo = 'confirmacion' and x.email = 'Correo.Uno.CB@Gmail.com'
                 and x.idioma = 'vi' and x.nombre = 'Correo' and x.fecha = v_c_dia and x.hora = '15:15'
                 and x.fila = 'carro' and x.codigo_corto like 'CB-%'));
    perform pg_temp.comprobar('Correos: si canceló antes de que saliera, la confirmación ya no se manda',
      not exists (select 1 from c_tomados x where x.token_qr = v_c_tres)
      and (select co.estado from correos co join citas c on c.id = co.cita_id where c.token_qr = v_c_tres) = 'omitido');
    perform pg_temp.comprobar('Correos: de una fecha que ya pasó no sale nada',
      not exists (select 1 from c_tomados x where x.token_qr = 'token-prueba-correo-viejo')
      and (select co.estado from correos co where co.cita_id = v_c_id) = 'omitido');
    perform pg_temp.comprobar('Correos: lo que ya se tomó no se vuelve a tomar',
      not exists (select 1 from correos_por_enviar(5000) x where x.token_qr = v_c_uno));

    select x.id into v_c_id from c_tomados x where x.token_qr = v_c_uno;
    v_texto := marcar_correo(v_c_id, true, 'msg-prueba');
    select v_texto || '/' || co.estado || '|' || co.id_mensaje into v_texto from correos co where co.id = v_c_id;
    perform pg_temp.comprobar('Correos: enviado queda enviado, con el número de Amazon',
      v_texto = 'enviado/enviado|msg-prueba', v_texto);

    select x.id into v_c_id from c_tomados x where x.token_qr = v_c_dos;
    perform pg_temp.comprobar('Correos: si Amazon falla, vuelve a pendiente para reintentarse',
      marcar_correo(v_c_id, false, null, '503 Amazon no contestó') = 'pendiente');
    update correos set estado = 'enviando', intentos = 5 where id = v_c_id;
    perform pg_temp.comprobar('Correos: al quinto intento ya no se reintenta',
      marcar_correo(v_c_id, false, null, '503 otra vez') = 'fallo');

    select x.id into v_c_id from c_tomados x where x.token_qr = v_c_cuatro;
    perform pg_temp.comprobar('Correos: si Amazon lo rechaza (correo mal escrito), no se reintenta',
      marcar_correo(v_c_id, false, null, '400 MessageRejected', true) = 'fallo');

    perform pg_temp.comprobar('Correos: el navegador no ve la lista de correos ni el boletín',
      not has_table_privilege('anon', 'correos', 'select') and not has_table_privilege('authenticated', 'correos', 'select')
      and not has_table_privilege('anon', 'boletin', 'select') and not has_table_privilege('authenticated', 'boletin', 'select'));
    perform pg_temp.comprobar('Correos: solo quien los manda puede tomarlos y marcarlos',
      not has_function_privilege('anon', 'correos_por_enviar(integer)', 'execute')
      and not has_function_privilege('authenticated', 'correos_por_enviar(integer)', 'execute')
      and not has_function_privilege('anon', 'marcar_correo(uuid, boolean, text, text, boolean)', 'execute')
      and not has_function_privilege('authenticated', 'marcar_correo(uuid, boolean, text, text, boolean)', 'execute')
      and has_function_privilege('service_role', 'correos_por_enviar(integer)', 'execute'));

    --  La iglesia cancela o mueve la entrega (solo admin).
    if v_admin is null then
      perform pg_temp.comprobar('Correos: avisos de entrega OMITIDOS porque no hay ninguna cuenta admin', true, 'omitidas');
    else
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
      --  Las pruebas de arriba le cambian el rol para probar permisos.
      update personal set rol = 'admin', activo = true where usuario_id = v_admin;

      perform cancelar_entrega(v_c_dia, 'Por lluvia');
      select count(*) into v_numero
        from correos co join citas c on c.id = co.cita_id join bloques b on b.id = c.bloque_id
       where b.fecha = v_c_dia and co.tipo = 'entrega_cancelada';
      perform pg_temp.comprobar('Correos: al cancelar la entrega se avisa a cada cita con correo (no a la que ya había cancelado)',
        v_numero = 3, v_numero::text);
      perform pg_temp.comprobar('Correos: el aviso de cancelación lleva el mensaje de la iglesia',
        exists (select 1 from correos_por_enviar(5000) x
                 where x.tipo = 'entrega_cancelada' and x.token_qr = v_c_uno and x.mensaje = 'Por lluvia'));

      v_c_cinco := pg_temp.valor(format('select r.token_qr from (%s) r',
        pg_temp.registro(v_c_bloque2, p_nombre => 'Correo', p_apellidos => 'Prueba Cinco', p_telefono => '+16195550966',
                         p_email => 'correo.cinco.cb@gmail.com', p_idioma => 'en')));
      perform mover_entrega(v_c_mover, v_c_nueva, 'No llegó el camión');
      perform pg_temp.comprobar('Correos: al mover la entrega se avisa con la fecha nueva, la anterior y el mensaje',
        exists (select 1 from correos_por_enviar(5000) x
                 where x.tipo = 'entrega_movida' and x.token_qr = v_c_cinco and x.fecha = v_c_nueva
                   and x.fecha_anterior = v_c_mover and x.mensaje = 'No llegó el camión' and x.idioma = 'en'));
    end if;
  exception when others then
    get stacked diagnostics v_c_donde = pg_exception_context;
    perform pg_temp.comprobar('Correos: las pruebas de correos corrieron completas', false,
      sqlerrm || ' | ' || split_part(v_c_donde, E'
', 1) || ' | ' || split_part(v_c_donde, E'
', 2));
  end;

  -- ==========================================================
  --  55. El escáner: cuántas cajas van hoy
  -- ==========================================================
  declare
    v_e_cajas   record;
    v_e_resumen record;
  begin
    if v_admin is null then
      perform pg_temp.comprobar('Cajas de hoy: OMITIDAS porque no hay ninguna cuenta admin', true, 'omitidas');
    else
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
      perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
      update personal set rol = 'admin', activo = true where usuario_id = v_admin;

      select * into v_e_cajas from cajas_de_hoy();
      select * into v_e_resumen from resumen_del_dia(current_date);
      perform pg_temp.comprobar('Cajas de hoy: las mismas que suma Citas de hoy en "Juntas"',
        v_e_cajas.cajas = v_e_resumen.ya_recibieron + v_e_resumen.sin_cita + v_e_resumen.con_pase
        and v_e_cajas.cajas_fila = v_e_cajas.cajas
        and v_e_cajas.faltan_fila = v_e_resumen.faltan_por_llegar,
        format('cajas %s, Juntas %s+%s+%s; faltan %s vs %s', v_e_cajas.cajas, v_e_resumen.ya_recibieron,
               v_e_resumen.sin_cita, v_e_resumen.con_pase, v_e_cajas.faltan_fila, v_e_resumen.faltan_por_llegar));

      select * into v_e_cajas from cajas_de_hoy('carro');
      select * into v_e_resumen from resumen_del_dia(current_date, 'carro');
      perform pg_temp.comprobar('Cajas de hoy: las de una fila, igual que Citas de hoy en esa fila',
        v_e_cajas.cajas_fila = v_e_resumen.ya_recibieron + v_e_resumen.sin_cita + v_e_resumen.con_pase
        and v_e_cajas.faltan_fila = v_e_resumen.faltan_por_llegar,
        format('fila %s vs %s+%s+%s', v_e_cajas.cajas_fila, v_e_resumen.ya_recibieron, v_e_resumen.sin_cita, v_e_resumen.con_pase));

      perform pg_temp.esperar_error('Cajas de hoy: una fila que no existe',
        'select * from cajas_de_hoy(''bicicleta'')', 'FILA_INVALIDA');

      --  Un voluntario las ve aunque no tenga la palomita de Citas de hoy.
      update personal set rol = 'voluntario' where usuario_id = v_admin;
      v_texto := pg_temp.valor('select cajas::text from cajas_de_hoy()');
      perform pg_temp.comprobar('Cajas de hoy: un voluntario las ve', v_texto not like 'ERROR%', v_texto);
      update personal set rol = 'admin' where usuario_id = v_admin;

      perform set_config('request.jwt.claim.sub', '', true);
      perform pg_temp.esperar_error('Cajas de hoy: sin sesión no se ven', 'select * from cajas_de_hoy()', 'SIN_SESION');
      perform set_config('request.jwt.claim.sub', v_admin::text, true);
    end if;
  exception when others then
    perform pg_temp.comprobar('Cajas de hoy: las pruebas corrieron completas', false, sqlerrm);
  end;

  -- ==========================================================
  --  56. ¿Ya viniste antes? El mismo código, sin llenar todo otra vez
  -- ==========================================================
  declare
    v_y_dia1     date := v_lunes + 105;
    v_y_dia2     date := v_lunes + 108;
    v_y_dia3     date := v_lunes + 112;
    v_y_b1       uuid;
    v_y_b2       uuid;
    v_y_b3       uuid;
    v_y_codigo   text;
    v_y_llave    text;
    v_y_fila     record;
    v_y_personas int;
    v_y_i        int;
  begin
    insert into dias_entrega (fecha, abre_en, codigo_anticipado) values
      (v_y_dia1, now() - interval '1 day', 'YAVIN1'),
      (v_y_dia2, now() - interval '1 day', 'YAVIN2'),
      (v_y_dia3, now() - interval '1 day', 'YAVIN3');
    insert into bloques (fecha, hora, capacidad) values (v_y_dia1, '15:00', 20) returning id into v_y_b1;
    insert into bloques (fecha, hora, capacidad) values (v_y_dia2, '15:00', 20) returning id into v_y_b2;
    insert into bloques (fecha, hora, capacidad) values (v_y_dia3, '15:00', 20) returning id into v_y_b3;

    --  La primera vez, con todos sus datos.
    v_y_codigo := pg_temp.valor(format('select r.codigo_corto from (%s) r',
      pg_temp.registro(v_y_b1, p_nombre => 'Yolanda', p_apellidos => 'Vino Antes', p_telefono => '+16195550971',
                       p_email => 'yolanda.cb@gmail.com')));

    select * into v_y_fila from abrir_mis_datos(v_y_codigo, '+16195550971');
    perform pg_temp.comprobar('Ya viniste antes: con su código y su teléfono la reconoce, solo con su nombre y una inicial',
      v_y_fila.resultado = 'LISTO' and v_y_fila.nombre = 'Yolanda V.' and length(v_y_fila.llave) >= 32,
      coalesce(v_y_fila.resultado, 'nada') || ' ' || coalesce(v_y_fila.nombre, ''));
    v_y_llave := v_y_fila.llave;

    select * into v_y_fila from abrir_mis_datos(lower(replace(v_y_codigo, '-', ' ')), '+16195550971');
    perform pg_temp.comprobar('Ya viniste antes: el código se acepta como se teclee', v_y_fila.resultado = 'LISTO', v_y_fila.resultado);

    --  La semana siguiente, sin llenar nada.
    select count(*) into v_y_personas from personas;
    select * into v_y_fila from registrar_y_reservar(p_nombre => null, p_apellidos => null, p_telefono => null,
      p_bloque_id => v_y_b3, p_email => null, p_llave_persona => v_y_llave, p_idioma => 'ht');
    perform pg_temp.comprobar('Ya viniste antes: aparta su lugar con su MISMO código CB, sin crear otra persona',
      v_y_fila.codigo_corto = v_y_codigo and (select count(*) from personas) = v_y_personas,
      coalesce(v_y_fila.codigo_corto, 'nada') || ' vs ' || v_y_codigo);
    perform pg_temp.comprobar('Ya viniste antes: guarda el idioma de hoy (criollo haitiano)',
      (select p.idioma from personas p where p.codigo_corto = v_y_codigo) = 'ht');
    perform pg_temp.comprobar('Ya viniste antes: su confirmación sale a su correo de siempre',
      exists (select 1 from correos co join citas c on c.id = co.cita_id
               where c.token_qr = v_y_fila.token_qr and co.tipo = 'confirmacion'));

    perform pg_temp.esperar_error('Ya viniste antes: una cita por semana (no el lunes y el jueves)',
      format('select * from registrar_y_reservar(p_nombre => null, p_apellidos => null, p_telefono => null, '
             'p_bloque_id => %L::uuid, p_email => null, p_llave_persona => %L)', v_y_b2, v_y_llave),
      'YA_TIENE_CITA_ESTA_SEMANA');
    perform pg_temp.esperar_error('Ya viniste antes: una llave que no existe no sirve',
      format('select * from registrar_y_reservar(p_nombre => null, p_apellidos => null, p_telefono => null, '
             'p_bloque_id => %L::uuid, p_email => null, p_llave_persona => %L)', v_y_b3, 'no-existe'),
      'LLAVE_VENCIDA');
    update llaves_persona set vence_en = now() - interval '1 minute' where llave = v_y_llave;
    perform pg_temp.esperar_error('Ya viniste antes: la llave vence a los 15 minutos',
      format('select * from registrar_y_reservar(p_nombre => null, p_apellidos => null, p_telefono => null, '
             'p_bloque_id => %L::uuid, p_email => null, p_llave_persona => %L)', v_y_b3, v_y_llave),
      'LLAVE_VENCIDA');

    --  Adivinar: un código equivocado no dice de quién es, y 5 frenan.
    select * into v_y_fila from abrir_mis_datos('CB-00000', '+16195550971');
    perform pg_temp.comprobar('Ya viniste antes: un código equivocado no dice nada de nadie',
      v_y_fila.resultado = 'NO_COINCIDE' and v_y_fila.nombre is null and v_y_fila.llave is null, v_y_fila.resultado);
    select * into v_y_fila from abrir_mis_datos(v_y_codigo, '+16195550000');
    perform pg_temp.comprobar('Ya viniste antes: su código con otro teléfono no entra', v_y_fila.resultado = 'NO_COINCIDE', v_y_fila.resultado);
    for v_y_i in 1..3 loop
      perform abrir_mis_datos('CB-00000', '+16195550971');
    end loop;
    select * into v_y_fila from abrir_mis_datos('CB-00000', '+16195550971');
    perform pg_temp.comprobar('Ya viniste antes: al quinto intento mal, ese teléfono se frena 15 minutos',
      v_y_fila.resultado = 'DEMASIADOS_INTENTOS' and v_y_fila.segundos = 900, v_y_fila.resultado);
    select * into v_y_fila from abrir_mis_datos(v_y_codigo, '+16195550971');
    perform pg_temp.comprobar('Ya viniste antes: frenado, ni con el código bueno entra',
      v_y_fila.resultado = 'DEMASIADOS_INTENTOS' and v_y_fila.llave is null, v_y_fila.resultado);
    update intentos_mis_datos set frenado_hasta = now() - interval '1 second' where telefono = '+16195550971';
    select * into v_y_fila from abrir_mis_datos(v_y_codigo, '+16195550971');
    perform pg_temp.comprobar('Ya viniste antes: pasado el freno, vuelve a entrar', v_y_fila.resultado = 'LISTO', v_y_fila.resultado);

    perform pg_temp.comprobar('Ya viniste antes: el navegador no ve las llaves ni los intentos',
      not has_table_privilege('anon', 'llaves_persona', 'select')
      and not has_table_privilege('anon', 'intentos_mis_datos', 'select')
      and has_function_privilege('anon', 'abrir_mis_datos(text, text)', 'execute'));
  exception when others then
    perform pg_temp.comprobar('Ya viniste antes: las pruebas corrieron completas', false, sqlerrm);
  end;

  -- ==========================================================
  --  57. La fila a pie: empezar a entregar y la espera aproximada
  -- ==========================================================
  declare
    v_r_dia   date := v_lunes + 119;
    v_r_b     uuid;
    v_r_p     uuid;
    v_r_citas uuid[] := '{}';
    v_r_t0    timestamptz := now() - interval '2 hours';
    v_r_i     int;
  begin
    insert into dias_entrega (fecha, abre_en, codigo_anticipado, a_pie_abre_en)
    values (v_r_dia, now() - interval '1 day', 'RITMO57', now() - interval '1 day');
    insert into bloques (fecha, hora, capacidad, fila) values (v_r_dia, '14:00', 50, 'a_pie') returning id into v_r_b;
    for v_r_i in 1..12 loop
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono)
      values (format('CB-RT%s', lpad(v_r_i::text, 2, '0')), format('Ritmo Prueba %s', v_r_i), 'Ritmo', format('Prueba %s', v_r_i),
              format('+16195551%s', lpad(v_r_i::text, 3, '0')))
      returning id into v_r_p;
      v_r_citas := v_r_citas || (reservar_cita(v_r_p, v_r_b)).id;
    end loop;

    perform pg_temp.comprobar('Empezar a entregar: con turnos dados pero nada entregado, la fila no ha empezado',
      fila_empezo_en(v_r_b) is null);

    --  Cuatro cajas: a los 0, 60, 150 y 240 segundos.
    update citas set estado = 'entregada', usado_en = v_r_t0 + make_interval(secs => x.s)
      from (select unnest(v_r_citas[1:4]) as id, unnest(array[0, 60, 150, 240]) as s) x
     where citas.id = x.id;
    perform pg_temp.comprobar('Empezar a entregar: sin tocar el botón, empieza sola con la primera caja',
      fila_empezo_en(v_r_b) = v_r_t0, fila_empezo_en(v_r_b)::text);
    perform pg_temp.comprobar('Espera aproximada: con menos de 5 cajas todavía no se calcula',
      ritmo_de_la_fila(v_r_b) is null, ritmo_de_la_fila(v_r_b)::text);

    update citas set estado = 'entregada', usado_en = v_r_t0 + interval '300 seconds' where id = v_r_citas[5];
    perform pg_temp.comprobar('Espera aproximada: el promedio entre una caja y la siguiente (300 s entre 4 = 75 s)',
      ritmo_de_la_fila(v_r_b) = 75, ritmo_de_la_fila(v_r_b)::text);

    --  Dos cajas, una pausa larga, y luego diez cajas cada minuto.
    update citas set estado = 'entregada', usado_en = v_r_t0 + make_interval(secs => 2000 + 60 * (x.n - 3))
      from (select v_r_citas[n] as id, n from generate_series(3, 12) as n) x
     where citas.id = x.id;
    perform pg_temp.comprobar('Espera aproximada: cuentan las últimas 10 cajas, y una pausa de antes ya no pesa',
      ritmo_de_la_fila(v_r_b) = 60, ritmo_de_la_fila(v_r_b)::text);

    perform pg_temp.comprobar('Empezar a entregar: el navegador sin cuenta no la empieza, ni ve las cuentas por dentro',
      not has_function_privilege('anon', 'empezar_fila_a_pie(boolean)', 'execute')
      and has_function_privilege('authenticated', 'empezar_fila_a_pie(boolean)', 'execute')
      and not has_function_privilege('anon', 'ritmo_de_la_fila(uuid)', 'execute')
      and not has_function_privilege('authenticated', 'fila_empezo_en(uuid)', 'execute'));
  exception when others then
    perform pg_temp.comprobar('Empezar a entregar: las pruebas corrieron completas', false, sqlerrm);
  end;

  -- ==========================================================
  --  58. La lista de quienes recibieron (Excel, PDF y CSV)
  -- ==========================================================
  if v_admin is null then
    perform pg_temp.comprobar('Lista de quienes recibieron: OMITIDAS porque no hay ninguna cuenta admin', true, 'omitidas');
  else
  declare
    v_l_dia    date := current_date - 3;
    v_l_bc     uuid;
    v_l_bp     uuid;
    v_l_p      uuid[] := '{}';
    v_l_id     uuid;
    v_l_pase   uuid;
    v_l_i      int;
    v_l_antes  int;
    v_l_texto  text;
  begin
    perform set_config('request.jwt.claim.sub', v_admin::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);

    insert into dias_entrega (fecha, abre_en, codigo_anticipado) values (v_l_dia, now() - interval '9 days', 'LISTA58')
      on conflict (fecha) do nothing;
    insert into bloques (fecha, hora, capacidad, fila) values (v_l_dia, '15:00', 50, 'carro') returning id into v_l_bc;
    insert into bloques (fecha, hora, capacidad, fila) values (v_l_dia, '14:00', 50, 'a_pie') returning id into v_l_bp;
    for v_l_i in 1..5 loop
      insert into personas (codigo_corto, nombre, nombres, apellidos, telefono, email, calle, numero_exterior,
                            ciudad, estado, codigo_postal, pais)
      values (format('CB-LS%s', v_l_i), format('Lista%s Prueba', v_l_i), format('Lista%s', v_l_i), format('Prueba%s', v_l_i),
              format('+161955520%s', lpad(v_l_i::text, 2, '0')), format('lista%s@ejemplo.com', v_l_i),
              'Calle de Prueba', '123', 'San Diego', 'CA', '92113', 'Estados Unidos')
      returning id into v_l_id;
      v_l_p := v_l_p || v_l_id;
    end loop;

    --  1 y 2 recibieron en carro (2 es acompanante de 1); 3 tenia cita y no
    --  vino; 4 recibio a pie; 5 recibio con su pase permanente.
    insert into citas (persona_id, bloque_id, semana, estado, token_qr, usado_en)
    values (v_l_p[1], v_l_bc, date_trunc('week', v_l_dia)::date, 'entregada', 'tk-lista-1',
            (v_l_dia + time '15:05') at time zone 'America/Los_Angeles')
    returning id into v_l_id;
    insert into citas (persona_id, bloque_id, semana, estado, token_qr, usado_en, acompana_a)
    values (v_l_p[2], v_l_bc, date_trunc('week', v_l_dia)::date, 'entregada', 'tk-lista-2',
            (v_l_dia + time '15:06') at time zone 'America/Los_Angeles', v_l_id);
    insert into citas (persona_id, bloque_id, semana, estado, token_qr)
    values (v_l_p[3], v_l_bc, date_trunc('week', v_l_dia)::date, 'reservada', 'tk-lista-3');
    insert into citas (persona_id, bloque_id, semana, estado, token_qr, usado_en)
    values (v_l_p[4], v_l_bp, date_trunc('week', v_l_dia)::date, 'entregada', 'tk-lista-4',
            (v_l_dia + time '14:20') at time zone 'America/Los_Angeles');
    insert into pases (persona_id, token) values (v_l_p[5], 'tk-lista-pase') returning id into v_l_pase;
    insert into entregas_pase (pase_id, fecha, usuario_id, fila) values (v_l_pase, v_l_dia, v_admin, 'carro');

    select count(*) into v_l_antes from descargas_lista;

    perform pg_temp.comprobar('Lista: de entrada solo quienes recibieron en carro, con cita o con pase',
      (select array_agg(l.codigo_corto order by l.codigo_corto)
         from lista_de_personas(v_l_dia, v_l_dia) l where l.codigo_corto like 'CB-LS%') = array['CB-LS1', 'CB-LS2', 'CB-LS5'],
      (select string_agg(l.codigo_corto, ',') from lista_de_personas(v_l_dia, v_l_dia) l where l.codigo_corto like 'CB-LS%'));
    perform pg_temp.comprobar('Lista: la completa trae teléfono, correo, domicilio y a qué hora recibió',
      exists (select 1 from lista_de_personas(v_l_dia, v_l_dia) l
               where l.codigo_corto = 'CB-LS1' and l.telefono = '+16195552001' and l.email = 'lista1@ejemplo.com'
                 and l.calle = 'Calle de Prueba' and l.codigo_postal = '92113' and l.situacion = 'recibio'
                 and l.recibio_en = v_l_dia + time '15:05' and l.hora_cita = '15:00' and l.tipo = 'cita'));
    perform pg_temp.comprobar('Lista: el acompañante dice en el carro de quién vino, y el pase dice que es pase',
      exists (select 1 from lista_de_personas(v_l_dia, v_l_dia) l where l.codigo_corto = 'CB-LS2' and l.tipo = 'acompanante' and l.en_carro_de = 'CB-LS1')
      and exists (select 1 from lista_de_personas(v_l_dia, v_l_dia) l where l.codigo_corto = 'CB-LS5' and l.tipo = 'pase'));
    perform pg_temp.comprobar('Lista: con «No vinieron» sale quien tenía cita y no llegó',
      exists (select 1 from lista_de_personas(v_l_dia, v_l_dia, true, true) l
               where l.codigo_corto = 'CB-LS3' and l.situacion = 'no_vino' and l.recibio_en is null));
    perform pg_temp.comprobar('Lista: sin «Recibieron», solo los que no vinieron',
      (select array_agg(l.codigo_corto) from lista_de_personas(v_l_dia, v_l_dia, false, true) l where l.codigo_corto like 'CB-LS%') = array['CB-LS3']);
    perform pg_temp.comprobar('Lista: la fila a pie solo si se pide',
      not exists (select 1 from lista_de_personas(v_l_dia, v_l_dia) l where l.codigo_corto = 'CB-LS4')
      and exists (select 1 from lista_de_personas(v_l_dia, v_l_dia, true, false, true) l where l.codigo_corto = 'CB-LS4' and l.fila = 'a_pie'));
    perform pg_temp.comprobar('Lista para compartir: sin teléfono, correo ni calle, pero con nombre, ciudad y código postal',
      exists (select 1 from lista_de_personas(v_l_dia, v_l_dia, true, false, false, 'compartir') l
               where l.codigo_corto = 'CB-LS1' and l.telefono is null and l.email is null and l.calle is null
                 and l.numero_exterior is null and l.direccion is null
                 and l.nombres = 'Lista1' and l.ciudad = 'San Diego' and l.codigo_postal = '92113'));

    perform pg_temp.comprobar('Lista: cada vez que se baja queda anotado quién, de qué fechas y qué versión',
      (select count(*) from descargas_lista) > v_l_antes
      and exists (select 1 from descargas_lista d where d.usuario_id = v_admin and d.desde = v_l_dia and d.hasta = v_l_dia
                     and d.version = 'compartir' and d.incluye = array['recibieron']));
    perform pg_temp.comprobar('Lista: en lo anotado van cuántos renglones salieron',
      exists (select 1 from descargas_lista d where d.incluye = array['no_vinieron'] and d.renglones >= 1));

    perform pg_temp.esperar_error('Lista: fechas al revés',
      format('select * from lista_de_personas(%L::date, %L::date)', v_l_dia, v_l_dia - 1), 'RANGO_INVALIDO');
    perform pg_temp.esperar_error('Lista: más de un año de golpe no',
      format('select * from lista_de_personas(%L::date, %L::date)', v_l_dia - 400, v_l_dia), 'RANGO_MUY_LARGO');
    perform pg_temp.esperar_error('Lista: una versión que no existe',
      format('select * from lista_de_personas(%L::date, %L::date, true, false, false, %L)', v_l_dia, v_l_dia, 'todo'), 'VERSION_INVALIDA');

    update personal set rol = 'voluntario' where usuario_id = v_admin;
    perform pg_temp.esperar_error('Lista: un voluntario no la baja, aunque vea los reportes',
      format('select * from lista_de_personas(%L::date, %L::date)', v_l_dia, v_l_dia), 'SIN_PERMISO');
    update personal set rol = 'admin' where usuario_id = v_admin;

    perform set_config('request.jwt.claim.sub', '', true);
    perform pg_temp.esperar_error('Lista: sin sesión no',
      format('select * from lista_de_personas(%L::date, %L::date)', v_l_dia, v_l_dia), 'SIN_SESION');
    perform set_config('request.jwt.claim.sub', v_admin::text, true);

    perform pg_temp.comprobar('Lista: desde el navegador sin cuenta no se puede llamar, y lo anotado no se lee directo',
      not has_function_privilege('anon', 'lista_de_personas(date, date, boolean, boolean, boolean, text)', 'execute')
      and has_function_privilege('authenticated', 'lista_de_personas(date, date, boolean, boolean, boolean, text)', 'execute')
      and (select relrowsecurity from pg_class where relname = 'descargas_lista')
      and not exists (select 1 from pg_policies where tablename = 'descargas_lista'));
  exception when others then
    perform pg_temp.comprobar('Lista de quienes recibieron: las pruebas corrieron completas', false, sqlerrm);
  end;

    -- ==========================================================
    --  60. Suscriptores de Facebook: el interruptor general
    -- ==========================================================
    declare
      v_s_fecha  date := current_date + 700;
      v_s_pasada date := current_date - 731;
      v_s_b      uuid;
      v_s_quedo  boolean;
    begin
      perform pg_temp.comprobar('Suscriptores: prendido (como lo dejan estas pruebas), se lee prendido',
        acceso_suscriptores_activo());

      --  Una fecha que abre mañana, con su hora de suscriptores ya corriendo,
      --  y una que ya pasó y tuvo acceso anticipado.
      insert into dias_entrega (fecha, abre_en, abre_anticipado_en, codigo_anticipado)
      values (v_s_fecha, now() + interval '1 day', now() - interval '1 hour', 'FBFBFB');
      insert into bloques (fecha, hora, capacidad) values (v_s_fecha, '14:00', 50) returning id into v_s_b;
      insert into dias_entrega (fecha, abre_en, abre_anticipado_en, codigo_anticipado)
      values (v_s_pasada, now() - interval '731 days', now() - interval '732 days', 'VIEJOS');
      perform pg_temp.comprobar('Suscriptores: prendido, el código sirve en su hora',
        validar_codigo_anticipado(v_s_fecha, 'FBFBFB'));

      --  En su propia instruccion: la lectura de la misma instruccion todavia
      --  ve el valor de antes.
      v_s_quedo := cambiar_acceso_suscriptores(false);
      perform pg_temp.comprobar('Suscriptores: al apagarlo dice que quedó apagado',
        v_s_quedo = false and not acceso_suscriptores_activo());
      perform pg_temp.comprobar('Suscriptores: al apagarlo, las fechas que vienen se quedan sin acceso anticipado',
        (select abre_anticipado_en is null from dias_entrega where fecha = v_s_fecha)
        and (select abre_anticipado_en is null from dias_entrega where fecha = v_ventana));
      perform pg_temp.comprobar('Suscriptores: al apagarlo, las fechas que ya pasaron no se tocan',
        (select abre_anticipado_en is not null from dias_entrega where fecha = v_s_pasada));
      perform pg_temp.comprobar('Suscriptores: al apagarlo, el código de la fecha se guarda',
        (select codigo_anticipado = 'FBFBFB' from dias_entrega where fecha = v_s_fecha));

      perform pg_temp.comprobar('Suscriptores: apagado, el código ya no sirve',
        not validar_codigo_anticipado(v_s_fecha, 'FBFBFB'));
      perform pg_temp.esperar_error('Suscriptores: apagado, nadie se registra antes de la apertura aunque traiga el código',
        pg_temp.registro(v_s_b, p_codigo => 'FBFBFB', p_telefono => '+16195557001', p_email => 'fb1@gmail.com'),
        'AUN_NO_ABRE');
      perform pg_temp.comprobar('Suscriptores: apagado, la página no recibe hora de suscriptores (no sale el botón)',
        not exists (select 1 from consultar_disponibilidad(v_s_fecha, v_s_fecha, 'carro') d
                     where d.abre_anticipado_en is not null));

      update dias_entrega set abre_anticipado_en = now() - interval '1 hour' where fecha = v_s_fecha;
      perform pg_temp.comprobar('Suscriptores: apagado, la base no deja ponerle acceso anticipado a una fecha',
        (select abre_anticipado_en is null from dias_entrega where fecha = v_s_fecha));
      execute pg_temp.crear(v_s_fecha + 7, '14:00', '14:30', 20, now() + interval '1 day', now() - interval '1 hour');
      perform pg_temp.comprobar('Suscriptores: apagado, una fecha nueva nace sin acceso anticipado',
        (select abre_anticipado_en is null from dias_entrega where fecha = v_s_fecha + 7));

      v_s_quedo := cambiar_acceso_suscriptores(true);
      perform pg_temp.comprobar('Suscriptores: al prenderlo otra vez dice que quedó prendido',
        v_s_quedo and acceso_suscriptores_activo());
      update dias_entrega set abre_anticipado_en = now() - interval '1 hour' where fecha = v_s_fecha;
      perform pg_temp.comprobar('Suscriptores: prendido otra vez y activado en la fecha, el mismo código vuelve a servir',
        validar_codigo_anticipado(v_s_fecha, 'FBFBFB'));

      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform pg_temp.esperar_error('Suscriptores: solo el administrador lo prende o lo apaga',
        'select cambiar_acceso_suscriptores(false)', 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;
      perform pg_temp.esperar_error('Suscriptores: sin decir prendido o apagado no',
        'select cambiar_acceso_suscriptores(null)', 'VALOR_INVALIDO');

      perform pg_temp.comprobar('Suscriptores: el interruptor no se cambia desde el navegador sin cuenta, y los ajustes no se leen directo',
        not has_function_privilege('anon', 'cambiar_acceso_suscriptores(boolean)', 'execute')
        and has_function_privilege('authenticated', 'cambiar_acceso_suscriptores(boolean)', 'execute')
        and (select relrowsecurity from pg_class where relname = 'configuracion')
        and not exists (select 1 from pg_policies where tablename = 'configuracion'));
    exception when others then
      perform pg_temp.comprobar('Suscriptores de Facebook: las pruebas corrieron completas', false, sqlerrm);
    end;

    -- ==========================================================
    --  61. El panel, mas a la mano
    -- ==========================================================
    declare
      v_m_fila  record;
      v_m_id    uuid;
      v_m_id2   uuid;
      v_m_texto text;
    begin
      insert into personas (codigo_corto, nombre) values
        ('CB-PRX1', 'Rosa Prueba Escáner'),
        ('CB-PRX2', 'ROSA prueba  escaner'),
        ('CB-PRX3', 'Lupe Prueba Borrar');
      perform crear_pase('CB-PRX1', 'Prueba');

      -- ---------- El escaner encuentra y entrega los pases ----------
      perform pg_temp.comprobar('Escáner y pases: por nombre, sin acentos y en otro orden',
        exists (select 1 from pases_para_escaneo('escaner rosa') s where s.codigo_corto = 'CB-PRX1' and not s.recibio_hoy));
      perform pg_temp.comprobar('Escáner y pases: por su código, aunque se escriba en minúsculas',
        (select count(*) = 1 and bool_and(s.codigo_corto = 'CB-PRX1') from pases_para_escaneo('cb-prx1') s));
      perform pg_temp.comprobar('Escáner y pases: con una sola letra no busca',
        not exists (select 1 from pases_para_escaneo('r')));
      perform pg_temp.comprobar('Escáner y pases: quien no tiene pase no sale',
        not exists (select 1 from pases_para_escaneo('lupe prueba borrar')));

      select r.resultado into v_m_texto from registrar_entrega_pase_por_codigo('cb-prx1') r;
      perform pg_temp.comprobar('Escáner y pases: se entrega con su código', v_m_texto = 'VALIDO_PASE', v_m_texto);
      select r.resultado into v_m_texto from registrar_entrega_pase_por_codigo('CB-PRX1') r;
      perform pg_temp.comprobar('Escáner y pases: una sola caja por día, también desde la búsqueda', v_m_texto = 'YA_USADO', v_m_texto);
      perform pg_temp.comprobar('Escáner y pases: la búsqueda dice que ya recibió hoy',
        (select s.recibio_hoy from pases_para_escaneo('CB-PRX1') s));
      select r.resultado into v_m_texto from registrar_entrega_pase_por_codigo('CB-NOEXISTE') r;
      perform pg_temp.comprobar('Escáner y pases: un código sin pase no existe', v_m_texto = 'NO_EXISTE', v_m_texto);

      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform pg_temp.comprobar('Escáner y pases: el voluntario que escanea también los busca',
        exists (select 1 from pases_para_escaneo('rosa escaner')));
      update personal set rol = 'admin' where usuario_id = v_admin;

      -- ---------- El mismo nombre ----------
      perform pg_temp.comprobar('Mismo nombre: la misma persona registrada otra vez ve el pase que ya existe',
        exists (select 1 from pases_con_mismo_nombre(p_codigo => 'cb-prx2') m where m.codigo_corto = 'CB-PRX1'));
      perform pg_temp.comprobar('Mismo nombre: también escribiendo el nombre (pase preferente)',
        exists (select 1 from pases_con_mismo_nombre(p_nombre => '  rosa prueba escaner ') m where m.codigo_corto = 'CB-PRX1'));
      perform pg_temp.comprobar('Mismo nombre: su propio pase no cuenta',
        not exists (select 1 from pases_con_mismo_nombre(p_codigo => 'CB-PRX1')));

      -- ---------- Borrar de la lista ----------
      perform pg_temp.esperar_error('Borrar pase: uno vigente no, primero se quita',
        'select borrar_pase(''CB-PRX1'')', 'PASE_ACTIVO');
      perform revocar_pase('CB-PRX1', 'Repetido');
      perform pg_temp.comprobar('Borrar pase: si ya recibió cajas solo se esconde',
        borrar_pase('cb-prx1') = 'OCULTO');
      perform pg_temp.comprobar('Borrar pase: escondido ya no sale en la lista de Pases',
        not exists (select 1 from listar_pases() l where l.codigo_corto = 'CB-PRX1'));
      perform pg_temp.comprobar('Borrar pase: sus cajas siguen guardadas',
        exists (select 1 from entregas_pase e join pases pa on pa.id = e.pase_id
                  join personas p on p.id = pa.persona_id where p.codigo_corto = 'CB-PRX1'));
      perform crear_pase('CB-PRX1', 'Se le devuelve');
      perform pg_temp.comprobar('Borrar pase: si se le vuelve a dar, sale otra vez',
        exists (select 1 from listar_pases() l where l.codigo_corto = 'CB-PRX1' and l.activo));

      perform crear_pase('CB-PRX3', 'Prueba');
      perform revocar_pase('CB-PRX3', 'Por error');
      --  En su propia instruccion: la lectura de la misma instruccion todavia
      --  ve el pase de antes.
      v_m_texto := borrar_pase('CB-PRX3');
      perform pg_temp.comprobar('Borrar pase: si nunca recibió caja, se borra',
        v_m_texto = 'BORRADO'
        and not exists (select 1 from pases pa join personas p on p.id = pa.persona_id where p.codigo_corto = 'CB-PRX3'),
        v_m_texto);
      perform pg_temp.comprobar('Borrar pase: la persona se queda',
        exists (select 1 from personas where codigo_corto = 'CB-PRX3'));
      perform pg_temp.esperar_error('Borrar pase: uno que no existe',
        'select borrar_pase(''CB-PRX3'')', 'PASE_NO_EXISTE');

      perform revocar_pase('CB-PRX1', 'Otra vez');
      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform pg_temp.esperar_error('Borrar pase: solo el administrador',
        'select borrar_pase(''CB-PRX1'')', 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;

      -- ---------- Personas recientes ----------
      insert into personas (codigo_corto, nombre, ciudad, creado_en)
      values ('CB-PRX4', 'Nueva Prueba Reciente', 'Chula Vista', now() + interval '1 day');
      insert into personas (codigo_corto, nombre, anonima, creado_en)
      values ('CB-PRX5', 'Turno 1', true, now() + interval '2 days');
      perform crear_pase('CB-PRX4', 'Prueba');
      select * into v_m_fila from personas_recientes(5) limit 1;
      perform pg_temp.comprobar('Recientes: lo más nuevo arriba, sin los turnos sin datos',
        v_m_fila.codigo_corto = 'CB-PRX4', v_m_fila.codigo_corto);
      perform pg_temp.comprobar('Recientes: su ciudad, y que se le dio su pase sin cita',
        v_m_fila.ciudad = 'Chula Vista' and v_m_fila.origen = 'pase' and v_m_fila.pase_activo
        and v_m_fila.cita_fecha is null, v_m_fila.origen);
      perform pg_temp.comprobar('Recientes: cuantas se piden',
        (select count(*) = 5 from personas_recientes(5)));

      update permisos set activo = false where clave = 'ver_personas';
      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform pg_temp.esperar_error('Recientes: sin la palomita de ver personas no',
        'select * from personas_recientes()', 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;

      -- ---------- Plantillas de Horarios ----------
      v_m_id := guardar_plantilla_dia('  Lunes   normal ', '{"filas": "ambas", "capacidad": "25"}'::jsonb, ' Carros y a pie ');
      perform pg_temp.comprobar('Plantillas: se guarda, con el nombre limpio',
        exists (select 1 from listar_plantillas_dia() pl
                 where pl.id = v_m_id and pl.nombre = 'Lunes normal' and pl.descripcion = 'Carros y a pie'
                   and pl.datos ->> 'capacidad' = '25'));
      v_m_id2 := guardar_plantilla_dia('LUNES NORMAL', '{"filas": "carro"}'::jsonb);
      perform pg_temp.comprobar('Plantillas: con el mismo nombre se reemplaza, no se repite',
        v_m_id2 = v_m_id
        and (select count(*) = 1 from listar_plantillas_dia() pl where lower(pl.nombre) = 'lunes normal')
        and (select pl.datos ->> 'filas' = 'carro' from listar_plantillas_dia() pl where pl.id = v_m_id));
      perform pg_temp.esperar_error('Plantillas: sin nombre no',
        'select guardar_plantilla_dia(''x'', ''{}''::jsonb)', 'NOMBRE_INVALIDO');
      perform pg_temp.esperar_error('Plantillas: los datos tienen que venir completos',
        'select guardar_plantilla_dia(''Jueves'', ''[]''::jsonb)', 'DATOS_INVALIDOS');
      perform pg_temp.esperar_error('Plantillas: una descripción larguísima no',
        format('select guardar_plantilla_dia(''Jueves'', ''{}''::jsonb, %L)', repeat('x', 301)), 'DESCRIPCION_MUY_LARGA');

      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform pg_temp.esperar_error('Plantillas: solo el administrador las ve',
        'select * from listar_plantillas_dia()', 'SIN_PERMISO');
      perform pg_temp.esperar_error('Plantillas: solo el administrador las guarda',
        'select guardar_plantilla_dia(''Jueves'', ''{}''::jsonb)', 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;

      perform pg_temp.comprobar('Plantillas: se borra', borrar_plantilla_dia(v_m_id));
      perform pg_temp.esperar_error('Plantillas: no se borra dos veces',
        format('select borrar_plantilla_dia(%L::uuid)', v_m_id), 'PLANTILLA_NO_EXISTE');

      -- ---------- La palomita de solo pases preferentes ----------
      update permisos set activo = false where clave = 'dar_pases';
      update permisos set activo = true  where clave = 'dar_pase_preferente';
      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform pg_temp.comprobar('Pase preferente: con su palomita, el voluntario lo da',
        exists (select 1 from crear_pase_preferente('Doña Prueba Palomita') p where p.codigo_corto ~ '^CB-\d{5}$'));
      perform pg_temp.comprobar('Pase preferente: y ve si ya hay otro con ese nombre',
        exists (select 1 from pases_con_mismo_nombre(p_nombre => 'dona prueba palomita')));
      perform pg_temp.esperar_error('Pase preferente: esa palomita no da pases comunes',
        'select * from crear_pase(''CB-PRX2'')', 'SIN_PERMISO');
      perform pg_temp.esperar_error('Pase preferente: ni quita pases',
        'select revocar_pase(''CB-PRX4'', null)', 'SIN_PERMISO');
      perform pg_temp.comprobar('Pase preferente: el panel sabe que la tiene',
        exists (select 1 from mis_permisos() m where m.clave = 'dar_pase_preferente' and m.activo));
      update permisos set activo = false where clave = 'dar_pase_preferente';
      perform pg_temp.esperar_error('Pase preferente: sin ninguna de las dos palomitas no',
        'select * from crear_pase_preferente(''Otra Prueba'')', 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;

      perform pg_temp.comprobar('El panel, más a la mano: nada se llama desde el navegador sin cuenta, y las plantillas no se leen directo',
        not has_function_privilege('anon', 'pases_para_escaneo(text)', 'execute')
        and not has_function_privilege('anon', 'registrar_entrega_pase_por_codigo(text)', 'execute')
        and not has_function_privilege('anon', 'personas_recientes(integer)', 'execute')
        and not has_function_privilege('anon', 'borrar_pase(text)', 'execute')
        and not has_function_privilege('anon', 'pases_con_mismo_nombre(text, text)', 'execute')
        and not has_function_privilege('anon', 'guardar_plantilla_dia(text, jsonb, text)', 'execute')
        and not has_function_privilege('authenticated', 'exigir_algun_permiso(text[])', 'execute')
        and has_function_privilege('authenticated', 'pases_para_escaneo(text)', 'execute')
        and (select relrowsecurity from pg_class where relname = 'plantillas_dia')
        and not exists (select 1 from pg_policies where tablename = 'plantillas_dia'));
    exception when others then
      update personal set rol = 'admin' where usuario_id = v_admin;
      perform pg_temp.comprobar('El panel, más a la mano: las pruebas corrieron completas', false, sqlerrm);
    end;

    -- ==========================================================
    --  63. Crear el mes de una vez y el calendario del equipo
    -- ==========================================================
    declare
      --  Un mes muy adelante, donde no hay nada de verdad.
      v_c_mes   date := date_trunc('month', current_date + 500)::date;
      v_c_a     date;
      v_c_b     date;
      v_c_c     date;
      v_c_d     date;
      v_c_e     date;
      v_c_f     date;
      v_c_cerca date;
      v_c_dia_a jsonb;
      v_c_dia_b jsonb;
      v_c_dia_c jsonb;
      v_c_r     jsonb;
      v_c_fila  record;
      v_c_def   text;
      v_c_hint  text;
    begin
      v_c_a := v_c_mes + 2;
      v_c_b := v_c_mes + 5;
      v_c_c := v_c_mes + 9;
      v_c_d := v_c_mes + 12;
      v_c_e := v_c_mes + 15;
      v_c_f := v_c_mes + 19;

      --  Como las arma la pantalla con la plantilla de cada dia.
      v_c_dia_a := jsonb_build_object('fecha', v_c_a, 'filas', 'ambas', 'hora_inicio', '14:30', 'hora_fin', '18:30',
        'capacidad', 25, 'abre_en', to_char(v_c_a - 2, 'YYYY-MM-DD') || 'T05:00',
        'a_pie', jsonb_build_object('hora', '14:00', 'cupo', null, 'abre_en', null, 'codigo', true, 'hasta', '13:00'));
      v_c_dia_b := jsonb_build_object('fecha', v_c_b, 'filas', 'carro', 'hora_inicio', '14:30', 'hora_fin', '18:30',
        'capacidad', 20, 'abre_en', to_char(v_c_b - 2, 'YYYY-MM-DD') || 'T14:30');
      v_c_dia_c := jsonb_build_object('fecha', v_c_c, 'filas', 'a_pie',
        'a_pie', jsonb_build_object('hora', '15:00', 'cupo', 80, 'abre_en', null, 'codigo', true, 'hasta', null));

      -- ---------- Todo el mes en una llamada ----------
      v_c_r := crear_mes(jsonb_build_array(v_c_dia_a, v_c_dia_b, v_c_dia_c),
                         jsonb_build_array(jsonb_build_object('fecha', v_c_d, 'motivo', '  Noche   buena ')));
      perform pg_temp.comprobar('Crear el mes: dice cuántas fechas y cuántos días sin entrega',
        v_c_r = '{"creadas": 3, "sin_entrega": 1}'::jsonb, v_c_r::text);
      perform pg_temp.comprobar('Crear el mes: los horarios de carro de 15 en 15, con su cupo',
        (select count(*) = 17 and bool_and(b.capacidad = 25) from bloques b where b.fecha = v_c_a and b.fila = 'carro'));
      perform pg_temp.comprobar('Crear el mes: las citas abren cuando dice la plantilla',
        (select d.abre_en = (v_c_a - 2 + time '05:00') at time zone 'America/Los_Angeles'
           from dias_entrega d where d.fecha = v_c_a));
      perform pg_temp.comprobar('Crear el mes: la fila a pie sin límite, abriendo una hora antes',
        (select b.hora = '14:00' and b.capacidad = cupo_sin_limite() from bloques b where b.fecha = v_c_a and b.fila = 'a_pie')
        and (select d.a_pie_abre_en = (v_c_a + time '13:00') at time zone 'America/Los_Angeles'
               from dias_entrega d where d.fecha = v_c_a));
      perform pg_temp.comprobar('Crear el mes: el código a pie del día, hasta la hora de la plantilla',
        (select d.a_pie_codigo ~ '^\d{4}$' and d.a_pie_codigo_hasta = '13:00' from dias_entrega d where d.fecha = v_c_a));
      perform pg_temp.comprobar('Crear el mes: solo carros, sin fila a pie ni código',
        (select count(*) = 17 from bloques b where b.fecha = v_c_b)
        and (select d.a_pie_codigo is null and d.a_pie_abre_en is null from dias_entrega d where d.fecha = v_c_b));
      perform pg_temp.comprobar('Crear el mes: solo a pie, con su cupo y su código',
        (select count(*) = 1 and bool_and(b.fila = 'a_pie' and b.capacidad = 80) from bloques b where b.fecha = v_c_c)
        and (select d.a_pie_codigo ~ '^\d{4}$' and d.a_pie_codigo_hasta is null from dias_entrega d where d.fecha = v_c_c));
      perform pg_temp.comprobar('Crear el mes: el día sin entrega, con su motivo limpio y sin horarios',
        (select s.motivo = 'Noche buena' from dias_sin_entrega s where s.fecha = v_c_d)
        and not exists (select 1 from dias_entrega d where d.fecha = v_c_d));

      -- ---------- Lo que no se puede ----------
      begin
        perform crear_mes(jsonb_build_array(jsonb_set(v_c_dia_b, '{fecha}', to_jsonb(v_c_f)), v_c_dia_b), '[]'::jsonb);
        perform pg_temp.comprobar('Crear el mes: si una fecha falla, marca error y dice cuál', false, 'no marcó error');
      exception when others then
        get stacked diagnostics v_c_hint = pg_exception_hint;
        perform pg_temp.comprobar('Crear el mes: si una fecha falla, marca error y dice cuál',
          sqlerrm like '%DIA_YA_EXISTE%' and v_c_hint = v_c_b::text, sqlerrm || ' / ' || coalesce(v_c_hint, ''));
      end;
      perform pg_temp.comprobar('Crear el mes: y no se crea ninguna (todo o nada)',
        not exists (select 1 from dias_entrega d where d.fecha = v_c_f));
      perform pg_temp.esperar_error('Crear el mes: la misma fecha dos veces no',
        format('select crear_mes(%L::jsonb, %L::jsonb)',
               jsonb_build_array(jsonb_set(v_c_dia_b, '{fecha}', to_jsonb(v_c_f))),
               jsonb_build_array(jsonb_build_object('fecha', v_c_f, 'motivo', 'Lluvia'))), 'FECHA_REPETIDA');
      perform pg_temp.esperar_error('Crear el mes: sin ninguna fecha no',
        'select crear_mes(''[]''::jsonb, ''[]''::jsonb)', 'SIN_FECHAS');
      perform pg_temp.esperar_error('Crear el mes: un día sin entrega lleva su motivo',
        format('select crear_mes(''[]''::jsonb, %L::jsonb)',
               jsonb_build_array(jsonb_build_object('fecha', v_c_f, 'motivo', ' x '))), 'MOTIVO_INVALIDO');
      perform pg_temp.esperar_error('Crear el mes: un día sin entrega no puede ser de antes',
        format('select crear_mes(''[]''::jsonb, %L::jsonb)',
               jsonb_build_array(jsonb_build_object('fecha', current_date - 1, 'motivo', 'Ayer'))), 'FECHA_PASADA');
      perform pg_temp.esperar_error('Crear el mes: una fecha con entrega no se marca sin entrega (eso es «Hay un problema este día»)',
        format('select crear_mes(''[]''::jsonb, %L::jsonb)',
               jsonb_build_array(jsonb_build_object('fecha', v_c_b, 'motivo', 'Lluvia'))), 'DIA_YA_EXISTE');

      -- ---------- El calendario del mes ----------
      perform actualizar_bloque((select b.id from bloques b where b.fecha = v_c_a and b.fila = 'carro'
                                  order by b.hora desc limit 1), null, true);
      perform cancelar_entrega(v_c_b, 'Lluvia');
      select * into v_c_fila from calendario_del_mes(v_c_mes + 20) c where c.fecha = v_c_a;
      perform pg_temp.comprobar('Calendario del mes: el horario y los cupos de carros, sin los horarios cerrados',
        v_c_fila.tipo = 'entrega' and v_c_fila.carros_desde = '14:30' and v_c_fila.carros_hasta = '18:15'
        and v_c_fila.carros_horarios = 16 and v_c_fila.carros_por_horario = 25 and v_c_fila.carros_cupos = 400,
        row_to_json(v_c_fila)::text);
      perform pg_temp.comprobar('Calendario del mes: cuándo abren las citas y el código a pie del día',
        v_c_fila.abre_en = v_c_a - 2 + time '05:00' and v_c_fila.con_a_pie and v_c_fila.a_pie_hora = '14:00'
        and v_c_fila.codigo_del_dia = (select d.a_pie_codigo from dias_entrega d where d.fecha = v_c_a)
        and v_c_fila.codigo_hasta = '13:00', row_to_json(v_c_fila)::text);
      perform pg_temp.comprobar('Calendario del mes: un día solo a pie no tiene carros ni apertura de citas',
        (select c.carros_horarios = 0 and c.abre_en is null and c.con_a_pie from calendario_del_mes(v_c_mes) c where c.fecha = v_c_c));
      perform pg_temp.comprobar('Calendario del mes: el día sin entrega, con su motivo',
        (select c.tipo = 'sin_entrega' and c.motivo = 'Noche buena' from calendario_del_mes(v_c_mes) c where c.fecha = v_c_d));
      perform pg_temp.comprobar('Calendario del mes: una entrega cancelada sale cancelada, con su mensaje',
        (select c.tipo = 'cancelada' and c.motivo = 'Lluvia' from calendario_del_mes(v_c_mes) c where c.fecha = v_c_b));
      perform pg_temp.comprobar('Calendario del mes: solo lo de ese mes',
        (select count(*) = 4 from calendario_del_mes(v_c_mes)));

      -- ---------- El motivo se cambia, y si luego sí hay entrega ----------
      perform crear_mes('[]'::jsonb, jsonb_build_array(jsonb_build_object('fecha', v_c_d, 'motivo', 'Nochebuena')));
      perform pg_temp.comprobar('Crear el mes: el motivo de un día sin entrega se cambia, sin repetirlo',
        (select count(*) = 1 and bool_and(s.motivo = 'Nochebuena') from dias_sin_entrega s where s.fecha = v_c_d));
      perform crear_mes(jsonb_build_array(jsonb_set(v_c_dia_b, '{fecha}', to_jsonb(v_c_d))), '[]'::jsonb);
      perform pg_temp.comprobar('Crear el mes: un día sin entrega que se vuelve a palomear ya tiene entrega',
        exists (select 1 from dias_entrega d where d.fecha = v_c_d)
        and not exists (select 1 from dias_sin_entrega s where s.fecha = v_c_d)
        and (select count(*) = 1 and bool_and(c.tipo = 'entrega') from calendario_del_mes(v_c_mes) c where c.fecha = v_c_d));
      perform crear_mes('[]'::jsonb, jsonb_build_array(jsonb_build_object('fecha', v_c_f, 'motivo', 'Posada')));
      perform crear_dia_entrega(v_c_f, '14:30', '15:00', 10, v_c_f - 2 + time '05:00', null);
      perform pg_temp.comprobar('Calendario del mes: si luego se crea la fecha con «Nueva fecha», la entrega manda',
        (select count(*) = 1 and bool_and(c.tipo = 'entrega') from calendario_del_mes(v_c_mes) c where c.fecha = v_c_f));

      -- ---------- El código a pie, distinto en cada día del mes ----------
      --  codigo_turno_a_pie() saca 4 numeros al azar. Para probar el choque
      --  sin depender de la suerte, por un momento da siempre '1234' (y
      --  '5678' al pedir uno nuevo), y el lunes de este mes ya tiene '1234'.
      --  Al final se pone la de verdad otra vez.
      update dias_entrega set a_pie_codigo = '1234' where fecha = v_c_a;
      v_c_def := pg_get_functiondef('codigo_turno_a_pie(date, boolean, boolean)'::regprocedure);
      execute $x$
        create or replace function codigo_turno_a_pie(p_fecha date, p_activo boolean default null, p_nuevo boolean default false)
        returns text language sql as $f$
          update dias_entrega set a_pie_codigo = case when p_nuevo then '5678' else '1234' end
           where fecha = p_fecha returning a_pie_codigo
        $f$
      $x$;
      perform crear_mes(jsonb_build_array(jsonb_set(v_c_dia_c, '{fecha}', to_jsonb(v_c_e))), '[]'::jsonb);
      execute v_c_def;
      perform pg_temp.comprobar('Crear el mes: el código a pie no repite el de otro día del mes',
        (select d.a_pie_codigo = '5678' from dias_entrega d where d.fecha = v_c_e),
        (select d.a_pie_codigo from dias_entrega d where d.fecha = v_c_e));
      perform pg_temp.comprobar('Crear el mes: la función del código quedó como estaba',
        pg_get_functiondef('codigo_turno_a_pie(date, boolean, boolean)'::regprocedure) = v_c_def);

      -- ---------- El aviso al público ----------
      select min(g)::date into v_c_cerca
        from generate_series(current_date + 1, current_date + 6, interval '1 day') g
       where not exists (select 1 from dias_entrega d where d.fecha = g::date);
      if v_c_cerca is not null then
        perform crear_mes('[]'::jsonb, jsonb_build_array(jsonb_build_object('fecha', v_c_cerca, 'motivo', 'Posada de la iglesia')));
        perform pg_temp.comprobar('Sin entrega, al público: el de esta semana sale con su motivo',
          exists (select 1 from dias_sin_entrega_publicos() p where p.fecha = v_c_cerca and p.motivo = 'Posada de la iglesia'));
      end if;
      perform pg_temp.comprobar('Sin entrega, al público: los de más adelante todavía no',
        not exists (select 1 from dias_sin_entrega_publicos() p where p.fecha >= v_c_mes));

      -- ---------- Quién puede ----------
      update personal set rol = 'voluntario' where usuario_id = v_admin;
      perform pg_temp.esperar_error('Crear el mes: solo el administrador',
        'select crear_mes(''[]''::jsonb, ''[]''::jsonb)', 'SIN_PERMISO');
      perform pg_temp.esperar_error('Calendario del mes: solo el administrador (junta los códigos a pie)',
        format('select * from calendario_del_mes(%L::date)', v_c_mes), 'SIN_PERMISO');
      update personal set rol = 'admin' where usuario_id = v_admin;

      perform pg_temp.comprobar('Crear el mes: sin cuenta solo se lee el aviso, y la tabla no se lee directo',
        not has_function_privilege('anon', 'crear_mes(jsonb, jsonb)', 'execute')
        and not has_function_privilege('anon', 'calendario_del_mes(date)', 'execute')
        and has_function_privilege('anon', 'dias_sin_entrega_publicos()', 'execute')
        and has_function_privilege('authenticated', 'crear_mes(jsonb, jsonb)', 'execute')
        and (select relrowsecurity from pg_class where relname = 'dias_sin_entrega')
        and not exists (select 1 from pg_policies where tablename = 'dias_sin_entrega'));
    exception when others then
      update personal set rol = 'admin' where usuario_id = v_admin;
      perform pg_temp.comprobar('Crear el mes: las pruebas corrieron completas', false, sqlerrm);
    end;
  end if;

  -- ==========================================================
  --  Resultado (y deshacer todo)
  -- ==========================================================
  select count(*),
         count(*) filter (where paso),
         string_agg(format('%s %s%s', case when paso then '✓' else '✗' end, prueba,
                           case when paso then '' else ' → ' || coalesce(detalle, '') end),
                    E'\n' order by n)
    into v_total, v_pasaron, v_lista
    from resultados;

  raise exception using
    message = format(E'PRUEBAS: %s de %s pasaron.%s\n\n%s',
                     v_pasaron, v_total,
                     case when v_pasaron = v_total then ' Todo bien.' else ' Revisa las marcadas con ✗.' end,
                     v_lista),
    hint = 'Este error es a proposito: deshace todo lo que crearon las pruebas. No quedo nada guardado.';
end
$pruebas$;
