import { useEffect, useMemo, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuCalendarPlus, LuCircleCheck } from 'react-icons/lu'
import Boton from './Boton'
import Campo from './Campo'
import { Cargando, EsqueletoLineas } from './Esqueleto'
import ResumenPlantilla from './ResumenPlantilla'
import Tarjeta from './Tarjeta'
import { listarPlantillasDia } from '../datos/diasEntrega'
import { formatearFechaHora, formatearHora } from '../datos/disponibilidad'
import { fechaLarga } from '../datos/incidencias'
import {
  MOTIVO_MAX,
  armarMes,
  calendarioDelMes,
  crearMes,
  diaDeEntrega,
  diaDesdePlantilla,
  fechasDelMes,
  hoySanDiego,
  mesesParaEscoger,
  nombreDelMes,
  plantillaPropuesta,
} from '../datos/mesDeEntregas'
import { plantillaValida } from '../datos/plantilla'

const ESTILO_SELECT =
  'min-h-14 w-full rounded-xl border border-principal/25 bg-superficie px-3 text-base text-principal shadow-sm outline-none focus:border-principal focus:ring-4 focus:ring-principal/15'

const BOTON_CANCELAR =
  'inline-flex min-h-14 w-full items-center justify-center rounded-xl border border-principal/25 bg-superficie px-4 text-base font-bold text-principal transition hover:border-principal'

//  Las que ya estan en la base: con entrega (aunque luego se cancelara).
const yaCreada = (renglon) => renglon && renglon.tipo !== 'sin_entrega'

/**
 * «Crear el mes» (seccion 63, docs/creacion-mensual.md): todos los lunes y
 * jueves que faltan del mes, de una vez. Los lunes salen con una plantilla
 * y los jueves con otra; el dia que no hay entrega se despalomea y se
 * escribe por que (la gente lo ve como aviso). Las fechas que ya existen
 * no se tocan. Todo o nada: si una falla, no se crea ninguna.
 *
 * alCrear({ creadas, sin_entrega }), alCancelar().
 */
