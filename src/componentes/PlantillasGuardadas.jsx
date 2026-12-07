import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuBookmark, LuCircleCheck, LuTrash2 } from 'react-icons/lu'
import { Cargando, EsqueletoLineas } from './Esqueleto'
import ResumenPlantilla from './ResumenPlantilla'
import { borrarPlantillaDia, listarPlantillasDia } from '../datos/diasEntrega'
import { plantillaValida } from '../datos/plantilla'

/**
 * Arriba de "Nueva fecha" (4 y 7 de diciembre de 2026): las plantillas
 * guardadas, chiquitas, un boton con el nombre de cada una. Con un toque se
 * llena el formulario y abajo se cambia lo que haga falta. La escogida
 * ensena su descripcion, lo que trae y "Borrar plantilla".
 *
 * Sin plantillas todavia, una linea que dice como se guardan. Si no se
 * pudieron leer (la base todavia no las tiene), no se pinta nada.
 *
 * usada: el id de la que se uso. alUsar(plantilla). alCargar(lista): todas
 * las guardadas, para avisar si el nombre de una nueva se repite.
 */
export default function PlantillasGuardadas({ usada = null, alUsar, alCargar }) {
  const { t } = useTranslation()
  //  undefined: preguntando. false: no se pudieron leer.
  const [plantillas, setPlantillas] = useState(undefined)
  const [recarga, setRecarga] = useState(0)
  const [error, setError] = useState(null)

  useEffect(() => {
    let vigente = true
    listarPlantillasDia()
      .then((lista) => {
        if (!vigente) return
        setPlantillas(lista.filter((p) => plantillaValida(p.datos)))
        alCargar?.(lista)
      })
      .catch(() => {
        if (vigente) setPlantillas(false)
      })
    return () => {
      vigente = false
    }
  }, [recarga, alCargar])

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
        <EsqueletoLineas lineas={1} />
      </Cargando>
    )
  }

  if (plantillas === false) return null

  const elegida = plantillas.find((p) => p.id === usada)

  return (
    <div className="space-y-2 rounded-xl bg-principal/5 p-3">
      <p className="flex items-center gap-2 text-base font-semibold text-principal">
        <LuBookmark aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
        <span className="min-w-0">{t('diasAdmin.plantillas.usar')}</span>
      </p>

      {plantillas.length === 0 ? (
        <p className="text-base text-principal/80">{t('diasAdmin.plantillas.ninguna')}</p>
      ) : (
        <div aria-label={t('diasAdmin.plantillas.usar')} className="flex flex-wrap gap-2" role="group">
          {plantillas.map((plantilla) => (
            <button
              aria-pressed={usada === plantilla.id}
              className={`inline-flex min-h-14 items-center gap-2 rounded-xl border-2 px-4 text-base font-bold text-principal transition ${
                usada === plantilla.id
                  ? 'border-accion bg-accion/15'
                  : 'border-principal/20 bg-superficie hover:border-principal/50'
              }`}
              key={plantilla.id}
              onClick={() => alUsar?.(plantilla)}
              type="button"
            >
              {usada === plantilla.id && (
                <LuCircleCheck aria-hidden="true" className="h-5 w-5 shrink-0 text-puede-pasar" />
              )}
              <span className="min-w-0">{plantilla.nombre}</span>
            </button>
          ))}
        </div>
      )}

      {elegida && (
        <div className="aparecer space-y-1 border-t border-principal/10 pt-2">
          <p className="text-base font-semibold text-puede-pasar" role="status">
            {t('diasAdmin.plantillas.usada', { nombre: elegida.nombre })}
          </p>
          {elegida.descripcion && <p className="text-base text-principal">{elegida.descripcion}</p>}
          <ResumenPlantilla datos={elegida.datos} />
          <button
            className="inline-flex min-h-12 items-center gap-1.5 text-base font-semibold text-ya-recibio underline underline-offset-4"
            onClick={() => borrar(elegida)}
            type="button"
          >
            <LuTrash2 aria-hidden="true" className="h-4 w-4 shrink-0" />
            <span className="min-w-0">{t('diasAdmin.plantillas.borrar')}</span>
          </button>
        </div>
      )}

      {error && (
        <p className="text-base font-semibold text-ya-recibio" role="alert">
          {t(`diasAdmin.errores.${error}`, { defaultValue: t('diasAdmin.errores.ERROR_DESCONOCIDO') })}
        </p>
      )}
    </div>
  )
}
