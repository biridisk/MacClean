<p align="center"><img src="docs/icono.png" width="128" alt=""></p>
<h1 align="center">MacClean</h1>
<p align="center">Encuentra lo que dejan los programas en tu Mac y los desinstala con todo lo suyo.<br>
<a href="README.en.md">English</a> · <a href="CHANGELOG.md">Cambios</a></p>

## Descargas
| Archivo | Qué es |
|---|---|
| 💿 **[MacClean.dmg](../../releases/latest/download/MacClean.dmg)** | La app, lista para instalar |
| 📦 [Código fuente (zip)](../../archive/refs/heads/main.zip) | Todo el código de la app |
| 📦 [Código fuente (tar.gz)](../../archive/refs/heads/main.tar.gz) | Todo el código de la app |

![Restos](docs/restos.png)

## Qué hace
- **Restos**: archivos de programas que ya no están, con la prueba de por qué cree que sobran.
- **Desinstalar**: una app, un paquete de Homebrew o de pipx, con sus ajustes, cachés y registros.
- **Probar**: apunta lo que hay antes de instalar algo y te enseña lo que ha aparecido después.
- **Lo aprendido**: recuerda tus respuestas «No es basura» y «Es de…».

![Desinstalar](docs/desinstalar.png)

*Las capturas usan datos de ejemplo.*

## Cuidado con tus cosas
- Los archivos van a la **Papelera**; no se borran. Homebrew y pipx son la excepción: desinstalan con su propia orden.
- Nada se quita sin que lo marques y lo confirmes. Lo que puede tener datos tuyos no viene marcado.
- La contraseña la pide macOS, no la app.
- Aun así, puede equivocarse: revisa la lista y ten copia de seguridad.

## Instalar
Necesita **macOS 14 o posterior** y un Mac con **Apple Silicon**. La app está en castellano.

1. Descarga [MacClean.dmg](../../releases/latest/download/MacClean.dmg) y arrastra MacClean a Aplicaciones.
2. La app no está notarizada por Apple, así que la primera vez macOS la bloquea. Ábrela, cierra el aviso y pulsa
   **Abrir igualmente** en Ajustes del Sistema → Privacidad y seguridad.
3. Si avisa de que no puede leer algunos sitios, dale **Acceso total al disco** con el botón «Dar acceso…».

## Desde la terminal (solo lectura)
```sh
/Applications/MacClean.app/Contents/MacOS/MacClean --informe
/Applications/MacClean.app/Contents/MacOS/MacClean --programa Firefox
```

## Compilar
Con Xcode o sus herramientas de línea de órdenes (Swift 5.9 o posterior):
```sh
swift test                     # pruebas (necesitan Xcode)
./compilar.sh --sin-instalar   # deja la app en .build/MacClean.app
./compilar.sh                  # además, la instala en /Applications
```
Para enseñarle un programa nuevo basta con `Sources/macclean/Catalog.swift`.

## Licencia
[PolyForm Noncommercial 1.0.0](LICENSE): puedes usarla, estudiarla, modificarla y compartirla para fines **no
comerciales**. Para cualquier uso comercial hace falta permiso previo: pídelo abriendo una [incidencia](../../issues).
