import { useCallback, useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuBan, LuPrinter, LuTicket } from 'react-icons/lu'
import AsignarTarjeta from '../../componentes/AsignarTarjeta'
import Boton from '../../componentes/Boton'
import Campo from '../../componentes/Campo'
import { EsqueletoLista } from '../../componentes/Esqueleto'
import Selector from '../../componentes/Selector'
import Tarjeta from '../../componentes/Tarjeta'
import TarjetaImpresa from '../../componentes/TarjetaImpresa'
import {
  ESTADOS_TARJETA,
  MAX_TARJETAS,
  POR_HOJA,
  anularTarjeta,
  contarTarjetas,
  crearTarjetas,
  enHojas,
  horaImpresa,
  horasParaTarjeta,
  listarTarjetas,
  normalizarCodigoTarjeta,
  qrDeTarjeta,
} from '../../datos/tarjetas'

/**
 * Tarjetas impresas con QR (seccion 66). Solo administradores.
 *
 *   1. Imprimir: tipo (FASTPASS o de cita con su hora) y cuantas hojas de 8.
 *      Se crean en blanco y sale la hoja carta lista para imprimir.
 *   2. Asignar por su T-, si el QR no se deja leer (lo normal es escanearla
 *      en Escanear).
 *   3. La lista: en blanco, asignadas, ya no sirven. Volver a imprimir las
 *      que siguen en blanco, y anular una que se perdio.
 *
 * Al imprimir sale solo la hoja (.solo-imprimir en index.css).
 */

const HOJAS = [1, 2, 3, 4, 5]

