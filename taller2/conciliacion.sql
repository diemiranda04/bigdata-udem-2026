/*
  Taller 2 · Conciliación entre capas · equipo ing_cluade_pro

  Corrida: pipeline_taxi en el Airflow del Code Editor del anfitrión (Diego), computo = glue_small,
  mes = 2024-01, limite = todos, 28 nov. 2026 (bronze, silver y gold en Glue de 01:20 a 01:33,
  hora de Colombia). Las consultas se corrieron en su cuenta.
  Athena: workgroup bigdata-wg, base bigdata_lake, región us-east-2.
  Snowflake: Snowsight con el USE de abajo.

  Tres cruces: (1) bronze -> silver, (2) silver -> gold, (3) gold -> Snowflake. Debajo de cada
  consulta: qué debe dar, el resultado, si cuadró y la captura (taller2/evidencia/).
  La verificación de la tabla del equipo (V1 a V5, A1 y A2) quedó integrada así:
  V1 = 3.2, V2 = 4.1, V3 = 4.2, V4 = 4.3, V5 = 2.3, A1 = 1.3, A2 = 2.1.

  RESUMEN: los tres cruces cuadran exactamente.
    bronze 19 663 930 - descartes 13 907 = silver 19 650 023
    silver 19 650 023 = SUM(VIAJES) gold del equipo = SUM(viajes) gold de la casa
    gold del equipo 62 filas = Snowflake 62 filas (gold de la casa 744 = 744)
*/


-- =============================================================================================
-- 1. BRONZE -> SILVER (Athena)
-- =============================================================================================

-- 1.1 Lotes de bronze del mes. Las tablas dev_bronze_* leen TODOS los lotes del mes.
SELECT regexp_extract("$path", 'lote=([^/]+)', 1) AS lote, count(*) AS filas
FROM bigdata_lake.dev_bronze_fhvhv
WHERE mes = '2024-01'
GROUP BY 1
ORDER BY 1;
-- Debe dar: un solo lote (dev se reseteó antes de la corrida oficial).
-- Resultado:
--   lote                       filas
--   20261128T062215Z_05a8a4    19663930
-- Cuadra: un lote, con las mismas filas que anotó la tabla de control para bronze (3.1).
-- Captura: conc_1.1.png

-- 1.2 Filas de bronze clasificadas por el PRIMER filtro de silver que no pasan (mismo orden y
--     mismas reglas de limpiar_viajes en silver.py). Cada fila cae en un solo tipo, así que
--     filas de bronze = pasa + suma de descartes.
--     Nota: la primera versión deduplicaba bronze por _hash_fila con row_number() y leía todas
--     las columnas; superó el límite de 1 GB del workgroup (el hash casi no se comprime). Como
--     la corrida oficial dejó un solo lote (1.1), no hay copias que quitar: se clasifica bronze
--     directamente, leyendo solo las columnas del filtro (185,81 MB escaneados).
SELECT
  CASE
    WHEN pickup_datetime IS NULL THEN '1_pickup_nulo'
    WHEN pulocationid IS NULL THEN '2_zona_recogida_nula'
    WHEN pickup_datetime < TIMESTAMP '2024-01-01 00:00:00'
      OR pickup_datetime >= TIMESTAMP '2024-02-01 00:00:00' THEN '3_fuera_del_mes'
    WHEN trip_miles IS NULL OR trip_miles <= 0 THEN '4_distancia_cero_o_nula'
    WHEN trip_miles >= 100 THEN '5_distancia_100_o_mas'
    WHEN base_passenger_fare IS NULL OR base_passenger_fare <= 0 THEN '6_tarifa_cero_o_negativa'
    WHEN trip_time IS NULL OR trip_time / 60.0 < 1 OR trip_time / 60.0 > 180
      THEN '7_duracion_fuera_de_1_a_180_min'
    ELSE '0_pasa_a_silver'
  END AS resultado,
  count(*) AS filas
