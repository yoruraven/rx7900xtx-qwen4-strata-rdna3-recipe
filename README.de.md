<p align="center">
  <img src="assets/banner.png" alt="rx7900xtx-qwen4-strata-rdna3-recipe" width="720">
</p>

# rx7900xtx-qwen4-strata-rdna3-recipe

[English](README.md) | [简体中文](README.zh-CN.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md) | **Deutsch** | [Français](README.fr.md) | [Русский](README.ru.md) | [Português](README.pt-BR.md)

Gemessene lokale LLM-Inferenz auf einer einzelnen RX 7900 XTX 24GB (RDNA3) mit Qwen4-35B-A3B: Strata-rdna3 + UD-IQ4_XS + DFlash2 Speculative Decoding, 262K Kontext.

**Prefill ~5,400 tok/s · Decode ~267 tok/s (Mittelwert EN/CODE) · 262K ctx** (800-Token-Decode, Mittelwert aus zwei Läufen, ±10% Schwankung pro Lauf)

Der auffälligste Wert ist der Prefill: Ein Prompt mit ~9.4K Token ist in etwa 1.7 Sekunden eingelesen. Das ist das ~1.45-Fache von Carnelians 3,726 tok/s und liegt vor Citrons 4,101 auf derselben Karte; ohne Spekulation sind es 6,361 tok/s (~1.71× Carnelian).

![Decode-Rennen der drei Engines](assets/decode-race.gif)

