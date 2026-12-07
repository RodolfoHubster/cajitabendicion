import { Fragment, useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuCircleCheck, LuInfo } from 'react-icons/lu'
import { useOutletContext } from 'react-router-dom'
import AvisoMismoNombre from '../../componentes/AvisoMismoNombre'
import AvisoPrivacidad from '../../componentes/AvisoPrivacidad'
import Boton from '../../componentes/Boton'
import Campo from '../../componentes/Campo'
import CampoTelefono from '../../componentes/CampoTelefono'
import CasillaVip from '../../componentes/CasillaVip'
import ComoVienes from '../../componentes/ComoVienes'
import CamposDomicilio from '../../componentes/CamposDomicilio'
import Tarjeta from '../../componentes/Tarjeta'
import {
  mensajeCorreo,
  mensajeNombre,
  mensajeTelefono,
  mensajesDomicilio,
} from '../../componentes/mensajesValidacion'
import useCodigoPostal from '../../componentes/useCodigoPostal'
import { normalizarCodigoCorto, pareceCodigoCorto } from '../../datos/codigoCorto'
import {
  aFechaLocal,
  agruparPorFecha,
  consultarDisponibilidad,
  formatearHora,
} from '../../datos/disponibilidad'
import { DOMICILIO_VACIO, PAISES_DOMICILIO, validarDomicilio } from '../../datos/domicilio'
import { faltaParaRegistrar, registrarDesdePanel } from '../../datos/panel'
import { crearPase, pasesConMismoNombre } from '../../datos/pases'
import { normalizarTelefono } from '../../datos/telefono'
import { formatearNombre, sugerirCorreo, validarCorreo, validarNombre } from '../../datos/validaciones'

const VACIO = { nombres: '', apellidos: '', telefono: '', email: '' }

// En este orden se revisan; se enfoca el primero que tenga error.
const CAMPOS = [
  'codigoDuenio',
  'nombres',
  'apellidos',
  'telefono',
  'correo',
  'codigoPostal',
  'colonia',
  'calle',
  'numero',
  'interior',
  'consentimiento',
]

//  Para saber si el aviso de "mismo nombre" ya se vio con este nombre.
const claveDeNombre = (nombres, apellidos) => `${nombres} ${apellidos}`.trim().replace(/\s+/g, ' ').toLowerCase()

const ESTILO_SELECT =
  'min-h-14 w-full rounded-xl border border-principal/25 bg-superficie px-3 text-base text-principal shadow-sm outline-none focus:border-principal focus:ring-4 focus:ring-principal/15'

/**
 * Registro desde el panel, para quien no puede registrarse por su cuenta:
 * el adulto mayor sin telefono, la persona que llega a la oficina.
 *
 * Solo admin. No aplica el limite por dispositivo (esta computadora
 * registra a muchas personas) y el correo es opcional. El domicilio y la
 * confirmacion de privacidad se piden igual que en el registro publico. El
 * cupo y la regla de una cita por semana si aplican: los revisa la base.
 *
 * Como en el registro publico, se pregunta como viene: con su carro (aparta
 * un lugar) o en el carro de alguien que ya tiene cita (el codigo CB de
 * quien maneja; va a su hora y no ocupa otro lugar).
 *
 * Esta pagina es solo para citas. Con modo = 'pase' es el registro de
 * Pases ("¿Ya tiene codigo CB?" -> "No"): los mismos datos, sin fecha ni
 * horario, y al terminar se le da su pase permanente (VIP si el
 * administrador lo marca). alTerminar({ codigo, nombre, token, vip }).
 *
 * Seccion 61 (4 de diciembre de 2026): vive en "Agregar persona" de
 * Personas (ya no en el menu). Con cita tambien avisa con alTerminar({
 * codigo, nombre }), para que salga en los recientes. Antes de dar el pase,
 * si ya hay uno vigente con ese nombre, lo ensena y pide un segundo toque.
 */
