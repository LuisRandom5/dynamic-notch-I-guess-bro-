#!/bin/bash
# Casa TV: la app de la tele que avisa de la lavadora y el refri sin la Mac (ver tv-app/README.md)
#   ./scripts/tv_app.sh build                compila y corre las pruebas
#   ./scripts/tv_app.sh install <ip-tele>    además la instala, le da los permisos y la abre
set -euo pipefail
cd "$(dirname "$0")/../tv-app"

if [ -z "${JAVA_HOME:-}" ]; then
    for studio in "$HOME/Applications/Android Studio.app" "/Applications/Android Studio.app"; do
        [ -d "$studio" ] && export JAVA_HOME="$studio/Contents/jbr/Contents/Home" && break
    done
fi
[ -f local.properties ] || echo "sdk.dir=$HOME/Library/Android/sdk" > local.properties
APK="$HOME/Library/Caches/CasaTV/build/app/outputs/apk/release/app-release.apk"
PACKAGE=com.luisrandom.casatv

case "${1:-build}" in
build|install) ;;
*) sed -n '2,4p' "../scripts/tv_app.sh"; exit 1 ;;
esac
if [ "${1:-build}" = install ] && [ -z "${2:-}" ]; then echo "Falta la IP de la tele"; exit 1; fi

./gradlew -q --console=plain --project-cache-dir "$HOME/Library/Caches/CasaTV/gradle" testDebugUnitTest assembleRelease
echo "✅ $APK"
[ "${1:-build}" = install ] || exit 0

TV="$2:5555"
adb connect "$TV"
WAS_INSTALLED=$(adb -s "$TV" shell pm list packages "$PACKAGE" | grep -c "$PACKAGE" || true)
adb -s "$TV" install -r "$APK"
# Dibujar encima de otras apps (como PiPup)
adb -s "$TV" shell appops set "$PACKAGE" SYSTEM_ALERT_WINDOW allow
# Las TCL bloquean el arranque automático con un permiso propio; en otras marcas no existe
adb -s "$TV" shell appops set "$PACKAGE" AUTO_START allow 2>/dev/null || true
# Al actualizar, el servicio se reabre solo: no hace falta interrumpir lo que estén viendo
if [ "$WAS_INSTALLED" != 0 ]; then echo "📺 Casa TV actualizada"; exit 0; fi
adb -s "$TV" shell am start -n "$PACKAGE/.MainActivity"
echo "📺 Listo: escribe tu cuenta de ConnectLife en la tele"