![GPU](https://img.shields.io/badge/GPU-RX%207900%20XTX%2024GB-red) ![Modell](https://img.shields.io/badge/Model-Qwen4--35B--A3B-blue) ![Kontext](https://img.shields.io/badge/Context-262144-green)

[Gemessene Geschwindigkeit](#gemessene-geschwindigkeit) · [Drei-Engine-Vergleich](#drei-engine-vergleich) · [Finale Konfiguration](#finale-konfiguration) · [Nachbauen](#nachbauen) · [Tuning-Notizen](#tuning-notizen-21-lauf-sweep) · [Bekannte Einschränkungen](#bekannte-einschränkungen) · [Referenzen](#referenzen)

> **TL;DR:** Ein gemessenes Setup für [`Qwen4-35B-A3B`](https://huggingface.co/Qwen/Qwen4-35B-A3B) (abliterated `UD-IQ4_XS` + [`DFlash2`](https://github.com/z-lab/dflash) `zh60k` Draft) auf einer einzelnen RX 7900 XTX 24GB mit [`Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3). Prefill läuft mit ~5,400 tok/s (~9.4K Prompt in etwa 1.7 Sekunden, ~1.45× Carnelians 3,726 auf derselben Karte; 6,361 ohne Spekulation), Decode mit ~267 tok/s (Mittelwert EN/CODE, 800 Token), bei 262K Kontext. Enthält bereinigte Configs, eine systemd-Unit, einen 21-Lauf-Tuning-Sweep und einen direkten Vergleich mit [Citron](https://github.com/kazuho/citron) und [Carnelian](https://github.com/android-imdad/Carnelian) auf derselben Karte. Die Schwankung pro Lauf liegt bei ~±10% — schau dir die Einschränkungen an, bevor du diese Zahlen zitierst.

## Was das ist

Ein normaler Desktop mit einer RX 7900 XTX drin, der dieses 35B-MoE-Modell (etwa 3B aktiv pro Token) als lokalen Inferenzdienst im VRAM resident hält.

Dieses Repo ist das Protokoll eines Abends voller Engine-Auswahl, Parameter-Sweeping und dem Festlegen auf eine finale Config (2026-12-20): warum `UD-IQ4_XS` statt `Q4_K_S`, welche Speculative-Decoding-Regler wirklich zählen, welche Placebos sind und welche die Geschwindigkeit in dem Moment killen, in dem du sie umlegst.

Um klar zu sein: **Das hier ist nicht die Inferenz-Engine selbst.** Die Engine ist [`nicejunjie/Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3) (ein RDNA3-Fork von [`Niko1221/Strata`](https://github.com/Niko1221/Strata); gemessen auf Commit `7f59195`). Hier liegen die getunte Config und die gemessenen Zahlen.


## Gemessene Geschwindigkeit

Bedingungen: einzelne RX 7900 XTX 24GB, Kontext auf `262144` gesetzt. EN- / ZH- / CODE-Prompts dekodieren jeweils 800 Token; Prefill nutzt einen ~9.4K-Token-Prompt. Die finalen Zahlen sind der Mittelwert aus zwei Läufen — die Speculative Acceptance hat etwas Zufall drin, also sind ±10% von Lauf zu Lauf normal.

| Config | EN | ZH | CODE | Prefill |
| --- | ---: | ---: | ---: | ---: |
| **Strata-rdna3 final** (UD-IQ4_XS + DFlash2 zh60k, spec8 / conf 0.65) | **~206** | **~168** | **~328** | **~5,400** |
| Strata-rdna3, ohne Speculation | 134.7 | 132.9 | 138.8 | 6,361 |
| Citron Q4_K_S + DFlash2 | 178 | 146 | 288 | 4,101 |
| Citron, ohne Speculation | 164 | 165 | 170 | — |
| Carnelian MTP | 148.5 | 113.7 | 210.4 | 3,726 |

Alle Einheiten sind `tok/s`. Die ~267 im Header ist nur der Mittelwert aus EN (~206) und CODE (~328) — ZH ist nicht drin; alle drei Rohzahlen stehen in der Tabelle oben.

![Decode-Vergleich der drei Engines](assets/decode-comparison.png)

![Prefill-Vergleich der drei Engines](assets/prefill-comparison.png)

Das Decode-Race-GIF mit demselben Prompt steht oben auf dieser Seite (CODE, 800 Token, auf die oben gemessenen Geschwindigkeiten skaliert, 0.5× Zeitlupe; die Zielzeiten sind die echten verstrichenen Zeiten).

Ein paar Details, die man wissen sollte:

- **Code ist viel schneller**: CODE schlägt EN und ZH deutlich, einfach weil Code regelmäßig und repetitiv ist, also rät DFlash2 gut. Chinesisch hat die niedrigste Acceptance Rate und die niedrigste Geschwindigkeit.
- **Speculation kostet ein bisschen Prefill**: ohne sie kommt Prefill auf 6,361 (etwa 5,400 mit ihr an). Speculative Decoding beschleunigt nur die Generierung, nicht Prefill — wenn deine Workload riesige Prompts mit winzigen Antworten ist, rechne das selbst durch.
- **Wähl eine Engine nicht nur nach Rohzahlen**: mit Speculation aus ist Citron (164/165/170) tatsächlich schneller als Strata, aber mit Speculation voll an zieht Strata davon. Was zählt, ist die End-to-End-Geschwindigkeit des Setups, das du wirklich fährst.

## Drei-Engine-Vergleich

Dieselbe Karte, dieselbe Modellfamilie, am selben Tag gemessen:

| Dimension | Strata-rdna3 | Citron | Carnelian |
| --- | --- | --- | --- |
| Quantisierung | UD-IQ4_XS (4.569 bpw, 20.5GB) | Q4_K_S (4.50 bpw, 20.92GB) | — |
| Speculation | DFlash2 zh60k | DFlash2 | MTP |
| EN / ZH / CODE | 206 / 168 / 328 | 178 / 146 / 288 | 148.5 / 113.7 / 210.4 |
| Prefill | ~5,400 | 4,101 | 3,726 |
| Rolle hier | Empfohlene Config | Fallback | Vergleichs-Baseline |

Die Quantisierungsqualität ist im Grunde gleichauf: [GSQ-RCO](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) `Q4_K_S` kommt im Mittel auf 79.91; `UD-IQ4_XS` erreicht 95.2% Accuracy (vs 95.3% bei BF16) mit KLD 0.04755. `UD-IQ4_XS` hat nicht wegen der Qualität gewonnen, sondern weil es einen abliterated Build von der Stange gibt und weil Stratas Prefill- + DFlash2-Kombi einfach schneller ist.

## Finale Konfiguration

```bash
--spec 8 --draft-conf 0.65 --prefill 8192 --kv int8 --kv-grow
--vram-reserve-mib 512 --conversation-cache-mib 8192 --conversation-cache-slots 8
```

Kontext `262144`, GR-Optimierungen auf ihren Defaults gelassen (an), alle Expert-Layer resident im VRAM.

Die vollständige bereinigte Config steht in `config/cfg-prod.example.json`; das Startskript und das Beispiel für die systemd-Unit sind `config/run-strata-rdna3.example.sh` und `config/strata-rdna3.service.example`. Die Pfade sind Platzhalter — pass sie an deine Maschine an.

> **Sicherheitshinweis**: Diese Config setzt keinen API-Key, und der Dienst bindet an `0.0.0.0:8080` ohne Auth. Das ist in einem vertrauenswürdigen LAN okay und sonst nirgends. Wenn du ihn exponierst, stell einen Reverse Proxy mit Auth davor.

## Nachbauen

1. **Engine bauen**: Folge `rdna3/README.md` in `nicejunjie/Strata-rdna3` (`gfx1100` + `rocWMMA` + TheRock ROCm Wheels). Gemessen auf Commit `7f59195`; Upstream benennt Flags vielleicht später um, also gewinnen die Upstream-Docs, wenn sie widersprechen.
2. **Modell holen**: Lade `UD-IQ4_XS` von [`lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF`](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) herunter — zwei Shards, etwa 32GB insgesamt (shard1 20.52GB + PLE shard2 11.52GB). Keine Weights in diesem Repo. Achtung: Das ist der abliterated Build, er wird schädlichen Anfragen nachkommen, stell ihn nicht öffentlich hin. Wenn du das nicht brauchst, nimm stattdessen die Stock-Weights — gleiche Geschwindigkeitsklasse (siehe die „stock“-Zeile in der Sweep-Tabelle).
3. **Packen**: Folge den Strata-rdna3-Qwen4-Docs, um das GGUF in `pack + trunk`-Form zu packen, und hab das DFlash2-Draft-Pack und das `zh60k` Draft-Vocab bereit.
4. **Config editieren**: Ersetze `<user>` und die Modellpfade in `config/cfg-prod.example.json` durch deine, und prüfe `gpu` gegen `HIP_VISIBLE_DEVICES` — auf einer Multi-GPU-Kiste müssen beide auf die RX 7900 XTX zeigen. Das Beispiel sagt `0`; ändere es passend zu deiner Maschine.
5. **Starten**: Führe `bash config/run-strata-rdna3.example.sh` aus oder richte die systemd-Unit für den Start beim Booten ein. Cold Load dauert etwa 25 Sekunden; sobald `curl http://127.0.0.1:8080/health` `ok` zurückgibt, bist du drin. Die API ist OpenAI-kompatibel, Modell-ID `qwen4-35b-a3b-ud-iq4xs-uncensored-rdna3`.

**Rechne zuerst den Platz auf der Platte durch**: Was tatsächlich auf der Platte bleibt, ist `trunk` (~19GB) + `PLE shard2` (~11GB) + `pack`. Nach dem Entpacken des Trunk kannst du den heruntergeladenen shard1 löschen, um Platz zurückzugewinnen. Prüfe deine Reserve, bevor du alte Modelle löschst, um Platz zu schaffen.

## Tuning-Notizen (21-Lauf-Sweep)

Vollständige Tabelle in `benchmarks/sweep-2026-12-20.csv`. Nach einem ganzen Abend Sweeping sind das die Schlussfolgerungen, die wirklich gehalten haben:

* **Schalte GR nicht aus**: Chinesisch fiel von 163 auf 151, insgesamt etwa 13% langsamer. Upstream gibt es Berichte über ein Korrektheitsproblem bei der GR-Reduction unter Dual-GPU TP2; auf einer einzelnen Karte konnte ich es nicht reproduzieren und stichprobenartig geprüfter Output sah okay aus. Wenn es dich stört, schalte es aus und schluck die 13%.
* **`--prefill 16384` ist eine Falle**: Beim abliterated Lauf fiel Prefill von ~5,400 auf 2,342 von der Klippe. Die finale Config nutzt `8192`; `4096` war auch okay.
* **`--draft-conf 0.65` ist der Sweet Spot**: bei `0.35` sackte Chinesisch ab, bei `0.8` fingen Englisch und Code an zurückzufallen. `--spec` 8 und 10 waren etwa gleich, 6 war klar schlechter, also bleibt es bei 8.
* **`conversation-cache` kannst du gratis aktivieren**: hilft stark bei wiederholten Prompts, verlangsamt den Cold Start nicht. Er bekam `8192MiB` / `8 slots`.
* **Abliterated kostet keine Geschwindigkeit**: Stock- und abliterated Weights liefen im selben Band; die kleinen Unterschiede zwischen den Läufen waren Speculative-Acceptance-Rauschen, nicht die Weights.

![Zentrale Tuning-Schlussfolgerungen](assets/tuning-conclusions.png)

## Bekannte Einschränkungen

* **±10% ist normales Rauschen**: Behandle keinen einzelnen Lauf als Wahrheit; die finalen Zahlen sind Mittelwerte aus zwei Läufen. Wenn deine Reproduktion innerhalb von 10% landet, hast du es getroffen.
* **Chinesisch ist die Schwachstelle**: 168 tok/s, und am empfindlichsten gegenüber `draft-conf`. Wenn deine Workload überwiegend Chinesisch ist, plane für diese Klasse.
* **Nur ein Stream**: Strata mit Qwen4 verarbeitet einen Stream zur Zeit; gleichzeitige Anfragen stehen in der Queue. Nichts für Multi-User-Serving.
* **Sehr langer Kontext ist ungetestet**: Der Kontext ist auf `262144` gesetzt, aber die gemessenen Prompts waren nur ~9.4K. Upstream erwähnt Host-Kernel-Probleme mit sehr langen Prompts (~500K) auf einer einzelnen Karte; ich habe nichts auch nur annähernd in der Richtung getestet.
* **Keine Auth**: siehe Sicherheitshinweis oben.
* **Die Zahlen hängen an diesem Setup**: diese Karte, dieser Commit, diese Quantisierung. Wechsel die GPU (sogar zu einer anderen RDNA3-Karte) oder upgrade die Engine, und du solltest neu messen.

## Repo-Struktur

```text
README.md, README.zh-CN.md, README.ja.md, README.ko.md, README.es.md, README.de.md, README.fr.md, README.ru.md, README.pt-BR.md (Übersetzungen)
config/              bereinigte Config, Startskript, Beispiel für systemd-Unit
benchmarks/          vollständige Sweep-CSV, Vergleichsdaten der drei Engines
assets/              Charts, Decode-Race-GIF
```

## Referenzen

### Engines

- [nicejunjie/Strata-rdna3](https://github.com/nicejunjie/Strata-rdna3) — die hier gemessene Engine, ein RDNA3-Fork von Strata; die finale Config und der Sweep basieren darauf (Commit `7f59195`).
- [Niko1221/Strata](https://github.com/Niko1221/Strata) — gemeinsames Upstream von Strata-rdna3 und Carnelian.
- [kazuho/citron](https://github.com/kazuho/citron) — eine der Vergleichs-Engines, Ruby + Vulkan, hart auf Qwen4 auf einer einzelnen 7900 XTX verdrahtet; inzwischen in Citri umbenannt, der alte Link leitet auf `citri-qwen4-rx7900xtx` weiter.
- [android-imdad/Carnelian](https://github.com/android-imdad/Carnelian) — die Vergleichs-Baseline, ein ROCm/HIP-7900-XTX-Fork von Strata; hier in seinem MTP-Modus gemessen.

### Modelle und Quantisierung

- [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) — Basismodell, 35B MoE mit etwa 3B aktiv pro Token.
- [lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) — die hier gemessenen abliterated Weights; nimm die beiden `UD-IQ4_XS`-Shards.
- [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) — Stock-Quelle der `UD-IQ4_XS`-Quantisierung; tausch sie ein, wenn du den abliterated Build nicht willst, gleiche Geschwindigkeitsklasse.
- [ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) — Quelle des GSQ-RCO `Q4_K_S` für den Citron-Vergleich; der 79.91-Mittelwert kommt von dieser Model Card.

### Spekulatives Dekodieren

- [z-lab/dflash](https://github.com/z-lab/dflash) — offizielles DFlash/DFlash2-Repo; hier ist es der DFlash2-Draft mit dem `zh60k` Draft-Vocab.
- [DFlash: Block Diffusion for Flash Speculative Decoding](https://arxiv.org/abs/2602.06036) — das DFlash-Paper (arXiv:2602.06036).
- [incoai/Qwen4-35B-A3B-DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) — DFlash2-Draft-Model-Card für Qwen4-35B-A3B.

*Wenn dir dieses Rezept Tuning-Zeit gespart hat, hilft ein ⭐ Star anderen RDNA3-Nutzern, es zu finden.*

## Lizenz

Configs und Docs in diesem Repo sind MIT. Die Engine und die Modell-Weights folgen ihren Upstream-Lizenzen (`Strata-rdna3` ist MIT, das Qwen4-Basismodell ist Apache 2.0, und der abliterated Build fällt unter seine Model Card).
