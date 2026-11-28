# Evidencia del Taller 2 (cuenta del anfitrión)

| Captura | Qué muestra | Criterio |
|---|---|---|
| `00a_pr11_ci_verde.png` | PR #11 (tabla del equipo): los cinco checks del CI en verde | 3 |
| `00b_pr11_aprobado_merged.png` | PR #11 aprobado por otro integrante y fusionado | 3 |
| `04_dag_glue_small.png` | `pipeline_taxi` con las cuatro tareas en `success` y la configuración `glue_small`, `todos`, `2024-01` | 4 |
| `05_job_glue.png` | Los tres jobs de Glue de la corrida oficial (bronze, silver y gold), 2 workers G.1X, duración y DPU-h | 4 y 6 |
| `conc_1.1.png` a `conc_5.1.png` | Resultado de cada consulta de `conciliacion.sql` (mismo número) | 5 |
| `06_respuesta.png` | Resultado de `respuesta.sql` | 5 |
| `01_base.png` | Duplicados, base: silver 1 000 filas = 1 000 hashes, 1 lote, gold 1 000 viajes | 6 |
| `reprocesar_glue_small.png` | Corrida con `reprocesar = true` (`limite = 1000`, `glue_small`) | 6 |
| `02_antes.png` | Reproceso sin `deduplicar`: 2 000 filas ≠ 1 000 hashes, 2 lotes, gold 8 000 viajes (×8) | 6 |
| `02b_antes_filas_gold.png` | Gold sigue con 5 filas aunque los viajes se inflan a 8 000 | 6 |
| `03_despues.png` | Reproceso con `deduplicar`: 1 000 = 1 000 hashes, 3 lotes, gold 1 000 viajes | 6 |
| `03c_despues_snowflake.png` | Snowflake después: 5 filas y 1 000 viajes | 6 |
| `07_creditos_snowflake.png` | Créditos de `BIGDATA_WH` desde el 23 de noviembre: 0,9172 | 6 |
