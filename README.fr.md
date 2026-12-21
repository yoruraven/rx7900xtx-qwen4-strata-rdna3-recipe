<p align="center">
  <img src="assets/banner.png" alt="rx7900xtx-qwen4-strata-rdna3-recipe" width="720">
</p>

# rx7900xtx-qwen4-strata-rdna3-recipe

[English](README.md) | [简体中文](README.zh-CN.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md) | [Deutsch](README.de.md) | **Français** | [Русский](README.ru.md) | [Português](README.pt-BR.md)

Inférence LLM locale mesurée sur une seule RX 7900 XTX 24GB (RDNA3) faisant tourner Qwen4-35B-A3B : Strata-rdna3 + UD-IQ4_XS + décodage spéculatif DFlash2, contexte de 262K.

**Prefill ~5,400 tok/s · Décodage ~267 tok/s (moyenne EN/CODE) · ctx 262K** (décodage de 800 tokens, moyenne de deux runs, variance d'environ ±10% d'un run à l'autre)

Le chiffre qui ressort, c'est le prefill : un prompt d'environ 9.4K tokens est ingéré en environ 1.7 seconde. C'est ~1.45× les 3,726 tok/s de Carnelian, devant les 4,101 de Citron sur la même carte ; sans spéculation, ça monte à 6,361 tok/s (~1.71× Carnelian).

![Course de décodage entre trois moteurs](assets/decode-race.gif)

![GPU](https://img.shields.io/badge/GPU-RX%207900%20XTX%2024GB-red) ![Modèle](https://img.shields.io/badge/Model-Qwen4--35B--A3B-blue) ![Contexte](https://img.shields.io/badge/Context-262144-green)

[Vitesse mesurée](#vitesse-mesurée) · [Comparaison des trois moteurs](#comparaison-des-trois-moteurs) · [Configuration finale](#configuration-finale) · [Pour le reproduire](#pour-le-reproduire) · [Notes de tuning](#notes-de-tuning-sweep-de-21-runs) · [Limites connues](#limites-connues) · [Références](#références)

> **TL;DR :** Un setup mesuré pour [`Qwen4-35B-A3B`](https://huggingface.co/Qwen/Qwen4-35B-A3B) (`UD-IQ4_XS` abliterated + draft [`DFlash2`](https://github.com/z-lab/dflash) `zh60k`) sur une seule RX 7900 XTX 24GB avec [`Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3). Le prefill tourne à ~5,400 tok/s (prompt d'environ 9.4K en ~1.7 seconde, ~1.45× les 3,726 de Carnelian sur la même carte ; 6,361 sans spéculation), le décodage à ~267 tok/s (moyenne EN/CODE, 800 tokens), avec un contexte de 262K. Ça inclut des configs nettoyées, une unit systemd, un sweep de tuning de 21 runs, et un face-à-face contre [Citron](https://github.com/kazuho/citron) et [Carnelian](https://github.com/android-imdad/Carnelian) sur la même carte. La variance d'un run à l'autre est d'environ ±10% — regardez les limites avant de citer ces chiffres.

## Ce que c'est

Un desktop ordinaire avec une RX 7900 XTX dedans, qui garde ce modèle MoE de 35B (environ 3B actifs par token) résident en VRAM comme service d'inférence local.

Ce repo, c'est le compte rendu d'une soirée de sélection de moteur, de sweep de paramètres, et de choix d'une config finale (2026-12-20) : pourquoi `UD-IQ4_XS` plutôt que `Q4_K_S`, quels réglages de décodage spéculatif comptent vraiment, lesquels sont des placebos, et lesquels plombent la vitesse dès qu'on les active.

Pour être clair, **ce n'est pas le moteur d'inférence lui-même**. Le moteur, c'est [`nicejunjie/Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3) (un fork RDNA3 de [`Niko1221/Strata`](https://github.com/Niko1221/Strata) ; mesuré sur le commit `7f59195`). Ici, il y a la config tunée et les chiffres mesurés.


## Vitesse mesurée

Conditions : une seule RX 7900 XTX 24GB, contexte réglé à `262144`. Les prompts EN / ZH / CODE décodent chacun 800 tokens ; le prefill utilise un prompt d'environ 9.4K tokens. Les chiffres finaux sont la moyenne de deux runs — l'acceptation spéculative a sa part d'aléatoire, donc ±10% d'un run à l'autre, c'est normal.

| Config | EN | ZH | CODE | Prefill |
| --- | ---: | ---: | ---: | ---: |
| **Strata-rdna3 final** (UD-IQ4_XS + DFlash2 zh60k, spec8 / conf 0.65) | **~206** | **~168** | **~328** | **~5,400** |
| Strata-rdna3, sans spéculation | 134.7 | 132.9 | 138.8 | 6,361 |
| Citron Q4_K_S + DFlash2 | 178 | 146 | 288 | 4,101 |
| Citron, sans spéculation | 164 | 165 | 170 | — |
| Carnelian MTP | 148.5 | 113.7 | 210.4 | 3,726 |

Toutes les unités sont en `tok/s`. Le ~267 en en-tête, c'est uniquement la moyenne de EN (~206) et CODE (~328) — ZH n'y est pas ; les trois chiffres bruts sont dans le tableau ci-dessus.

![Comparaison du décodage entre les trois moteurs](assets/decode-comparison.png)

![Comparaison du prefill entre les trois moteurs](assets/prefill-comparison.png)

Le GIF de course de décodage sur le même prompt est en haut de cette page (CODE, 800 tokens, mis à l'échelle des vitesses mesurées ci-dessus, ralenti 0.5× ; les temps d'arrivée sont les temps écoulés réels).

Quelques détails qui valent le coup d'être connus :

- **Le code va beaucoup plus vite** : CODE bat EN et ZH largement, simplement parce que le code est régulier et répétitif, donc DFlash2 devine bien. Le chinois a le taux d'acceptation le plus bas et la vitesse la plus basse.
- **La spéculation coûte un peu de prefill** : sans elle, le prefill monte à 6,361 (environ 5,400 avec). Le décodage spéculatif n'accélère que la génération, pas le prefill — si votre workload, c'est des prompts énormes avec des réponses minuscules, faites le calcul vous-même.
- **Ne choisissez pas un moteur sur les chiffres bruts seuls** : spéculation coupée, Citron (164/165/170) est en fait plus rapide que Strata, mais spéculation à fond, Strata passe devant. Ce qui compte, c'est la vitesse de bout en bout du setup que vous faites vraiment tourner.

## Comparaison des trois moteurs

Même carte, même famille de modèle, mesurés le même jour :

| Dimension | Strata-rdna3 | Citron | Carnelian |
| --- | --- | --- | --- |
| Quantification | UD-IQ4_XS (4.569 bpw, 20.5GB) | Q4_K_S (4.50 bpw, 20.92GB) | — |
| Spéculation | DFlash2 zh60k | DFlash2 | MTP |
| EN / ZH / CODE | 206 / 168 / 328 | 178 / 146 / 288 | 148.5 / 113.7 / 210.4 |
| Prefill | ~5,400 | 4,101 | 3,726 |
| Rôle ici | Config recommandée | Fallback | Baseline de comparaison |

Côté qualité de quantification, c'est à peu près kif-kif : [GSQ-RCO](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) `Q4_K_S` fait 79.91 de moyenne ; `UD-IQ4_XS` affiche 95.2% d'accuracy (contre 95.3% pour BF16) avec un KLD de 0.04755. `UD-IQ4_XS` a gagné non pas sur la qualité, mais parce qu'un build abliterated existe déjà tout prêt, et parce que le combo prefill + DFlash2 de Strata est simplement plus rapide.

## Configuration finale

```bash
--spec 8 --draft-conf 0.65 --prefill 8192 --kv int8 --kv-grow
--vram-reserve-mib 512 --conversation-cache-mib 8192 --conversation-cache-slots 8
```

Contexte `262144`, optimisations GR laissées à leurs valeurs par défaut (activées), toutes les couches d'experts résidentes en VRAM.

La config complète nettoyée est dans `config/cfg-prod.example.json` ; les exemples de script de lancement et d'unit systemd sont `config/run-strata-rdna3.example.sh` et `config/strata-rdna3.service.example`. Les chemins sont des placeholders — adaptez-les à votre machine.

> **Note de sécurité** : cette config ne définit aucune clé API, et le service bind `0.0.0.0:8080` sans auth. C'est ok sur un LAN de confiance et nulle part ailleurs. Si vous l'exposez, mettez un reverse proxy avec auth devant.

## Pour le reproduire

1. **Builder le moteur** : suivez `rdna3/README.md` dans `nicejunjie/Strata-rdna3` (`gfx1100` + `rocWMMA` + wheels TheRock ROCm). Mesuré sur le commit `7f59195` ; upstream peut renommer des flags plus tard, donc en cas de désaccord, la doc upstream gagne.
2. **Récupérer le modèle** : téléchargez `UD-IQ4_XS` depuis [`lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF`](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) — deux shards, environ 32GB au total (shard1 20.52GB + PLE shard2 11.52GB). Aucun poids dans ce repo. Attention : c'est le build abliterated, il se conformera aux requêtes nuisibles, ne le mettez pas face au public. Si vous n'avez pas besoin de ça, utilisez les poids stock à la place — même classe de vitesse (voir la ligne « stock » dans le tableau du sweep).
3. **Le packer** : suivez la doc Qwen4 de Strata-rdna3 pour packer le GGUF au format `pack + trunk`, et ayez le pack draft DFlash2 et le vocab draft `zh60k` prêts.
4. **Éditer la config** : remplacez `<user>` et les chemins du modèle dans `config/cfg-prod.example.json` par les vôtres, et vérifiez `gpu` par rapport à `HIP_VISIBLE_DEVICES` — sur une machine multi-GPU, les deux doivent pointer sur la RX 7900 XTX. L'exemple dit `0` ; changez-le pour correspondre à votre machine.
5. **Le démarrer** : lancez `bash config/run-strata-rdna3.example.sh`, ou mettez en place l'unit systemd pour un démarrage au boot. Le cold load prend environ 25 secondes ; une fois que `curl http://127.0.0.1:8080/health` renvoie `ok`, vous y êtes. L'API est compatible OpenAI, model id `qwen4-35b-a3b-ud-iq4xs-uncensored-rdna3`.

**Faites d'abord le calcul disque** : ce qui reste vraiment sur le disque, c'est `trunk` (~19GB) + `PLE shard2` (~11GB) + `pack`. Après avoir extrait le trunk, vous pouvez supprimer le shard1 téléchargé pour récupérer de la place. Vérifiez votre marge avant de supprimer de vieux modèles pour faire de la place.

## Notes de tuning (sweep de 21 runs)

Tableau complet dans `benchmarks/sweep-2026-12-20.csv`. Après une soirée entière de sweep, voici les conclusions qui ont vraiment tenu :

* **Ne coupez pas GR** : le chinois est passé de 163 à 151, environ 13% plus lent au global. Upstream a des rapports d'un problème de correctness de la réduction GR en dual-GPU TP2 ; sur une seule carte, je n'ai pas pu le reproduire et les sorties vérifiées par échantillon avaient l'air ok. Si ça vous gêne, coupez-le et encaissez les 13%.
* **`--prefill 16384` est un piège** : sur le run abliterated, le prefill s'est effondré d'environ ~5,400 à 2,342. La config finale utilise `8192` ; `4096` allait bien aussi.
* **`--draft-conf 0.65` est le sweet spot** : à `0.35`, le chinois s'affaissait ; à `0.8`, l'anglais et le code commençaient à reculer. `--spec` 8 et 10 étaient à peu près égaux, 6 était nettement pire, donc ce sera 8.
* **`conversation-cache` est gratuit à activer** : ça aide beaucoup sur les prompts répétés, ça ne ralentit pas le cold start. Il a eu droit à `8192MiB` / `8 slots`.
* **Abliterated ne coûte pas de vitesse** : les poids stock et abliterated tournaient dans la même fourchette ; les petites différences d'un run à l'autre, c'était le bruit d'acceptation spéculative, pas les poids.

![Conclusions clés du tuning](assets/tuning-conclusions.png)

## Limites connues

* **±10%, c'est du bruit normal** : ne prenez aucun run isolé pour la vérité ; les chiffres finaux sont des moyennes de deux runs. Si votre reproduction tombe dans les 10%, vous avez matché.
* **Le chinois est le point faible** : 168 tok/s, et le plus sensible à `draft-conf`. Si votre workload est surtout en chinois, budgétez pour ce niveau.
* **Un seul stream** : Strata faisant tourner Qwen4 gère un stream à la fois ; les requêtes concurrentes font la queue. Pas fait pour du serving multi-utilisateur.
* **Le très long contexte n'est pas testé** : le contexte est réglé à `262144`, mais les prompts mesurés ne faisaient qu'environ 9.4K. Upstream mentionne des soucis de host-kernel avec de très longs prompts (~500K) sur une seule carte ; je n'ai rien testé qui s'en approche.
* **Pas d'auth** : voir la note de sécurité ci-dessus.
* **Les chiffres sont liés à ce setup** : cette carte, ce commit, cette quantification. Changez de GPU (même pour une autre carte RDNA3) ou upgradez le moteur, et vous devriez re-mesurer.

## Structure du repo

```text
README.md, README.zh-CN.md, README.ja.md, README.ko.md, README.es.md, README.de.md, README.fr.md, README.ru.md, README.pt-BR.md  traductions (anglais par défaut)
config/              config nettoyée, script de lancement, exemple d'unit systemd
benchmarks/          CSV complet du sweep, données de comparaison des trois moteurs
assets/              graphiques, GIF de course de décodage
```

## Références

### Moteurs

- [nicejunjie/Strata-rdna3](https://github.com/nicejunjie/Strata-rdna3) — le moteur mesuré ici, un fork RDNA3 de Strata ; la config finale et le sweep sont basés dessus (commit `7f59195`).
- [Niko1221/Strata](https://github.com/Niko1221/Strata) — upstream commun de Strata-rdna3 et Carnelian.
- [kazuho/citron](https://github.com/kazuho/citron) — un des moteurs de comparaison, Ruby + Vulkan, hard-codé pour Qwen4 sur une seule 7900 XTX ; depuis renommé Citri, l'ancien lien redirige vers `citri-qwen4-rx7900xtx`.
- [android-imdad/Carnelian](https://github.com/android-imdad/Carnelian) — la baseline de comparaison, un fork ROCm/HIP 7900 XTX de Strata ; mesuré ici dans son mode MTP.

### Modèles et quantification

- [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) — modèle de base, MoE 35B avec environ 3B actifs par token.
- [lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) — les poids abliterated mesurés ici ; prenez les deux shards `UD-IQ4_XS`.
- [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) — source stock de la quantification `UD-IQ4_XS` ; basculez là-dessus si vous ne voulez pas le build abliterated, même classe de vitesse.
- [ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) — source du GSQ-RCO `Q4_K_S` utilisé pour la comparaison Citron ; la moyenne de 79.91 vient de cette model card.

### Décodage spéculatif

- [z-lab/dflash](https://github.com/z-lab/dflash) — repo officiel DFlash/DFlash2 ; ici, c'est le draft DFlash2 avec le vocab draft `zh60k`.
- [DFlash: Block Diffusion for Flash Speculative Decoding](https://arxiv.org/abs/2602.06036) — le papier DFlash (arXiv:2602.06036).
- [incoai/Qwen4-35B-A3B-DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) — model card du draft DFlash2 pour Qwen4-35B-A3B.

*Si cette recette vous a fait gagner du temps de réglage, une ⭐ étoile aidera d'autres utilisateurs RDNA3 à la trouver.*

## Licence

Les configs et la doc de ce repo sont en MIT. Le moteur et les poids du modèle suivent leurs licences upstream (`Strata-rdna3` est en MIT, le modèle de base Qwen4 est en Apache 2.0, et le build abliterated est couvert par sa model card).