FROM bigdata_lake.dev_bronze_fhvhv
WHERE mes = '2024-01'
GROUP BY 1
ORDER BY 1;
-- Debe dar: «0_pasa_a_silver» = filas de silver (1.3), y la suma de todo = filas de bronze (1.1).
-- Resultado:
--   0_pasa_a_silver                   19650023
--   4_distancia_cero_o_nula               3286
--   5_distancia_100_o_mas                 1660
--   6_tarifa_cero_o_negativa              7331
--   7_duracion_fuera_de_1_a_180_min       1630
--   (1_pickup_nulo, 2_zona_recogida_nula y 3_fuera_del_mes no aparecen: 0 filas)
-- Cuadra: 19 650 023 + 13 907 descartes = 19 663 930 = bronze. Los descartes son 0,07 % del mes;
-- el motivo más frecuente es la tarifa cero o negativa. Las reglas 1, 2 y 3 no detectaron nada:
-- el dato venía bien en esas columnas.
-- Captura: conc_1.2.png

-- 1.3 Filas de silver del mes.
--     COUNT(DISTINCT _hash_fila) y approx_distinct sobre el mes completo también superan 1 GB, así
--     que aquí solo se cuentan filas. La prueba de que silver no tiene duplicados con hashes está
--     en la evidencia con limite = 1000 (01_base, 02_antes, 03_despues) y, para el mes completo,
--     en que silver = filas que pasan los filtros de un solo lote (1.1 y 1.2).
SELECT count(*) AS filas_silver
FROM bigdata_lake.dev_silver_fhvhv
WHERE mes = '2024-01';
-- Debe dar: igual a «0_pasa_a_silver» de 1.2.
-- Resultado: 19650023. Cuadra.
-- Captura: conc_1.3.png


-- =============================================================================================
-- 2. SILVER -> GOLD (Athena contra Snowflake)
-- =============================================================================================
-- La tabla del equipo no existe en Athena (sus tablas tienen esquema fijo): su suma de viajes
-- se lee en Snowflake (2.3) y se compara con silver (1.3).

-- 2.1 Viajes de silver que salen de JFK y LaGuardia (para la parte «aeropuerto» de 2.3).
SELECT z.zone AS zona, count(*) AS viajes
FROM bigdata_lake.dev_silver_fhvhv f
JOIN bigdata_lake.dev_silver_taxi_zones z ON z.locationid = f.pu_location_id
WHERE f.mes = '2024-01'
  AND z.zone IN ('JFK Airport', 'LaGuardia Airport')
GROUP BY z.zone
ORDER BY z.zone;
-- Resultado:
--   JFK Airport        373370
--   LaGuardia Airport  344847
-- Total: 718 217 viajes que salen de los aeropuertos.
-- Captura: conc_2.1.png

-- 2.2 Control con el gold de la casa (misma corrida): suma de viajes = filas de silver.
SELECT
  (SELECT sum(viajes) FROM bigdata_lake.dev_gold_tarifa_por_milla_barrio WHERE mes = '2024-01')
    AS viajes_gold_casa,
  (SELECT count(*) FROM bigdata_lake.dev_silver_fhvhv WHERE mes = '2024-01') AS filas_silver;
-- Debe dar: iguales (relación 1; si da ×4 u ×8, deduplicar no está actuando).
-- Resultado: 19650023 | 19650023. Cuadra: relación 1.
-- Captura: conc_2.2.png

-- 2.3 (Snowflake) Viajes de la tabla del equipo por tipo de zona y total.
USE ROLE BIGDATA_DEV;
USE WAREHOUSE BIGDATA_WH;
USE DATABASE BIGDATA;

SELECT TIPO_ZONA, SUM(VIAJES) AS VIAJES
FROM BIGDATA.DEV.ING_CLUADE_PRO_AEROPUERTOS_LLUVIA
GROUP BY TIPO_ZONA
UNION ALL
SELECT 'TOTAL', SUM(VIAJES)
FROM BIGDATA.DEV.ING_CLUADE_PRO_AEROPUERTOS_LLUVIA
ORDER BY TIPO_ZONA;
-- Debe dar: TOTAL = filas_silver (1.3) y aeropuerto = JFK + LaGuardia (2.1).
-- Resultado:
--   TOTAL       19650023
--   aeropuerto    718217
--   resto       18931806
-- Cuadra: TOTAL = silver (gold agrupa sin perder ni repetir viajes) y aeropuerto = 373 370 +
-- 344 847 (la tabla clasifica como aeropuerto exactamente los viajes de JFK y LaGuardia).
-- Captura: conc_2.3.png


-- =============================================================================================
-- 3. GOLD -> SNOWFLAKE y tabla de control (Snowflake)
-- =============================================================================================