export default function Tarjetas() {
  const { t } = useTranslation()
  const [tipo, setTipo] = useState('fastpass')
  const [hora, setHora] = useState('15:05')
  const [hojas, setHojas] = useState(1)
  const [paraImprimir, setParaImprimir] = useState(null)
  const [lista, setLista] = useState(null)
  const [filtro, setFiltro] = useState('SIN_ASIGNAR')
  const [codigo, setCodigo] = useState('')
  const [asignando, setAsignando] = useState(null)
  const [aviso, setAviso] = useState(null)
  const [error, setError] = useState(null)
  const [ocupado, setOcupado] = useState(false)

  const cargar = useCallback(() => {
    listarTarjetas()
      .then(setLista)
      .catch((e) => {
        setLista([])
        setError(e.message)
      })
  }, [])

  useEffect(() => {
    cargar()
  }, [cargar])

  //  Les dibuja su QR y las deja listas en la hoja.
  async function preparar(tarjetas) {
    const conQr = await Promise.all(tarjetas.map(async (x) => ({ ...x, qr: await qrDeTarjeta(x.token) })))
    setParaImprimir(conQr)
    //  Que se vea la hoja: esta abajo de todo.
    requestAnimationFrame(() => document.getElementById('hoja-tarjetas')?.scrollIntoView({ behavior: 'smooth' }))
  }

  async function crear(evento) {
    evento.preventDefault()
    setOcupado(true)
    setError(null)
    setAviso(null)
    try {
      await preparar(await crearTarjetas(tipo, hora, hojas * POR_HOJA))
      cargar()
    } catch (e) {
      setError(e.message)
    } finally {
      setOcupado(false)
    }
  }

  function buscarParaAsignar(evento) {
    evento.preventDefault()
    setAviso(null)
    const normal = normalizarCodigoTarjeta(codigo)
    if (!normal) return setError('TARJETA_NO_EXISTE')
    setError(null)
    setAsignando(normal)
  }

  async function anular(x) {
    const motivo = window.prompt(t('tarjetas.lista.motivoAnular', { codigo: x.codigo }))
    if (motivo === null) return
    setError(null)
    try {
      await anularTarjeta(x.codigo, motivo)
      setAviso(t('tarjetas.lista.anulada', { codigo: x.codigo }))
      cargar()
    } catch (e) {
      setError(e.message)
    }
  }

  const cuenta = contarTarjetas(lista)
  const filtradas = (lista ?? []).filter((x) => filtro === 'todas' || x.estado === filtro)
  const enBlanco = filtradas.filter((x) => x.estado === 'SIN_ASIGNAR' && x.token)

  return (
    <div className="solo-imprimir space-y-4">
      <Tarjeta className="print:hidden">
        <h1 className="flex items-center gap-2 text-2xl font-bold">
          <LuTicket aria-hidden="true" className="h-7 w-7 shrink-0 text-accion" />
          <span className="min-w-0">{t('tarjetas.titulo')}</span>
        </h1>
        <p className="mt-1 text-base text-principal/80">{t('tarjetas.ayuda')}</p>

        <form className="mt-4 space-y-3" onSubmit={crear}>
          <fieldset>
            <legend className="text-base font-bold text-principal">{t('tarjetas.imprimir.tipo')}</legend>
            <div className="mt-2 grid grid-cols-[repeat(auto-fit,minmax(10rem,1fr))] gap-2">
              {['fastpass', 'cita'].map((x) => (
                <label
                  className={`flex min-h-14 cursor-pointer items-start gap-2 rounded-xl border-2 p-3 ${
                    tipo === x ? 'border-principal bg-principal/5' : 'border-principal/20'
                  }`}
                  key={x}
                >
                  <input checked={tipo === x} className="mt-1 h-5 w-5 shrink-0" name="tipo-tarjeta" onChange={() => setTipo(x)} type="radio" />
                  <span className="min-w-0">
                    <span className="block text-base font-bold">{t(`tarjetas.tipos.${x}`)}</span>
                    <span className="block text-base text-principal/70">{t(`tarjetas.tipos.${x}Ayuda`)}</span>
                  </span>
                </label>
              ))}
            </div>
          </fieldset>

          <div className="grid grid-cols-[repeat(auto-fit,minmax(10rem,1fr))] gap-3">
            {tipo === 'cita' && (
              <Selector etiqueta={t('tarjetas.imprimir.hora')} id="tarjeta-hora" onChange={(e) => setHora(e.target.value)} value={hora}>
                {horasParaTarjeta().map((h) => {
                  const impresa = horaImpresa(h)
                  return (
                    <option key={h} value={h}>
                      {impresa.hora} {impresa.ampm}
                    </option>
                  )
                })}
              </Selector>
            )}
            <Selector
              etiqueta={t('tarjetas.imprimir.cuantas')}
              id="tarjeta-hojas"
              onChange={(e) => setHojas(Number(e.target.value))}
              value={hojas}
            >
              {HOJAS.filter((n) => n * POR_HOJA <= MAX_TARJETAS).map((n) => (
                <option key={n} value={n}>
                  {t('tarjetas.imprimir.hojas', { count: n, tarjetas: n * POR_HOJA })}
                </option>
              ))}
            </Selector>
          </div>

          <Boton disabled={ocupado} type="submit">
            <LuPrinter aria-hidden="true" className="h-5 w-5" />
            <span className="min-w-0">{ocupado ? t('tarjetas.imprimir.creando') : t('tarjetas.imprimir.boton')}</span>
          </Boton>
        </form>
      </Tarjeta>

      <Tarjeta className="print:hidden">
        <h2 className="text-xl font-bold">{t('tarjetas.asignar.titulo')}</h2>
        <p className="mt-1 text-base text-principal/80">{t('tarjetas.asignar.ayuda')}</p>
        {asignando ? (
          <div className="mt-3">
            <p className="mb-2 text-lg font-bold">{t('tarjetas.asignar.tarjeta', { codigo: asignando })}</p>
            <AsignarTarjeta
              alAsignada={(r) => {
                setAsignando(null)
                setCodigo('')
                setAviso(
                  r?.cambio_de
                    ? t('tarjetas.asignar.cambiada', { codigo: r.codigo, nombre: r.nombre, cb: r.codigo_corto, vieja: r.cambio_de })
                    : t('tarjetas.asignar.lista', { codigo: r?.codigo, nombre: r?.nombre, cb: r?.codigo_corto }),
                )
                cargar()
              }}
              tarjeta={asignando}
            />
            <Boton className="mt-2" onClick={() => setAsignando(null)} variant="secondary">
              {t('tarjetas.asignar.cancelar')}
            </Boton>
          </div>
        ) : (
          <form className="mt-3 space-y-3" onSubmit={buscarParaAsignar}>
            <Campo
              autoCapitalize="characters"
              autoComplete="off"
              etiqueta={t('tarjetas.asignar.codigoTarjeta')}
              id="tarjeta-codigo"
              onChange={(e) => setCodigo(e.target.value)}
              placeholder="T-48219"
              value={codigo}
            />
            <Boton type="submit" variant="secondary">
              {t('tarjetas.asignar.seguir')}
            </Boton>
          </form>
        )}
      </Tarjeta>

      {(aviso || error) && (
        <div className="print:hidden">
          {aviso && (
            <p className="rounded-xl bg-puede-pasar/10 p-3 text-base font-semibold text-puede-pasar" role="status">
              {aviso}
            </p>
          )}
          {error && (
            <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
              {t(`tarjetas.errores.${error}`, { defaultValue: t('tarjetas.errores.ERROR_DESCONOCIDO') })}
            </p>
          )}
        </div>
      )}

      <Tarjeta className="print:hidden">
        <h2 className="text-xl font-bold">{t('tarjetas.lista.titulo')}</h2>
        <div className="mt-3 flex flex-wrap gap-2" role="group">
          {[...ESTADOS_TARJETA, 'todas'].map((e) => (
            <button
              aria-pressed={filtro === e}
              className={`min-h-12 rounded-full border-2 px-4 text-base font-semibold ${
                filtro === e ? 'border-principal bg-principal/10' : 'border-principal/20'
              }`}
              key={e}
              onClick={() => setFiltro(e)}
              type="button"
            >
              {t(`tarjetas.estados.${e}`)} ({cuenta[e]})
            </button>
          ))}
        </div>

        {lista === null ? (
          <div className="mt-3">
            <EsqueletoLista texto={t('tarjetas.lista.cargando')} />
          </div>
        ) : filtradas.length === 0 ? (
          <p className="mt-3 text-base text-principal/80">{t('tarjetas.lista.ninguna')}</p>
        ) : (
          <>
            {enBlanco.length > 0 && (
              <Boton className="mt-3" onClick={() => preparar(enBlanco)} variant="secondary">
                <LuPrinter aria-hidden="true" className="h-5 w-5" />
                <span className="min-w-0">{t('tarjetas.lista.reimprimir', { count: enBlanco.length })}</span>
              </Boton>
            )}
            <ul className="mt-3 divide-y divide-principal/15">
              {filtradas.map((x) => {
                const h = horaImpresa(x.hora)
                return (
                  <li className="flex flex-wrap items-center gap-x-3 gap-y-1 py-3" key={x.codigo}>
                    <div className="min-w-0 flex-1">
                      <p className="text-lg font-bold">
                        {x.codigo}{' '}
                        <span className="text-base font-semibold text-principal/70">
                          · {t(`tarjetas.tipos.${x.tipo}`)}
                          {h ? ` · ${h.hora} ${h.ampm}` : ''}
                        </span>
                      </p>
                      <p className="text-base text-principal/80">
                        {t(`tarjetas.estados.${x.estado}`)}
                        {x.nombre ? ` · ${x.nombre} (${x.codigo_corto})` : ''}
                        {x.motivo_anulacion ? ` · ${x.motivo_anulacion}` : ''}
                      </p>
                    </div>
                    {x.estado !== 'YA_NO_SIRVE' && (
                      <button
                        className="inline-flex min-h-12 items-center gap-2 rounded-xl border border-principal/25 px-3 text-base font-semibold text-ya-recibio"
                        onClick={() => anular(x)}
                        type="button"
                      >
                        <LuBan aria-hidden="true" className="h-5 w-5" />
                        <span className="min-w-0">{t('tarjetas.lista.anular')}</span>
                      </button>
                    )}
                  </li>
                )
              })}
            </ul>
          </>
        )}
      </Tarjeta>

      {paraImprimir?.length > 0 && (
        <section aria-labelledby="hoja-tarjetas-titulo" id="hoja-tarjetas">
          <Tarjeta className="print:hidden">
            <h2 className="text-xl font-bold" id="hoja-tarjetas-titulo">
              {t('tarjetas.hoja.titulo', { count: paraImprimir.length })}
            </h2>
            <p className="mt-1 text-base text-principal/80">{t('tarjetas.hoja.ayuda')}</p>
            <Boton className="mt-3" onClick={() => window.print()}>
              <LuPrinter aria-hidden="true" className="h-5 w-5" />
              <span className="min-w-0">{t('tarjetas.hoja.imprimir')}</span>
            </Boton>
          </Tarjeta>
          {/* Hojas carta: 2 columnas x 4 filas, con linea punteada para recortar. */}
          <div className="mt-4 space-y-6 overflow-x-auto print:mt-0 print:space-y-0 print:overflow-visible">
            {enHojas(paraImprimir).map((hoja, i) => (
              <div
                className="mx-auto grid w-max grid-cols-1 gap-[0.12in] sm:grid-cols-2 print:grid-cols-2 [&:not(:last-child)]:print:break-after-page"
                key={i}
              >
                {hoja.map((x) => (
                  <div className="rounded-[10pt] p-[0.03in] outline-dashed outline-1 outline-[#b9b9b9]" key={x.codigo}>
                    <TarjetaImpresa qr={x.qr} tarjeta={x} />
                  </div>
                ))}
              </div>
            ))}
          </div>
        </section>
      )}
    </div>
  )
}
