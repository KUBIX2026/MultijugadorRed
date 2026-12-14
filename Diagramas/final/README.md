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
<!-- Responsable: Julián Gómez -->
![FSM 32 bits](./04_fsm_unificada_32bits.png.)

*Descripción pendiente: (Explicar los 7 estados: CARGAR, ENVIAR, RECIBIR, VALIDAR, GUARDAR, ERROR y FINISH).*

---

## 5. Ruta de Datos (Datapath)
<!-- Responsable: Isaías Gallardo -->
![Datapath SIO](./05_datapath_32bits.png)

*Descripción pendiente: (Explicar los registros de desplazamiento TX y RX, contador de bits, comparador, validador de cabecera 0xAA/comando y registro de salida).*

---

## 6. Cartas ASM de Control (Maestro y Esclavo)
<!-- Responsable: Dania Pérez -->

### 6.1 ASM Maestro (`sio_ctrl` — Modo Maestro)
![ASM Maestro](./06_asm_maestro.png)

*Descripción pendiente: (Explicar estados M_LOAD, M_SHIFT, M_CHECK, M_ACCEPT, M_ERROR y señales de control hacia el datapath).*

### 6.2 ASM Esclavo (`sio_ctrl` — Modo Esclavo)
![ASM Esclavo](./07_asm_esclavo.png)

*Descripción pendiente: (Explicar sincronización inicial S_SYNC con T_GAP, S_READY, S_SHIFT, vigilancia de TIMEOUT y validación).*

---

## 7. Subflujos de Transmisión, Recepción y Validación
<!-- Responsable: Cristian Rojas -->
![Flujos TX RX y Validación](./10_flujo_tx_rx_verificacion.jpg)

* **Descripción:** Operación paralela de los subbloques controlada por las señales de temporización de `sio_timing.v` (divisor de `SC` a 100 kHz, sincronizador de doble flip-flop y filtro digital antirrebote):
  * **Subflujo TX:** Mantiene `SO` estable salvo en `LD_TX` (carga) o `TX_STEP` (desplazamiento en flanco de bajada `F_DOWN`).
  * **Subflujo RX:** Muestrea `SI` sincronizado en cada `RX_STEP` (flanco de subida `F_UP`), actualiza `RX_PENDING` al recibir una trama válida y activa `OVERRUN` si llega una nueva trama antes de que el CPU ejecute `ACK_RX` (conservando siempre la más reciente).
  * **Validación:** Verifica por posición los bits `[31:24] == 0xAA` y `[23:16]` dentro de los comandos válidos (`0x01`, `0x02`, `0x03`, `0xF0`, `0xF1`), evitando falsos positivos cuando un dato toma el valor `0xAA`.

---

## 8. Evolución del Diseño (Versiones Anteriores)
<!-- Responsable: Isaías Gallardo -->

### 8.1 Primera versión (Tramas de 8 bits)
![Evolución V1 8 bits](./09_evolucion_v1_8bits.png)

*Descripción pendiente: (Explicar por qué se migró de tramas de 8 bits a una trama unificada de 32 bits).*

### 8.2 Versión intermedia (4 tramas consecutivas de 8 bits)
![Evolución 4 tramas](./10_evolucion_4tramas.png)

*Descripción pendiente: (Explicar cómo se agruparon 4 bytes antes de consolidar el registro continuo de 32 bits).*
