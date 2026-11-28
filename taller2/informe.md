# Taller 2 · Informe · equipo ing_cluade_pro

Brayan Andrés Muñoz Bedoya (analista y modelador SQL) · Julián Andrés Urrea Escobar (ingeniero de datos) · Diego Alejandro Miranda Marín (operador cloud y calidad, anfitrión)

Corrida de la respuesta: `pipeline_taxi` en el Airflow del Code Editor de Diego, `computo = glue_small`, `mes = 2024-01`, `limite = todos`, `reprocesar = false`, 28 nov. 2026. Consultas en `conciliacion.sql` y `respuesta.sql`; capturas en `evidencia/` (índice en `evidencia/README.md`).

## 1. La pregunta y la respuesta

**Pregunta.** En enero de 2024, ¿los viajes de Uber y Lyft que salen de los aeropuertos (JFK y LaGuardia) cambian más con la lluvia que los viajes que salen del resto de la ciudad?

**Hipótesis.** Con lluvia, los viajes del resto de la ciudad suben más (en porcentaje) que los de los aeropuertos, porque dentro de la ciudad la gente cambia caminar o el metro por un carro, mientras que los viajes del aeropuerto dependen de los vuelos.

| Tipo de zona | Días con lluvia | Días secos | Viajes/día con lluvia | Viajes/día secos | Diferencia simple | Mismo día de la semana |
|---|---|---|---|---|---|---|
| aeropuerto | 14 | 17 | 23 241 | 23 108 | +0,6 % | +6,1 % |
| resto | 14 | 17 | 624 784 | 599 107 | +4,3 % | +1,5 % |

**Respuesta.** En la comparación simple, la hipótesis se sostiene: en los días con lluvia (1 mm o más) los viajes del resto de la ciudad fueron 4,3 % más que en los secos, y los de los aeropuertos solo 0,6 % más. **Pero no se puede confirmar.** Al comparar el mismo día de la semana (lunes con lunes, viernes con viernes) el resultado se invierte: aeropuertos +6,1 % y resto +1,5 %. Los días con lluvia tuvieron 3 viernes, que son de mucho movimiento, y el festivo del 15 de enero; los secos tuvieron 4 lunes, el 1 de enero y la primera semana del año, que todavía es de vacaciones. Gran parte del +4,3 % viene de esa mezcla de días, no de la lluvia.

**Para qué sirve.** A la autoridad de movilidad: con un mes de datos no hay base para reforzar en días de lluvia un tipo de zona más que el otro. Para decidirlo hay que repetir la comparación con varios meses, controlando el día de la semana y los festivos.

**Limitaciones.** n pequeño (14 y 17 días); en la comparación por día de la semana cada día tiene de 1 a 4 casos, y el único lunes con lluvia es el festivo de MLK, que sube los viajes de los aeropuertos. Es un solo mes de invierno.

## 2. La tabla del equipo y sus decisiones

