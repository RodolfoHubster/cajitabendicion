import { useTranslation } from 'react-i18next'
import { LuTriangleAlert } from 'react-icons/lu'

/**
 * Antes de dar un pase (seccion 61, 4 de diciembre de 2026): ya hay pases
 * vigentes de otra persona con el mismo nombre. Puede ser la misma que se
 * registro dos veces, o alguien que se llama igual (pasa mucho). No detiene
 * nada: quien da el pase lo revisa y vuelve a tocar el boton.
 *
 * pases: [{ codigo_corto, nombre, vip, preferente, cajas }] (pasesConMismoNombre).
 */
export default function AvisoMismoNombre({ pases }) {
  const { t } = useTranslation()
  if (!pases?.length) return null

  return (
    <div className="aparecer rounded-xl border-2 border-accion bg-accion/10 p-3" role="alert">
      <p className="flex items-start gap-2 text-base font-bold text-principal">
        <LuTriangleAlert aria-hidden="true" className="mt-0.5 h-5 w-5 shrink-0 text-accion" />
        <span className="min-w-0">{t('pases.mismoNombre.titulo', { count: pases.length })}</span>
      </p>
      <ul className="mt-2 space-y-1">
        {pases.map((pase) => (
          <li className="text-base text-principal" key={pase.codigo_corto}>
            <span className="font-semibold">{pase.nombre}</span>
            {' · '}
            <span className="font-titulo font-bold tracking-wide">{pase.codigo_corto}</span>
            {pase.vip && ' · VIP'}
            {pase.preferente && ` · ${t('preferente.etiqueta')}`}
            {` · ${t('personas.cajas', { count: pase.cajas ?? 0 })}`}
          </li>
        ))}
      </ul>
      <p className="mt-2 text-base text-principal/80">{t('pases.mismoNombre.ayuda')}</p>
    </div>
  )
}
