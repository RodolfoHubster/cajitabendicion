import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { FaWhatsapp } from 'react-icons/fa6'
import { LuCircleCheck, LuMessageSquareText, LuPencil, LuUndo2 } from 'react-icons/lu'
import CampoTelefono from './CampoTelefono'
import { mensajeTelefono } from './mensajesValidacion'
import { corregirTelefonoSinCita } from '../datos/citas'
import { enlaceInvitacion, enlaceInvitacionSms, envioDe, marcarInvitada } from '../datos/invitarSinCita'
import { hoyLocal } from '../datos/panel'
import { normalizarTelefono } from '../datos/telefono'

const BOTON =
  'inline-flex min-h-14 w-full items-center justify-center gap-2 rounded-xl px-4 text-base font-bold transition'

const ENLACE =
  'inline-flex min-h-12 items-center gap-2 text-base font-semibold text-principal underline underline-offset-4'

/**
 * La invitacion a sacar cita, en el comprobante de "Entro sin cita": por
 * mensaje de texto o por WhatsApp (mucha gente, sobre todo mayor, no tiene
 * WhatsApp). La manda el telefono de quien la toca.
 *
 * Los botones no se quitan al tocarlos: se puede abrir otra vez, mandarla
 * por el otro, corregir el telefono (se guarda en la entrada) o deshacer.
 * Deshacer solo quita la marca de "Invitado": lo ya enviado no regresa.
 *
 * alCorregir(telefono): el telefono ya guardado. alCambiar: refrescar la lista.
 */
export default function InvitacionSinCita({ codigo, nombre, telefono, alCorregir, alCambiar }) {
  const { t, i18n } = useTranslation()

  // Por donde se abrio: null, 'sms' o 'whatsapp'.
  const [abierto, setAbierto] = useState(null)
  const [corrigiendo, setCorrigiendo] = useState(false)
  const [nuevo, setNuevo] = useState('')
  const [pais, setPais] = useState('US')
  const [tocado, setTocado] = useState(false)
  const [ocupado, setOcupado] = useState(false)
  const [error, setError] = useState(null)

  const envio = envioDe({ nombre, telefono })
  const sitio = globalThis.location?.origin ?? ''
  const revisado = normalizarTelefono(pais, nuevo)
  const errorTelefono = tocado ? mensajeTelefono(t, revisado, i18n.language) : undefined

  function marcar(medio) {
    marcarInvitada(hoyLocal(), envio.clave, medio !== null)
    setAbierto(medio)
    alCambiar?.()
  }

  function corregir() {
    //  Sin la lada, que ya la dice el pais: asi se lee completo.
    const actual = normalizarTelefono('US', telefono)
    setPais(actual.pais)
    setNuevo(actual.nacional ?? telefono)
    setTocado(false)
    setError(null)
    setCorrigiendo(true)
  }

  async function guardar(evento) {
    evento.preventDefault()
    setTocado(true)
    if (!revisado.valido) {
      document.getElementById('corregirTelefonoSinCita')?.focus()
      return
    }

    setOcupado(true)
    setError(null)
    try {
      const guardado = await corregirTelefonoSinCita(codigo, revisado.e164)
      //  Con otro numero la invitacion todavia no se manda.
      if (envioDe({ nombre, telefono: guardado })?.clave !== envio.clave) {
        marcarInvitada(hoyLocal(), envio.clave, false)
        setAbierto(null)
      }
      setCorrigiendo(false)
      alCorregir(guardado)
      alCambiar?.()
    } catch (e) {
      setError(e.message)
    } finally {
      setOcupado(false)
    }
  }

  if (corrigiendo) {
    return (
      <form className="mt-3 space-y-3 rounded-xl bg-principal/5 p-3 text-left" noValidate onSubmit={guardar}>
        <CampoTelefono
          alCambiarPais={setPais}
          alCambiarValor={setNuevo}
          apilado
          error={errorTelefono}
          etiqueta={t('sinCita.invitar.telefonoCorrecto')}
          id="corregirTelefonoSinCita"
          onBlur={() => setTocado(true)}
          pais={pais}
          valor={nuevo}
        />
        {error && (
          <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
            {t(`citas.errores.${error}`, { defaultValue: t('citas.errores.ERROR_DESCONOCIDO') })}
          </p>
        )}
        <div className="grid gap-2 sm:grid-cols-2">
          <button className={`${BOTON} bg-marca text-white disabled:opacity-60`} disabled={ocupado} type="submit">
            {ocupado ? t('sinCita.invitar.guardando') : t('sinCita.invitar.guardarTelefono')}
          </button>
          <button
            className={`${BOTON} border border-principal/30 bg-superficie text-principal`}
            onClick={() => setCorrigiendo(false)}
            type="button"
          >
            {t('sinCita.invitar.noCorregir')}
          </button>
        </div>
      </form>
    )
  }

  return (
    <div className="mt-3 rounded-xl bg-principal/5 p-3 text-left">
      {abierto ? (
        <>
          <p className="flex items-start gap-2 text-base font-semibold text-puede-pasar" role="status">
            <LuCircleCheck aria-hidden="true" className="mt-0.5 h-5 w-5 shrink-0" />
            <span className="min-w-0">
              {t(abierto === 'sms' ? 'sinCita.invitar.abiertoSms' : 'sinCita.invitar.abiertoWhatsapp', { telefono })}
            </span>
          </p>
          <p className="mt-2 text-base text-principal/80">{t('sinCita.invitar.otraVez')}</p>
        </>
      ) : (
        <p className="text-base font-semibold text-principal">{t('sinCita.invitar.pregunta')}</p>
      )}

      <div className="mt-2 grid gap-2 sm:grid-cols-2">
        <a
          className={`${BOTON} bg-marca text-white hover:brightness-110`}
          href={enlaceInvitacionSms(envio, hoyLocal(), sitio)}
          onClick={() => marcar('sms')}
        >
          <LuMessageSquareText aria-hidden="true" className="h-6 w-6 shrink-0" />
          <span className="min-w-0">{t('sinCita.invitar.porSms')}</span>
        </a>
        <a
          className={`${BOTON} bg-[#1F7A47] text-white hover:brightness-110`}
          href={enlaceInvitacion(envio, hoyLocal(), sitio)}
          onClick={() => marcar('whatsapp')}
          rel="noopener noreferrer"
          target="_blank"
        >
          <FaWhatsapp aria-hidden="true" className="h-6 w-6 shrink-0" />
          <span className="min-w-0">{t('sinCita.invitar.porWhatsapp')}</span>
        </a>
      </div>

      {!abierto && <p className="mt-1 text-chica text-principal/70">{t('sinCita.invitar.siNoQuiere')}</p>}

      <div className="mt-1 flex flex-wrap gap-x-5">
        <button className={ENLACE} onClick={corregir} type="button">
          <LuPencil aria-hidden="true" className="h-5 w-5 shrink-0" />
          <span className="min-w-0">{t('sinCita.invitar.corregir')}</span>
        </button>
        {abierto && (
          <button className={ENLACE} onClick={() => marcar(null)} type="button">
            <LuUndo2 aria-hidden="true" className="h-5 w-5 shrink-0" />
            <span className="min-w-0">{t('sinCita.invitar.deshacer')}</span>
          </button>
        )}
      </div>
      {abierto && <p className="text-chica text-principal/70">{t('sinCita.invitar.deshacerAyuda')}</p>}
    </div>
  )
}