Tabla de gold propia `ing_cluade_pro_aeropuertos_lluvia` (función `aeropuertos_lluvia` en `src/pipeline/gold.py`, PR #11), cargada en `BIGDATA.DEV.ING_CLUADE_PRO_AEROPUERTOS_LLUVIA`. El gold de la casa agrupa por barrio y franja horaria: no separa los aeropuertos del resto ni clasifica el día por lluvia. El cambio va solo en gold; silver no se toca.

**Grano.** Una fila por fecha y tipo de zona: 31 días × 2 tipos = 62 filas. La lluvia queda una vez por día, y así se evita la trampa del Taller 1 (la lluvia repetida en todas las filas del día).

**Decisiones:**

- **Aeropuerto** = zona de recogida `JFK Airport` o `LaGuardia Airport`; todo lo demás es `resto`.
- **Newark va en resto.** Está en Nueva Jersey y tuvo **1 viaje** en enero (consulta 5.1): no cambia el resultado.
- **Día con lluvia** = 1 mm o más (`con_lluvia`); menos es `sin_lluvia`. Por debajo de 1 mm es llovizna que casi no se nota.
- **Sin dato de clima** = `sin_dato`, se reporta aparte y no entra en la comparación. En enero hubo **0 días** sin dato.
- **Zonas fuera del catálogo** (`Zona <id>`) cuentan como `resto`: **0 viajes** en enero.
- **Qué se mide:** `viajes` (conteo), `propina_total` e `ingreso_total` (sumas, redondeadas a 2 decimales al final). Sumas y no promedios, para poder ponderar después.

**Cómo lo comprobamos.** `tests/test_gold.py` prueba cada decisión con valores conocidos (JFK y LaGuardia son aeropuerto, Newark es resto, 5 mm es con lluvia, 0,5 mm es sin lluvia, la lluvia nula queda en `sin_dato`, no se pierden viajes) y `tests/test_carga.py`, que el `CREATE TABLE` tiene las mismas columnas que la función. Con los datos reales: grano 62 | 31 | 31 | 31 | 62 (3.2), 0 días con lluvia distinta (4.1) y 0 filas con el nivel mal (4.2).

## 3. Conciliación entre capas

| Cruce | Un lado | Otro lado | ¿Cuadra? |
|---|---|---|---|
| Bronze → silver | 19 663 930 (1 lote) − 13 907 descartes | 19 650 023 filas de silver | Sí, exacto |
| Silver → gold (equipo) | 19 650 023 filas de silver | 19 650 023 = SUM(VIAJES) en Snowflake | Sí |
| Silver → gold (casa) | 19 650 023 filas de silver | 19 650 023 = SUM(viajes) en Athena | Sí (relación 1) |
| Aeropuerto | JFK 373 370 + LaGuardia 344 847 = 718 217 | 718 217 viajes «aeropuerto» en gold | Sí |
| Gold → Snowflake | 62 filas de gold en la WATERMARK | 62 filas cargadas (casa: 744 = 744) | Sí |

**Descartes de silver por tipo** (consulta 1.2):

| Regla de `limpiar_viajes` | Filas descartadas |
|---|---|
| Tarifa base cero o negativa | 7 331 |
| Distancia cero o nula | 3 286 |
| Distancia de 100 millas o más | 1 660 |
| Duración fuera de 1 a 180 min | 1 630 |
| Pickup nulo, zona de recogida nula, fecha fuera del mes | 0 |
| **Total** | **13 907 (0,07 % del mes)** |

La diferencia entre bronze y silver se explica completa por los filtros de limpieza: no queda ninguna fila sin explicar. La tabla de control confirma la cadena: cada capa lee lo que escribió la anterior, y clima (31) y zonas (265) no crecen.

## 4. Calidad de datos: cómo aseguramos que no llegaran duplicados de silver a gold

1. **Qué hace `deduplicar`** (PR #9). Deja una fila por `_hash_fila` (`dropDuplicates`). El hash lo calcula `agregar_metadatos` en bronze (PR #8) sobre las columnas originales, así que dos filas con el mismo hash son la misma fila y da igual cuál se conserva. La casa la aplica a las tres tablas de silver después de limpiarlas: si viajes, clima o zonas quedaran repetidos, el cruce de `enriquecer` en gold multiplicaría cada viaje.
2. **Antes y después (Athena, `limite = 1000`, glue_small).**

   | Momento | Lotes en bronze | Filas de silver | Hashes distintos | SUM(viajes) gold | Filas de gold |
   |---|---|---|---|---|---|
   | Base (1.ª ingesta) | 1 | 1 000 | 1 000 | 1 000 | 5 |
   | Antes: reproceso sin `deduplicar` | 2 | 2 000 | 1 000 | 8 000 (×8) | 5 |
   | Después: reproceso con `deduplicar` | 3 | 1 000 | 1 000 | 1 000 | 5 |

   En Snowflake, después: 5 filas y SUM(VIAJES) = 1 000. Capturas: `01_base`, `02_antes`, `02b_antes_filas_gold`, `03_despues`, `03c_despues_snowflake`.
3. **Reproceso de un mes.** Con `reprocesar` marcado, bronze escribe un lote nuevo cada vez (pasó de 1 a 3 lotes), pero con `deduplicar` silver y gold vuelven a 1 000 y 1 000: no crecen. El ×8 del «antes» es silver ×2 (viajes duplicados) por el cruce con zonas ×2 y clima ×2.
4. **Advertencia.** Gold tuvo 5 filas antes y después: agrupa, así que el número de filas no cambia con duplicados; lo que se infla es la suma de `viajes`. Por eso se compara la **suma** y no las filas.
5. **Otras reglas y qué detectaron.** Los filtros de silver descartaron 13 907 viajes (tabla de la sección 3); las reglas de pickup nulo, zona nula y fecha fuera del mes no detectaron nada: el dato venía bien. `quality.validar` (tabla no vacía, llaves no nulas, rangos de distancia, tarifa y duración) no encontró fallas: si una fallara, la tarea de silver se detiene con error, y terminó en `success`. Con el mes completo, `COUNT(DISTINCT _hash_fila)` supera el límite de 1 GB del workgroup (el hash casi no se comprime); por eso la ausencia de duplicados en el mes completo se demuestra con la conciliación (un solo lote y silver = filas que pasan los filtros) y la prueba con hashes se hizo con `limite = 1000`.

## 5. Costo

| Concepto | Valor |
|---|---|
| Snowflake, `BIGDATA_WH` desde el 23 nov. (todo el taller) | 0,9172 créditos |
| Glue, corrida oficial (`glue_small`, 2 workers G.1X) | bronze 5 min (0,16 DPU-h) + silver 4 min (0,15) + gold 2 min (0,07) = 0,38 DPU-h; 12 min 38 s de reloj |
| Glue, relanzamiento para la carga (pasos saltados por la tabla de control) | 0,13 DPU-h |
| Glue, total | 0,51 DPU-h ≈ US$0,22 (a US$0,44 por DPU-h) |
| Athena | La primera versión de la consulta 1.2 y los conteos de `_hash_fila` superaron el límite de 1 GB y se cancelaron; leyendo solo las columnas del filtro, la 1.2 escaneó 185,81 MB |

**Comparación de configuración.** Solo corrimos `glue_small`. La medición de la clase 8 (mismo mes, todos los viajes) muestra que `glue_medium` (4 workers) y `glue_large` (6) no acortan el DAG: las tres corridas duran unos 4,5 min porque cada job tarda más de un minuto en arrancar y el trabajo útil es de menos de un minuto. Duplicar los workers no redujo el tiempo a la mitad, pero sí el costo de Glue: 359, 754 y 1 140 DPU·segundo (×2,1 y ×3,2).

**Configuración elegida para correrlo cada mes: `glue_small`**, porque con un mes de 19,7 millones de viajes el tiempo lo pone el arranque de Glue y no el cómputo: más workers cuestan el doble o el triple sin terminar antes.

## 6. Cambios al contrato

Ver `contrato.md`, sección 9. La respuesta agrega una comparación que el contrato no tenía (mismo día de la semana, consulta 4.4), porque la comparación simple estaba sesgada por el calendario.
