/*
  Taller 2 · Respuesta · equipo ing_cluade_pro

  Pregunta: en enero de 2024, ¿los viajes de Uber y Lyft que salen de JFK y LaGuardia cambian más
  con la lluvia que los que salen del resto de la ciudad?

  Sale de BIGDATA.DEV.ING_CLUADE_PRO_AEROPUERTOS_LLUVIA (ya conciliada en conciliacion.sql).
  Días con lluvia = 1 mm o más. Los días sin dato de clima no entran. Los días se cuentan una vez
  (COUNT DISTINCT FECHA) y el promedio es viajes del grupo / días del grupo.
*/

USE ROLE BIGDATA_DEV;
USE WAREHOUSE BIGDATA_WH;
USE DATABASE BIGDATA;

WITH d AS (
  SELECT TIPO_ZONA, NIVEL_LLUVIA,
         COUNT(DISTINCT FECHA) AS DIAS,
         SUM(VIAJES) / COUNT(DISTINCT FECHA) AS PROM_DIA
  FROM BIGDATA.DEV.ING_CLUADE_PRO_AEROPUERTOS_LLUVIA
  WHERE NIVEL_LLUVIA <> 'sin_dato'
  GROUP BY TIPO_ZONA, NIVEL_LLUVIA
)
SELECT TIPO_ZONA,
       MAX(IFF(NIVEL_LLUVIA = 'con_lluvia', DIAS, NULL)) AS DIAS_LLUVIA,
       MAX(IFF(NIVEL_LLUVIA = 'sin_lluvia', DIAS, NULL)) AS DIAS_SECOS,
       ROUND(MAX(IFF(NIVEL_LLUVIA = 'con_lluvia', PROM_DIA, NULL)), 0) AS PROM_LLUVIA,
       ROUND(MAX(IFF(NIVEL_LLUVIA = 'sin_lluvia', PROM_DIA, NULL)), 0) AS PROM_SECO,
       ROUND(100 * (PROM_LLUVIA / PROM_SECO - 1), 1) AS DIF_PCT
FROM d
GROUP BY TIPO_ZONA
ORDER BY TIPO_ZONA;

-- Lectura: la hipótesis se sostiene si DIF_PCT de «resto» es mayor que la de «aeropuerto».
-- Resultado (cuenta del anfitrión, corrida del 28 nov., limite = todos):
--   TIPO_ZONA   DIAS_LLUVIA  DIAS_SECOS  PROM_LLUVIA  PROM_SECO  DIF_PCT
--   aeropuerto  14           17          23241        23108      0.6
--   resto       14           17          624784       599107     4.3
-- Captura: evidencia/06_respuesta.png
--
-- Cifra final: en enero de 2024, en los días con lluvia (1 mm o más) los viajes diarios que salen
-- del resto de la ciudad fueron 4,3 % más que en los días secos, y los que salen de JFK y LaGuardia
-- solo 0,6 % más (14 días con lluvia y 17 secos). En la comparación simple la hipótesis se
-- sostiene.
--
-- Pero no se puede confirmar: al comparar el mismo día de la semana (consulta 4.4 de
-- conciliacion.sql) el resultado se invierte (aeropuerto +6,1 %, resto +1,5 %), porque los días
-- con lluvia tuvieron 3 viernes y el festivo del 15 de enero, y los secos 4 lunes y el 1 de enero.
-- Con un solo mes y de 1 a 4 días por día de la semana, la diferencia está dentro de lo que mueve
-- el calendario: se reportan las dos cifras y la conclusión es que enero no alcanza para separar
-- el efecto de la lluvia.
