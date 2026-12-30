# Cómo funciona Dynamic Notch

Guía para quien retome este proyecto, sobre todo otra IA. Explica qué hace cada parte, dónde está, por qué se hizo así y qué cuidar al cambiarla.

- **Escrita contra el código el 29 de diciembre de 2026** (versión 2.1 en preparación, rama `feat/casa-tv`).
- Si algo de aquí no coincide con el código, **manda el código**. Corrige esta guía en el mismo cambio.
- Los comentarios del código están en español y explican el porqué de cada decisión rara. Léelos antes de "simplificar" algo: casi siempre arreglan un error que ya pasó.

## Índice

1. [Empieza aquí](#1-empieza-aquí)
2. [Quiero cambiar… ¿dónde está?](#2-quiero-cambiar-dónde-está)
3. [Palabras que se usan](#3-palabras-que-se-usan)
4. [Compilar, instalar y probar](#4-compilar-instalar-y-probar)
5. [Cómo está armada la app](#5-cómo-está-armada-la-app)
6. [La ventana y los clics](#6-la-ventana-y-los-clics)
7. [Los modos de la isla](#7-los-modos-de-la-isla)
8. [Actividades y bolitas](#8-actividades-y-bolitas)
9. [Gestos](#9-gestos)
10. [Música](#10-música)
11. [Las barritas](#11-las-barritas)
12. [Menús, escritorios y pantalla completa](#12-menús-escritorios-y-pantalla-completa)
13. [Pantalla bloqueada](#13-pantalla-bloqueada)
14. [Avisos, uno por uno](#14-avisos-uno-por-uno)
15. [Claude y otros agentes](#15-claude-y-otros-agentes)
16. [Repisa, capturas y lo copiado](#16-repisa-capturas-y-lo-copiado)
17. [Casa y la tele](#17-casa-y-la-tele)
18. [Aspecto y animaciones](#18-aspecto-y-animaciones)
19. [Ajustes e idiomas](#19-ajustes-e-idiomas)
20. [Batería y rendimiento](#20-batería-y-rendimiento)
21. [Privacidad y seguridad](#21-privacidad-y-seguridad)
22. [La página web](#22-la-página-web)
23. [Errores que ya pasaron](#23-errores-que-ya-pasaron)
24. [Cómo le gusta al dueño](#24-cómo-le-gusta-al-dueño)
25. [Lo que falta](#25-lo-que-falta)

---

## 1. Empieza aquí

Dynamic Notch pone una Isla Dinámica como la del iPhone alrededor del notch de la Mac. En pantallas sin notch dibuja una cápsula flotante. Está hecha en Swift con SwiftUI y AppKit, sin librerías de terceros. No tiene ícono en el Dock: vive en la barra de menús.

Tres piezas hacen casi todo:

| Pieza | Qué decide |
|---|---|
| `AppState` | En qué modo está la isla (cerrada, con música, abierta, repisa) y todos los ajustes |
| `ActivityCenter` | Qué aviso va en el notch, cuál en una bolita y cuál espera |
| `NotchContainerView` | Dibuja la isla según lo que digan las otras dos |

Todo lo demás son **servicios** que se enteran de algo (música, batería, WhatsApp…) y se lo pasan a una de esas dos.

Antes de tocar algo:

1. Lee la sección de lo que vas a cambiar y la [23](#23-errores-que-ya-pasaron).
2. Corre `./scripts/test.sh`. Debe pasar completo antes y después.
3. Revisa si la app está en uso: instalar la cierra y la vuelve a abrir, y macOS puede pedir la contraseña del Llavero.

Otros documentos: `CLAUDE.md` (las reglas cortas), `ARCHITECTURE.md` (más técnico, de octubre de 2026, con partes viejas), `CHANGELOG.md` (historia para el usuario), `docs/API.md` (actividades desde scripts), `tv-app/README.md` (la app de la tele) y `PLAN_ISLA_DINAMICA.md` (plan y pendientes).

---

## 2. Quiero cambiar… ¿dónde está?

Las rutas son dentro de `Sources/DynamicNotch/`.

| Quiero cambiar… | Archivo |
|---|---|
| Tamaño, esquinas o resortes de la isla | `Views/NotchContainerView+Geometry.swift`, `Views/NotchTuning.swift`, `Core/ExitAnimationMetrics.swift` |
| La isla cerrada con música (portada y barras) | `Views/NotchCompactView.swift` |
| El reproductor abierto | `Views/NotchPlayerView.swift`, medidas en `Core/PlayerMetrics.swift` |
| Cómo se mueven las barritas | `Services/IslandSpectrum.swift` (movimiento), `Views/AudioVisualizer.swift` (dibujo) |
| El color de las barritas | `Views/ArtworkPalette.swift` |
| Una bolita: cómo se ve | `Views/NotchSatelliteBubbleView.swift` |
| Una bolita: cómo sale y se guarda | `Views/LiquidSatelliteModifier.swift`, `Views/LiquidMotionTuning.swift` |
| Quién va en el notch y quién en bolita | `Activities/PresentationEngine.swift`, `Activities/ActivityRelevance.swift` |
| Que la isla no tape menús | `Services/MenuBarSpace.swift`, `Services/MenuBarContents.swift` |
| Lo que pasa al cambiar de escritorio | `Services/DesktopSwipe.swift`, `Views/IslandFold.swift` |
| Gestos del trackpad | `Window/NotchGestureDispatcher.swift` |
| La pantalla bloqueada | `LockScreen/` (ver sección 13) |
| La hora de vidrio | `LockScreen/LockClockView.swift`, `LockScreen/GlassText.swift` |
| La letra de las canciones | `Services/LyricsService.swift`, `Services/LyricsTiming.swift`, `LockScreen/SyncedLyricsView.swift` |
| La portada que se mueve | `LockScreen/LivingCoverView.swift` |
| Carga y batería baja | `Activities/Providers/ChargingActivityProvider.swift`, `Activities/Templates/LowBatteryCardView.swift`, `Activities/Templates/BatteryNoticePillView.swift` |
| Mensajes de WhatsApp o iMessage | `Services/WhatsAppWebObserverService.swift`, `Services/MessagesObserverService.swift` |
| La repisa y lo copiado | `Views/NotchShelfView.swift`, `Views/ClipboardViews.swift` |
| La lavadora y el refri | `Activities/Providers/HomeActivityProvider.swift` **y** `AlertEngine.kt` de `tv-app` |
| En qué pantalla vive la isla | `Services/ScreenService.swift`, `Core/SurfaceGeometry.swift`; una en cada pantalla: `Window/TwinIslands.swift` |
| Una opción de Ajustes | `Views/Settings/SettingsView.swift` y su propiedad en `Core/AppState.swift` |
| El menú de la barra | `Menu/StatusPanel.swift`, `Menu/StatusItemManager.swift` |
| Traducir un texto | `Resources/en.lproj/Localizable.strings` |

---

## 3. Palabras que se usan

| Palabra | Qué es |
|---|---|
| **Isla** o **notch** | Lo que dibuja la app alrededor de la cámara |
| **Alas** | Lo que sobresale a los lados con música: portada a la izquierda, barras a la derecha (42 pt cada una) |
| **Bolita** o **satélite** | Un aviso separado del notch, en un círculo. Hay hasta dos a la vista |
| **Actividad** | Cualquier cosa que se muestra en la isla: un temporizador, una llamada, un mensaje (`LiveActivity`) |
| **Tarjeta** | Una actividad abierta hacia abajo, con su contenido |
| **Repisa** | La bandeja donde se guardan archivos un rato |
| **Vista grande** | El reproductor a pantalla completa de la pantalla bloqueada (`ambientCanvas`) |
| **HUD** | El aviso de volumen o brillo |
| **Casa TV** | La app aparte para la tele, en `tv-app/` |

---

## 4. Compilar, instalar y probar

```bash
./scripts/test.sh                        # pruebas (207 al escribir esto)
./scripts/test.sh --filter "MenuBar"     # sólo algunas
./scripts/build_app.sh                   # compila, firma, cierra la app y la vuelve a abrir
BETA_NUMBER=5 ./scripts/build_app.sh --beta   # .zip para probadores, sin herramientas de desarrollo
./scripts/tv_app.sh build                # la app de la tele y sus pruebas
./scripts/tv_app.sh install <ip-tele>    # instalarla en la tele
```

- **Usa siempre `build_app.sh`**, no `swift build` a secas: le faltan banderas y da errores que no son reales.
- Las pruebas compilan aparte, en `~/Library/Caches/DynamicNotchTests`.
- **Cada instalación puede sacar la ventana del Llavero.** Con la firma local, macOS cree que es otra app. Junta los cambios e instala lo menos posible. Se arregla con un certificado gratuito "Apple Development" (ver `README.md` › Firma estable); el script lo usa solo si existe.
- **Antes de instalar, mira que no haya una llamada** ni nada grabando: `GET /debug/activities` y busca `call_live_activity` o `system_privacy`.
- No abras la app ejecutando el binario desde la terminal: los permisos de macOS se le cargan a la terminal y se cierra. Usa `open DynamicNotch.app`.

### Ver qué está pasando

- **Registro:** `/tmp/notch_dnd.log`. Se escribe con `DNDLogger.log(...)`.
- **Diagnóstico por HTTP** en `127.0.0.1:48123` (`Services/AgentIPCService.swift`). Las rutas `/debug/…` sólo existen en la compilación de desarrollo. Las más útiles:

| Ruta | Para qué |
|---|---|
| `GET /debug/activities` | Qué actividades hay, cuál va en el notch y cuáles en bolitas |
| `GET /debug/menu-space` | Cuánto lugar dejan los menús de cada app y los íconos |
| `POST /debug/app-style` | Forzar cómo se acomoda la isla en una app (`{"app":"com.apple.Safari","style":"full"}`; sin `style`, lo quita) |
| `GET /debug/audio` | Si se está escuchando el sonido y los niveles de cada barra |
| `POST /debug/now-playing` | Leer qué suena, o simular una canción (`title`, `artist`, `album`, `source`, `isPlaying`, `position`, `duration`, `lyrics` en formato LRC) |
| `POST /debug/desktop-swipe` | Simular el gesto de cambiar de escritorio |
| `POST /debug/clipboard` | Poner ejemplos en lo copiado |
| `GET /debug/hit` | Zonas de clic |
| `POST /debug/speed` | Cámara lenta (`{"speed":0.15}`) |
| `POST /debug/settings-snapshot` | Dibujar una sección de Ajustes en `/tmp/dn_settings.png` (`{"tab":"Música"}`) |
| `POST /activity`, `/timer`, `/claude` | Las rutas de verdad, también sirven para probar |

- **Disparadores:** notificaciones distribuidas `com.luisrandom.DynamicNotch.<nombre>`. La lista está en `App/AppDelegate.swift`. Por ejemplo `testCharging`, `testLowBattery`, `testLowPowerMode`, `testWhatsAppAna`, `testMusicDemo`, `previewLockScreenPlayer`, `hideLockScreenPlayer`, `openTimer`, `openShelf`, `expand`, `collapse`. Se mandan así:

```bash
osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("com.luisrandom.DynamicNotch.testCharging", $(), $(), true)'
```

### Revisar una animación de verdad

Una captura fija no sirve. Lo que funcionó: sacar imágenes **sólo de la ventana de la isla** muchas veces por segundo con `CGWindowListCreateImage` (se carga con `dlsym`, porque el SDK ya no la expone) y armar una tira de cuadros. No graba la pantalla del usuario y no falla como `screencapture -v`, que a veces se congela.

### Probar con un monitor externo sin tenerlo

`scripts/monitor_de_prueba.m` crea uno de mentiras; macOS y la app lo ven como uno de verdad. Las instrucciones están en el archivo.

- Mover la isla: `POST /debug/island` con `{"placement":"withoutNotch"}` (monitor), `followCursor` (donde esté el puntero), `everywhere` (en todas) o `automatic` (notch). **Déjalo en `withoutNotch` (el de fábrica) al terminar**, porque cambia la preferencia del usuario.
- Capturas: `screencapture -x -D 2`. Para video con el puntero, `-C -v -V <segundos> -D 2`. No grabes con `-R` a la vez: oscurece la otra pantalla.
- Prueba siempre: abrir con un clic, pasar el puntero de una pantalla a otra y **desconectarlo mientras la isla está ahí**.

Para que la prueba no engañe:

- Si el usuario está oyendo música en esta Mac (`/debug/now-playing` con `elsewhere: false`), **no pongas sonidos encima**: mide con su canción.
- En demostraciones usa nombres inventados y poco comunes. Con uno real, la app toma la foto o las iniciales de sus contactos.

---

## 5. Cómo está armada la app

```
Sources/DynamicNotch/
├── App/          arranque (AppDelegate) y disparadores de prueba
├── Core/         AppState, medidas, resortes, ahorro de batería, idiomas
├── Window/       la ventana flotante, los clics y los gestos
├── Views/        lo que se dibuja: isla, reproductor, repisa, bolitas, Ajustes
├── Activities/   actividades: reparto, ciclo de vida
│   ├── Providers/   quien crea cada aviso (carga, llamada, temporizador…)
│   ├── Templates/   cómo se ve cada aviso
│   └── Debug/       paneles de prueba
├── Services/     lo que se entera de las cosas: música, audio, WhatsApp, batería…
│   └── Home/        lavadora, refri y tele
├── LockScreen/   la pantalla bloqueada
├── DragDrop/     arrastrar archivos
└── Menu/         el ícono de la barra de menús
Bridge/           biblioteca para preguntarle a macOS qué está sonando
Resources/        textos en inglés, script de perl del puente
scripts/          compilar, probar, hooks de Claude, comando dynamicnotch
tv-app/           Casa TV (Kotlin)
web/              página de presentación
```

**Arranque** (`AppDelegate.applicationDidFinishLaunching`): cierra cualquier copia anterior, crea la ventana y va encendiendo servicios uno por uno. El orden importa en un caso: `TVNotifier` antes que `HomeStore`, porque leer la contraseña de Casa puede sacar la ventana del Llavero y ese aviso sale en la tele.

**Camino típico de un aviso:**

```
algo pasa → Servicio → Provider arma una LiveActivity → ActivityCenter.publish
         → PresentationEngine.decide → currentActivity / secondaryActivities
         → NotchContainerView se redibuja con su resorte
```

**Reglas del código:**

- Los servicios son objetos únicos (`.shared`).
- Todo lo que cambie un `@Published` va en el **hilo principal**. Preguntas lentas (ventanas, accesibilidad, AppleScript) van en una cola aparte y regresan.
- La lógica que se puede separar es una función `static` **pura**, y ésa es la que se prueba. No pruebes objetos únicos como `MusicService.shared`: piden permisos de macOS y la prueba se cuelga.

---

## 6. La ventana y los clics

- `Window/NotchPanel.swift`: ventana sin bordes, transparente, que no roba el foco (`.nonactivatingPanel`), al nivel de la barra de menús, presente en todos los escritorios. Mide 680 × 440 pt aunque la isla sea chica.
- Como la ventana es más grande que la isla, **los clics fuera de la isla deben pasar** a lo que haya debajo. Lo resuelve `NotchHitTestView` con el área que calcula `NotchWindowManager.updateHitAreaForCurrentState` y las zonas que cada vista declara con `.notchHitRegion`.
- Si agregas algo que se pueda tocar y no responde, casi siempre falta su zona de clic.
- `NotchPanel` responde `true` a `_hasActiveAppearance`. Sin eso, macOS apaga el vidrio (gris y sin brillos) porque la ventana nunca es la activa. `LockScreenPanel` hace lo mismo.
- `Core/SurfaceGeometry.swift` describe dónde vive la isla: notch real (`physicalNotch`), notch dibujado (`virtualNotch`) o cápsula flotante (`floatingIsland`). `ScreenService` la calcula.
- **Más de una pantalla:** `ScreenService` elige dónde vive (`islandScreenPlacement`: el monitor que conectes, el notch, donde esté el puntero o en todas). **De fábrica se va sola al monitor que conectes al último y regresa al notch al quitarlo** (`SurfaceGeometry.newestMonitor`). En una Mac sin pantalla propia se queda en la principal. La isla de verdad es una sola. Al cambiar de pantalla se desvanece y aparece allá (`NotchWindowManager.repositionWindow`); mientras tanto `movingTo` guarda el destino, que puede cambiar a medio camino.
- **"En todas"** (`everywhere`, `Window/TwinIslands.swift` y `Views/TwinIslandView.swift`): la isla de verdad anda donde está el puntero, y cada una de las demás pantallas tiene una **gemela** que sólo enseña lo de la isla cerrada (música, bolitas, temporizador). Los avisos salen nada más donde estás.
  - Al pasar de pantalla se cambian de lugar sin que se note: primero aparece la gemela de aquí, la isla se va escondida, toma la forma de allá (`settleTime`) y reemplaza a esa gemela.
  - Con algo abierto la isla no se va detrás del puntero (`ScreenService.isBusy`).
  - Si cambias cómo se ve la isla cerrada en `NotchContainerView`, cámbialo también en `TwinIslandView`.
- Las pantallas se cuentan desde abajo y las ventanas y los menús desde arriba. Al comparar, pasa todo al mismo lado (`MenuBarScreens`) y mira **en qué pantalla** está algo, no sólo su tamaño.
- `Window/IslandPresence.swift`: macOS a veces deja la ventana amarrada a un solo escritorio, sobre todo tras dormir o bloquear. Esto lo detecta y crea otra ventana con el mismo contenido.

---

## 7. Los modos de la isla

`AppState.mode`:

| Modo | Qué se ve |
|---|---|
| `idle` | Sólo el notch |
| `compact` | Música: portada y barras a los lados |
| `expanded` | Reproductor abierto, 456 × 196 pt (264 de alto con el detalle del volumen) |
| `shelf` | La repisa |

- Al pausar, las alas se quedan **30 segundos** y luego se cierran.
- Abrir y cerrar: `AppState.expand()` y `collapse()` (en `Core/AppState+Mode.swift`). La entrada y salida escalonada del contenido está en `Views/NotchContainerView+Transitions.swift`.
- Con el reproductor abierto puede haber una **mini app** encima (`MiniAppKind`): temporizador (`Views/TimerMiniAppView.swift`), Casa (`Views/HomeMiniAppView.swift`) o el medidor de audio.
- Una **tarjeta de actividad** no es un modo: es `ActivityCenter.expandedActivity`, y manda sobre el modo. Sólo puede haber una cosa abierta a la vez.

---

## 8. Actividades y bolitas

Una `LiveActivity` tiene un `id`, una relevancia, un estilo y sus vistas. Estilos: `pill` (cápsula a los lados), `sliderPill` (volumen y brillo), `airpodsPill` y `card` (hacia abajo).

### Quién gana

`ActivityRelevance`, de más a menos: AirPods 1000 · llamada entrante y temporizador sonando 950 · llamada 920 · mensaje 900 · AirDrop 880 · batería 860 · último minuto del temporizador 850 · un agente pregunta 820 · temporizador 800 · Claude y descargas 700 · otras 600 · música 500 · repisa 400. Lo que pide atención suma 100.

`PresentationEngine.decide` reparte. Es una función pura, con sus pruebas:

- Primero lo urgente, luego lo más relevante; con la misma relevancia, lo que empezó antes.
- Una en el notch, hasta dos en bolitas y el resto en espera.
- La del notch no cambia antes de 3 s, salvo por algo urgente. Así no parpadea.
- El volumen y los avisos breves (`isSystemNotice`) pasan por encima de todo. Al irse, el notch queda limpio un momento y luego vuelve lo de antes.
- Lo que el usuario elige (deslizar entre bolitas, traer una al notch) manda sobre la relevancia.

**La música no es una actividad**: es lo que se ve cuando no hay otra. Sólo se vuelve bolita al recorrer el carrusel (`Activities/ActivityCenter+Carousel.swift`).

**Claude, la repisa y lo marcado con `prefersBubble`** nunca ocupan el notch, sólo son bolitas.

### Las bolitas

- Cada una conserva su lado mientras viva (`PresentationEngine.assignSides`). La primera va a la derecha.
- El anillo y el ícono se apagan antes de tocar la isla (`LiquidSatelliteModifier.drawingOpacity`); si no, la orilla los rebana.
- Salen y entran como gotas con `LiquidSatelliteHost`. No uses transiciones de SwiftUI para esto: en macOS 27 no les llega su valor.
- Las que se van se siguen dibujando un momento en `departingSatellites`.
- Clic: lo que diga `bubbleTapAction` (abrir su app, traerla al notch o expandirla). Mantener presionado siempre la expande (`Activities/ActivityCenter+Fusion.swift`).

### No avisar de lo que ya estás viendo

`Activities/AppVisibilityMonitor.swift`: la bolita de una app se esconde mientras esa app está a la vista.

- La primera vez **espera a saber** antes de sacar la bolita. Si no, salía y se escondía.
- La app que está al frente siempre cuenta como vista, aunque la lista de ventanas de macOS diga que la tapan: al cambiar de app, esa lista tarda cerca de un segundo.
- Los demás cambios se confirman con dos lecturas.

### Ciclo de vida

`Activities/ActivityLifecycle.swift`: duran máximo 8 horas, se atenúan si nadie las actualiza (`staleDate`) y alertan como mucho cada 30 s.

### Agregar un aviso nuevo

1. Crea su Provider en `Activities/Providers/`, con un `id` fijo.
2. Elige una relevancia de `ActivityRelevance`; no inventes números.
3. Publica con `ActivityCenter.shared.publish(actividad)`. Volver a publicar con el mismo `id` la actualiza.
4. Quítala con `remove(id:)`, `dismissWithAnimation(id:)` o `end(id:…)` si quieres que muestre un resumen.
5. Si es breve, pon `isSystemNotice = true` y `duration`.
6. Agrega su ajuste para apagarla, un disparador de prueba y, si viene de una app, su lugar en `ActivitySourceApp`.

Desde fuera de la app también se puede, sin tocar código: `docs/API.md`.

---

## 9. Gestos

`Window/TrackpadGestureRecognizer.swift` entiende los dedos y `Window/NotchGestureDispatcher.swift` decide qué hacer según lo que esté en pantalla. Un gesto hace **una sola cosa**, y la inercia no cuenta.

| Con la isla… | Deslizar | Hace |
|---|---|---|
| cerrada | abajo | abre |
| cerrada | a los lados, sobre la isla | recorre las bolitas; si no hay, esconde o regresa la música |
| abierta | arriba | cierra siguiendo los dedos |
| abierta | abajo | muestra el volumen |
| abierta | a los lados | reproductor ⇄ repisa |
| con un mensaje | abajo / arriba | responder / quitar |
| en llamada | abajo / arriba | abrir / cerrar la tarjeta |

El **cierre interactivo** sigue los dedos y decide al soltar. Lo que cambia en cada movimiento (hasta 120 por segundo) vive en `Core/GestureFeedback.swift` y **no** en `AppState`: publicar ahí redibujaba unas veinte vistas y se trababa.

---

## 10. Música

### De dónde sale

| Fuente | Cómo |
|---|---|
| Spotify y Apple Music | Los avisos que publican solos, más AppleScript para la posición y los botones (`Services/MusicService.swift`) |
| Navegadores y lo demás | "Ahora suena" de macOS (`Services/NowPlayingService.swift`) |

Lo segundo es privado de macOS y **sólo responde a programas de Apple**. Por eso `Bridge/MediaRemoteBridge.swift` se compila como biblioteca y la carga `/usr/bin/perl`, que está firmado por Apple. No lo conviertas en un programa propio: dejaría de funcionar.

- **La música conserva su lugar.** Un reel o un video no quita la canción de la isla (`musicKeepsItsPlace`), y si algo la quitó, regresa sola (`recoverPlayingMusic`).
- **El tiempo se calcula con el reloj** desde un punto conocido; no se suma un segundo por tic. Cada 10 s se compara con el reproductor.
- **Spotify da la duración en milisegundos**, Apple Music en segundos.

### Portada

`Services/ArtworkResolverService.swift`: primero la que da el reproductor; buscarla por nombre es lo último y exige que coincidan título y artista. Se guardan hasta 500 en `~/Library/Caches/com.luisrandom.DynamicNotch/Covers`. Una canción se identifica por título, artista y álbum (`SongIdentity`), porque hay muchas que se llaman igual.

### Cuando suena en otro aparato

`Services/LocalAudioOutput.swift` nota que Spotify dice "reproduciendo" pero no sale sonido de la Mac. `Services/PlaybackLocation.swift` busca en la red qué aparato es. Entonces las barras se quedan quietas, se muestra el nombre del aparato y el volumen de la isla mueve el de allá (`Services/SpotifyVolume.swift`).

### Letra

- `Services/LyricsService.swift` la pide a LRCLIB (gratis, sin cuenta), mandando sólo título, artista y duración. Si no hay, no inventa nada.
- Las letras traen el segundo en que empieza cada línea. El avance **dentro** de la línea lo estima `Services/LyricsTiming.swift` con el ritmo al que se canta esa canción. Si traen el tiempo de cada palabra, se usa ése.
- Las partes sin voz de 5 s o más muestran puntos.
- La letra sigue lo que se **oye**: `AudioSpectrumEngine.measureOutputLatency` le pregunta al aparato cuánto se atrasa (los AirPods, unos 0.17 s). Eso no escucha nada.

---

## 11. Las barritas

Es la parte que más se ha ajustado. Imitan las de un iPhone real, medidas cuadro por cuadro.

**Camino:** sonido que sale de la Mac → `AudioSpectrumEngine` (espectro de 4096 muestras) → `IslandSpectrum` (seis alturas) → `AudioVisualizer` (dibujo).

**De izquierda a derecha:** bombo, bajo, voz grave, voz, tarola y platillos.

**Reglas de `IslandSpectrum`:**

- **Una sola escala para todas.** Lo que suena bajito se queda en puntito. No estires cada barra por su cuenta: se intentó y los bajos se veían exagerados.
- La del bajo (la segunda) casi nunca pasa de la mitad.
- Suben y bajan igual de rápido, unas 7 centésimas, sin rebotar.
- `punch` exagera los golpes y las caídas: aleja cada barra de donde venía andando. Es el ajuste **Qué tanto se mueven** (`SpectrumMetrics.islandPunch`, de 0 = como el iPhone a 2; viene en 1.1).
- `IslandBarShape`: van a la misma distancia y engordan hasta 1.44 veces al crecer. Miden 20 pt como máximo.

**De dónde salen los números:** del estudio publicado en [vorssaint/vorssaint-utils#3752](https://github.com/vorssaint/vorssaint-utils/pull/3752) (GPL-3.0; **hay que darle crédito al publicar**) y de un video de un iPhone 15.

**Cuándo escucha:** sólo si algo suena, suena aquí y hay barras a la vista (`Services/LiveAudioDemand.swift`). Con la Mac bloqueada, nunca. Mientras escucha, macOS muestra un punto morado.

**Si no puede oír** (canciones protegidas llegan en silencio), `Services/ProceduralMotionEngine.swift` las mueve al ritmo real de la canción, que saca `Services/SongTempoAnalyzer.swift`.

**Color:** el que más llama la atención de la portada, o sus dos si tiene dos bien distintos (`Views/ArtworkPalette.swift`).

Los otros estilos de Ajustes (Suave, Normal, Intenso) usan el método anterior, que sigue dentro de `AudioSpectrumEngine`.

---

## 12. Menús, escritorios y pantalla completa

### No tapar los menús (`Services/MenuBarSpace.swift`)

Sirve para **cualquier app**, no sólo Safari.

1. Al cambiar de app, pregunta por accesibilidad dónde acaba su último menú de cada lado.
2. También mide los íconos de la derecha: reloj, Wi‑Fi y demás (`MenuBarIcons` en `Services/MenuBarContents.swift`).
3. Con ese espacio decide las alas: `both`, `rightOnly` (sólo la portada, a la derecha), `leftOnly` o `none`.
4. Recuerda la medida de cada app para acomodarse al instante la próxima vez.

Detalles que cuestan caro si se pierden:

- **Al cambiar de app, lo que se mueve sin parar se queda quieto 0.5 s** (`Services/AppSwitch.swift`: las barritas y el logo de Claude). Con el Organizador Visual encendido, macOS congela unas décimas las ventanas que se están actualizando justo ahí, y lo demás de la isla se veía como un corte. Si agregas algo que se mueva de corrido con la isla cerrada, respeta `AppSwitch.shared.isHappening`.
- Además **espera 0.25 s** (`activationTime`) antes de moverse. La bolita de la app que llega se guarda justo antes (`AppVisibilityMonitor.frontTime`), para que no cambie de lado primero.
- Una segunda medida que da lo mismo **no interrumpe** el movimiento en curso (`destination`).
- Si un lado se queda, no se mueve; sólo se recoge el otro (`Motion.sliding`). Para cruzar de lado pasa por dentro de la cámara.
- Si no cabe y está guardada, se asoma 3 s al cambiar de canción.
- En cada app se puede elegir: automático, completa, sólo la portada o guardada (`IslandAppStyle`).

### Pantalla completa

- Con un video o con música sonando, la isla se esconde (`Services/FullScreenMediaMonitor.swift`).
- Si no se esconde, usa todo el espacio: ahí no hay menús a la vista. Al subir el cursor y bajar la barra, se vuelve a acomodar (`MenuBarVisibility`).
- En una MacBook con notch, la ventana de la barra de menús **nunca desaparece** de la lista de macOS. Por eso se pregunta por el tipo de escritorio (`Spaces.isFullScreen`) y no por esa ventana.

### Cambiar de escritorio (`Services/DesktopSwipe.swift`)

La isla está fija en todos los escritorios, así que al deslizar se quedaba pintada encima. Ahora se cierra al ritmo de los dedos (`Views/IslandFold.swift`), desaparece y vuelve a abrirse al llegar. Escucha el mismo gesto que usa el Dock, sólo para leerlo. Con el teclado no hay gesto y la isla se queda como está.

---

## 13. Pantalla bloqueada

macOS no deja poner cosas ahí con funciones públicas. `LockScreen/LockScreenSkyLightBridge.swift` usa una parte privada (SkyLight) y, si algún día falta, apaga la función sola en vez de fallar.

- `LockScreenManager`: cuándo aparece. Se muestra al bloquear con música y se va un rato después de pausar.
- `LockScreenPanel`: su ventana. **Nunca recibe el teclado**, para no estorbar la contraseña ni Touch ID. No cambies eso.
- `LockScreenPlayerView`: elige el estilo. **Grande** (`heroWidget`), **Compacto** (`compactCard`) o **Con letra** (`ambientCanvas`), que es la vista grande.

**La vista grande** (`LockScreen/AmbientMusicCanvasView.swift`):

| Parte | Cómo funciona |
|---|---|
| Portada en movimiento | `LivingCoverView`: separa a la persona del fondo con Vision, rellena el hueco que deja y mueve cada capa a su ritmo con un dibujo en Metal a 30 cuadros. Todo en la Mac |
| Hora | `LockClockView`: los mismos números que usa macOS (`ADTNumeric.ttc`), en 12 o 24 horas según la Mac |
| Vidrio | `GlassText`: convierte el texto en su contorno, porque el vidrio de Apple sólo se recorta con figuras |
| Letra | `SyncedLyricsView`: la línea se llena letra por letra y las demás suben una tras otra |
| Botones de arriba | Quitar la letra, portada normal o en movimiento, y cerrar |

- Las portadas en video de Apple Music son de Apple y no se pueden usar; por eso existe la propia.
- El movimiento entre la persona y el fondo es chico **a propósito**: con más, se ve un halo alrededor.
- Sobre portadas muy claras, la hora lleva una sombra difusa detrás (`LockClock.glare`).
- Una `.shadow` sobre el vidrio lo aplana y le quita los brillos.
- El dibujo de Metal va como texto dentro de `LivingCoverView` porque compilar por terminal no arma archivos `.metal`. Una prueba revisa que compile.
- **Para verla sin bloquear:** Ajustes › Pantalla bloqueada › Ver cómo se ve, o el disparador `previewLockScreenPlayer`. Dura 10 segundos.

---

## 14. Avisos, uno por uno

| Aviso | Cómo se entera | Qué cuidar |
|---|---|---|
| **WhatsApp** (`WhatsAppWebObserverService`) | Lee la pestaña de WhatsApp Web en el navegador, por JavaScript si se deja o por accesibilidad | No avisa si estás viendo WhatsApp. Recuerda lo ya avisado 48 h |
| **iMessage** (`MessagesObserverService`) | Los avisos del Centro de notificaciones y la app Mensajes | Lee el aviso, muestra el suyo y quita el de macOS |
| **Responder** (`MessageReplyService`) | Abre el chat y confirma que sea el correcto | **Si no está seguro del destinatario, no manda nada**: copia la respuesta y avisa. No relajes esto |
| **Llamadas** (`CallDetectorService`) | FaceTime y celular por TelephonyUtilities (privado); WhatsApp y Discord por accesibilidad | El micrófono sólo se consulta, nunca se abre |
| **Volumen y brillo** (`VolumeInterceptorService`, `BrightnessService`) | Intercepta las teclas y esconde el aviso de macOS | Necesita el permiso de Accesibilidad |
| **Carga** (`ChargingActivityProvider`) | macOS avisa | Batería sin contorno: color oscuro y lo cargado encima, como el iPhone |
| **Batería baja** (`LowBatteryCardView`) | Al cruzar 20, 10 y 5 % | Un solo aviso aunque cruce varios. Tocarla activa el ahorro (abajo) |
| **AirPods** (`BluetoothAudioService`, `AirPodsBLEMonitor`) | Bluetooth | Las animaciones son de Apple: sólo se bajan si la persona acepta y **nunca van en el repositorio**. El modelo sale del código de producto, no del nombre (abajo) |
| **Bloq Mayús, red, VPN, cámara, micrófono, Concentración** (`SystemStatusActivityProvider`) | macOS avisa o se consulta | La cámara y el micrófono nunca se abren |
| **Próxima reunión** (`CalendarActivityProvider`) | Calendario | Viene apagado; pide permiso al encenderlo |
| **Descargas** (`DownloadsActivityProvider`) | El progreso que publican Safari y otras apps | Una sola bolita para todas |
| **AirDrop** (`AirDropTransferMonitor`, `AirDropObserverService`) | El registro de macOS y la carpeta Descargas | |
| **Temporizador y cronómetro** (`TimerActivityProvider`) | Propio, con la hora real | Le deja el notch a la música y se va a bolita |

**Qué AirPods son:** el nombre lo pone la persona y no dice la generación. Al arrancar se lee el código de producto de los emparejados (`BluetoothAudioService.loadPairedModels`) y se baja su animación, si la aceptó. Los códigos están en `AirPodsModel.known` y salen de los que declara macOS en CoreTypes. El nombre del paquete de Apple engaña: `AirPodsPro1,3` son los Pro 3 y `AirPods3,7` los AirPods 5; para uno nuevo, compara sus imágenes. Si el modelo no es seguro, no se escribe. Al conectar salen las alas; con el puntero la isla baja un poco y enseña nombre y batería (`ActivityCenter.isPeekingHeadphones`), y el clic abre la tarjeta. Mientras la ves no se va. El mismo par llega con varios nombres al conectarse; `isAirPodsAlias` deja sólo uno. La batería viene de 10 en 10 hacia arriba (3 % llega como 10), también en `system_profiler` y `pmset`: por eso hasta 10 se escribe "≤10%", y el estuche con 20 o menos sale en rojo en el ala. Que la tarjeta salga sola 8 s es opcional y viene apagado (`airPodsOpenCardOnConnect`). Sin mover el puntero se prueba con `POST /debug/headphones-pointer` (`enter`, `tap`, `leave`).

**Otras marcas** (`Services/HeadphoneAccessory.swift`, `Activities/Templates/HeadphonesCardView.swift`): Beats, Sony, JBL y demás van por el mismo aviso, con `accessory` en el estado. Son audífonos si lo dice su clase Bluetooth o su nombre; coches, teles y micrófonos no cuentan. La marca sale del nombre o del código del fabricante, y si no es segura no se escribe. Para agregar una, ponla en `brands`. Los dibujos son SF Symbols, sin fotos de nadie. La batería se pregunta dos veces (a los 0.3 y 4 s) y, si no la dan, sale "Conectado". El reporte de macOS lo lee `BluetoothReportDevice.parse`. Se prueba con `POST /debug/headphones` y `{"name": "WH-1000XM5", "battery": 70}`.

**Tarjeta transparente** (`airPodsClearCard`): con audífonos en pantalla, `DynamicNotchBackgroundView.prefersClear` usa siempre el vidrio `clear` con poco velo, también sobre fondos claros. Por eso el texto lleva sombra (`clearCardShadow`), en el contenido y nunca en el vidrio.

**Modo de bajo consumo** (`Services/LowPowerMode.swift`): una app no puede encenderlo. Si hay un atajo llamado "Modo de bajo consumo" en Atajos, lo ejecuta; si no, abre los Ajustes de batería.

La animación de batería baja (anillo tipo radar y paso a amarillo) copia medidas y tiempos de iOS 26, vistos cuadro por cuadro.

---

## 15. Claude y otros agentes

- `scripts/claude_notch_hook.py` se registra en los hooks de Claude Code y manda a `/claude` en qué va. Nunca debe bloquear a Claude: siempre termina bien y rápido.
- `scripts/claude_permission_hook.py` muestra en la isla los permisos que pide y espera la respuesta. Si no contestas, Claude usa su ventana normal.
- `scripts/claude_statusline.py` manda cuánto uso de la suscripción queda.
- `Activities/Providers/ClaudeActivityProvider.swift` lo convierte en bolita y tarjeta (`Activities/Templates/ClaudeStatusView.swift`).
- `Services/ClaudeAttentionMonitor.swift` avisa en la tele si Claude te espera y no estás.
- **En la tele nunca se dice qué pediste ni qué comando es**: la ve toda la casa.
- `AgentActivityProvider` hace lo mismo para otros agentes, con el comando `scripts/dnotch`.

---

## 16. Repisa, capturas y lo copiado

**Repisa** (`Services/ShelfStorageService.swift`): arrastra un archivo al notch y se guarda en `~/Library/Application Support/DynamicNotch/Shelf`. Según el ajuste, **lo mueve o lo copia**; se puede regresar a su lugar o deshacer. Son archivos del usuario: no los toques en pruebas. `DragDrop/DragDetectionProbe.swift` detecta que se acerca un archivo.

**Capturas** (`Services/ScreenshotShelf.swift`): las nuevas aparecen 10 minutos, hasta 3. Son una referencia; el archivo se queda donde lo guardó macOS.

**Lo último que copiaste** (`Services/ClipboardHistory.swift`): viene apagado.

- **Vive sólo en la memoria.** Nunca se escribe en el disco ni en el registro.
- Lo que copia un gestor de contraseñas no entra.
- Lo que parece contraseña sale con puntitos y se borra a los 5 minutos.

---

## 17. Casa y la tele

**Casa** (`Services/Home/`) lee la lavadora y el refri por la nube de ConnectLife. La API no es oficial: puede cambiar sin aviso y no hay que saturarla (30 s con la lavadora en marcha, 60 s en reposo, 120 s con batería). El correo va en las preferencias y la contraseña en el Llavero.

**Reglas de los avisos** (`HomeActivityProvider`):

- "La ropa está lista" al terminar, y un recordatorio a los 15 minutos. La lavadora quita el seguro de la puerta al terminar: eso **no** quiere decir que ya la vaciaron.
- El refri sube y baja solo entre 8 y 11 °C. Por eso avisa desde 10 °C sólo si pasan 2 horas, o desde 13 °C a los 15 minutos.

**Las mismas reglas están en `tv-app/…/AlertEngine.kt`. Si cambias una, cambia la otra.**

**Casa TV** (`tv-app/`) es una app para Google TV que avisa sola, aunque la Mac esté apagada. La Mac le pregunta en `http://<tele>:7981/status` si está funcionando y, si es así, no repite el aviso. Los que sólo sabe la Mac (Claude, temporizador, contraseña) se los manda por ADB. Si la tele no tiene Casa TV se usa PiPup, otra app.

**Control de la tele:** `Services/Home/TVRemote.swift`, por ADB.

Nada de la tele está en la beta (`BuildFlavor.hasTVSupport`).

---

## 18. Aspecto y animaciones

**Tres estilos** (`NotchAppearanceMode`): negro puro, cristal oscuro y cristal claro. El interruptor "Liquid Glass" (Ajustes › Apariencia y menú de la barra, `usesLiquidGlass`) pasa a negro y, al encenderlo, regresa el cristal que tenías. Con "Reducir transparencia" o "Aumentar contraste" de macOS siempre es negro. El vidrio es el Liquid Glass de Apple, desde macOS 26.

**Reglas que evitan errores feos:**

- Usa resortes con `AnimationSpeedManager.shared.spring(...)`, no animaciones lineales, para la forma de la isla.
- El tamaño viaja **dentro de la figura** (`ElasticPillShape.surfaceSize`), así fondo, borde y recorte van juntos.
- El contenido se recorta con `SurfaceClip`, no con `.clipShape`: con algo recién puesto, `clipShape` toma el tamaño final y se sale de la isla mientras crece.
- No cambies de una vista a otra a la mitad de una animación de la forma: la que sale se dibuja afuera.
- `MorphBlur` desenfoca un instante el contenido mientras cambia la forma. Es a propósito.
- Respeta "Reducir movimiento" (`accessibilityReduceMotion`).

---

## 19. Ajustes e idiomas

- Cada ajuste es una propiedad `@Published` de `AppState` que se guarda sola en `UserDefaults` con su propio nombre. Las opciones de las listas están en `Core/AppSettingsTypes.swift`.
- La ventana es `Views/Settings/SettingsView.swift`, con piezas ya hechas: `SettingsGroup`, `SettingToggle`, `SettingSlider`, `SettingPicker`.
- Para agregar uno: la propiedad en `AppState` con su valor de fábrica, la fila en `SettingsView` y sus textos en inglés.
- **El español es el idioma base.** Un `Text("…")` se traduce solo; lo demás pasa por `L("…")`. La traducción va en `Resources/en.lproj/Localizable.strings`. Revisa con `plutil -lint` y que no haya claves repetidas.

---

## 20. Batería y rendimiento

- **Ahorro** (`Core/EnergySaver.swift`): con batería, lo que la app pregunta una y otra vez se espacia. Usa `PacedTimer(every:saving:)` para cualquier consulta repetida.
- **Pantalla apagada o bloqueada** (`Core/SystemIdleState.swift`): las consultas se detienen.
- Prefiere que macOS avise en vez de preguntar.
- `CGWindowList` y accesibilidad cuestan decenas de milisegundos: fuera del hilo principal.
- Preguntarle a cada proceso es carísimo: cada pestaña de Safari es uno y tarda 200 ms en contestar. Filtra antes por los que tienen interfaz.
- Medido el 28 de diciembre de 2026: cerca de 1 % de CPU en reposo, 10 % con música y barras, y 11 a 21 % con la vista grande.

---

## 21. Privacidad y seguridad

Son promesas de la app. No las rompas:

- **Nunca se usa el micrófono.** Las barras oyen lo que sale de la Mac, y no se graba.
- **Lo copiado no toca el disco.** El registro no guarda el texto de los mensajes.
- **El servidor local sólo acepta esta Mac** y rechaza lo que venga de una página web (`AgentIPCService`).
- **Las rutas `/debug` no existen en la beta.** Tampoco hay un "modo administrador" escondido, por decisión.
- **Ni claves ni contraseñas en el código.** Van en el Llavero; en la tele, cifradas.
- **El repositorio es público.** No subas direcciones de red, correos, nombres ni recursos de Apple.

**A dónde se conecta la app:** LRCLIB (letra), iTunes (portada de último recurso y un avance de 30 s para el ritmo), Spotify (sus portadas), ConnectLife (sólo con cuenta), Apple (animaciones de AirPods, sólo si se acepta) y la red de la casa (la tele y los aparatos con Spotify).

**Funciones privadas de macOS que usa:** MediaRemote, SkyLight, DisplayServices y TelephonyUtilities. Se cargan en marcha y, si faltan, esa función se apaga. Por ellas la app no puede entrar a la Mac App Store.

---

## 22. La página web

`web/index.html`, una sola página sin herramientas de compilación, con sus videos en `web/media/`.

- Estilo: minimalista, blanco y morado, mucho aire.
- Los videos se grabaron con la app de verdad sobre un fondo morado. La canción, la portada, la letra y los nombres son inventados. Mantenlo así.
- "También en tu monitor" es **un solo video** (`monitor.mp4`) con las dos pantallas juntas, para que no se desfasen. El SVG dibuja los aparatos encima y `#pantallas` recorta el video; si cambias el tamaño de uno, cambia el otro. El monitor es el de prueba (sección 4).
- **No está en GitHub.** El fondo es de Apple y el repositorio es público: hasta tener uno propio, `web/` está en `.gitignore` y sus versiones viven en la rama `pagina-local`, que **no se sube**.

---

## 23. Errores que ya pasaron

| Pasó | Por qué | Regla |
|---|---|---|
| La isla se cortaba al cambiar de app; primero se culpó a la grabadora y luego sólo se esperó un poco | Las barritas y el logo de Claude se movían sin parar, y macOS congela esas ventanas al cambiar de app | Si el usuario ve algo, créele. Una ventanita de prueba con una cosa distinta en cada una encontró la causa en minutos |
| Los bajos se veían exagerados | Cada barra se estiraba por su lado | Una sola escala |
| La bolita de Claude salía y se escondía | Se mostraba antes de saber si estabas viendo Claude | Primero preguntar, luego mostrar |
| La bolita se iba a la izquierda y luego se escondía | Se enteraba tarde de que Claude estaba al frente | La app del frente cuenta como vista de inmediato |
| Una bolita desaparecía por un punto de espacio | Los íconos de la barra traen aire a los lados | `MenuBarIcons.padding` |
| La isla se movía dos veces al abrir la app | "Sin límite" se guardaba como 100000 y no se convertía de regreso | `MenuBarSpace.free(saved:)` |
| El vidrio salía gris y plano | macOS lo apaga en ventanas que no están activas | `_hasActiveAppearance` |
| El aviso de batería salía tres veces | Se revisaba un nivel por vez | `BatteryService.crossedThresholds` |
| No llegaba "La ropa está lista" a la tele | La lavadora quita el seguro al terminar y parecía que ya la vaciaron | Ver sección 17 |
| Una respuesta podía irse a otra persona | Bastaba una parte del nombre | El nombre debe coincidir completo |
| El swipe se trababa | Cada movimiento publicaba en `AppState` | `GestureFeedback` aparte |
| La isla desaparecía al desconectar un monitor | Terminaba de mudarse al lugar viejo | `movingTo`, y `IslandPresence` la regresa por si acaso |
| La isla se cerraba sola recién abierta, con un monitor | Una ventana grande en la otra pantalla parecía pantalla completa: sólo se veía el tamaño | `FullScreenDetectorService.covers` |
| Una prueba se quedaba colgada | Usaba un objeto único que pedía un permiso | Sólo funciones puras |
| Un ritmo de prueba sonó encima de la música del usuario | No se revisó si estaba oyendo algo | Ver sección 4 |

---

## 24. Cómo le gusta al dueño

- Habla español de México, informal. **Explícale sin tecnicismos.**
- Al terminar, siempre dos listas: **qué cambió** y **qué tiene que probar**.
- La vara es el iPhone: si dudas de cómo debe verse o moverse, busca cómo lo hace la Isla Dinámica real y mídelo.
- Le gustan los detalles finos y que las cosas se puedan personalizar en Ajustes.
- No cambies el aspecto de la isla sin que lo pida.
- Di qué comprobaste y qué no. Si te equivocaste, dilo.
- **No publiques ni subas a GitHub sin que lo pida.** Guardar en git local sí.
- Las contraseñas y los permisos de macOS los pone él: nunca le hagas clic a esas ventanas ni cambies ajustes de seguridad.
- No borres archivos suyos sin preguntar.

---

## 25. Lo que falta

**Para publicar (decidido: código abierto con donaciones):**

- Licencia GPL-3.0. La obliga la parte de Casa, basada en librerías con esa licencia.
- Créditos: ConnectLife (`connectlife` y `connectlife-ha`), PiPup, LRCLIB y el estudio de las barras.
- Página pública, fondo propio y descarga lista.
- Firma con certificado de Apple. Sin una cuenta de pago, macOS advierte al abrirla.

**Sin comprobar con las manos** (funcionan en pruebas o en vista previa):

- Hora de vidrio, portada en movimiento y audio apagado con la Mac **de verdad** bloqueada.
- Batería baja real y el atajo de bajo consumo.
- Que la letra y las barras vayan a tiempo con AirPods.
- Bajar la barra de menús con el cursor en pantalla completa.
- Responder un iMessage real.
- Un monitor externo físico. Con uno simulado funciona; falta la pantalla bloqueada con dos pantallas.

**Ideas anotadas:**

- **Contar cuánta gente la usa, sin espiar** (al usuario le gustó, para más adelante). La app revisaría una vez al día si hay versión nueva descargando un archivito de las versiones de GitHub; GitHub ya cuenta las descargas. Otros dos archivitos, uno al instalar y otro una vez al mes, darían instalaciones nuevas y gente activa por mes. Sin identificadores, avisando la primera vez y con un interruptor en Ajustes. Antes hay que subir la app lista a las versiones de GitHub (hoy sólo traen código) y comprobar qué tan exacto cuenta. Plan B: un contador propio muy pequeño.
- Si lo de la derecha no cabe pero a la izquierda hay lugar, pasar ahí la primera bolita. Hoy se guarda.
- "Ocultar la canción" no aplica a la vista grande de la pantalla bloqueada; sólo a los otros dos estilos.
- Más pendientes en `PLAN_ISLA_DINAMICA.md`.
