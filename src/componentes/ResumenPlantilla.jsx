import { useTranslation } from 'react-i18next'
import { FaCarSide, FaPersonWalking } from 'react-icons/fa6'
import { totalDeLugares } from '../datos/diasEntrega'
import { formatearHora } from '../datos/disponibilidad'
import { resumenPlantilla } from '../datos/plantilla'

/**
 * Lo que trae una plantilla de Horarios (seccion 61), en dos o tres
 * renglones: los carros (de que hora a que hora, cuantos por horario y el
 * total), cuando abren los registros, y la fila a pie.
 */
export default function ResumenPlantilla({ datos }) {
  const { t } = useTranslation()
  const { carros, abre, aPie } = resumenPlantilla(datos)
  const total = carros ? totalDeLugares(carros.desde, carros.hasta, carros.porHorario)?.total : null

  return (
    <span className="block space-y-0.5 text-base text-principal/80">
      {carros && (
        <span className="flex items-start gap-2">
          <FaCarSide aria-hidden="true" className="mt-1 h-4 w-4 shrink-0 text-accion" />
          <span className="min-w-0">
            {t('diasAdmin.plantillas.resumenCarros', {
              desde: formatearHora(carros.desde),
              hasta: formatearHora(carros.hasta),
              porHorario: carros.porHorario,
            })}
            {total !== null && total !== undefined && ` (${t('diasAdmin.plantillas.resumenTotal', { total })})`}
            {abre && `. ${t('diasAdmin.plantillas.resumenAbre', { count: abre.dias, hora: formatearHora(abre.hora) })}`}
          </span>
        </span>
      )}
      {aPie && (
        <span className="flex items-start gap-2">
          <FaPersonWalking aria-hidden="true" className="mt-1 h-4 w-4 shrink-0 text-accion" />
          <span className="min-w-0">
            {aPie.cupo === null
              ? t('diasAdmin.plantillas.resumenAPieSinLimite', { hora: formatearHora(aPie.hora) })
              : t('diasAdmin.plantillas.resumenAPie', { hora: formatearHora(aPie.hora), cupo: aPie.cupo })}
            {aPie.codigo &&
              `. ${
                aPie.hasta
                  ? t('diasAdmin.plantillas.resumenCodigoHasta', { hora: formatearHora(aPie.hasta) })
                  : t('diasAdmin.plantillas.resumenCodigo')
              }`}
          </span>
        </span>
      )}
    </span>
  )
}