export default function CrearMes({ alCrear, alCancelar }) {
  const { t, i18n } = useTranslation()
  const idioma = i18n.language
  const hoy = useMemo(() => hoySanDiego(), [])
  const meses = useMemo(() => mesesParaEscoger(hoy), [hoy])

  //  Si este mes ya no tiene lunes ni jueves, se propone el que sigue.
  const [mes, setMes] = useState(() => meses.find((m) => fechasDelMes(m, hoy).length > 0) ?? meses[0])
  //  undefined: buscando. false: no se pudieron leer.
  const [plantillas, setPlantillas] = useState(undefined)
  const [idLunes, setIdLunes] = useState('')
  const [idJueves, setIdJueves] = useState('')
  //  Lo que ya tiene el mes: Map(fecha -> renglon). undefined: buscando.
  //  { error }: no se pudo leer.
  const [existentes, setExistentes] = useState(undefined)
  //  { [fecha]: { incluida, motivo } }
  const [renglones, setRenglones] = useState({})
  const [guardando, setGuardando] = useState(false)
  //  { codigo, fecha }
  const [error, setError] = useState(null)

  useEffect(() => {
    let vigente = true
    listarPlantillasDia()
      .then((lista) => {
        if (!vigente) return
        const validas = lista.filter((p) => plantillaValida(p.datos))
        setPlantillas(validas)
        setIdLunes(plantillaPropuesta(validas, 'lunes') ?? '')
        setIdJueves(plantillaPropuesta(validas, 'jueves') ?? '')
      })
      .catch(() => {
        if (vigente) setPlantillas(false)
      })
    return () => {
      vigente = false
    }
  }, [])

  const fechas = useMemo(() => fechasDelMes(mes, hoy), [mes, hoy])

  useEffect(() => {
    let vigente = true
    calendarioDelMes(mes)
      .then((lista) => {
        if (!vigente) return
        const mapa = new Map(lista.map((r) => [r.fecha, r]))
        setExistentes(mapa)
        //  Todo palomeado, salvo los dias sin entrega que ya se habian puesto.
        const nuevos = {}
        for (const fecha of fechas) {
          const r = mapa.get(fecha)
          if (yaCreada(r)) continue
          nuevos[fecha] = r ? { incluida: false, motivo: r.motivo ?? '' } : { incluida: true, motivo: '' }
        }
        setRenglones(nuevos)
      })
      .catch((e) => {
        if (vigente) setExistentes({ error: e.message })
      })
    return () => {
      vigente = false
    }
  }, [mes, fechas])

  const porDia = {
    lunes: plantillas ? plantillas.find((p) => p.id === idLunes) : null,
    jueves: plantillas ? plantillas.find((p) => p.id === idJueves) : null,
  }
  const editables = fechas.filter((f) => renglones[f])
  const incluidas = editables.filter((f) => renglones[f].incluida).length
  const sinEntrega = editables.length - incluidas

  function cambiarMes(nuevo) {
    setMes(nuevo)
    setExistentes(undefined)
    setError(null)
  }

  function cambiar(fecha, cambio) {
    setError(null)
    setRenglones((actual) => ({ ...actual, [fecha]: { ...actual[fecha], ...cambio } }))
  }

  async function crear() {
    const { dias, sinEntrega: sin, problema } = armarMes(
      editables.map((fecha) => ({ fecha, ...renglones[fecha] })),
      { lunes: porDia.lunes?.datos ?? null, jueves: porDia.jueves?.datos ?? null },
    )
    if (problema) {
      setError(problema)
      return
    }
    setGuardando(true)
    setError(null)
    try {
      alCrear(await crearMes({ dias, sinEntrega: sin }))
    } catch (e) {
      setError({ codigo: e.message, fecha: e.fecha ?? null, deLaBase: true })
      setGuardando(false)
    }
  }

  const mensajeError = (codigo) =>
    t(`diasAdmin.mes.errores.${codigo}`, {
      defaultValue: t(`diasAdmin.errores.${codigo}`, { defaultValue: t('diasAdmin.mes.errores.ERROR_DESCONOCIDO') }),
    })

  //  Lo que trae la fecha con su plantilla, en un renglon.
  function detalle(fecha) {
    const plantilla = porDia[diaDeEntrega(fecha)]
    if (!plantilla) return t('diasAdmin.mes.sinPlantillaDia')
    const dia = diaDesdePlantilla(fecha, plantilla.datos)
    return dia.abre_en
      ? t('diasAdmin.mes.conPlantilla', { nombre: plantilla.nombre, cuando: formatearFechaHora(dia.abre_en, idioma) })
      : t('diasAdmin.mes.conPlantillaAPie', { nombre: plantilla.nombre, hora: formatearHora(dia.a_pie.hora) })
  }

  return (
    <Tarjeta className="aparecer space-y-4">
      <div>
        <h2 className="text-xl font-bold">{t('diasAdmin.mes.titulo')}</h2>
        <p className="text-base text-principal/80">{t('diasAdmin.mes.ayuda')}</p>
      </div>

      {plantillas === undefined && (
        <Cargando texto={t('diasAdmin.plantillas.cargando')}>
          <EsqueletoLineas lineas={3} />
        </Cargando>
      )}

      {plantillas === false && (
        <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
          {mensajeError('ERROR_DESCONOCIDO')}
        </p>
      )}

      {plantillas && plantillas.length === 0 && (
        <p className="rounded-xl bg-accion/15 p-3 text-base text-principal" role="status">
          {t('diasAdmin.mes.sinPlantillas')}
        </p>
      )}

      {plantillas && plantillas.length > 0 && (
        <>
          <label className="flex flex-col gap-2" htmlFor="mesACrear">
            <span className="text-base font-semibold text-principal">{t('diasAdmin.mes.mes')}</span>
            <select className={ESTILO_SELECT} id="mesACrear" onChange={(e) => cambiarMes(e.target.value)} value={mes}>
              {meses.map((m) => (
                <option key={m} value={m}>
                  {nombreDelMes(m, idioma)}
                </option>
              ))}
            </select>
          </label>

          <div className="grid gap-4 sm:grid-cols-2">
            {[
              ['lunes', idLunes, setIdLunes],
              ['jueves', idJueves, setIdJueves],
            ].map(([dia, valor, poner]) => (
              <div className="space-y-2" key={dia}>
                <label className="flex flex-col gap-2" htmlFor={`plantilla-${dia}`}>
                  <span className="text-base font-semibold text-principal">{dia === 'lunes' ? t('diasAdmin.mes.plantillaLunes') : t('diasAdmin.mes.plantillaJueves')}</span>
                  <select
                    className={ESTILO_SELECT}
                    id={`plantilla-${dia}`}
                    onChange={(e) => {
                      setError(null)
                      poner(e.target.value)
                    }}
                    value={valor}
                  >
                    {plantillas.map((p) => (
                      <option key={p.id} value={p.id}>
                        {p.nombre}
                      </option>
                    ))}
                  </select>
                </label>
                {porDia[dia] && <ResumenPlantilla datos={porDia[dia].datos} />}
              </div>
            ))}
          </div>

          <section className="space-y-2">
            <h3 className="text-lg font-bold text-principal">{t('diasAdmin.mes.fechas', { mes: nombreDelMes(mes, idioma) })}</h3>

            {existentes === undefined && (
              <Cargando texto={t('diasAdmin.mes.cargando')}>
                <EsqueletoLineas lineas={4} />
              </Cargando>
            )}

            {existentes?.error && (
              <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
                {mensajeError(existentes.error)}
              </p>
            )}

            {existentes instanceof Map && fechas.length === 0 && (
              <p className="text-base text-principal">{t('diasAdmin.mes.nadaQueCrear')}</p>
            )}

            {existentes instanceof Map && fechas.length > 0 && (
              <ul className="space-y-2">
                {fechas.map((fecha) => {
                  const larga = fechaLarga(fecha, idioma)
                  if (!renglones[fecha]) {
                    return (
                      <li
                        className="flex min-h-14 flex-wrap items-center gap-x-3 gap-y-1 rounded-xl bg-principal/5 px-4 py-2"
                        key={fecha}
                      >
                        <LuCircleCheck aria-hidden="true" className="h-6 w-6 shrink-0 text-puede-pasar" />
                        <span className="min-w-0 text-base font-semibold text-principal">{larga}</span>
                        <span className="ml-auto text-base text-principal/70">{t('diasAdmin.mes.yaCreada')}</span>
                      </li>
                    )
                  }
                  const { incluida, motivo } = renglones[fecha]
                  const conError = error?.fecha === fecha
                  return (
                    <li
                      className={`space-y-2 rounded-xl border-2 p-3 ${
                        conError ? 'border-ya-recibio' : incluida ? 'border-principal/20' : 'border-ya-recibio/40 bg-ya-recibio/5'
                      }`}
                      key={fecha}
                    >
                      <label className="flex min-h-12 cursor-pointer items-start gap-3" htmlFor={`incluir-${fecha}`}>
                        <input
                          checked={incluida}
                          className="mt-1 h-6 w-6 shrink-0 accent-principal"
                          id={`incluir-${fecha}`}
                          onChange={(e) => cambiar(fecha, { incluida: e.target.checked })}
                          type="checkbox"
                        />
                        <span className="min-w-0">
                          <span className="block text-base font-bold text-principal">{larga}</span>
                          <span className="block text-base text-principal/80">
                            {incluida ? detalle(fecha) : t('diasAdmin.mes.sinEntrega')}
                          </span>
                        </span>
                      </label>
                      {!incluida && (
                        <Campo
                          error={conError && error.codigo === 'MOTIVO_INVALIDO' ? mensajeError('MOTIVO_INVALIDO') : null}
                          etiqueta={t('diasAdmin.mes.motivo')}
                          id={`motivo-${fecha}`}
                          maxLength={MOTIVO_MAX}
                          onChange={(e) => cambiar(fecha, { motivo: e.target.value })}
                          placeholder={t('diasAdmin.mes.motivoEjemplo')}
                          value={motivo}
                        />
                      )}
                    </li>
                  )
                })}
              </ul>
            )}

            {existentes instanceof Map && fechas.length > 0 && editables.length === 0 && (
              <p className="text-base font-semibold text-puede-pasar" role="status">
                {t('diasAdmin.mes.todasCreadas')}
              </p>
            )}
          </section>

          {editables.length > 0 && (
            <p className="text-base font-semibold text-principal" role="status">
              {t('diasAdmin.mes.resumen', { count: incluidas })}
              {sinEntrega > 0 && ` ${t('diasAdmin.mes.resumenSinEntrega', { count: sinEntrega })}`}
            </p>
          )}
          {editables.length > 0 && <p className="text-base text-principal/80">{t('diasAdmin.mes.motivoAyuda')}</p>}
        </>
      )}

      {error && (
        <p className="rounded-xl bg-ya-recibio/10 p-3 text-base font-semibold text-ya-recibio" role="alert">
          {error.fecha ? `${fechaLarga(error.fecha, idioma)}: ` : ''}
          {mensajeError(error.codigo)}
          {error.deLaBase && ` ${t('diasAdmin.mes.ningunaCreada')}`}
        </p>
      )}

      <div className="flex flex-col gap-3 sm:flex-row">
        {plantillas && plantillas.length > 0 && existentes instanceof Map && editables.length > 0 && (
          <Boton className="sm:w-auto sm:px-6" disabled={guardando} onClick={crear}>
            <LuCalendarPlus aria-hidden="true" className="h-5 w-5" />
            <span className="min-w-0">{guardando ? t('diasAdmin.mes.creando') : t('diasAdmin.mes.crear')}</span>
          </Boton>
        )}
        <button className={`${BOTON_CANCELAR} sm:w-auto sm:px-6`} disabled={guardando} onClick={alCancelar} type="button">
          {t('diasAdmin.cancelar')}
        </button>
      </div>
    </Tarjeta>
  )
}
