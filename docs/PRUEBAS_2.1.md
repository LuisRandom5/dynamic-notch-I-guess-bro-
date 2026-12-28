# Pruebas antes de la 2.1

Marca cada punto con ✅ o anota qué falló. Si algo se ve raro, una captura ayuda mucho.

Las demos están en el ícono de la barra de menús, submenú **Demostraciones de prueba**.

## A. Monitor sin notch (B-8)

Conecta el ASUS. En **Isla Dinámica › Dónde se ve** elige su pantalla, y en **Forma en pantallas sin notch** elige **Flotante**.

1. **Reposo:** la cápsula está centrada arriba, separada del borde y del alto de la barra de menús; no tapa menús ni íconos.
2. **Colgante:** cambia la forma a Colgante y luego regrésala a Flotante.
3. **Reconectar:** desconecta y conecta el monitor; la isla regresa sola.
4. **Música:**
   - La carátula va a la izquierda y las barras a la derecha.
   - Clic para abrir el reproductor: botones de Apple Music, y al cambiar de canción la carátula se voltea como página.
5. **Mensajes en la isla:** usa **WhatsApp: foto**. La tarjeta queda pareja arriba y abajo, sin hueco de cámara.
6. **Mission Control** (F3 o tres dedos hacia arriba): la isla se queda fija arriba.
7. **Pantalla completa:** con un video de YouTube a pantalla completa la isla se esconde, y vuelve al salir.
8. **Barra que se oculta:**
   - Ajustes del Sistema › Centro de control › Ocultar automáticamente la barra de menús › Siempre.
   - La isla debe seguir bien colocada.
   - Luego déjalo como estaba.
9. **Bloqueo:** bloquea la pantalla (Ctrl+Cmd+Q) y revisa cómo se ve el monitor.

## B. Novedades de la 2.1

10. **Carrusel con la música:**
    - Con música sonando, usa **Actividad de la API** para que salga una bolita.
    - Desliza a lo ancho sobre la isla: "Compilando" pasa al notch y la música se vuelve bolita rosa.
    - Desliza otra vez, o toca la bolita rosa: la música regresa.
11. **Mensajes seguidos:** usa **WhatsApp: dos mensajes seguidos**. Carlos se queda unos 2.5 s y luego sale Ana; ninguno tapa al otro de golpe.
12. **Mismo contacto:** usa **Notificación Dinámica** y enseguida **WhatsApp: foto**. La misma tarjeta cambia a "📷 Foto".
13. **Carga completa:** usa la demo, o espera a que llegue al 100 % con el cargador.
14. **Concentración:**
    - La demo debe mostrar la luna.
    - Luego activa No molestar de verdad desde el Centro de control y dime si sale el aviso. Si no sale, macOS 27 ya no avisa de ese cambio.
15. **Próxima reunión:**
    - La demo debe mostrar la bolita con cuenta regresiva y la tarjeta "Unirse con Meet".
    - Para probarla de verdad: Ajustes › Actividades › Integraciones › **Próxima reunión** (pide permiso de Calendario) y crea un evento dentro de 5 min.
16. **Notas de Voz:** graba algo en Notas de Voz; debe salir la onda roja con el tiempo.
17. **Ocultar mensajes al grabar:**
    - Abre Cmd+Shift+5 y graba la pantalla.
    - Usa **Notificación Dinámica**: debe decir "Mensaje nuevo".
18. **API desde la Terminal:**
    ```bash
    ./scripts/dynamicnotch run tests --title "Prueba" -- sleep 5
    ```
    Debe salir la bolita y al final la ✓ verde.
19. **Claude:** mientras trabajo, la bolita de Claude respira igual que antes, pero ya no calienta la Mac (ahora gasta ~2 % de CPU en vez de ~9 %).

20. **Atajos:** abre la app Atajos, crea un atajo nuevo y busca "Dynamic Notch". Deben salir "Mostrar actividad en la isla" y "Terminar actividad de la isla". Pruébalas con un título y un ícono, como `hammer.fill`. Si no salen, abre la app una vez desde Finder y reinicia Atajos.
21. **Inglés:** en Ajustes del Sistema › General › Idioma y región, en "Aplicaciones", agrega Dynamic Notch en English. Al reabrirla, Ajustes, menú y avisos deben verse en inglés. Luego quítalo.
22. **Bordes de color en las bolitas:** con la Mac en modo oscuro y la apariencia OLED, cada bolita tiene un borde fino de su color.

22b. **AirPods:**
    - Conecta tus AirPods: el estuche oficial se abre en la isla.
    - Toca la isla: sale la tarjeta con izquierdo, estuche y derecho con su batería.
    - Con la tapa del estuche abierta cerca de la Mac, la tarjeta también marca qué se está cargando.
