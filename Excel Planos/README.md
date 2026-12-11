# Excel Planos

Hacer automáticamente el **Excel plano** de cada gráfico: una sola hoja con los datos que se ven dibujados en el
gráfico (título, paneles, unidades, leyendas, fechas/categorías y valores), para que quien lo descargue pueda
consultar el dato de cada leyenda y fecha. No es para replicar el gráfico: es para leer sus datos.

Objetivo: integrarlo en la app de [Maquetacion Graficos Cuadros BdE](../Maquetacion%20Graficos%20Cuadros%20BdE/README.md),
que ya va a sacar del EXCEL terminado la ficha y el PDF; el plano sería una salida más de esa misma ficha.

Referencias en esta carpeta: `Excel planos.Tutorial.mp4` (no va a git), su `Tutorial transcripción.md` y
`Paso a paso Excel Planos.md` (guía para hacerlos a mano).

## Cómo se hace hoy (tutorial, 01/07/2025)

Plantillas en «Recursos» (Windows): `ExcelPlanos2025.xlsx` y `ExcelPlanos2025_Ing.xlsx`, hoja **D1**,
BdE Neue Helvetica 7 pt.

1. **Nombre** del archivo: publicación + año + periodo, título corto y número.
   Boletín: `AB253TR_EfectoRegulacion_01.xlsx` (artículo del Boletín, 2025, 3.er trimestre).
   Informe Anual: `IA2025_Cap_1_G01.xlsx`. LATAM: `A262S_EconomiaLatinoamericana_Arg_G01.xlsx`. Inglés: `…_Ing`.
2. **A1**: publicación en la 1.ª línea («BOLETÍN ECONÓMICO DEL BANCO DE ESPAÑA») y título del artículo en la 2.ª
   (del correo o del Word en la carpeta de publicaciones). Celda **combinada desde A hasta la última columna
   usada** (se suele hacer mal: con 2 paneles se descombina y se vuelve a combinar hasta donde llegue).
3. **A2** «Gráfico N»; **A3** título del gráfico (combinada A3:A7 en la plantilla; A3:A4 en los planos del IA); **A8** «FUENTE: …» o «FUENTES: …» y debajo las notas
   (A5 en los planos del IA)
   («a. …», «b. …»), con el formato de la plantilla (se corrige si viene mal).
4. **Cada panel** en sus columnas (fechas + una por leyenda), con una columna estrecha vacía entre paneles:
   - Fila 2: título del panel («1.a  …»), combinado sobre sus columnas. **Novedad**: ya no se alinea a mano la
     primera letra con la fila de abajo (se descuadra con otra resolución).
   - Fila 3: «Unidades escala izda.: …» y, si hay eje derecho, «Unidades escala dcha.: …».
   - Fila 4: **solo las leyendas que aparecen dibujadas** (aunque los datos tengan 18 series).
   - Filas 5…: **solo las fechas/categorías que se ven en el gráfico** (no las anteriores que haya en los datos),
     con la fecha completa si el dato la tiene («31-mar.-2024» aunque el eje diga «mar-24»).
   - Valores copiados tal cual (todos sus decimales) y **mostrados siempre con 2 decimales** (**novedad**:
     antes 1, o 2 si era «0,0…»).
   - Eje de dos niveles (p. ej. años que agrupan meses): se pasan también las columnas del nivel de arriba,
     **combinadas y centradas** sobre sus filas; si salen como fecha, formato General.
5. Se quitan las filas y columnas sobrantes de la plantilla; se ajusta un poco el alto de las filas de
   leyendas/unidades si sobra espacio.
6. Se guarda con el zoom normal (no alejado: «no se ve nada»).
7. **Inglés**: copia del español + `_Ing`, macro **PlanosIngles** (Ctrl+Mayús+M en Windows; ya adaptada a Mac en
   `Graficos Excel BdE/macros/MacrosBdE.bas`): pide el título del informe en inglés para A1 («/» = salto de
   línea), cambia «Gráfico» → «Chart», trimestres, países, fechas y «Unidades escala» → «Units left-hand
   scale». A mano: título del gráfico, fuentes, títulos de panel y leyendas en inglés.

## Material para probar

- Parejas reales gráfico ↔ plano: `~/Desktop/Informe Anual 2025/TERMINADOS/InformeAnual_2025/` (`G_IA2025_1.1.xlsx`
  → `ExcelPlanos_cap1/IA2025_Cap_1_G01.xlsx`, 69 planos en 3 capítulos) y lo mismo en `InformeAnual_2025_Ing/`.
  También LATAM: `~/Desktop/LATAM/2026 TERMINADOS/…/ExcelPlanos`.
- El plano copia los datos de las series del gráfico: en el EXCEL terminado están en la hoja D (los rangos de
  cada serie en `xl/charts/chartN.xml`), así que se pueden sacar sin teclear nada y comparar con los planos hechos
  a mano.

## Plantillas (en esta carpeta desde 2026-12-11)

`ExcelPlanos2025.xlsx` y `ExcelPlanos2025_Ing.xlsx`, hoja D1, 2 paneles: A1:N1 combinada; panel 1 = C (fechas) + D–H;
I separación; panel 2 = J (fechas) + K–N; A3:A7 título; A8:A47 fuentes. Fechas `dd-mmm-yyyy` (inglés `[$-809]`).
- Mandan las plantillas sobre el vídeo (decisión del usuario, 2026-12-11): A1 «BOLETÍN ECONÓMICO DEL BANCO DE ESPAÑA:»
  con dos puntos. «FUENTE»/«FUENTES» según las entidades citadas, con la regla de Cuadros Excel BdE (README,
  2026-11-17); fuente y notas acaban en punto.
- Arregladas el 2026-12-11 (XML del .xlsx, comprobado al abrirlas en Excel; originales intactos en ~/Desktop/Varios):
  la de castellano traía `#,##0.0` (1 decimal) en las filas 5–45 y las dos, `0.0` en O–R: todo a 2 decimales.
  Quitados el vínculo externo (`Copia de Consejo_junio99.xls`, de una unidad de red) y los nombres rotos `_Fil2`, `_Fill`.
- **Al pasar la macro a Windows: sustituir las plantillas de «Recursos» por estas** (recordárselo al usuario).

## Decisiones

- 2026-12-10: los planos se dejan **para el final**, después de las fases previstas de Maquetación (ficha + PDF,
  script de Illustrator, cuadros, unir apps, casos B y C).
- 2026-12-10: **una sola macro VBA** (como PlanosIngles) hace el plano en Windows y en Mac; la app del Mac la
  llama, sin otro código propio para planos. Se escribe y prueba primero en el Excel del Mac, comparando con
  las parejas hechas a mano del Informe Anual 2025, y luego se lleva a Windows.
- La macro pide el título del artículo para A1 (no está en el Excel) y avisa de las series sin leyenda (Excel
  no dice qué entrada de leyenda se borró).
