import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuDownload, LuKeyRound, LuRefreshCw } from 'react-icons/lu'
import HastaCodigo from './HastaCodigo'
import { dibujarCartelQr, urlDeTurno } from '../datos/cartelQr'
import { formatearHora } from '../datos/disponibilidad'
import { codigoHastaAPie, codigoTurnoAPie } from '../datos/filaAPie'
import { guardarImagen } from '../datos/imagenCita'
import { ORGANIZACION } from '../datos/organizacion'

const BOTON =
  'inline-flex min-h-12 items-center justify-center gap-2 rounded-xl border border-principal/25 bg-superficie px-4 text-base font-semibold text-principal transition hover:border-principal disabled:cursor-not-allowed disabled:opacity-50'

/**
 * En la Fila a pie de una fecha: el codigo del dia y el cartel del QR.
 *
 * El codigo del dia (seccion 43 de la base): con la casilla prendida, para
 * sacar turno en /turno hay que escribir 4 numeros que solo se ven en la
 * entrada (pizarron, o los dice la voluntaria). Asi nadie saca turno desde
 * su casa. Cada fecha tiene los suyos, al azar. Los turnos que da la
 * voluntaria no lo piden.
 *
 * Hasta que hora se pide (seccion 47): todo el dia, o hasta cierta hora;
 * despues cualquiera saca turno con el QR. abreEn ('2026-10-19T13:00') y
 * horaInicio ('14:00') son para avisar y para sugerir la hora.
 *
 * El cartel: el QR de /turno con el logo, listo para imprimir, con un
 * recuadro en blanco para escribir a mano el codigo de ese dia. Seccion 61:
 * con el codigo prendido, un segundo boton baja el cartel de este dia con
 * el codigo ya escrito.
 */
