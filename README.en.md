<p align="center"><img src="docs/icono.png" width="128" alt=""></p>
<h1 align="center">MacClean</h1>
<p align="center">Finds what apps leave behind on your Mac, and uninstalls them with everything they own.<br>
<a href="README.md">Castellano</a></p>

## Downloads
| File | What it is |
|---|---|
| 💿 **[MacClean.dmg](../../releases/latest/download/MacClean.dmg)** | The app, ready to install |
| 📦 [Source code (zip)](../../archive/refs/heads/main.zip) | All the app's code |
| 📦 [Source code (tar.gz)](../../archive/refs/heads/main.tar.gz) | All the app's code |

> The app's interface is in Spanish only.

![Leftovers](docs/restos.png)

## What it does
- **Restos** (leftovers): files from apps that are gone, with the evidence for each one.
- **Desinstalar** (uninstall): an app, Homebrew formula or pipx package, with its settings, caches and logs.
- **Probar** (try): records what is there before you install something, then shows what appeared.
- **Lo aprendido** (learned): remembers your "not junk" and "belongs to…" answers.

![Uninstall](docs/desinstalar.png)

*Screenshots use sample data.*

## Safety
- Files go to the **Trash**; they are not deleted. Homebrew and pipx are the exception: they uninstall with their own command.
- Nothing is removed until you tick and confirm it. Anything that may hold your data starts unticked.
- macOS asks for the password, not the app.
- It can still be wrong: review the list and keep a backup.

## Install
Requires **macOS 14 or later** on **Apple Silicon**.

1. Download [MacClean.dmg](../../releases/latest/download/MacClean.dmg) and drag MacClean to Applications.
2. The app is not notarized by Apple, so macOS blocks it the first time. Open it, dismiss the warning and click
   **Open Anyway** in System Settings → Privacy & Security.
3. If it says it cannot read some places, grant **Full Disk Access** with the "Dar acceso…" button.

## Build
```sh
swift test                     # needs Xcode
./compilar.sh --sin-instalar   # leaves the app in .build/MacClean.app
./compilar.sh                  # also installs it in /Applications
```

## License
[PolyForm Noncommercial 1.0.0](LICENSE): you may use, study, modify and share it for **noncommercial** purposes.
Any commercial use requires prior permission: ask by opening an [issue](../../issues).