-- 3.1 Último registro por (TABLA, CAPA, MES). En gold, FILAS = filas de gold (grupos), no viajes.
SELECT TABLA, CAPA, MES, FILAS, LEIDAS, COMPUTO, LIMITE, INICIO
FROM BIGDATA.CONTROL_DEV.WATERMARK
QUALIFY ROW_NUMBER() OVER (PARTITION BY TABLA, CAPA, MES ORDER BY INICIO DESC) = 1
ORDER BY CAPA, TABLA, MES;
-- Debe dar: silver/fhvhv FILAS = 1.3; gold y snowflake del equipo con 62 filas; glue_small, todos.
-- Resultado (INICIO en UTC):
--   TABLA                              CAPA       MES      FILAS     LEIDAS    INICIO
--   clima                              bronze     2024-01  31        31        06:25:46
--   fhvhv                              bronze     2024-01  19663930  19663930  06:22:32
--   taxi_zones                         bronze     sin_mes  265       265       06:25:40
--   ing_cluade_pro_aeropuertos_lluvia  gold       2024-01  62        19650023  06:33:12
--   tarifa_por_milla_barrio            gold       2024-01  744       19650023  06:32:31
--   clima                              silver     2024-01  31        31        06:30:46
--   fhvhv                              silver     2024-01  19650023  19663930  06:27:09
--   taxi_zones                         silver     sin_mes  265       265       06:30:40
--   ing_cluade_pro_aeropuertos_lluvia  snowflake  2024-01  62        62        16:29:43
--   tarifa_por_milla_barrio            snowflake  2024-01  744       744       16:29:37
--   (todas con COMPUTO = glue_small y LIMITE = todos)
-- Cuadra: cada capa lee lo que escribió la anterior (silver lee 19 663 930 y escribe 19 650 023;
-- gold lee 19 650 023); gold del equipo escribe 62 filas y Snowflake carga 62. Clima y zonas no
-- crecen (31 y 265). La carga a Snowflake es de un segundo intento (16:29 UTC): en el primero
-- cargar_snowflake falló y se relanzó; bronze, silver y gold se saltaron por la tabla de control.
-- Captura: conc_3.1.png

-- 3.2 La tabla del equipo en Snowflake: grano (62 filas, 31 días, 31 por tipo, sin repetidos).
SELECT COUNT(*) AS FILAS,
       COUNT(DISTINCT FECHA) AS DIAS,
       COUNT_IF(TIPO_ZONA = 'aeropuerto') AS FILAS_AEROPUERTO,
       COUNT_IF(TIPO_ZONA = 'resto') AS FILAS_RESTO,
       COUNT(DISTINCT FECHA || '|' || TIPO_ZONA) AS FECHA_Y_TIPO_DISTINTOS
FROM BIGDATA.DEV.ING_CLUADE_PRO_AEROPUERTOS_LLUVIA;
-- Debe dar: 62 | 31 | 31 | 31 | 62, y FILAS = FILAS de gold en 3.1.
-- Resultado: 62 | 31 | 31 | 31 | 62. Cuadra: una fila por fecha y tipo de zona, sin repetidos.
-- Captura: conc_3.2.png


-- =============================================================================================
-- 4. REGLAS DE LA TABLA DEL EQUIPO (Snowflake)
-- =============================================================================================

-- 4.1 La lluvia es una sola por día (aeropuerto y resto tienen la misma).
SELECT COUNT(*) AS DIAS_CON_LLUVIA_DISTINTA
FROM (
  SELECT FECHA
  FROM BIGDATA.DEV.ING_CLUADE_PRO_AEROPUERTOS_LLUVIA
  GROUP BY FECHA
  HAVING COUNT(DISTINCT COALESCE(LLUVIA_MM, -1)) > 1 OR COUNT(DISTINCT NIVEL_LLUVIA) > 1
);
-- Debe dar: 0.
-- Resultado: 0. Cuadra: cada día tiene una sola lluvia y un solo nivel.
-- Captura: conc_4.1.png

-- 4.2 El nivel sigue la regla del contrato (con_lluvia >= 1 mm, sin_lluvia < 1, sin_dato nulo).
SELECT COUNT(*) AS FILAS_CON_NIVEL_MAL
FROM BIGDATA.DEV.ING_CLUADE_PRO_AEROPUERTOS_LLUVIA
WHERE NIVEL_LLUVIA <> CASE WHEN LLUVIA_MM IS NULL THEN 'sin_dato'
                           WHEN LLUVIA_MM >= 1.0 THEN 'con_lluvia'
                           ELSE 'sin_lluvia' END;
