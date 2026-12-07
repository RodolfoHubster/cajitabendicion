import { useTranslation } from 'react-i18next'
import { LuBookmarkPlus, LuTriangleAlert } from 'react-icons/lu'
import Campo from './Campo'

/**
 * Abajo de "Nueva fecha" (7 de diciembre de 2026): "Guardar tambien como
 * plantilla". Con la palomita salen el nombre y la descripcion; al tocar
 * "Crear fecha" se guarda lo que tiene el formulario con ese nombre, y la
 * proxima vez se escoge arriba con un toque. Con un nombre que ya existe,
 * avisa que se reemplaza.
 *
 * valor: { activa, nombre, descripcion }. alCambiar(valor). existentes: las
 * plantillas guardadas (con su nombre).
 */
export default function PlantillaAlCrear({ valor, alCambiar, existentes = [] }) {
  const { t } = useTranslation()
  const cambiar = (cambios) => alCambiar({ ...valor, ...cambios })

  const limpio = valor.nombre.trim().toLowerCase()
  const repetida =
    valor.activa && limpio ? existentes.find((p) => String(p.nombre).trim().toLowerCase() === limpio) : null

  return (
    <div
      className={`space-y-3 rounded-xl border-2 p-4 ${valor.activa ? 'border-accion bg-accion/5' : 'border-principal/20'}`}
    >
      <label className="flex min-h-14 cursor-pointer items-start gap-3" htmlFor="guardarComoPlantilla">
        <input
          checked={valor.activa}
          className="mt-1 h-6 w-6 shrink-0"
          id="guardarComoPlantilla"
          onChange={(e) => cambiar({ activa: e.target.checked })}
          type="checkbox"
        />
        <span className="min-w-0">
          <span className="flex items-center gap-2 text-base font-bold text-principal">
            <LuBookmarkPlus aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
            <span className="min-w-0">{t('diasAdmin.plantillas.alCrear')}</span>
          </span>
          <span className="block text-base text-principal/80">{t('diasAdmin.plantillas.alCrearAyuda')}</span>
        </span>
      </label>

      {valor.activa && (
        <div className="aparecer space-y-3">
          <Campo
            autoComplete="off"
            etiqueta={t('diasAdmin.plantillas.nombre')}
            id="nuevaPlantillaNombre"
            maxLength={60}
            onChange={(e) => cambiar({ nombre: e.target.value })}
            placeholder={t('diasAdmin.plantillas.nombreEjemplo')}
            required
            value={valor.nombre}
          />
          <Campo
            autoComplete="off"
            etiqueta={t('diasAdmin.plantillas.descripcion')}
            id="nuevaPlantillaDescripcion"
            maxLength={300}
            onChange={(e) => cambiar({ descripcion: e.target.value })}
            placeholder={t('diasAdmin.plantillas.descripcionEjemplo')}
            value={valor.descripcion}
          />
          {repetida && (
            <p className="flex items-start gap-2 rounded-xl bg-accion/15 p-3 text-base text-principal" role="status">
              <LuTriangleAlert aria-hidden="true" className="mt-0.5 h-5 w-5 shrink-0 text-accion" />
              <span className="min-w-0">{t('diasAdmin.plantillas.yaExiste', { nombre: repetida.nombre })}</span>
            </p>
          )}
        </div>
      )}
    </div>
  )
}