22c. **Tus propios mensajes:** responde un WhatsApp desde el celular mientras ves el aviso; tu respuesta no debe salir como aviso nuevo.

22d. **Casa (lavadora, refri y tele):**
    - Ajustes › Casa: conecta tu cuenta de ConnectLife; deben salir la lavadora y el refri.
    - Pon una lavada: en un minuto sale la bolita con el anillo; al terminar, "La ropa está lista" en la isla y en la tele; deja la puerta cerrada 15 min y sale "La ropa sigue en la lavadora"; al abrirla, la bolita se va.
    - Deja abierta la puerta del refri: al minuto (o cuando pite) sale el aviso en la isla y en la tele, y se va al cerrarla.
    - Toca la tarjeta del refri en Casa: cambia una temperatura y un modo, y revisa que la app ConnectLife lo muestre igual.
    - Menú de la barra › Banco de pruebas › "Casa y tele": revisa cada aviso, en la isla y sólo en la tele, y dime cuál cambiar.

22e. **Casa TV (avisos sin la Mac):**
    - Después de instalarla y escribir la cuenta en la tele, "Mostrar un aviso de prueba" debe dibujar la cápsula arriba a la derecha.
    - Cierra Dynamic Notch en la Mac y deja abierta la puerta del refri más de un minuto: debe salir el aviso; al cerrarla se va.
    - Pon una lavada y apaga la tele antes de que termine: al prenderla sale "La ropa está lista".
    - Desenchufa la tele un minuto y vuelve a prenderla: la app arranca sola (Ajustes › Casa › "Comprobar" debe decir "Funcionando").
    - Con Dynamic Notch abierto, cada aviso real sale una sola vez en la tele.
    - Banco de pruebas › "Casa y tele": cada botón muestra su aviso en la tele, en la esquina elegida.
    - Banco de pruebas: "Lavadora sin agua", "Falta suavizante" y "Falla de la lavadora (F05)". Cuando salga uno de verdad, compara con lo que dice ConnectLife en el celular.