export default function CodigoDelDia({ fecha, abreEn = '', horaInicio = '' }) {
  const { t } = useTranslation()
  //  undefined: preguntando; null: no se pide; '1234': el codigo.
  const [codigo, setCodigo] = useState(undefined)
  const [disponible, setDisponible] = useState(true)
  const [ocupado, setOcupado] = useState(false)
  const [error, setError] = useState(null)
  const [cartel, setCartel] = useState(null)
  //  Hasta que hora se pide. undefined: preguntando; null: todo el dia;
  //  '13:00:00'. false: no se pudo saber (la base todavia no lo tiene).
  const [hasta, setHasta] = useState(undefined)
  //  Lo que se escogio y todavia no se guarda (null: lo guardado).
  const [borrador, setBorrador] = useState(null)
  const [horaGuardada, setHoraGuardada] = useState(false)

  useEffect(() => {
    let vigente = true
    codigoHastaAPie(fecha)
      .then((actual) => {
        if (vigente) setHasta(actual ?? null)
      })
      .catch((e) => {
        if (!vigente) return
        if (e.message !== 'FUNCION_NO_INSTALADA') setError(e.message)
        setHasta(false)
      })
    return () => {
      vigente = false
    }
  }, [fecha])

  const guardado = { conHora: Boolean(hasta), hasta: hasta ? String(hasta).slice(0, 5) : '' }
  const vista = borrador ?? guardado
  const hayCambio =
    Boolean(borrador) && (vista.conHora !== guardado.conHora || (vista.conHora && vista.hasta !== guardado.hasta))

  async function guardarHasta() {
    setOcupado(true)
    setError(null)
    try {
      setHasta((await codigoHastaAPie(fecha, { cambiar: true, hasta: vista.conHora ? vista.hasta : null })) ?? null)
      setBorrador(null)
      setHoraGuardada(true)
    } catch (e) {
      setError(e.message)
    } finally {
      setOcupado(false)
    }
  }

  useEffect(() => {
    let vigente = true
    codigoTurnoAPie(fecha)
      .then((actual) => {
        if (vigente) setCodigo(actual ?? null)
      })
      .catch((e) => {
        if (!vigente) return
        //  La base todavia no lo tiene: no se ofrece.
        if (e.message === 'FUNCION_NO_INSTALADA') setDisponible(false)
        else setError(e.message)
        setCodigo(null)
      })
    return () => {
      vigente = false
    }
  }, [fecha])

  async function cambiar(opciones) {
    setOcupado(true)
    setError(null)
    try {
      setCodigo((await codigoTurnoAPie(fecha, opciones)) ?? null)
    } catch (e) {
      setError(e.message)
    } finally {
      setOcupado(false)
    }
  }

  //  conCodigo: el de este dia, con el codigo ya escrito en el recuadro.
  async function descargarCartel(conCodigo = false) {
    setCartel('dibujando')
    try {
      const blob = await dibujarCartelQr({
        url: urlDeTurno(),
        mensaje: t('codigoDelDia.cartel.mensaje'),
        programa: ORGANIZACION.programa,
        iglesia: ORGANIZACION.iglesia,
        recuadro: t('codigoDelDia.cartel.recuadro'),
        valorRecuadro: conCodigo && codigo ? codigo : '',
      })
      const nombre = conCodigo && codigo ? `cajita-cartel-turnos-${fecha}.png` : 'cajita-cartel-turnos-a-pie.png'
      const resultado = await guardarImagen(blob, nombre)
      setCartel(resultado === 'descargada' ? 'descargada' : null)
    } catch {
      setCartel('error')
    }
  }

  return (
    <div className="mt-4 space-y-3 rounded-xl border border-principal/15 p-3">
      {disponible && (
        <div>
          <label className="flex min-h-12 items-center gap-3 text-base font-semibold text-principal">
            <input
              checked={Boolean(codigo)}
              className="h-6 w-6 shrink-0 accent-principal"
              disabled={ocupado || codigo === undefined}
              onChange={(e) => cambiar({ activo: e.target.checked })}
              type="checkbox"
            />
            {t('codigoDelDia.casilla')}
          </label>
          <p className="text-base text-principal/70">{t('codigoDelDia.ayuda')}</p>

          {codigo && (
            <div className="aparecer mt-2 flex flex-wrap items-center justify-between gap-2 rounded-xl border-2 border-dashed border-accion bg-accion/10 px-3 py-2">
              <span className="inline-flex items-center gap-2 text-base font-semibold text-principal">
                <LuKeyRound aria-hidden="true" className="h-5 w-5 text-accion" />
                <span className="min-w-0">{t('codigoDelDia.esteDia')}</span>
              </span>
              <span className="font-titulo text-4xl font-bold tracking-[0.3em] text-principal">{codigo}</span>
              <button
                className="inline-flex min-h-12 items-center gap-1.5 text-base font-semibold text-principal underline underline-offset-4 disabled:opacity-50"
                disabled={ocupado}
                onClick={() => cambiar({ activo: true, nuevo: true })}
                type="button"
              >
                <LuRefreshCw aria-hidden="true" className="h-4 w-4" />
                <span className="min-w-0">{t('codigoDelDia.otro')}</span>
              </button>
            </div>
          )}

          {codigo && hasta !== undefined && hasta !== false && (
            <div className="mt-3 space-y-2">
              <p className="text-base font-semibold text-principal">
                {hasta
                  ? t('codigoDelDia.hasta.sePideHasta', { hora: formatearHora(hasta) })
                  : t('codigoDelDia.hasta.sePideTodoElDia')}
              </p>
              <HastaCodigo
                abreEn={abreEn}
                alCambiar={(valor) => {
                  setBorrador(valor)
                  setHoraGuardada(false)
                }}
                conHora={vista.conHora}
                disabled={ocupado}
                fecha={fecha}
                hasta={vista.hasta}
                id={fecha}
                sugerida={horaInicio}
              />
              {hayCambio && (
                <button
                  className={BOTON}
                  disabled={ocupado || (vista.conHora && !vista.hasta)}
                  onClick={guardarHasta}
                  type="button"
                >
                  {t('codigoDelDia.hasta.guardar')}
                </button>
              )}
              {horaGuardada && !hayCambio && (
                <p className="text-base font-semibold text-puede-pasar" role="status">
                  {t('codigoDelDia.hasta.guardada')}
                </p>
              )}
            </div>
          )}

          {error && (
            <p className="mt-2 rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
              {t(`diasAdmin.errores.${error}`, { defaultValue: t('codigoDelDia.error') })}
            </p>
          )}
        </div>
      )}

      <div>
        <div className="flex flex-wrap gap-2">
          <button className={BOTON} disabled={cartel === 'dibujando'} onClick={() => descargarCartel(false)} type="button">
            <LuDownload aria-hidden="true" className="h-5 w-5 text-accion" />
            <span className="min-w-0">{cartel === 'dibujando' ? t('codigoDelDia.cartel.dibujando') : t('codigoDelDia.cartel.boton')}</span>
          </button>
          {codigo && (
            <button className={BOTON} disabled={cartel === 'dibujando'} onClick={() => descargarCartel(true)} type="button">
              <LuDownload aria-hidden="true" className="h-5 w-5 text-accion" />
              <span className="min-w-0">{t('codigoDelDia.cartel.botonDelDia')}</span>
            </button>
          )}
        </div>
        <p className="mt-1 text-base text-principal/70">
          {codigo ? t('codigoDelDia.cartel.ayudaConCodigo') : t('codigoDelDia.cartel.ayuda')}
        </p>
        {cartel === 'descargada' && (
          <p className="mt-1 text-base font-semibold text-puede-pasar" role="status">
            {t('codigoDelDia.cartel.listo')}
          </p>
        )}
        {cartel === 'error' && (
          <p className="mt-1 text-base text-ya-recibio" role="alert">
            {t('codigoDelDia.cartel.error')}
          </p>
        )}
      </div>
    </div>
  )
}
