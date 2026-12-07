import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { FaWheelchair } from 'react-icons/fa6'
import { LuChevronRight, LuClock, LuCrown, LuMonitor, LuSmartphone, LuStar } from 'react-icons/lu'
import { EsqueletoLista } from './Esqueleto'
import Paginacion from './Paginacion'
import { BORDE_ORO, FONDO_ORO } from './SelloVip'
import Tarjeta from './Tarjeta'
import { aFechaLocal, formatearHora, horaSanDiego, sumarDias } from '../datos/disponibilidad'
import { TAMANOS_PAGINA, paginar } from '../datos/filtros'
import { hoyLocal } from '../datos/panel'
import { personasRecientes, recientesPorDia } from '../datos/personas'

const ICONO_ORIGEN = { sola: LuSmartphone, panel: LuMonitor, pase: LuStar }

/**
 * Personas, antes de buscar (seccion 61, 4 de diciembre de 2026): los
 * ultimos que se registraron, lo mas nuevo arriba y por dia. Para llevar la
 * cuenta de quien va llegando: a que hora, de donde, para cuando es su
 * cita y si se registro sola o la registraron en el panel. Al tocar a
 * alguien se abre su ficha.
 *
 * recarga: cambia despues de agregar a alguien. alAbrir(codigo).
 */
