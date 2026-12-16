# Documentos Ocasionales: qué cambia la app respecto al AUTOR

Lo hecho con `herramientas/probar.sh` (motor → «N EXCEL.xlsx» → ficha → «N.ai»), 2026-12-16.
Para rehacerlos a mano en la app y comparar paso a paso.

## Común a los seis

Paso 1:
- Se quitan las formas vacías e invisibles que el autor dejó dentro del gráfico (restos de su plantilla).
- Se borran la retícula y la pastilla del autor (rosa F3CED3). Se ponen las de Documentos Ocasionales (FFE0C9), y el .ai sale en naranja.
- Se aplican las letras de la plantilla:
  - «Gráfico N»: Roboto Regular 7 pt.
  - Título: Medium 8,5 pt.
  - Título de panel: Regular 8 pt.
  - FUENTE: Light 7 pt, con «FUENTE:» en mayúsculas.
  - Ejes: 7 pt.
  - Interior del gráfico: 6 pt.
- Los títulos vinculados a celdas se cambian también en su celda (Datos!B2…).

Paso 2:
- Las leyendas de barras llevan muestras anchas, añadiendo una serie blanca « » sin datos al final.

Paso 3:
- Ejes de 0,5 pt.
- Rejilla de 0,3 pt.
- Marcas hacia dentro.
- Etiquetas abajo.

Paso 5:
- Se aplica la paleta BdE_2026 en el orden de la guía.
- Las líneas van a 2,25 pt.

## G_DO2624_01: «Aumenta el uso de la inteligencia artificial…»

- Títulos de panel: «1 a» → «1.a», con 2 espacios tras el número, espacios dobles reducidos a uno y sangría bajo el título.
- Aviso: «Grandes␣» → «Grandes», sin el espacio final que hacía cortar a Excel.
- **Aviso, panel 1.c**: categorías a 6 pt en vez de 7, porque «Incompatibilidad» no cabe a 7 pt. Decidir si es mejor 7 pt en vertical.
- Panel 1.c: una marca del eje por categoría (el autor tenía una cada 2).
- Categorías de dos niveles: «PYMEs/Grandes» solo en la primera categoría de cada grupo, como Excel.

## G_DO2624_02: «El uso de IA tiene efectos significativos…»

- Títulos de panel: «2 a» → «2.a».
- Aviso: «Inversión␣» y «Grandes␣» recortados.
- Panel 2.a: crece a 13 filas para que quepa la leyenda de 6 entradas.
  - En el Excel la leyenda sigue algo más abierta que en el .ai, porque Excel reparte el hueco a partes iguales con entradas de 1 a 3 líneas.
- Panel 2.b: categorías en vertical a 6 pt, «Gasto servicios⏎externos».
- **Aviso, panel 2.c**: intervalo del eje fijado en 20. El autor fijó el máximo (100) y dejó el intervalo en automático, así que se fija para que Excel y el .ai numeren igual.
- **Aviso**: la FUENTE acaba 24 mm por debajo de la retícula. El gráfico no cabe en la página y hay que decidir a mano (reducir paneles o partirlo).
- Para revisar: la leyenda del 2.c pone «sin efectos» en minúscula y la del 2.b «Sin efectos». Viene así del autor.

## G_DO2628_01: «Bondad de la simulación…» (4 paneles de dispersión, 2×2)

- Los cuatro títulos de panel estaban dentro del gráfico y pasan a la hoja.
- La retícula es la de dos columnas iguales (paneles lado a lado).
- **Aviso**: hay dos gráficos sueltos del autor fuera de la retícula, a 278 mm. Se dejan como están; borrarlos si sobran.
- **Aviso, panel 1.b**: 11 puntos por encima del máximo fijado por el autor (3.000). Excel no los dibuja; ampliar la escala a mano si hace falta.
- **Aviso, panel 1.c**:
  - 1 punto (25) por debajo del mínimo fijado (40).
  - Escala de 40 a 140 con tramos vacíos (los datos van de 46,9 a 132).
- **Aviso**: los paneles 1.a, 1.b y 1.c van sin leyenda. Comprobar que el título explica lo que se ve.
- **Aviso, paneles 1.a, 1.b y 1.d**: intervalo fijado en 500, como en el G_DO2624_02.
- Marcadores del tamaño que puso el autor (2 pt): decisión del 2026-12-16; antes se subían a 5 pt y quedaban como una mancha.
- Leyenda del 1.d en fila, debajo del panel. En el .ai «Resto» pasa a una segunda línea porque la muestra de la plantilla deja más aire que Excel.
- El publicado solo tiene 1.a y 1.b, con otro título en el 1.b: el autor lo cambió después.

## G_DO2628_02: «Distribución de las edades de jubilación…»

- Paneles 2.a y 2.b: categorías en vertical. Con 19 categorías no caben en horizontal con el aire que necesita Excel; el publicado las tiene en horizontal, colocadas a mano.
- **Aviso**: punto final del título quitado (el título no lleva punto; decisión del 2026-12-16). El publicado añade «(2010-2017)»: corrección posterior.
- El publicado añade el título del eje «Edad (años)»: lo puso el autor después.

## G_DO2628_03: «Proceso de ingresos - valor de los indicadores categóricos de edad»

- **Aviso, nuevo**: el título de panel era el mismo título del gráfico y se ha quitado, como en el publicado.
- **Aviso**: escala de 6 a 9 en saltos de 0,5. El autor solo fijó el mínimo (6) y el máximo (9).
- Las categorías van en vertical, una de cada dos; el publicado las tiene todas en horizontal.
- Los marcadores de las dos últimas series se espacian, como mucho uno cada 4 mm.
- **Aviso**: «Régimen General - educación media» parece una media. La mayoría de las veces van discontinuas y del color de su serie: la app avisa y hay un botón para ponerla discontinua (decisión del 2026-12-16: que avise, no que la cambie).
- Erratas del autor que la app no toca: «Trabjadores», «dependentie». El publicado además pone «general», «especial», «mar» y «carbón» en minúscula.

## A_DO2628_G_01: «Reescalado del número de altas de jubilación…»

- «A1.a  Proporción…» con 2 espacios tras el número (arreglado hoy: la «A» de los anejos no se reconocía).
- Escala automática de 0,78 a 0,96 en saltos de 0,02, igual que Excel (arreglado hoy: el .ai ponía de 0,82 a 0,94).
- **Aviso**: «Promedio (alfa)» es una media; ver la nota del G_DO2628_03. El publicado la quita de la leyenda.
- **Aviso**: «Gráfico A1» → «Gráfico A.1», como lo publicado (decisión del 2026-12-16); el panel sigue «A1.a».

## Lo que no es de la app

El PDF del Excel que saca el Mac no sirve para comparar los gráficos con muchos puntos ni los marcadores de las líneas:
- en el G_DO2628_01 descoloca o pierde los puntos;
- en el G_DO2628_03 descoloca los marcadores o no los dibuja.

Con el PDF del Excel del autor pasa lo mismo. En Windows, con Adobe PDF, habría que comprobarlo.
