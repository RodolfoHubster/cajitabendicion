import { useEffect, useMemo, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuDownload, LuTriangleAlert } from 'react-icons/lu'
import Boton from './Boton'
import { Cargando, EsqueletoLineas } from './Esqueleto'
import Tarjeta from './Tarjeta'
import { guardarImagen } from '../datos/imagenCita'
import {
  calendarioDelMes,
  datosDelCalendario,
  dibujarCalendario,
  hoySanDiego,
  mesesParaEscoger,
  nombreArchivoCalendario,
  nombreDelMes,
  textosDelCalendario,
} from '../datos/mesDeEntregas'

const ESTILO_SELECT =
  'min-h-14 w-full rounded-xl border border-principal/25 bg-superficie px-3 text-base text-principal shadow-sm outline-none focus:border-principal focus:ring-4 focus:ring-principal/15'

const BOTON_CANCELAR =
  'inline-flex min-h-14 w-full items-center justify-center rounded-xl border border-principal/25 bg-superficie px-4 text-base font-bold text-principal transition hover:border-principal'

/**
 * El calendario del mes para el equipo (seccion 63): una imagen con todas
 * las fechas, el codigo a pie de cada dia, los dias sin entrega y cuando
 * abren las citas. Lo que antes se armaba a mano cada mes. Lleva los
 * codigos a pie: es solo para el equipo, por eso el aviso.
 *
 * alCerrar().
 */
export default function CalendarioDelMes({ alCerrar }) {
  const { t, i18n } = useTranslation()
  const idioma = i18n.language
  const hoy = useMemo(() => hoySanDiego(), [])
  const meses = useMemo(() => mesesParaEscoger(hoy), [hoy])
  const [mes, setMes] = useState(meses[0])
  //  undefined: armando. { error }: no se pudo. { renglones, blob, url }: lista.
  const [imagen, setImagen] = useState(undefined)
  //  null, 'guardando', 'descargada' o 'error'.
  const [guardado, setGuardado] = useState(null)

  useEffect(() => {
    let vigente = true
    let url = null

    calendarioDelMes(mes)
      .then(async (renglones) => {
        if (!vigente) return
        if (renglones.length === 0) {
          setImagen({ renglones, blob: null, url: null })
          return
        }
        const datos = datosDelCalendario(renglones, mes, hoy)
        const blob = await dibujarCalendario({ datos, textos: textosDelCalendario(t, datos, mes, idioma) })
        if (!vigente) return
        url = URL.createObjectURL(blob)
        setImagen({ renglones, blob, url })
      })
      .catch((e) => {
        if (vigente) setImagen({ error: e.message })
      })

    return () => {
      vigente = false
      if (url) URL.revokeObjectURL(url)
    }
  }, [mes, hoy, t, idioma])

  function cambiarMes(nuevo) {
    setMes(nuevo)
    setImagen(undefined)
    setGuardado(null)
  }

  async function guardar() {
    setGuardado('guardando')
    try {
      const resultado = await guardarImagen(imagen.blob, nombreArchivoCalendario(mes))
      setGuardado(resultado === 'descargada' ? 'descargada' : null)
    } catch {
      setGuardado('error')
    }
  }

  return (
    <Tarjeta className="aparecer space-y-4">
      <div>
        <h2 className="text-xl font-bold">{t('diasAdmin.calendario.titulo')}</h2>
        <p className="text-base text-principal/80">{t('diasAdmin.calendario.ayuda')}</p>
      </div>

      <p className="flex items-start gap-2 rounded-xl bg-accion/15 p-3 text-base font-semibold text-principal" role="note">
        <LuTriangleAlert aria-hidden="true" className="mt-0.5 h-5 w-5 shrink-0 text-accion" />
        <span className="min-w-0">{t('diasAdmin.calendario.aviso')}</span>
      </p>

      <label className="flex flex-col gap-2" htmlFor="mesDelCalendario">
        <span className="text-base font-semibold text-principal">{t('diasAdmin.mes.mes')}</span>
        <select className={ESTILO_SELECT} id="mesDelCalendario" onChange={(e) => cambiarMes(e.target.value)} value={mes}>
          {meses.map((m) => (
            <option key={m} value={m}>
              {nombreDelMes(m, idioma)}
            </option>
          ))}
        </select>
      </label>

      {imagen === undefined && (
        <Cargando texto={t('diasAdmin.calendario.cargando')}>
          <EsqueletoLineas lineas={4} />
        </Cargando>
      )}

      {imagen?.error && (
        <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
          {t(`diasAdmin.mes.errores.${imagen.error}`, { defaultValue: t('diasAdmin.mes.errores.ERROR_DESCONOCIDO') })}
        </p>
      )}

      {imagen?.renglones && imagen.renglones.length === 0 && (
        <p className="text-base text-principal">{t('diasAdmin.calendario.sinFechas')}</p>
      )}

      {imagen?.url && (
        <img
          alt={t('diasAdmin.calendario.vista', { mes: nombreDelMes(mes, idioma) })}
          className="aparecer w-full rounded-xl ring-1 ring-principal/15"
          src={imagen.url}
        />
      )}

      {guardado === 'descargada' && (
        <p className="text-base font-semibold text-puede-pasar" role="status">
          {t('diasAdmin.calendario.descargada')}
        </p>
      )}
      {guardado === 'error' && (
        <p className="text-base font-semibold text-ya-recibio" role="alert">
          {t('diasAdmin.mes.errores.ERROR_DESCONOCIDO')}
        </p>
      )}

      <div className="flex flex-col gap-3 sm:flex-row">
        {imagen?.blob && (
          <Boton className="sm:w-auto sm:px-6" disabled={guardado === 'guardando'} onClick={guardar}>
            <LuDownload aria-hidden="true" className="h-5 w-5" />
            <span className="min-w-0">
              {guardado === 'guardando' ? t('diasAdmin.calendario.preparando') : t('diasAdmin.calendario.guardar')}
            </span>
          </Boton>
        )}
        <button className={`${BOTON_CANCELAR} sm:w-auto sm:px-6`} onClick={alCerrar} type="button">
          {t('diasAdmin.calendario.cerrar')}
        </button>
      </div>
    </Tarjeta>
  )
}