export default function RegistrarPersona({ modo = 'cita', alTerminar } = {}) {
  const { t, i18n } = useTranslation()

  const [bloques, setBloques] = useState(null)
  const [errorCarga, setErrorCarga] = useState(null)
  const [recarga, setRecarga] = useState(0)

  //  'cita' aparta un horario. 'pase' da de alta a la persona y le da su
  //  pase permanente, sin horario.
  const tipo = modo === 'pase' ? 'pase' : 'cita'
  const esPase = tipo === 'pase'
  const { rol } = useOutletContext() ?? {}
  const esAdmin = rol === 'admin'
  const [motivoPase, setMotivoPase] = useState('')
  const [vip, setVip] = useState(false)

  // En carro: 'propio' aparta un lugar; 'acompanante' va en el de quien maneja.
  const [comoViene, setComoViene] = useState('propio')
  const [codigoDuenio, setCodigoDuenio] = useState('')
  const deAcompanante = tipo === 'cita' && comoViene === 'acompanante'

  const [fecha, setFecha] = useState('')
  const [bloqueId, setBloqueId] = useState('')
  const [datos, setDatos] = useState(VACIO)
  const [pais, setPais] = useState('US')
  const [domicilio, setDomicilio] = useState(DOMICILIO_VACIO)
  const [acepto, setAcepto] = useState(false)
  const [tocados, setTocados] = useState(() => new Set())
  const [intento, setIntento] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [error, setError] = useState(null)
  const [registrada, setRegistrada] = useState(null)
  //  { clave, pases }: pases vigentes con el mismo nombre (solo al dar pase).
  const [mismoNombre, setMismoNombre] = useState(null)

  const busqueda = useCodigoPostal(domicilio.pais, domicilio.codigoPostal)

  // Se vuelve a consultar despues de cada registro: los lugares cambiaron.
  useEffect(() => {
    //  El pase no lleva fecha ni horario: no hace falta preguntar los lugares.
    if (esPase) return undefined
    let vigente = true

    consultarDisponibilidad()
      .then((resultado) => {
        if (!vigente) return
        setBloques(resultado)
        setErrorCarga(null)
      })
      .catch((e) => {
        if (vigente) setErrorCarga(e.message)
      })

    return () => {
      vigente = false
    }
  }, [recarga, esPase])

  const fechaLarga = (valor) =>
    new Intl.DateTimeFormat(i18n.language, {
      weekday: 'long',
      day: 'numeric',
      month: 'long',
    }).format(aFechaLocal(valor))

  const cambiar = (campo, valor) => setDatos((actual) => ({ ...actual, [campo]: valor }))
  const tocar = (campo) => setTocados((actuales) => new Set(actuales).add(campo))

  const telefonoRevisado = normalizarTelefono(pais, datos.telefono)
  const erroresDomicilio = validarDomicilio(domicilio, busqueda)

  const errores = {
    codigoDuenio: deAcompanante && !pareceCodigoCorto(codigoDuenio) ? t('acompanante.faltaCodigo') : undefined,
    nombres: mensajeNombre(t, validarNombre(datos.nombres), 'nombres'),
    apellidos: mensajeNombre(t, validarNombre(datos.apellidos), 'apellidos'),
    telefono: mensajeTelefono(t, telefonoRevisado, i18n.language),
    // Muchos adultos mayores no tienen correo: aqui es opcional.
    correo: mensajeCorreo(t, validarCorreo(datos.email, { requerido: false })),
    ...mensajesDomicilio(t, erroresDomicilio),
    consentimiento: acepto ? undefined : t('privacidad.faltaPanel'),
  }

  // La casilla y "revisando el codigo postal" solo se avisan al intentar enviar.
  const errorDe = (campo) => {
    if (!intento && (campo === 'consentimiento' || erroresDomicilio[campo] === 'BUSCANDO')) return undefined
    return intento || tocados.has(campo) ? errores[campo] : undefined
  }

  const sugerencia = errores.correo ? null : sugerirCorreo(datos.email)

  // Mientras no haya escrito el codigo postal, el domicilio sigue al pais del telefono.
  function cambiarPaisTelefono(nuevo) {
    setPais(nuevo)
    if (!domicilio.codigoPostal && PAISES_DOMICILIO.includes(nuevo)) {
      setDomicilio((antes) => ({ ...antes, pais: nuevo }))
    }
  }

  async function enviar(evento) {
    evento.preventDefault()
    setError(null)

    const falta = faltaParaRegistrar({ tipo, bloqueId, fecha, acompanante: deAcompanante })
    if (falta) {
      setIntento(true)
      setError(falta)
      document.getElementById('fecha')?.focus()
      return
    }

    const conError = CAMPOS.find((campo) => errores[campo])
    if (conError) {
      setIntento(true)
      document.getElementById(conError)?.focus()
      return
    }

    const nombres = formatearNombre(datos.nombres)
    const apellidos = formatearNombre(datos.apellidos)

    //  Seccion 61: si ya hay un pase con ese nombre, primero se ensena.
    if (esPase && mismoNombre?.clave !== claveDeNombre(nombres, apellidos)) {
      setEnviando(true)
      //  Si no se pudo preguntar (sin senal, base sin actualizar), se sigue.
      const iguales = await pasesConMismoNombre({ nombre: `${nombres} ${apellidos}` }).catch(() => [])
      setEnviando(false)
      if (iguales.length > 0) {
        setMismoNombre({ clave: claveDeNombre(nombres, apellidos), pases: iguales })
        return
      }
    }

    setEnviando(true)

    try {
      const alta = await registrarDesdePanel({
        nombres,
        apellidos,
        telefono: telefonoRevisado.e164,
        email: datos.email.trim(),
        domicilio,
        aceptoPrivacidad: acepto,
        // El pase no aparta lugar: se da de alta a la persona y ya. El
        // acompanante va al horario de quien maneja: basta la fecha.
        bloqueId: esPase || deAcompanante ? null : bloqueId,
        fecha: deAcompanante ? fecha : null,
        codigoAcompanante: deAcompanante ? normalizarCodigoCorto(codigoDuenio) : null,
      })

      if (esPase) {
        const pase = await crearPase(alta.codigo_corto, motivoPase, { vip: esAdmin && vip })
        alTerminar?.({
          codigo: alta.codigo_corto,
          nombre: `${nombres} ${apellidos}`,
          token: pase?.token ?? null,
          vip: esAdmin && vip,
        })
      } else {
        setRegistrada({
          ...alta,
          nombre: `${nombres} ${apellidos}`,
          enCarroDe: deAcompanante ? normalizarCodigoCorto(codigoDuenio) : null,
        })
        alTerminar?.({ codigo: alta.codigo_corto, nombre: `${nombres} ${apellidos}` })
      }
      setMismoNombre(null)
      setMotivoPase('')
      setVip(false)
      setComoViene('propio')
      setCodigoDuenio('')
      setDatos(VACIO)
      setDomicilio(DOMICILIO_VACIO)
      setAcepto(false)
      setTocados(new Set())
      setIntento(false)
      setFecha('')
      setBloqueId('')
      setRecarga((n) => n + 1)
    } catch (e) {
      setError(e.message)
    } finally {
      setEnviando(false)
    }
  }

  if (registrada) {
    return (
      <Tarjeta className="max-w-2xl">
        {/* La misma persona ya tenia cita ese dia: se muestra la suya en
            vez de darle una segunda (seccion 33 de schema.sql). */}
        {registrada.ya_existia ? (
          <>
            <p className="flex items-center gap-2 text-lg font-bold text-principal">
              <LuInfo aria-hidden="true" className="h-6 w-6 text-accion" />
              <span className="min-w-0">{t('registrarPanel.yaTenia')}</span>
            </p>
            <p className="mt-1 text-base text-principal/80">{t('registrarPanel.yaTeniaAyuda')}</p>
          </>
        ) : (
          <p className="flex items-center gap-2 text-lg font-bold text-puede-pasar">
            <LuCircleCheck aria-hidden="true" className="h-6 w-6" />
            <span className="min-w-0">{t('registrarPanel.listo')}</span>
          </p>
        )}
        <p className="mt-2 text-2xl font-bold first-letter:uppercase">
          {`${fechaLarga(registrada.fecha)}, ${formatearHora(registrada.hora)}`}
        </p>
        {registrada.enCarroDe && (
          <p className="mt-1 text-base text-principal/80">
            {t('registrarPanel.enCarroDe', { codigo: registrada.enCarroDe })}
          </p>
        )}
        <p className="mt-3 text-base text-principal/70">
          {t('confirmacion.aNombreDe')} <span className="font-semibold">{registrada.nombre}</span>
        </p>
        <p className="my-2 font-titulo text-4xl font-bold tracking-wide text-principal">
          {registrada.codigo_corto}
        </p>

        <div className="mt-4 grid gap-2 sm:grid-cols-2">
          {/* En otra pestana: es la misma pagina que ve la persona, con su horario. */}
          <a
            className="inline-flex min-h-14 items-center justify-center rounded-xl bg-marca px-4 text-base font-bold text-white shadow-sm transition hover:brightness-110"
            href={`/confirmacion/${registrada.token_qr}`}
            rel="noopener noreferrer"
            target="_blank"
          >
            {t('registrarPanel.verQR')}
          </a>
          <Boton onClick={() => setRegistrada(null)}>{t('registrarPanel.otra')}</Boton>
        </div>
      </Tarjeta>
    )
  }

  const avisado =
    esPase && mismoNombre?.clave === claveDeNombre(formatearNombre(datos.nombres), formatearNombre(datos.apellidos))
      ? mismoNombre.pases
      : null

  const dias = agruparPorFecha(bloques ?? [])
  const horarios = (bloques ?? []).filter((bloque) => bloque.fecha === fecha)

  //  En Pases va dentro de su tarjeta; aqui, en la suya.
  const Envoltura = esPase ? Fragment : Tarjeta

  return (
    <div className={esPase ? undefined : 'max-w-3xl'}>
      <Envoltura>
        {!esPase && <h2 className="mb-1 text-2xl font-bold">{t('registrarPanel.titulo')}</h2>}
        {!esPase && <p className="mb-4 text-base text-principal/70">{t('registrarPanel.ayuda')}</p>}

        {/* En Pases no se preguntan los lugares: estos dos no salen. */}
        {errorCarga && (
          <p className="mb-4 rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
            {t('registrarPanel.errorCarga')}
          </p>
        )}

        {bloques && dias.length === 0 && (
          <p className="mb-4 text-base">{t('registrarPanel.sinFechas')}</p>
        )}

        <form className="space-y-4" noValidate onSubmit={enviar}>
          {/* El pase no aparta lugar y no tiene horario. */}
          {esPase && (
            <>
              <p className="rounded-xl bg-accion/15 p-3 text-base text-principal">
                {t('registrarPanel.avisoPase')}
              </p>
              <Campo
                etiqueta={t('registrarPanel.motivoPase')}
                id="motivo-pase"
                onChange={(e) => setMotivoPase(e.target.value)}
                type="text"
                value={motivoPase}
              />
              {esAdmin && <CasillaVip alCambiar={setVip} id="registro-pase-vip" marcada={vip} />}
            </>
          )}

          {/* Un lugar es un carro: quien viene en el de alguien mas no ocupa otro. */}
          {tipo === 'cita' && (
            <ComoVienes
              alCambiar={(opcion) => {
                setComoViene(opcion)
                setError(null)
              }}
              alCambiarCodigo={setCodigoDuenio}
              alSalirCodigo={() => codigoDuenio && tocar('codigoDuenio')}
              codigo={codigoDuenio}
              error={errorDe('codigoDuenio')}
              panel
              valor={comoViene}
            />
          )}

          <div className={`grid gap-4 sm:grid-cols-2 ${tipo === 'pase' ? 'hidden' : ''}`}>
            <label className="flex flex-col gap-2" htmlFor="fecha">
              <span className="text-base font-semibold text-principal">{t('registrarPanel.fecha')}</span>
              <select
                className={ESTILO_SELECT}
                id="fecha"
                onChange={(e) => {
                  setFecha(e.target.value)
                  setBloqueId('')
                }}
                value={fecha}
              >
                <option value="">{t('registrarPanel.elegirFecha')}</option>
                {dias.map((dia) => (
                  // El acompanante no ocupa lugar: entra aunque la fecha este llena.
                  <option disabled={!deAcompanante && dia.libres === 0} key={dia.fecha} value={dia.fecha}>
                    {fechaLarga(dia.fecha)} ·{' '}
                    {dia.libres > 0
                      ? t('registrarPanel.lugares', { count: dia.libres })
                      : t('registrarPanel.lleno')}
                  </option>
                ))}
              </select>
            </label>

            {deAcompanante ? (
              <p className="self-end rounded-xl bg-principal/5 p-3 text-base text-principal">
                {t('registrarPanel.horaDeQuienManeja')}
              </p>
            ) : (
              <label className="flex flex-col gap-2" htmlFor="horario">
                <span className="text-base font-semibold text-principal">{t('registrarPanel.horario')}</span>
                <select
                  className={ESTILO_SELECT}
                  disabled={!fecha}
                  id="horario"
                  onChange={(e) => setBloqueId(e.target.value)}
                  value={bloqueId}
                >
                  <option value="">{t('registrarPanel.elegirHorario')}</option>
                  {horarios.map((bloque) => (
                    <option disabled={bloque.libres === 0} key={bloque.bloque_id} value={bloque.bloque_id}>
                      {formatearHora(bloque.hora)} ·{' '}
                      {bloque.libres > 0
                        ? t('registrarPanel.lugares', { count: bloque.libres })
                        : t('registrarPanel.lleno')}
                    </option>
                  ))}
                </select>
              </label>
            )}
          </div>

          <div className="grid gap-4 sm:grid-cols-2">
            <Campo
              error={errorDe('nombres')}
              etiqueta={t('registro.nombre')}
              id="nombres"
              onBlur={() => {
                tocar('nombres')
                cambiar('nombres', formatearNombre(datos.nombres))
              }}
              onChange={(e) => cambiar('nombres', e.target.value)}
              required
              value={datos.nombres}
            />
            <Campo
              error={errorDe('apellidos')}
              etiqueta={t('registro.apellidos')}
              id="apellidos"
              onBlur={() => {
                tocar('apellidos')
                cambiar('apellidos', formatearNombre(datos.apellidos))
              }}
              onChange={(e) => cambiar('apellidos', e.target.value)}
              required
              value={datos.apellidos}
            />
          </div>

          <CampoTelefono
            alCambiarPais={cambiarPaisTelefono}
            alCambiarValor={(valor) => cambiar('telefono', valor)}
            error={errorDe('telefono')}
            etiqueta={t('registro.telefono')}
            id="telefono"
            onBlur={() => tocar('telefono')}
            pais={pais}
            valor={datos.telefono}
          />

          <div>
            <Campo
              error={errorDe('correo')}
              etiqueta={t('registrarPanel.correoOpcional')}
              id="correo"
              inputMode="email"
              onBlur={() => tocar('correo')}
              onChange={(e) => cambiar('email', e.target.value)}
              type="email"
              value={datos.email}
            />
            {sugerencia && (
              <p className="mt-1 text-base text-principal">
                {t('validacion.correo.sugerencia', { correo: sugerencia })}{' '}
                <button
                  className="min-h-10 font-semibold underline underline-offset-4"
                  onClick={() => cambiar('email', sugerencia)}
                  type="button"
                >
                  {t('validacion.correo.usarSugerencia')}
                </button>
              </p>
            )}
          </div>

          <CamposDomicilio
            alCambiar={setDomicilio}
            busqueda={busqueda}
            errorDe={errorDe}
            panel
            tocar={tocar}
            valor={domicilio}
          />

          <AvisoPrivacidad acepto={acepto} alCambiar={setAcepto} error={errorDe('consentimiento')} panel />

          <AvisoMismoNombre pases={avisado} />

          {error && (
            <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
              {t(`registro.errores.${error}`, {
                defaultValue: t(`panel.errores.${error}`, {
                  defaultValue: t('registro.errores.ERROR_DESCONOCIDO'),
                }),
              })}
            </p>
          )}

          {/* Solo se apaga mientras envia. Si falta el horario, al tocarlo lo dice. */}
          <Boton disabled={enviando} type="submit">
            {enviando
              ? t('registrarPanel.registrando')
              : avisado
                ? t('pases.mismoNombre.darIgual')
                : esPase
                  ? t('pases.registrarYDar')
                  : t('registrarPanel.registrar')}
          </Boton>
        </form>
      </Envoltura>
    </div>
  )
}
