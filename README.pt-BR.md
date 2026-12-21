<p align="center">
  <img src="assets/banner.png" alt="rx7900xtx-qwen4-strata-rdna3-recipe" width="720">
</p>

# rx7900xtx-qwen4-strata-rdna3-recipe

[English](README.md) | [简体中文](README.zh-CN.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Русский](README.ru.md) | **Português**

Inferência local de LLM medida em uma única RX 7900 XTX 24GB (RDNA3) rodando o Qwen4-35B-A3B: Strata-rdna3 + UD-IQ4_XS + decodificação especulativa DFlash2, contexto de 262K.

**Prefill ~5,400 tok/s · Decode ~267 tok/s (média EN/CODE) · 262K ctx** (decode de 800 tokens, média de duas execuções, variação de ±10% por execução)

O número que mais chama atenção é o prefill: um prompt de ~9.4K tokens é ingerido em cerca de 1.7 segundo. É ~1.45× os 3,726 tok/s do Carnelian e fica à frente dos 4,101 do Citron na mesma placa; sem especulação, chega a 6,361 tok/s (~1.71× o Carnelian).

![Corrida de decode entre três engines](assets/decode-race.gif)

![GPU](https://img.shields.io/badge/GPU-RX%207900%20XTX%2024GB-red) ![Model](https://img.shields.io/badge/Model-Qwen4--35B--A3B-blue) ![Context](https://img.shields.io/badge/Context-262144-green)

[Velocidade medida](#velocidade-medida) · [Comparação entre três engines](#comparação-entre-três-engines) · [Configuração final](#configuração-final) · [Como reproduzir](#como-reproduzir) · [Notas de tuning](#notas-de-tuning-sweep-de-21-execuções) · [Limitações conhecidas](#limitações-conhecidas) · [Referências](#referências)

> **TL;DR:** Um setup medido para o [`Qwen4-35B-A3B`](https://huggingface.co/Qwen/Qwen4-35B-A3B) (`UD-IQ4_XS` abliterated + draft [`DFlash2`](https://github.com/z-lab/dflash) `zh60k`) em uma única RX 7900 XTX 24GB usando o [`Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3). O prefill roda a ~5,400 tok/s (prompt de ~9.4K em cerca de 1.7 segundo, ~1.45× os 3,726 do Carnelian na mesma placa; 6,361 sem especulação), o decode a ~267 tok/s (média EN/CODE, 800 tokens), com contexto de 262K. Inclui configs sanitizadas, uma unit do systemd, um sweep de tuning com 21 execuções e um confronto direto contra o [Citron](https://github.com/kazuho/citron) e o [Carnelian](https://github.com/android-imdad/Carnelian) na mesma placa. A variação por execução é de ~±10% — confira as limitações antes de sair citando esses números.

## O que é isso

Um desktop comum com uma RX 7900 XTX dentro, mantendo esse modelo MoE de 35B (cerca de 3B ativos por token) residente na VRAM como serviço local de inferência.

Este repo é o registro de uma noite de seleção de engine, sweep de parâmetros e fechamento de uma config final (2026-12-20): por que `UD-IQ4_XS` em vez de `Q4_K_S`, quais knobs da decodificação especulativa realmente importam, quais são placebo e quais derrubam a velocidade no momento em que você mexe neles.

Pra deixar claro, **isto não é a engine de inferência em si**. A engine é o [`nicejunjie/Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3) (um fork RDNA3 do [`Niko1221/Strata`](https://github.com/Niko1221/Strata); medido no commit `7f59195`). O que tem aqui é a config tunada e os números medidos.


## Velocidade medida

Condições: uma única RX 7900 XTX 24GB, contexto configurado em `262144`. Os prompts EN / ZH / CODE fazem decode de 800 tokens cada; o prefill usa um prompt de ~9.4K tokens. Os números finais são a média de duas execuções — a aceitação especulativa tem um tanto de aleatoriedade, então ±10% de uma execução pra outra é normal.

| Config | EN | ZH | CODE | Prefill |
| --- | ---: | ---: | ---: | ---: |
| **Strata-rdna3 final** (UD-IQ4_XS + DFlash2 zh60k, spec8 / conf 0.65) | **~206** | **~168** | **~328** | **~5,400** |
| Strata-rdna3, sem especulação | 134.7 | 132.9 | 138.8 | 6,361 |
| Citron Q4_K_S + DFlash2 | 178 | 146 | 288 | 4,101 |
| Citron, sem especulação | 164 | 165 | 170 | — |
| Carnelian MTP | 148.5 | 113.7 | 210.4 | 3,726 |

Todas as unidades são `tok/s`. O ~267 do cabeçalho é só a média de EN (~206) e CODE (~328) — ZH não entra; os três números brutos estão na tabela acima.

![Comparação de decode entre três engines](assets/decode-comparison.png)

![Comparação de prefill entre três engines](assets/prefill-comparison.png)

O GIF da corrida de decode com o mesmo prompt está no topo desta página (CODE, 800 tokens, escalado para as velocidades medidas acima, câmera lenta de 0.5×; os tempos de chegada são os tempos reais decorridos).

Alguns detalhes que vale saber:

- **Código é bem mais rápido**: CODE ganha de EN e ZH por muito, simplesmente porque código é regular e repetitivo, então o DFlash2 acerta bem os palpites. Chinês tem a menor taxa de aceitação e a menor velocidade.
- **Especulação custa um pouco de prefill**: sem ela, o prefill bate 6,361 (cerca de 5,400 com ela ligada). Decodificação especulativa só acelera a geração, não o prefill — se o seu workload é prompt gigante com resposta minúscula, faça essa conta você mesmo.
- **Não escolha engine só pelo número bruto**: com a especulação desligada, o Citron (164/165/170) é na verdade mais rápido que o Strata, mas com a especulação totalmente ligada, o Strata passa na frente. O que importa é a velocidade ponta a ponta do setup que você realmente roda.

## Comparação entre três engines

Mesma placa, mesma família de modelo, medido no mesmo dia:

| Dimensão | Strata-rdna3 | Citron | Carnelian |
| --- | --- | --- | --- |
| Quantização | UD-IQ4_XS (4.569 bpw, 20.5GB) | Q4_K_S (4.50 bpw, 20.92GB) | — |
| Especulação | DFlash2 zh60k | DFlash2 | MTP |
| EN / ZH / CODE | 206 / 168 / 328 | 178 / 146 / 288 | 148.5 / 113.7 / 210.4 |
| Prefill | ~5,400 | 4,101 | 3,726 |
| Papel aqui | Config recomendada | Fallback | Baseline de comparação |

A qualidade da quantização é basicamente empate: o [GSQ-RCO](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) `Q4_K_S` tem média 79.91; o `UD-IQ4_XS` marca 95.2% de accuracy (contra 95.3% do BF16) com KLD 0.04755. O `UD-IQ4_XS` ganhou não pela qualidade, mas porque existe uma build abliterated pronta na prateleira, e porque o combo prefill + DFlash2 do Strata é simplesmente mais rápido.

## Configuração final

```bash
--spec 8 --draft-conf 0.65 --prefill 8192 --kv int8 --kv-grow
--vram-reserve-mib 512 --conversation-cache-mib 8192 --conversation-cache-slots 8
```

Contexto `262144`, otimizações GR deixadas no padrão (ligadas), todas as camadas de experts residentes na VRAM.

A config sanitizada completa está em `config/cfg-prod.example.json`; os exemplos de script de inicialização e unit do systemd são `config/run-strata-rdna3.example.sh` e `config/strata-rdna3.service.example`. Os caminhos são placeholders — ajuste para a sua máquina.

> **Nota de segurança**: esta config não define nenhuma API key, e o serviço faz bind em `0.0.0.0:8080` sem auth. Isso é de boa numa LAN confiável e em nenhum outro lugar. Se for expor, coloque um reverse proxy com auth na frente.

## Como reproduzir

1. **Compile a engine**: siga o `rdna3/README.md` no `nicejunjie/Strata-rdna3` (`gfx1100` + `rocWMMA` + wheels TheRock ROCm). Medido no commit `7f59195`; o upstream pode renomear flags depois, então se houver divergência, vale a doc do upstream.
2. **Pegue o modelo**: baixe o `UD-IQ4_XS` do [`lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF`](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) — dois shards, cerca de 32GB no total (shard1 20.52GB + PLE shard2 11.52GB). Nenhum peso neste repo. Aviso: esta é a build abliterated, ela vai obedecer a pedidos nocivos, não coloque na frente do público. Se você não precisa disso, use os pesos stock — mesma faixa de velocidade (veja a linha "stock" na tabela do sweep).
3. **Empacote**: siga a doc do Qwen4 do Strata-rdna3 para empacotar o GGUF no formato `pack + trunk`, e deixe prontos o draft pack do DFlash2 e o draft vocab `zh60k`.
4. **Edite a config**: troque `<user>` e os caminhos do modelo em `config/cfg-prod.example.json` pelos seus, e confira o `gpu` contra o `HIP_VISIBLE_DEVICES` — numa máquina multi-GPU os dois têm que apontar para a RX 7900 XTX. O exemplo diz `0`; mude para bater com a sua máquina.
5. **Suba o serviço**: rode `bash config/run-strata-rdna3.example.sh`, ou configure a unit do systemd para subir no boot. O carregamento a frio leva cerca de 25 segundos; quando `curl http://127.0.0.1:8080/health` retornar `ok`, você está dentro. A API é compatível com OpenAI, model id `qwen4-35b-a3b-ud-iq4xs-uncensored-rdna3`.

**Faça a conta do disco antes**: o que realmente fica no disco é `trunk` (~19GB) + `PLE shard2` (~11GB) + `pack`. Depois de extrair o trunk você pode apagar o shard1 baixado para recuperar espaço. Confira sua margem antes de apagar modelos antigos para abrir lugar.

## Notas de tuning (sweep de 21 execuções)

Tabela completa em `benchmarks/sweep-2026-12-20.csv`. Depois de uma noite inteira de sweep, estas são as conclusões que realmente se sustentaram:

* **Não desligue o GR**: o chinês caiu de 163 para 151, cerca de 13% mais lento no geral. O upstream tem relatos de um problema de correção na redução do GR em TP2 dual-GPU; numa placa só eu não consegui reproduzir e a saída conferida por amostragem parecia ok. Se isso te incomoda, desligue e engula os 13%.
* **`--prefill 16384` é armadilha**: na execução abliterated, o prefill despencou de ~5,400 para 2,342. A config final usa `8192`; `4096` também foi de boa.
* **`--draft-conf 0.65` é o ponto ideal**: em `0.35` o chinês afundou, em `0.8` inglês e código começaram a recuar. `--spec` 8 e 10 ficaram mais ou menos iguais, 6 foi claramente pior, então ficou 8.
* **`conversation-cache` é de graça ligar**: ajuda muito em prompts repetidos, não atrasa o cold start. Ficou com `8192MiB` / `8 slots`.
* **Abliterated não custa velocidade**: pesos stock e abliterated rodaram na mesma faixa; as pequenas diferenças entre execuções eram ruído de aceitação especulativa, não os pesos.

![Principais conclusões de tuning](assets/tuning-conclusions.png)

## Limitações conhecidas

* **±10% é ruído normal**: não trate nenhuma execução isolada como verdade; os números finais são médias de duas execuções. Se a sua reprodução cair dentro de 10%, você bateu com o resultado.
* **Chinês é o ponto fraco**: 168 tok/s, e o mais sensível ao `draft-conf`. Se o seu workload é majoritariamente chinês, faça orçamento para esse patamar.
* **Só um stream por vez**: o Strata rodando o Qwen4 aguenta um stream de cada vez; requisições concorrentes entram na fila. Não serve para serving multiusuário.
* **Contexto muito longo não foi testado**: o contexto está configurado em `262144`, mas os prompts medidos tinham só ~9.4K. O upstream menciona problema de host-kernel com prompts muito longos (~500K) numa placa só; eu não testei nada perto disso.
* **Sem auth**: veja a nota de segurança acima.
* **Os números estão amarrados a este setup**: esta placa, este commit, esta quantização. Troque a GPU (mesmo por outra placa RDNA3) ou atualize a engine, e você deve medir de novo.

## Estrutura do repositório

```text
README.md, README.zh-CN.md, README.ja.md, README.ko.md, README.es.md, README.de.md, README.fr.md, README.ru.md, README.pt-BR.md  traduções
config/              config sanitizada, script de inicialização, exemplo de unit do systemd
benchmarks/          CSV completo do sweep, dados da comparação entre três engines
assets/              gráficos, GIF da corrida de decode
```

## Referências

### Engines

- [nicejunjie/Strata-rdna3](https://github.com/nicejunjie/Strata-rdna3) — a engine medida aqui, um fork RDNA3 do Strata; a config final e o sweep são baseados nela (commit `7f59195`).
- [Niko1221/Strata](https://github.com/Niko1221/Strata) — upstream comum do Strata-rdna3 e do Carnelian.
- [kazuho/citron](https://github.com/kazuho/citron) — uma das engines de comparação, Ruby + Vulkan, hard-coded para o Qwen4 numa única 7900 XTX; desde então renomeada para Citri, o link antigo redireciona para `citri-qwen4-rx7900xtx`.
- [android-imdad/Carnelian](https://github.com/android-imdad/Carnelian) — a baseline de comparação, um fork ROCm/HIP 7900 XTX do Strata; medido aqui no seu modo MTP.

### Modelos e quantização

- [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) — modelo base, MoE de 35B com cerca de 3B ativos por token.
- [lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) — os pesos abliterated medidos aqui; pegue os dois shards `UD-IQ4_XS`.
- [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) — fonte stock da quantização `UD-IQ4_XS`; troque para esta se você não quer a build abliterated, mesma faixa de velocidade.
- [ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) — fonte do GSQ-RCO `Q4_K_S` usado na comparação com o Citron; a média 79.91 vem deste model card.

### Decodificação especulativa

- [z-lab/dflash](https://github.com/z-lab/dflash) — repo oficial do DFlash/DFlash2; aqui é o draft DFlash2 com o draft vocab `zh60k`.
- [DFlash: Block Diffusion for Flash Speculative Decoding](https://arxiv.org/abs/2602.06036) — o paper do DFlash (arXiv:2602.06036).
- [incoai/Qwen4-35B-A3B-DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) — model card do draft DFlash2 para o Qwen4-35B-A3B.

*Se esta receita economizou seu tempo de ajuste, uma ⭐ estrela ajuda outros donos de RDNA3 a encontrá-la.*

## Licença

Configs e docs neste repo são MIT. A engine e os pesos do modelo seguem suas licenças upstream (`Strata-rdna3` é MIT, o modelo base Qwen4 é Apache 2.0, e a build abliterated é coberta pelo seu model card).
