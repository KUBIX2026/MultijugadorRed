# Documentación de Diseño — Periférico Multijugador SIO

Este directorio presenta los artefactos de diseño definitivos del protocolo maestro-esclavo **SIO** siguiendo una metodología de diseño descendente (*top-down*), desde la abstracción de caja negra hasta la arquitectura RTL de 32 bits.

---

## 1. Diagrama de Caja Negra
<!-- Responsable: Dania Pérez -->
![Diagrama Caja Negra](../Caja_negra.png)

El diagrama de caja negra representa la interfaz funcional del módulo SIO maestro-esclavo. El sistema recibe 24 bits de información útil, incorpora la cabecera 0xAA y realiza el intercambio serial síncrono de una trama de 32 bits mediante las señales SI, SO, SC_IN y SC_OUT.

Como resultado, entrega la trama recibida en DATA_OUT e indica la finalización del intercambio o la detección de errores mediante las señales DONE y FRAME_ERROR.
---

## 2. Arquitectura General (Maestro – Esclavo)
<!-- Responsable: Dania Pérez -->
![Diagrama de Arquitectura](../Arquitectura.png)

El diagrama representa la arquitectura del protocolo **SIO síncrono Full-Duplex**, en la cual cada nodo dispone de un registro de transmisión (`TX`), un registro de recepción (`RX`) y una unidad de control.

El maestro genera la señal de reloj `SC`, sincronizando el intercambio simultáneo de información mediante las líneas `SO` y `SI`. Esta comunicación permite compartir los controles y estados del juego entre ambos jugadores.

> [!NOTE]
> En la implementación definitiva de una sola FPGA, los nodos maestro y esclavo se interconectan internamente, conservando la arquitectura y el funcionamiento del protocolo SIO.

---

## 3. Diagrama de Flujo Algorítmico (32 bits)
<!-- Responsable: Julián Gómez -->
![Flujo 32 bits](./03_flujo_32bits.png.)
* *Descripción:* Flujo algorítmico completo de una transferencia full-duplex de 32 bits (0xAA | CMD | DATO1 | DATO2), mostrando la inicialización, el desplazamiento de 32 ciclos y la validación final (FRAME_OK) antes de hacer COMMIT en sio_rx.v.
---

## 4. Máquina de Estados Finitos (FSM Unificada)
<!-- Responsable: Dania Pérez -->
![FSM 32 bits](../Maquina_estados.png)

**Descripción:** La máquina de estados unificada resume el comportamiento funcional del protocolo mediante los estados **CARGAR**, **ENVIAR**, **RECIBIR**, **VALIDAR**, **GUARDAR**, **ERROR** y **FINISH**. Esta representación permite identificar la secuencia de control necesaria para coordinar la transmisión, recepción y validación de la trama de 32 bits.

---

## 5. Ruta de Datos (Datapath)
<!-- Responsable: Isaías Gallardo -->
![Datapath SIO](https://github.com/user-attachments/assets/fac1a771-8abb-46da-888a-89479ebc3ba0)

**Descripción:** El Datapath del protocolo SIO está conformado por el registro de transmisión (`TX`), el registro de recepción (`RX`), el contador de bits, el comparador de fin de trama, el validador de cabecera/comando y el registro de salida. Estos bloques permiten cargar, desplazar, recibir, verificar y almacenar la trama de 32 bits intercambiada entre maestro y esclavo.

---


## 6. Subflujos de Transmisión, Recepción y Validación
<!-- Responsable: Cristian Rojas -->
![Flujos TX RX y Validación](./10_flujo_tx_rx_verificacion.jpg)

* **Descripción:** Operación paralela de los subbloques controlada por las señales de temporización de `sio_timing.v` (divisor de `SC` a 100 kHz, sincronizador de doble flip-flop y filtro digital antirrebote):
  * **Subflujo TX:** Mantiene `SO` estable salvo en `LD_TX` (carga) o `TX_STEP` (desplazamiento en flanco de bajada `F_DOWN`).
  * **Subflujo RX:** Muestrea `SI` sincronizado en cada `RX_STEP` (flanco de subida `F_UP`), actualiza `RX_PENDING` al recibir una trama válida y activa `OVERRUN` si llega una nueva trama antes de que el CPU ejecute `ACK_RX` (conservando siempre la más reciente).
  * **Validación:** Verifica por posición los bits `[31:24] == 0xAA` y `[23:16]` dentro de los comandos válidos (`0x01`, `0x02`, `0x03`, `0xF0`, `0xF1`), evitando falsos positivos cuando un dato toma el valor `0xAA`.

---

### 7 Versión anterior (4 tramas consecutivas de 8 bits)

![Evolución 4 tramas](../10_evolucion_4tramas.png)

**Descripción:** El diagrama presenta la evolución del protocolo SIO mediante un flujo de transmisión y recepción de 8 bits, un controlador encargado de agrupar cuatro bytes consecutivos y su correspondiente máquina de estados. La señal `DONE` indica la finalización de cada byte, mientras que `DONE_TRAMA` señala que se ha completado la transferencia de los 32 bits.
