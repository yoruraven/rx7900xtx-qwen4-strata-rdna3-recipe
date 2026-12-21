<p align="center">
  <img src="assets/banner.png" alt="rx7900xtx-qwen4-strata-rdna3-recipe" width="720">
</p>

# rx7900xtx-qwen4-strata-rdna3-recipe

[English](README.md) | [简体中文](README.zh-CN.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | **Español** | [Deutsch](README.de.md) | [Français](README.fr.md) | [Русский](README.ru.md) | [Português](README.pt-BR.md)

Inferencia local de LLM medida en una sola RX 7900 XTX 24GB (RDNA3) corriendo Qwen4-35B-A3B: Strata-rdna3 + UD-IQ4_XS + decodificación especulativa DFlash2, contexto de 262K.

**Prefill ~5,400 tok/s · Decodificación ~267 tok/s (media EN/CODE) · 262K ctx** (decodificación de 800 tokens, media de dos ejecuciones, varianza de ±10% en una sola ejecución)

Lo que más destaca es el prefill: un prompt de ~9.4K tokens se ingiere en unos 1.7 segundos. Es ~1.45× los 3,726 tok/s de Carnelian y supera los 4,101 de Citron en la misma tarjeta; sin especulación llega a 6,361 tok/s (~1.71× Carnelian).

![Carrera de decodificación entre tres motores](assets/decode-race.gif)

![GPU](https://img.shields.io/badge/GPU-RX%207900%20XTX%2024GB-red) ![Model](https://img.shields.io/badge/Model-Qwen4--35B--A3B-blue) ![Context](https://img.shields.io/badge/Context-262144-green)

[Velocidad medida](#velocidad-medida) · [Comparación de los tres motores](#comparación-de-los-tres-motores) · [Configuración final](#configuración-final) · [Cómo reproducirlo](#cómo-reproducirlo) · [Notas de ajuste](#notas-de-ajuste-barrido-de-21-ejecuciones) · [Limitaciones conocidas](#limitaciones-conocidas) · [Referencias](#referencias)

> **TL;DR:** Una configuración medida para [`Qwen4-35B-A3B`](https://huggingface.co/Qwen/Qwen4-35B-A3B) (`UD-IQ4_XS` abliterated + draft [`DFlash2`](https://github.com/z-lab/dflash) `zh60k`) en una sola RX 7900 XTX 24GB usando [`Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3). El prefill va a ~5,400 tok/s (prompt de ~9.4K en unos 1.7 segundos, ~1.45× los 3,726 de Carnelian en la misma tarjeta; 6,361 sin especulación), la decodificación a ~267 tok/s (media EN/CODE, 800 tokens), con contexto de 262K. Incluye configs saneadas, una unidad systemd, un barrido de ajuste de 21 ejecuciones y una comparativa directa contra [Citron](https://github.com/kazuho/citron) y [Carnelian](https://github.com/android-imdad/Carnelian) en la misma tarjeta. La varianza entre ejecuciones es de ~±10% — echa un vistazo a las limitaciones antes de citar estos números.

## Qué es esto

Un PC de escritorio normal y corriente con una RX 7900 XTX dentro, manteniendo este modelo MoE de 35B (unos 3B activos por token) residente en VRAM como servicio local de inferencia.

Este repo es el registro de una tarde de selección de motor, barrido de parámetros y cierre de una configuración final (2026-12-20): por qué `UD-IQ4_XS` frente a `Q4_K_S`, qué mandos de la decodificación especulativa importan de verdad, cuáles son placebo y cuáles te hunden la velocidad en cuanto los tocas.

Para que quede claro, **esto no es el motor de inferencia en sí**. El motor es [`nicejunjie/Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3) (un fork RDNA3 de [`Niko1221/Strata`](https://github.com/Niko1221/Strata); medido en el commit `7f59195`). Lo que hay aquí es la config ajustada y los números medidos.


## Velocidad medida

Condiciones: una sola RX 7900 XTX 24GB, contexto fijado a `262144`. Los prompts EN / ZH / CODE decodifican 800 tokens cada uno; el prefill usa un prompt de ~9.4K tokens. Los números finales son la media de dos ejecuciones — la aceptación especulativa tiene algo de aleatoriedad, así que un ±10% entre ejecuciones es normal.

| Config | EN | ZH | CODE | Prefill |
| --- | ---: | ---: | ---: | ---: |
| **Strata-rdna3 final** (UD-IQ4_XS + DFlash2 zh60k, spec8 / conf 0.65) | **~206** | **~168** | **~328** | **~5,400** |
| Strata-rdna3, sin especulación | 134.7 | 132.9 | 138.8 | 6,361 |
| Citron Q4_K_S + DFlash2 | 178 | 146 | 288 | 4,101 |
| Citron, sin especulación | 164 | 165 | 170 | — |
| Carnelian MTP | 148.5 | 113.7 | 210.4 | 3,726 |

Todas las unidades son `tok/s`. El ~267 de la cabecera es la media solo de EN (~206) y CODE (~328) — ZH no entra; los tres números en bruto están en la tabla de arriba.

![Comparación de decodificación entre tres motores](assets/decode-comparison.png)

![Comparación de prefill entre tres motores](assets/prefill-comparison.png)

El GIF de la carrera de decodificación con el mismo prompt está arriba del todo en esta página (CODE, 800 tokens, escalado a las velocidades medidas de arriba, cámara lenta 0.5×; los tiempos de llegada son los tiempos reales transcurridos).

Unos cuantos detalles que merece la pena saber:

- **El código va mucho más rápido**: CODE gana por goleada a EN y ZH, simplemente porque el código es regular y repetitivo, así que DFlash2 acierta bien. El chino tiene la tasa de aceptación más baja y la velocidad más baja.
- **La especulación cuesta un poco de prefill**: sin ella, el prefill llega a 6,361 (unos 5,400 con ella activada). La decodificación especulativa solo acelera la generación, no el prefill — si tu carga son prompts enormes con respuestas diminutas, haz tú las cuentas.
- **No elijas motor solo por los números en bruto**: con la especulación apagada, Citron (164/165/170) es en realidad más rápido que Strata, pero con la especulación a tope, Strata se pone por delante. Lo que importa es la velocidad de principio a fin de la configuración que realmente vas a usar.

## Comparación de los tres motores

Misma tarjeta, misma familia de modelo, medido el mismo día:

| Dimensión | Strata-rdna3 | Citron | Carnelian |
| --- | --- | --- | --- |
| Cuantización | UD-IQ4_XS (4.569 bpw, 20.5GB) | Q4_K_S (4.50 bpw, 20.92GB) | — |
| Especulación | DFlash2 zh60k | DFlash2 | MTP |
| EN / ZH / CODE | 206 / 168 / 328 | 178 / 146 / 288 | 148.5 / 113.7 / 210.4 |
| Prefill | ~5,400 | 4,101 | 3,726 |
| Papel aquí | Config recomendada | Respaldo | Base de comparación |

En calidad de cuantización están prácticamente empatados: [GSQ-RCO](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) `Q4_K_S` promedia 79.91; `UD-IQ4_XS` saca un 95.2% de precisión (frente al 95.3% de BF16) con KLD 0.04755. `UD-IQ4_XS` no ganó por calidad, sino porque existe una build abliterated lista para usar, y porque el combo de prefill + DFlash2 de Strata es simplemente más rápido.

## Configuración final

```bash
--spec 8 --draft-conf 0.65 --prefill 8192 --kv int8 --kv-grow
--vram-reserve-mib 512 --conversation-cache-mib 8192 --conversation-cache-slots 8
```

Contexto `262144`, optimizaciones GR dejadas en sus valores por defecto (activadas), todas las capas expert residentes en VRAM.

La config saneada completa está en `config/cfg-prod.example.json`; los ejemplos de script de arranque y unidad systemd son `config/run-strata-rdna3.example.sh` y `config/strata-rdna3.service.example`. Las rutas son marcadores de posición — ajústalas a tu máquina.

> **Nota de seguridad**: esta config no pone ninguna API key, y el servicio escucha en `0.0.0.0:8080` sin auth. Eso está bien en una LAN de confianza y en ningún otro sitio. Si lo expones, pon delante un proxy inverso con auth.

## Cómo reproducirlo

1. **Compila el motor**: sigue `rdna3/README.md` en `nicejunjie/Strata-rdna3` (`gfx1100` + `rocWMMA` + wheels ROCm de TheRock). Medido en el commit `7f59195`; upstream puede renombrar flags más adelante, así que si hay desacuerdo, manda la documentación de upstream.
2. **Consigue el modelo**: descarga `UD-IQ4_XS` desde [`lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF`](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) — dos shards, unos 32GB en total (shard1 20.52GB + PLE shard2 11.52GB). No hay pesos en este repo. Ojo: esta es la build abliterated, cumplirá con peticiones dañinas, no la pongas de cara al público. Si no necesitas eso, usa los pesos stock — misma clase de velocidad (mira la fila "stock" en la tabla del barrido).
3. **Empaquétalo**: sigue la documentación de Qwen4 de Strata-rdna3 para empaquetar el GGUF en formato `pack + trunk`, y ten listos el pack draft de DFlash2 y el vocab draft `zh60k`.
4. **Edita la config**: reemplaza `<user>` y las rutas del modelo en `config/cfg-prod.example.json` por las tuyas, y comprueba `gpu` frente a `HIP_VISIBLE_DEVICES` — en una máquina multi-GPU ambos tienen que apuntar a la RX 7900 XTX. El ejemplo dice `0`; cámbialo para que coincida con tu máquina.
5. **Arráncalo**: ejecuta `bash config/run-strata-rdna3.example.sh`, o configura la unidad systemd para que arranque al encender. La carga en frío tarda unos 25 segundos; en cuanto `curl http://127.0.0.1:8080/health` devuelva `ok`, ya estás dentro. La API es compatible con OpenAI, model id `qwen4-35b-a3b-ud-iq4xs-uncensored-rdna3`.

**Haz primero las cuentas del disco**: lo que realmente se queda en disco es `trunk` (~19GB) + `PLE shard2` (~11GB) + `pack`. Tras extraer el trunk puedes borrar el shard1 descargado para recuperar espacio. Comprueba tu margen antes de borrar modelos viejos para hacer hueco.

## Notas de ajuste (barrido de 21 ejecuciones)

Tabla completa en `benchmarks/sweep-2026-12-20.csv`. Tras una tarde entera de barrido, estas son las conclusiones que realmente aguantaron:

* **No apagues GR**: el chino cayó de 163 a 151, alrededor de un 13% más lento en general. Upstream tiene informes de un problema de corrección en la reducción GR con dual-GPU TP2; en una sola tarjeta no pude reproducirlo y la salida que revisé por muestreo se veía bien. Si te preocupa, apágalo y traga con el 13%.
* **`--prefill 16384` es una trampa**: en la ejecución abliterated, el prefill se desplomó de ~5,400 a 2,342. La config final usa `8192`; `4096` también iba bien.
* **`--draft-conf 0.65` es el punto dulce**: con `0.35` el chino se hundía, con `0.8` el inglés y el código empezaban a retroceder. `--spec` 8 y 10 quedaron más o menos igual, 6 fue claramente peor, así que se queda el 8.
* **`conversation-cache` sale gratis activarlo**: ayuda mucho con prompts repetidos y no ralentiza el arranque en frío. Se llevó `8192MiB` / `8 slots`.
* **Abliterated no cuesta velocidad**: los pesos stock y abliterated corrieron en la misma banda; las pequeñas diferencias entre ejecuciones fueron ruido de aceptación especulativa, no los pesos.

![Conclusiones clave del ajuste](assets/tuning-conclusions.png)

## Limitaciones conocidas

* **±10% es ruido normal**: no trates ninguna ejecución suelta como la verdad; los números finales son medias de dos ejecuciones. Si tu reproducción cae dentro del 10%, lo has igualado.
* **El chino es el punto débil**: 168 tok/s, y el más sensible a `draft-conf`. Si tu carga es sobre todo en chino, presupuesta ese nivel.
* **Solo un stream**: Strata corriendo Qwen4 maneja un stream a la vez; las peticiones concurrentes hacen cola. No sirve para servir a varios usuarios.
* **El contexto muy largo no está probado**: el contexto está fijado a `262144`, pero los prompts medidos fueron solo de ~9.4K. Upstream menciona problemas del kernel del host con prompts muy largos (~500K) en una sola tarjeta; yo no probé nada ni de lejos parecido.
* **Sin auth**: mira la nota de seguridad de arriba.
* **Los números van ligados a esta configuración**: esta tarjeta, este commit, esta cuantización. Cambia la GPU (incluso por otra tarjeta RDNA3) o actualiza el motor, y deberías volver a medir.

## Estructura del repo

```text
README.md, README.zh-CN.md, README.ja.md, README.ko.md, README.es.md, README.de.md, README.fr.md, README.ru.md, README.pt-BR.md  traducciones
config/              config saneada, script de arranque, ejemplo de unidad systemd
benchmarks/          CSV completo del barrido, datos de la comparación de tres motores
assets/              gráficos, GIF de la carrera de decodificación
```

## Referencias

### Motores

- [nicejunjie/Strata-rdna3](https://github.com/nicejunjie/Strata-rdna3) — el motor medido aquí, un fork RDNA3 de Strata; la config final y el barrido se basan en él (commit `7f59195`).
- [Niko1221/Strata](https://github.com/Niko1221/Strata) — upstream común de Strata-rdna3 y Carnelian.
- [kazuho/citron](https://github.com/kazuho/citron) — uno de los motores de comparación, Ruby + Vulkan, hecho a medida para Qwen4 en una sola 7900 XTX; desde entonces renombrado a Citri, el enlace antiguo redirige a `citri-qwen4-rx7900xtx`.
- [android-imdad/Carnelian](https://github.com/android-imdad/Carnelian) — la base de comparación, un fork ROCm/HIP para 7900 XTX de Strata; medido aquí en su modo MTP.

### Modelos y cuantización

- [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) — modelo base, MoE de 35B con unos 3B activos por token.
- [lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) — los pesos abliterated medidos aquí; llévate los dos shards `UD-IQ4_XS`.
- [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) — fuente stock de la cuantización `UD-IQ4_XS`; cambia a esta si no quieres la build abliterated, misma clase de velocidad.
- [ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) — fuente del GSQ-RCO `Q4_K_S` usado para la comparación con Citron; la media de 79.91 sale de esta model card.

### Decodificación especulativa

- [z-lab/dflash](https://github.com/z-lab/dflash) — repo oficial de DFlash/DFlash2; aquí es el draft DFlash2 con el vocab draft `zh60k`.
- [DFlash: Block Diffusion for Flash Speculative Decoding](https://arxiv.org/abs/2602.06036) — el paper de DFlash (arXiv:2602.06036).
- [incoai/Qwen4-35B-A3B-DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) — model card del draft DFlash2 para Qwen4-35B-A3B.

*Si esta receta te ahorró tiempo de ajuste, una ⭐ estrella ayuda a que otros usuarios de RDNA3 la encuentren.*

## Licencia

Las configs y la documentación de este repo son MIT. El motor y los pesos del modelo siguen sus licencias upstream (`Strata-rdna3` es MIT, el modelo base Qwen4 es Apache 2.0, y la build abliterated está cubierta por su model card).
