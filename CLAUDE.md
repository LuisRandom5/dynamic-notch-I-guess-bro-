# Dynamic Notch

**Antes de cambiar algo, lee `COMO_FUNCIONA.md`.** Explica cada parte, dónde está, por qué se hizo así, los errores que ya pasaron y cómo probar. La sección 2 dice qué archivo tocar para cada cosa.

## Lo indispensable

- Responde en **español de México, sencillo y sin tecnicismos**. Al terminar da dos listas: **qué cambió** y **qué tiene que probar el usuario**.
- Pruebas: `./scripts/test.sh`, completas antes y después. Instalar: `./scripts/build_app.sh` (nunca `swift build` a secas).
- Instalar cierra la app y puede sacar la ventana del Llavero: junta cambios y revisa antes que no haya una llamada (`GET 127.0.0.1:48123/debug/activities`).
- La contraseña y los permisos de macOS los pone el usuario. No toques esas ventanas ni ajustes de seguridad.
- El repositorio es **público**: sin direcciones de red, correos, nombres ni recursos de Apple. Guarda en git local; **no subas ni publiques sin que lo pida**.
- Nunca se usa el micrófono, y lo copiado nunca se escribe en el disco.
- Las reglas de la lavadora y el refri están en dos lugares: `HomeActivityProvider.swift` y `tv-app/…/AlertEngine.kt`.
- No pongas sonidos de prueba si el usuario está oyendo música.

## Al terminar un cambio

Si cambió cómo funciona algo, actualiza `COMO_FUNCIONA.md` en el mismo cambio, y `CHANGELOG.md` si el usuario lo nota.
