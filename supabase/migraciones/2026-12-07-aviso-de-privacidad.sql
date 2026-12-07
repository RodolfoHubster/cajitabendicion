-- ============================================================
--  El aviso de privacidad (seccion 62)
-- ============================================================
--  SQL Editor de Supabase -> pegar completo -> Run. Primero en la base de
--  pruebas y luego en la real, ANTES de subir la pagina nueva. Se puede
--  correr a cualquier hora, aunque este la entrega, y dos veces sin romper
--  nada.
--
--  Requiere todas las anteriores, hasta 2026-12-04-panel-mas-a-la-mano.sql.
--
--  Una seccion nueva de avisos, 'privacidad': la pagina /privacidad, que
--  Google pide para dejar entrar al panel a cualquier cuenta. Se edita en
--  "Textos y reglas" como Preguntas y Quienes somos. Trae el primer texto;
--  si ya habia algo en esa seccion, no lo toca.
--
--  Solo cambia guardar_aviso() (acepta la seccion nueva). No toca citas,
--  cupos, reservar_cita() ni registrar_entrega().

begin;

--  El nombre de la restriccion lo pone Postgres al crear la tabla; se quita
--  por nombre y se vuelve a poner con la seccion nueva.
alter table avisos drop constraint if exists avisos_seccion_check;
alter table avisos add constraint avisos_seccion_check
  check (seccion in ('inicio', 'registro', 'registro_a_pie', 'preguntas', 'quienes', 'privacidad'));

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

--  El primer aviso, con lo que el sistema hace de verdad. Solo si la
--  seccion esta vacia: si el pastor ya lo cambio, no se toca.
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

commit;
