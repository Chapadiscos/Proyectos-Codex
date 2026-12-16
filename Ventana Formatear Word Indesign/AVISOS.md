# Avisos del motor

Lo que escriben los scripts que lanza «Crear Publicación» (importar, llevar al número, preparar y
crear número, ortotipografía, finalizar, nueva publicación) sigue el mismo sistema que «Gráficos
Excel BdE» y «Cuadros Excel BdE», para que las tres apps vayan en la misma sintonía.

## Tipos de línea

| Empieza por | Qué es | En la app |
|---|---|---|
| `Aviso: …` | Algo que se aparta de lo que dejó el autor (o la galerada), o que hay que hacer a mano | Arriba, en rojo y negrita, con triángulo; cuenta en el globo «⚠ N» del paso |
| `Cambio: …` | Un arreglo hecho (corrección ortotipográfica, puntuación, enlaces…) | En naranja, plegado; debajo van sus ejemplos (líneas con sangría) |
| `ERROR: …` | El paso no ha podido terminar | Rojo, y además en una ventana |
| lo demás | Información (páginas, figuras, foliación…) | Normal |

**Qué es aviso.** Todo lo que cambia, quita, recorta o reinterpreta palabras, números o cosas del
autor; lo que no ha podido ponerse; lo que se queda distinto de la galerada; y lo que hay que
ajustar a mano. Ejemplos: la cabecera no cabe, título de la cornisa recortado, figuras
renumeradas, dudas que quedan en el texto, estilos del número que cambian, sobra texto.

**Qué no es aviso.** Los arreglos rutinarios que no cambian lo que el autor quería decir: las
correcciones ortotipográficas aplicadas (son `Cambio:`), el nombre del comentarista sacado de la
configuración, la portadilla puesta en su tabla…

## Marcas

- `⟪ … ⟫`: lo que cambia o se pierde dentro de la línea (la app lo pinta en rojo). Por ejemplo
  `renumeradas como ⟪9⟫.x`, `sin «⟪Fundamentos biomecánicos…⟫»`, `⟪Ladillo 1⟫ → ⟪Texto⟫`.
- Al final de la línea, dónde está en InDesign (la app pone una diana y, al pulsarla, lleva allí
  con `jsx/ver_marca.jsx`):
  - `⟦marco:<documento>|<id>⟧`: selecciona ese marco (o cualquier objeto con ese id).
  - `⟦pagina:<documento>|<nombre de página>⟧`: va a esa página.

Las dudas dentro del texto (texto condicional «Duda…») siguen siendo cosa de «Revisar dudas»; en
los avisos solo sale su recuento.

En los .toml de configuración, «⚠» sigue marcando las líneas que revisar: eso no es un aviso de la
app.
