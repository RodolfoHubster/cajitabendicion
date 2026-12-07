import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuBookmark, LuCircleCheck, LuTrash2 } from 'react-icons/lu'
import { Cargando, EsqueletoLineas } from './Esqueleto'
import ResumenPlantilla from './ResumenPlantilla'
import { borrarPlantillaDia, listarPlantillasDia } from '../datos/diasEntrega'
import { plantillaValida } from '../datos/plantilla'

/**
 * En "Nueva fecha" (seccion 61, 4 de diciembre de 2026): las plantillas
 * guardadas, cada una con su nombre, su descripcion y lo que trae. Con un
 * toque se llena el formulario; se revisa y se crea la fecha.
 *
 * Sin plantillas todavia, una linea que dice de donde salen. Si no se
 * pudieron leer (la base todavia no las tiene), no se pinta nada.
 *
 * usada: el id de la que se uso. alUsar(plantilla).
 */
export default function PlantillasGuardadas({ usada = null, alUsar }) {
  const { t } = useTranslation()
  //  undefined: preguntando. false: no se pudieron leer.
  const [plantillas, setPlantillas] = useState(undefined)
  const [recarga, setRecarga] = useState(0)
  const [error, setError] = useState(null)

  useEffect(() => {
    let vigente = true
    listarPlantillasDia()
      .then((lista) => {
        if (vigente) setPlantillas(lista.filter((p) => plantillaValida(p.datos)))
      })
      .catch(() => {
        if (vigente) setPlantillas(false)
      })
    return () => {
      vigente = false
    }
  }, [recarga])

  async function borrar(plantilla) {
    if (!window.confirm(t('diasAdmin.plantillas.confirmarBorrar', { nombre: plantilla.nombre }))) return
    setError(null)
    try {
      await borrarPlantillaDia(plantilla.id)
      setRecarga((n) => n + 1)
    } catch (e) {
      setError(e.message)
    }
  }

  if (plantillas === undefined) {
    return (
      <Cargando texto={t('diasAdmin.plantillas.cargando')}>
        <EsqueletoLineas lineas={2} />
      </Cargando>
    )
  }

  if (plantillas === false) return null

  if (plantillas.length === 0) {
    return <p className="text-base text-principal/70">{t('diasAdmin.plantillas.ninguna')}</p>
  }

  const elegida = plantillas.find((p) => p.id === usada)

  return (
    <div className="space-y-3 rounded-xl border-2 border-principal/20 p-4">
      <p className="flex items-center gap-2 text-base font-semibold text-principal">
        <LuBookmark aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
        <span className="min-w-0">{t('diasAdmin.plantillas.usar')}</span>
      </p>
      <ul className="grid gap-2 sm:grid-cols-2">
        {plantillas.map((plantilla) => (
          <li
            className={`flex flex-col rounded-xl border-2 ${
              usada === plantilla.id ? 'border-accion bg-accion/10' : 'border-principal/20 bg-superficie'
            }`}
            key={plantilla.id}
          >
            <button
              aria-pressed={usada === plantilla.id}
              className="min-h-14 flex-1 rounded-xl p-3 text-left transition hover:bg-principal/5"
              onClick={() => alUsar?.(plantilla)}
              type="button"
            >
              <span className="flex items-center gap-2 text-lg font-bold text-principal">
                {usada === plantilla.id && <LuCircleCheck aria-hidden="true" className="h-5 w-5 shrink-0 text-puede-pasar" />}
                <span className="min-w-0">{plantilla.nombre}</span>
              </span>
              {plantilla.descripcion && (
                <span className="mb-1 block text-base text-principal">{plantilla.descripcion}</span>
              )}
              <ResumenPlantilla datos={plantilla.datos} />
            </button>
            <button
              className="inline-flex min-h-12 items-center gap-1.5 self-end px-3 text-base font-semibold text-ya-recibio underline underline-offset-4"
              onClick={() => borrar(plantilla)}
              type="button"
            >
              <LuTrash2 aria-hidden="true" className="h-4 w-4 shrink-0" />
              <span className="min-w-0">{t('diasAdmin.plantillas.borrar')}</span>
            </button>
          </li>
        ))}
      </ul>
      {elegida && (
        <p className="text-base font-semibold text-puede-pasar" role="status">
          {t('diasAdmin.plantillas.usada', { nombre: elegida.nombre })}
        </p>
      )}
      {error && (
        <p className="text-base font-semibold text-ya-recibio" role="alert">
          {t(`diasAdmin.errores.${error}`, { defaultValue: t('diasAdmin.errores.ERROR_DESCONOCIDO') })}
        </p>
      )}
    </div>
  )
}
