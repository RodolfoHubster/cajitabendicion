import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { FaWheelchair } from 'react-icons/fa6'
import { LuCircleCheck, LuCrown, LuStar } from 'react-icons/lu'
import Boton from './Boton'
import { BORDE_ORO, FONDO_ORO } from './SelloVip'
import { pasesParaEscaneo } from '../datos/escaneo'

/**
 * Debajo de la camara, en las dos filas (seccion 61, 4 de diciembre de
 * 2026): los pases que se parecen a lo que se escribe, por nombre o por su
 * codigo CB, para entregarles ahi mismo. Antes la busqueda del escaner solo
 * encontraba citas y para entregarle a alguien con pase preferente habia
 * que salirse a Pases.
 *
 * Del preferente se ve su nota ("andadera azul") y el boton dice "Si es la
 * persona, entregar", igual que al escanear su QR. Entregar es un toque a
 * proposito, nunca automatico; la base no deja dar dos cajas el mismo dia.
 *
 * texto: lo escrito. version: cambia despues de cada entrega, para volver a
 * preguntar. alEntregar(pase). Si la base todavia no lo tiene, o no hay
 * senal, no se pinta nada: la busqueda de siempre sigue igual.
 */
export default function PasesEncontrados({ texto, version = 0, ocupado = false, alEntregar }) {
  const { t } = useTranslation()
  const buscado = String(texto ?? '').trim()
  //  Lo que se pregunto y lo que llego, para no ensenar lo de otra busqueda.
  const [resultado, setResultado] = useState({ clave: '', pases: [] })

  //  Espera a que deje de escribir: no se pregunta letra por letra.
  useEffect(() => {
    if (buscado.length < 2) return undefined
    let vigente = true
    const clave = `${buscado}|${version}`
    const espera = setTimeout(() => {
      pasesParaEscaneo(buscado)
        .then((pases) => {
          if (vigente) setResultado({ clave, pases })
        })
        .catch(() => {
          if (vigente) setResultado({ clave, pases: [] })
        })
    }, 300)
    return () => {
      vigente = false
      clearTimeout(espera)
    }
  }, [buscado, version])

  const pases = buscado.length >= 2 && resultado.clave.startsWith(`${buscado}|`) ? resultado.pases : []
  if (pases.length === 0) return null

  return (
    <section aria-labelledby="pases-encontrados" className="mt-4">
      <h3 className="flex items-center gap-2 text-base font-bold text-principal" id="pases-encontrados">
        <LuStar aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
        <span className="min-w-0">{t('escaneo.pases.titulo')}</span>
      </h3>
      <ul aria-live="polite" className="mt-2 space-y-2">
        {pases.map((pase) => (
          <li
            className={`rounded-xl border-2 p-3 ${
              pase.vip ? `${BORDE_ORO} ${FONDO_ORO}` : pase.preferente ? 'border-principal bg-principal/5' : 'border-principal/20'
            }`}
            key={pase.codigo_corto}
          >
            <p className="flex flex-wrap items-center gap-2">
              <span className="text-lg font-semibold text-principal">{pase.nombre}</span>
              {pase.vip && (
                <span
                  className={`inline-flex items-center gap-1 rounded-full border ${BORDE_ORO} bg-superficie px-2 text-chica font-bold text-principal`}
                >
                  <LuCrown aria-hidden="true" className="h-4 w-4 text-[#B8860B]" />
                  VIP
                </span>
              )}
              {pase.preferente && (
                <span className="inline-flex items-center gap-1 rounded-full border border-principal bg-superficie px-2 text-chica font-bold text-principal">
                  <FaWheelchair aria-hidden="true" className="h-4 w-4" />
                  <span className="min-w-0">{t('preferente.etiqueta')}</span>
                </span>
              )}
            </p>
            <p className="text-base text-principal/70">
              {pase.codigo_corto} · {t('escaneo.pases.conPase')}
            </p>
            {pase.nota && (
              <p className="mt-1 text-base font-semibold text-principal">{t('escaneo.preferente.nota', { nota: pase.nota })}</p>
            )}

            {pase.recibio_hoy ? (
              <p className="mt-2 flex items-center gap-2 text-base font-bold text-ya-recibio">
                <LuCircleCheck aria-hidden="true" className="h-5 w-5 shrink-0" />
                <span className="min-w-0">{t('escaneo.pases.yaRecibio')}</span>
              </p>
            ) : (
              <>
                {pase.preferente && <p className="mt-2 text-base text-principal">{t('escaneo.preferente.revisa')}</p>}
                <Boton className="mt-2" disabled={ocupado} onClick={() => alEntregar?.(pase)}>
                  {ocupado
                    ? t('escaneo.registrando')
                    : pase.preferente
                      ? t('escaneo.preferente.entregar')
                      : t('escaneo.registrarEntrega')}
                </Boton>
              </>
            )}
          </li>
        ))}
      </ul>
    </section>
  )
}