22g. **Ahorro de batería:** desconecta el cargador y pide que te manden un WhatsApp: puede tardar unos segundos más, pero debe llegar. Prueba también una llamada de FaceTime.
22h. **Temporizador:** elige 7 min con +, inícialo, súmale un minuto, páusalo y cancélalo. Deja que uno de 1 min termine y toca "Repetir".
22i. **Cronómetro:** marca tres vueltas, pausa, reanuda y reinicia.
22j. **Cerrar con swipe hacia arriba:** lento, rápido y a medias (debe regresar), con el reproductor, la repisa, el temporizador y Casa. No debe detenerse ni asomar nada por los lados.
22k. **Abrir la isla:** con el temporizador, Casa, la repisa y un aviso de WhatsApp, sobre un fondo claro: nada se ve fuera de la forma mientras crece.
22l. **Vista extendida del reproductor:** doble swipe hacia abajo y de regreso, con y sin cargador, y con música sonando: el desenfoque entra y sale parejo. Revisa que la sombra de la isla se vea igual sobre un fondo claro.
22m. **AirPods:** al conectarlos sale tu animación de siempre. En Ajustes › AirPods apaga "Animaciones oficiales de Apple" y conéctalos: se ve el ícono de tu modelo. Vuelve a prenderlo y espera a que se descargue.
22n. **Bolitas:** inicia y cancela un temporizador con música y sin música, sobre un fondo claro: la gota sale y regresa sin rayitas ni sombras sueltas. Prueba también con dos bolitas (una por lado), al tocarlas, y en Liquid Glass.
22o. **Duplicación del iPhone:** el botón junto al del temporizador cierra la isla y abre la app; se esconde y vuelve en Ajustes. Con Spotify sonando, cierra y abre Dynamic Notch: el tiempo restante es normal.
22p. **Spotify en otro aparato:** pasa la música de la Mac a la tele o la consola: en unos segundos las barras se quedan quietas y la isla abierta muestra el ícono y el nombre del aparato (o "Otro aparato", con un clic para elegir). De regreso en la Mac, las barras siguen el sonido real.
22q. **WhatsApp a la vista:** con WhatsApp Web al frente, pide que te escriban: la isla no avisa. Cambia de pestaña o de app y que te escriban otra vez: sí avisa.
22r. **Claude en la tele:** pídele a Claude algo de más de un minuto con la tele prendida: al terminar sale "Claude terminó" con el proyecto y el tiempo. Con la tele apagada no sale después.
22s. **Contraseña en la tele:** al instalar una versión nueva, no contestes el Llavero (puedes mover el mouse): a los 8 s la tele dice "Tu Mac pide tu contraseña" y lo repite cada minuto. Si contestas de inmediato no sale nada.
22t. **Claude te necesita:** banco de pruebas › Actividades › "Claude te necesita" y suelta el mouse: a los 5 s sale en la tele. Si sigues usando la Mac no sale.
22u. **Volumen de Spotify:** con la música en la Play, abre la vista extendida y mueve la barra: cambia el de la música en la tele, no el de la Mac. De regreso en la Mac, mueve el de la Mac.
22v. **Temporizador en la tele:** pon uno de 1 minuto y vete a la tele: sale "Se acabó el tiempo".
22w. **Dos avisos juntos:** en el banco pica "Pide tu contraseña" y luego "Se acabó el tiempo": sale uno y después el otro.
22x. **Claude en otro proyecto:** ábrelo en otra carpeta: sale su bolita y la tele avisa al terminar.
22y. **Carátulas:** pon dos canciones distintas con el mismo nombre, una tras otra (p. ej. "Volver"): cada una con su portada.
22z. **Menús:** con música, cambia entre Safari y otra app con pocos menús: en Safari la portada queda a la derecha de la cámara y "Ayuda" se ve y se puede abrir; en la otra vuelven las dos alas. Repite con una y dos bolitas. La isla se recoge en la cámara y sale del otro lado; al cambiar rápido de app no brinca.
22aa. **Según la app:** en Ajustes › General agrega Safari como "Guardada": al pasar a Safari la isla se guarda; ponla en "Automático" y regresa.
22ab. **Capturas:** toma una con ⌘⇧4: en unos segundos sale la bolita de la repisa; ábrela, arrástrala a un chat y cópiala con clic derecho. El archivo sigue en el escritorio.
22ac. **Error de Claude:** banco de pruebas › Casa y tele › "Claude tuvo un problema".
22ad. **Lo último que copiaste:** préndelo en Ajustes › Repisa de archivos, copia un texto, un enlace y una imagen; en la repisa › Copiado, un clic los vuelve a copiar. Cámbialo a "En el ícono de la barra de menús" y a "Apagado": la repisa vuelve a quedar como antes. Una contraseña copiada desde Contraseñas no sale.
22ae. **Cambiar de escritorio:** con música y una bolita, desliza con tres o cuatro dedos: la isla se recoge y desaparece completa, y vuelve al llegar. Desliza a medias y regresa: vuelve igual. Con la isla abierta también desaparece y regresa abierta.
22ag. **Una sola vista:** con la isla abierta mantén presionada una bolita: la isla se cierra y queda su tarjeta. Con la tarjeta puesta abre la repisa: queda sólo la repisa. Nunca se ve aplastada.
22ah. **Sin barras no escucha:** con música, pasa a Safari (sólo portada): a los 3 segundos se va el punto morado. Regresa a otra app: vuelven las barras y siguen la canción.
22ai. **Contraseña copiada de un chat:** copia algo como Perro#2026: en "Copiado" sale con puntitos, se puede volver a copiar y se borra a los 5 minutos.
22aj. **iMessage exacto:** contesta desde la isla un mensaje de alguien de confianza: llega a su chat y no a un grupo. Si no encuentra el chat, sale "Respuesta sin enviar" y queda copiada.
22ak. **Contraseña en la tele:** cuando el Llavero pregunte, el aviso sale en la tele a los 3 segundos y se quita al ponerla.
22al. **Color de las barras:** con una portada blanca o en blanco y negro las barras son blancas; con una de color, de ese color.
22am. **Música y reels:** con Spotify sonando en la Mac abre reels de Instagram: la isla sigue con la canción. Pausa Spotify con un video sonando: ahora sí sale el video; al reanudar Spotify regresa la canción.
22an. **Isla abierta tras dormir la Mac:** bloquea o duerme la Mac, desbloquéala, abre la isla y desliza a otro escritorio: llega abierta y completa, sin tardarse.
22af. **Casa TV sola:** apaga la tele desde la corriente, préndela y espera un minuto sin abrir nada; en el banco de pruebas › Casa y tele manda un aviso.
22f. **Teclas de brillo:** suben y bajan igual que antes, también después de que macOS cambie el brillo solo.

## C. Pendientes que dependen de ti

23. **WhatsApp con la pestaña de fondo:**
    - En Safari ve a Ajustes › Avanzado y marca "Mostrar funciones para desarrolladores web".
    - Luego en Ajustes › Desarrollador marca "Permitir JavaScript desde Apple Events" (pide tu contraseña) y reinicia Safari.
    - Con WhatsApp en una pestaña de fondo, los avisos deben mostrar el mensaje real (y "📷 Foto", "Sticker", etc.).
24. **Rendimiento después de unas horas:** en el Monitor de Actividad, la memoria de Dynamic Notch no debería crecer sin parar (antes llegaba a 253 MB) y la CPU debería quedar muy por debajo del 21 % de antes.

Cuando todo esté ✅, se publica la **2.1**: tag `v2.1` y la página del release con el CHANGELOG.
