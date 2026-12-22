# Casa TV

App para la tele (Google TV / Android TV) que avisa cuando la ropa está lista o el refri se queda abierto, **sin necesitar la Mac**. Pregunta a ConnectLife por su cuenta y dibuja el aviso encima de lo que estén viendo, con la forma de la isla.

## Instalar
La tele necesita la depuración por USB activada y esta Mac autorizada (lo mismo que usa el control de la tele de Dynamic Notch).

```bash
./scripts/tv_app.sh install <ip-de-la-tele>
```

Compila, corre las pruebas, instala, da los permisos y abre la app. Para actualizarla se usa el mismo comando: conserva la sesión y no interrumpe la tele. Después se escribe la cuenta de ConnectLife **en la tele**: no pasa por la Mac ni por ADB, que viaja sin cifrar.

Permisos que se dan por ADB:

| Permiso | Para qué |
|---|---|
| `SYSTEM_ALERT_WINDOW` | Dibujar el aviso encima de otras apps |
| `AUTO_START` (sólo TCL) | Arrancar sola al prender la tele. TCL lo bloquea por defecto y por eso PiPup se quedaba cerrada |

Para quitarla: `adb -s <ip>:5555 uninstall com.luisrandom.casatv`.

## Cómo funciona
- `WatcherService`: pregunta cada minuto (30 s si hay algo que vigilar). Con la pantalla apagada guarda los avisos; al prenderla pregunta de nuevo y muestra sólo lo que sigue siendo cierto, hasta 6 horas después.
- `AlertEngine`: decide qué avisar. Son las reglas de `HomeActivityProvider.swift` más dos casos de la tele: que estuviera dormida, y que la lavadora apague su Wi-Fi al terminar. Si cambias una regla, cámbiala en los dos lados.
- `ConnectLifeClient`: la misma API no oficial que `ConnectLifeClient.swift`, sólo para leer. No manda órdenes a los aparatos.
- `StatusServer`: `GET http://<tele>:7981/status` le dice a la Mac si la app está avisando; si es así, la Mac no repite el aviso.
- `MacReceiver`: muestra lo que manda Dynamic Notch (el banco de pruebas, o los avisos reales si la app no tiene cuenta). Llega por ADB y exige el permiso `DUMP`, que ninguna otra app tiene. Comparte la cola con los avisos propios: salen uno tras otro.
- `BootReceiver` y `WatchdogJob`: la abren al prender la tele y, si algo la cierra, en unos 15 minutos.

La contraseña se guarda cifrada con una llave del Android Keystore de la tele. "Cerrar sesión" la borra.

## Desarrollo
```bash
./scripts/tv_app.sh build
```
La compilación va a `~/Library/Caches/CasaTV`, porque iCloud duplica archivos dentro de Documentos. La versión `debug` acepta un servidor de prueba: `adb shell am start -n com.luisrandom.casatv/.MainActivity --es testServer http://10.0.2.2:8765`.