export default function RegistrosRecientes({ recarga = 0, alAbrir }) {
  const { t, i18n } = useTranslation()
  const [filas, setFilas] = useState(null)
  const [fallo, setFallo] = useState(null)
  const [pagina, setPagina] = useState(1)
  const [porPagina, setPorPagina] = useState(TAMANOS_PAGINA[0])

  useEffect(() => {
    let vigente = true
    personasRecientes(200)
      .then((lista) => {
        if (!vigente) return
        setFilas(lista)
        setFallo(null)
      })
      .catch((e) => {
        if (vigente) setFallo(e.message)
      })
    return () => {
      vigente = false
    }
  }, [recarga])

  const hoy = hoyLocal()
  const ayer = sumarDias(hoy, -1)
  const nombreDia = (dia) =>
    dia === hoy
      ? t('personas.recientes.hoy')
      : dia === ayer
        ? t('personas.recientes.ayer')
        : new Intl.DateTimeFormat(i18n.language, { weekday: 'long', day: 'numeric', month: 'long' }).format(
            aFechaLocal(dia),
          )
  const fechaCorta = (dia) =>
    new Intl.DateTimeFormat(i18n.language, { weekday: 'short', day: 'numeric', month: 'short' }).format(aFechaLocal(dia))

  function textoCita(fila) {
    if (!fila.cita_fecha) return fila.pase_activo ? t('personas.recientes.soloPase') : t('personas.recientes.sinCita')
    const dia = fechaCorta(fila.cita_fecha)
    const texto =
      fila.cita_fila === 'a_pie'
        ? t('personas.recientes.citaAPie', { dia })
        : t('personas.recientes.cita', { dia, hora: formatearHora(fila.cita_hora) })
    return fila.cita_estado && fila.cita_estado !== 'reservada'
      ? `${texto} (${t(`panel.estado.${fila.cita_estado}`, { defaultValue: fila.cita_estado })})`
      : texto
  }

  //  Quien la registro desde el panel: lo de antes de la @, para que quepa.
  const quien = (correo) => String(correo ?? '').split('@')[0]

  if (fallo && !filas) {
    return (
      <Tarjeta>
        <p className="text-base text-principal/80">{t('personas.recientes.error')}</p>
      </Tarjeta>
    )
  }

  if (!filas) {
    return (
      <Tarjeta>
        <EsqueletoLista filas={4} texto={t('personas.recientes.cargando')} />
      </Tarjeta>
    )
  }

  //  Cuantos van cada dia, de toda la lista (no solo de esta pagina).
  const porDia = new Map(recientesPorDia(filas).map(({ dia, filas: delDia }) => [dia, delDia.length]))
  const paginaActual = paginar(filas, pagina, porPagina)

  return (
    <Tarjeta>
      <h2 className="flex scroll-mt-24 items-center gap-2 text-xl font-bold text-principal" id="registros-recientes">
        <LuClock aria-hidden="true" className="h-6 w-6 shrink-0 text-accion" />
        <span className="min-w-0">{t('personas.recientes.titulo')}</span>
      </h2>
      <p className="mb-2 text-base text-principal/70">{t('personas.recientes.ayuda')}</p>

      {filas.length === 0 ? (
        <p className="text-base">{t('personas.recientes.sinRegistros')}</p>
      ) : (
        recientesPorDia(paginaActual.filas).map(({ dia, filas: delDia }) => (
          <section className="mt-4" key={dia}>
            <h3 className="border-b-2 border-principal/15 pb-1 text-base font-bold text-principal first-letter:uppercase">
              {nombreDia(dia)}
              <span className="font-semibold text-principal/70">
                {' · '}
                {t('personas.recientes.cuantos', { count: porDia.get(dia) ?? delDia.length })}
              </span>
            </h3>
            <ul className="divide-y divide-principal/10">
              {delDia.map((fila) => {
                const Icono = ICONO_ORIGEN[fila.origen] ?? LuMonitor
                return (
                  <li key={fila.codigo_corto}>
                    <button
                      className="flex min-h-16 w-full items-start gap-3 rounded-xl px-1 py-2 text-left transition hover:bg-principal/5"
                      onClick={() => alAbrir?.(fila.codigo_corto)}
                      type="button"
                    >
                      <span className="w-[4.75rem] shrink-0 pt-0.5 text-base font-semibold tabular-nums text-principal/70">
                        {horaSanDiego(fila.registrada_en)}
                      </span>
                      <span className="min-w-0 flex-1">
                        <span className="flex flex-wrap items-center gap-x-2 gap-y-1">
                          <span className="text-lg font-bold text-principal">{fila.nombre}</span>
                          <span className="font-titulo text-base font-bold tracking-wide text-principal/80">
                            {fila.codigo_corto}
                          </span>
                          {fila.vip && (
                            <span
                              className={`inline-flex items-center gap-1 rounded-full border ${BORDE_ORO} ${FONDO_ORO} px-2 text-chica font-bold text-principal`}
                            >
                              <LuCrown aria-hidden="true" className="h-4 w-4 text-[#B8860B]" />
                              VIP
                            </span>
                          )}
                          {fila.preferente && (
                            <span className="inline-flex items-center gap-1 rounded-full border border-principal px-2 text-chica font-bold text-principal">
                              <FaWheelchair aria-hidden="true" className="h-4 w-4" />
                              <span className="min-w-0">{t('preferente.etiqueta')}</span>
                            </span>
                          )}
                        </span>
                        <span className="block text-base text-principal/80">
                          {[fila.ciudad, textoCita(fila)].filter(Boolean).join(' · ')}
                        </span>
                        <span className="mt-1 inline-flex items-center gap-1 rounded-full bg-principal/10 px-2 text-chica font-semibold text-principal">
                          <Icono aria-hidden="true" className="h-4 w-4 shrink-0" />
                          <span className="min-w-0">
                            {t(`personas.recientes.origen.${fila.origen}`, {
                              defaultValue: t('personas.recientes.origen.panel'),
                            })}
                            {fila.origen !== 'sola' && fila.registro_por && ` (${quien(fila.registro_por)})`}
                          </span>
                        </span>
                      </span>
                      <LuChevronRight aria-hidden="true" className="mt-1 h-6 w-6 shrink-0 text-principal/70" />
                    </button>
                  </li>
                )
              })}
            </ul>
          </section>
        ))
      )}

      {filas.length > TAMANOS_PAGINA[0] && (
        <Paginacion
          alCambiarPagina={setPagina}
          alCambiarPorPagina={(tamano) => {
            setPorPagina(tamano)
            setPagina(1)
          }}
          ancla="registros-recientes"
          id="recientes"
          porPagina={porPagina}
          resultado={paginaActual}
        />
      )}
    </Tarjeta>
  )
}
