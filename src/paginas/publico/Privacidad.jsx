import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuShieldCheck } from 'react-icons/lu'
import EnlaceVolver from '../../componentes/EnlaceVolver'
import Tarjeta from '../../componentes/Tarjeta'
import { EsqueletoTexto } from '../../componentes/Esqueleto'
import { avisosPublicos, textoDeAviso, tituloDeAviso } from '../../datos/avisos'
import { ORGANIZACION } from '../../datos/organizacion'

/**
 * El aviso de privacidad (7 de diciembre de 2026): que se pide, para que y
 * quien lo ve. Google pide su direccion para dejar entrar al panel con
 * cualquier cuenta de Google.
 *
 * Como "Quienes somos", el texto lo edita la iglesia desde el panel
 * (Textos y reglas, pestana Privacidad), cada parrafo con su encabezado.
 */
export default function Privacidad() {
  const { t, i18n } = useTranslation()
  const [parrafos, setParrafos] = useState(null)

  useEffect(() => {
    let vigente = true

    avisosPublicos('privacidad')
      .then((lista) => {
        if (vigente) setParrafos(lista)
      })
      .catch(() => {
        if (vigente) setParrafos([])
      })

    return () => {
      vigente = false
    }
  }, [])

  return (
    <Tarjeta>
      <EnlaceVolver a="/">{t('navegacion.inicio')}</EnlaceVolver>

      <div className="mb-4 flex flex-col items-center gap-3 text-center">
        <span className="flex h-16 w-16 items-center justify-center rounded-full bg-principal/10">
          <LuShieldCheck aria-hidden="true" className="h-9 w-9 text-principal" />
        </span>
        <h1 className="text-2xl font-bold">{t('privacidadPagina.titulo')}</h1>
        <p className="text-base text-principal/70">{t('marca.ministerio', { iglesia: ORGANIZACION.iglesia })}</p>
      </div>

      {parrafos === null && <EsqueletoTexto parrafos={3} texto={t('privacidadPagina.cargando')} />}

      {parrafos !== null && parrafos.length === 0 && <p className="text-base">{t('privacidadPagina.sinTexto')}</p>}

      {parrafos !== null &&
        parrafos.map((parrafo) => {
          const titulo = tituloDeAviso(parrafo, i18n.language)

          return (
            <section className="mt-4" key={parrafo.id}>
              {titulo && <h2 className="text-lg font-bold text-principal">{titulo}</h2>}
              <p className="mt-1 text-base text-principal/80">{textoDeAviso(parrafo, i18n.language)}</p>
            </section>
          )
        })}

      <a
        className="mt-6 inline-flex min-h-14 w-full items-center justify-center rounded-xl border border-principal/25 bg-superficie px-4 text-base font-bold text-principal transition hover:border-principal"
        href={ORGANIZACION.sitioIglesia}
        rel="noopener noreferrer"
        target="_blank"
      >
        {t('quienesSomos.sitioIglesia')}
      </a>
    </Tarjeta>
  )
}