-- Debe dar: 0.
-- Resultado: 0. Cuadra: el umbral de 1 mm y los nulos se aplicaron como dice el contrato.
-- Captura: conc_4.2.png

-- 4.3 Qué días fueron con lluvia y qué día de la semana (el n de la comparación y su sesgo).
SELECT FECHA, DAYNAME(FECHA) AS DIA_SEMANA, LLUVIA_MM, NIVEL_LLUVIA
FROM BIGDATA.DEV.ING_CLUADE_PRO_AEROPUERTOS_LLUVIA
WHERE TIPO_ZONA = 'resto'
ORDER BY NIVEL_LLUVIA, FECHA;
-- Debe dar: 31 días.
-- Resultado: 14 días con lluvia, 17 secos y 0 sin_dato (suman 31; ningún día sin dato de clima).
-- La mezcla de días de la semana no es pareja: con lluvia hay 3 viernes y el festivo del 15 de
-- enero (MLK); los secos tienen 4 lunes y el 1 de enero (festivo) y la primera semana del año.
-- Los fines de semana pesan parecido (29 % de los días con lluvia y 24 % de los secos).
-- Captura: conc_4.3.png

-- 4.4 Mismo día de la semana: compara lunes con lunes, viernes con viernes, etc. Así se quita el
--     sesgo de que los días con lluvia y los secos no tienen la misma mezcla de días de la semana.
--     Para cada tipo de zona y día de la semana: viajes promedio con lluvia y sin lluvia; después,
--     el promedio de las diferencias porcentuales de los días que aparecen en los dos grupos.
WITH por_dia AS (
  SELECT TIPO_ZONA, DAYNAME(FECHA) AS DIA_SEMANA,
         AVG(IFF(NIVEL_LLUVIA = 'con_lluvia', VIAJES, NULL)) AS PROM_LLUVIA,
         AVG(IFF(NIVEL_LLUVIA = 'sin_lluvia', VIAJES, NULL)) AS PROM_SECO
  FROM BIGDATA.DEV.ING_CLUADE_PRO_AEROPUERTOS_LLUVIA
  WHERE NIVEL_LLUVIA <> 'sin_dato'
  GROUP BY TIPO_ZONA, DAYNAME(FECHA)
)
SELECT TIPO_ZONA,
       COUNT(*) AS DIAS_SEMANA_COMPARADOS,
       ROUND(100 * AVG(PROM_LLUVIA / PROM_SECO - 1), 1) AS DIF_PCT_MISMO_DIA
FROM por_dia
WHERE PROM_LLUVIA IS NOT NULL AND PROM_SECO IS NOT NULL
GROUP BY TIPO_ZONA
ORDER BY TIPO_ZONA;
-- Resultado:
--   TIPO_ZONA   DIAS_SEMANA_COMPARADOS  DIF_PCT_MISMO_DIA
--   aeropuerto  7                       6.1
--   resto       7                       1.5
-- Lectura: comparando el mismo día de la semana, el resultado se invierte frente a respuesta.sql
-- (aeropuerto +0,6 %, resto +4,3 %). Parte de la diferencia simple venía de la mezcla de días de
-- la semana. Esta cifra también es frágil: cada día de la semana tiene de 1 a 4 días por grupo, y
-- el único lunes con lluvia es el festivo del 15 de enero, que sube los viajes de los
-- aeropuertos. Con un solo mes no se puede separar el efecto de la lluvia del día de la semana.
-- Captura: conc_4.4_mismo_dia.png


-- =============================================================================================
-- 5. DECISIONES QUE SE COMPRUEBAN CON DATOS (Athena)
-- =============================================================================================

-- 5.1 Newark y zonas fuera del catálogo: cuántos viajes son (todos van a «resto»).
SELECT COALESCE(z.zone, 'Zona fuera del catálogo') AS zona, count(*) AS viajes
FROM bigdata_lake.dev_silver_fhvhv f
LEFT JOIN bigdata_lake.dev_silver_taxi_zones z ON z.locationid = f.pu_location_id
WHERE f.mes = '2024-01'
  AND (z.zone IS NULL OR z.zone = 'Newark Airport')
GROUP BY 1;
-- Resultado: Newark Airport 1 viaje; ningún viaje fuera del catálogo.
-- Cuadra con la decisión del contrato: dejar Newark en «resto» no cambia la respuesta.
-- Captura: conc_5.1.png
