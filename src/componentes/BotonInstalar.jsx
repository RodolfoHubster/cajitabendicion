import { useState, useSyncExternalStore } from 'react'
import { useTranslation } from 'react-i18next'
import { LuSmartphone } from 'react-icons/lu'
import Tarjeta from './Tarjeta'
import {
  instalar,
  noOfrecerPorUnTiempo,
  ofrecerEnPortada,
  sePuedeInstalar,
  suscribirInstalacion,
  yaEsApp,
} from '../datos/instalar'

/**
 * "Agregar a la pantalla de inicio" (datos/instalar.js). Solo sale cuando
 * Chrome ya dijo que se puede instalar: en iPhone, o si ya esta instalada,
 * no se ve nada.
 */
function useSePuedeInstalar() {
  return useSyncExternalStore(suscribirInstalacion, sePuedeInstalar, () => false)
}

const ESTILOS = {
  //  Sobre el azul del pie de pagina publico.
  claro:
    'inline-flex min-h-14 items-center gap-2 rounded-xl bg-white/10 px-4 text-base font-semibold text-white transition hover:bg-white/20 focus-visible:outline-none focus-visible:ring-4 focus-visible:ring-accion/60',
  //  En el pie del panel, junto al tamano de letra.
  borde:
    'inline-flex min-h-14 items-center gap-2 rounded-xl border border-principal/25 px-4 text-base font-semibold text-principal transition hover:border-principal focus-visible:outline-none focus-visible:ring-4 focus-visible:ring-principal/30',
  //  En el menu del panel, como "Guia de uso".
  menu: 'flex min-h-14 w-full items-center gap-2 rounded-xl px-4 text-left text-base font-semibold leading-tight text-principal transition hover:bg-principal/10',
}

export default function BotonInstalar({ variante = 'borde', alInstalar }) {
  const { t } = useTranslation()
  const puede = useSePuedeInstalar()

  if (!puede || yaEsApp()) return null

  return (
    <button
      className={ESTILOS[variante] ?? ESTILOS.borde}
      onClick={() => {
        alInstalar?.()
        instalar()
      }}
      type="button"
    >
      <LuSmartphone aria-hidden="true" className={`h-5 w-5 shrink-0 ${variante === 'menu' ? 'text-accion' : ''}`} />
      <span className="min-w-0">{t('instalar.boton')}</span>
    </button>
  )
}

/** En la portada: la recomendacion, con "Ahora no" (no vuelve a salir en 30 dias). */
export function TarjetaInstalar() {
  const { t } = useTranslation()
  const puede = useSePuedeInstalar()
  const [oculta, setOculta] = useState(() => !ofrecerEnPortada())

  if (!puede || oculta || yaEsApp()) return null

  return (
    <Tarjeta>
      <h2 className="flex items-center gap-3 text-xl font-bold">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-accion/15 text-accion">
          <LuSmartphone aria-hidden="true" className="h-6 w-6" />
        </span>
        <span className="min-w-0">{t('instalar.titulo')}</span>
      </h2>
      <p className="mt-2 text-base text-principal/80">{t('instalar.texto')}</p>
      <div className="mt-4 grid gap-2 sm:grid-cols-2">
        <button
          className="inline-flex min-h-14 w-full items-center justify-center gap-2 rounded-xl bg-marca px-4 text-center text-base font-bold text-white transition hover:brightness-110 focus-visible:outline-none focus-visible:ring-4 focus-visible:ring-principal/30"
          onClick={() => instalar()}
          type="button"
        >
          <LuSmartphone aria-hidden="true" className="h-5 w-5 shrink-0" />
          <span className="min-w-0">{t('instalar.boton')}</span>
        </button>
        <button
          className="inline-flex min-h-14 w-full items-center justify-center rounded-xl border border-principal/25 px-4 text-base font-semibold text-principal transition hover:border-principal"
          onClick={() => {
            noOfrecerPorUnTiempo()
            setOculta(true)
          }}
          type="button"
        >
          {t('instalar.ahoraNo')}
        </button>
      </div>
    </Tarjeta>
  )
}
