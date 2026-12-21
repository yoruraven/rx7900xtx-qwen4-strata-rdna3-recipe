<p align="center">
  <img src="assets/banner.png" alt="rx7900xtx-qwen4-strata-rdna3-recipe" width="720">
</p>

# rx7900xtx-qwen4-strata-rdna3-recipe

[English](README.md) | **简体中文** | [日本語](README.ja.md) | [한국어](README.ko.md) | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Русский](README.ru.md) | [Português](README.pt-BR.md)

单张 RX 7900 XTX 24GB（RDNA3）跑 Qwen4-35B-A3B 的本地推理实测：Strata-rdna3 + UD-IQ4_XS + DFlash2 投机解码，262K context。

**Prefill ~5,400 tok/s · Decode ~267 tok/s（EN/CODE 均值）· 262K ctx**（800-token decode，两轮均值，单轮方差 ±10%）

最亮眼的是 prefill：约 9.4K token 的 prompt 大约 1.7 秒就读完，是同卡 Carnelian（3,726 tok/s）的约 1.45 倍，也压过 Citron 的 4,101；关掉投机时 prefill 能到 6,361 tok/s（约为 Carnelian 的 1.71 倍）。

![三引擎吐字竞速](assets/decode-race.gif)

![GPU](https://img.shields.io/badge/GPU-RX%207900%20XTX%2024GB-red) ![Model](https://img.shields.io/badge/Model-Qwen4--35B--A3B-blue) ![Context](https://img.shields.io/badge/Context-262144-green)

[实测速度](#实测速度) · [三引擎对比](#三引擎对比) · [定版配置](#定版配置) · [复现步骤](#复现步骤) · [调优记录](#调优记录21-组扫参) · [已知局限](#已知局限) · [References](#references)

> **TL;DR：** 单张 RX 7900 XTX 24GB 上用 [`Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3) 跑 [`Qwen4-35B-A3B`](https://huggingface.co/Qwen/Qwen4-35B-A3B)（abliterated `UD-IQ4_XS` + [`DFlash2`](https://github.com/z-lab/dflash) `zh60k` 草稿）的实测配置。prefill 约 ~5,400 tok/s（约 9.4K prompt 大约 1.7 秒读完，约为同卡 Carnelian 3,726 的 1.45 倍；关投机时 6,361），800-token decode 约 ~267 tok/s（EN/CODE 均值），262K context。含脱敏配置、systemd unit、21 组扫参，以及同卡对 [Citron](https://github.com/kazuho/citron) 和 [Carnelian](https://github.com/android-imdad/Carnelian) 的横评。单轮方差约 ±10%，引用数字前先看已知局限。

## 这是什么

一台普通主机，插一张 RX 7900 XTX，把这个 35B 的 MoE 模型（每次激活约 3B）放进显存里当本地推理服务用。

这个仓库记录的是 2026-12-20 折腾了一晚上的选型、扫参和最终定版：为什么挑了 `UD-IQ4_XS` 而不是 `Q4_K_S`、投机解码参数怎么调顺手、哪些选项纯属心理安慰、哪些一开速度直接崩。

先说明一下，**这不是推理引擎本体**。底层用的是 [`nicejunjie/Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3)（上游 [`Niko1221/Strata`](https://github.com/Niko1221/Strata) 的 RDNA3 fork，实测基于 commit `7f59195`），这里只放我调好的配置和实测数据。


## 实测速度

测试条件：单卡 RX 7900 XTX 24GB，上下文开到 `262144`。EN / ZH / CODE 三类 prompt 各 decode 800 token，prefill 用了一段约 9.4K token 的长文本。定版数据取的是两轮均值——投机解码的接受率本身带点随机性，单次跑下来浮动在 ±10% 左右，很正常。

| 配置 | EN | ZH | CODE | Prefill |
| --- | ---: | ---: | ---: | ---: |
| **Strata-rdna3 定版**（UD-IQ4_XS + DFlash2 zh60k，spec8 / conf 0.65） | **~206** | **~168** | **~328** | **~5,400** |
| Strata-rdna3 无投机 | 134.7 | 132.9 | 138.8 | 6,361 |
| Citron Q4_K_S + DFlash2 | 178 | 146 | 288 | 4,101 |
| Citron 无投机 | 164 | 165 | 170 | — |
| Carnelian MTP | 148.5 | 113.7 | 210.4 | 3,726 |

单位均为 `tok/s`。文首的 ~267 是 EN（~206）与 CODE（~328）两项的均值，不含 ZH；三项原始数据都在上表。

![三引擎 decode 对比](assets/decode-comparison.png)

![三引擎 prefill 对比](assets/prefill-comparison.png)

同 prompt 吐字竞速 GIF 在文首（CODE 800 token，按上表实测速度等比，0.5× 慢放；终点时间是真实耗时）。

几个值得注意的细节：

- **写代码快一大截**：CODE 明显高于中英文，纯粹是因为代码结构规整、重复度高，DFlash2 猜得准；中文接受率最低，速度也垫底。
- **开了投机，prefill 反而慢一点**：无投机时 prefill 能到 6,361（开了大概 5,400）。投机解码只加速吐字，不帮 prefill，如果你的场景全是超长 prompt、只回几个字，这笔账得自己算一下。
- **选引擎别只看裸跑分**：不开投机时 Citron（164/165/170）其实比 Strata 更快，但把投机全开起来后 Strata 直接反超。还是得看最终落地的整机速度。

## 三引擎对比

同一张卡、同系列模型、同一天测的横向对比：

| 维度 | Strata-rdna3 | Citron | Carnelian |
| --- | --- | --- | --- |
| 量化 | UD-IQ4_XS（4.569 bpw，20.5GB） | Q4_K_S（4.50 bpw，20.92GB） | — |
| 投机 | DFlash2 zh60k | DFlash2 | MTP |
| EN / ZH / CODE | 206 / 168 / 328 | 178 / 146 / 288 | 148.5 / 113.7 / 210.4 |
| Prefill | ~5,400 | 4,101 | 3,726 |
| 当前定位 | 推荐配置 | 备选 | 对比基线 |

量化精度上两者半斤八两：[GSQ-RCO](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) `Q4_K_S` 均分 79.91；`UD-IQ4_XS` 准确率 95.2%（对照 BF16 是 95.3%），KLD 0.04755。最后拍板选 `UD-IQ4_XS` 倒不是因为精度有多大优势，主要还是它有现成的 abliterated（去拒绝）版本，加上 Strata 的 prefill + DFlash2 组合确实更快。

## 定版配置

```bash
--spec 8 --draft-conf 0.65 --prefill 8192 --kv int8 --kv-grow
--vram-reserve-mib 512 --conversation-cache-mib 8192 --conversation-cache-slots 8
```

上下文 `262144`，GR 优化默认全开，所有专家层全塞进显存。

脱敏后的完整配置在 `config/cfg-prod.example.json`，启动脚本和 systemd unit 示例分别是 `config/run-strata-rdna3.example.sh` 和 `config/strata-rdna3.service.example`。里面的路径都是占位符，照着自己机器改就行。

> **安全提醒**：这套配置没设 API key，服务默认绑在 `0.0.0.0:8080` 且无鉴权，只适合可信局域网。如果要对外暴露，务必自己套一层反代和鉴权。

## 复现步骤

1. **编译引擎**：跟着 `nicejunjie/Strata-rdna3` 里的 `rdna3/README.md` 走（`gfx1100` + `rocWMMA` + TheRock ROCm wheels）。实测用的是 commit `7f59195`，上游更新后参数名可能会变，遇到问题以上游文档为准。
2. **拉模型**：下载 [`lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF`](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) 的 `UD-IQ4_XS`，两个分片一共约 32GB（shard1 20.52GB + PLE shard2 11.52GB），本仓库不放权重。提醒一句，这是去拒绝版，会配合有害请求，别拿去做面向公众的助手；不需要这个特性直接换原版权重就行，速度同量级（见扫参表里的「原版」行）。
3. **打包**：按 Strata-rdna3 的 Qwen4 文档把 GGUF 打成 `pack + trunk` 形式，同时把 DFlash2 草稿包和 `zh60k` draft vocab 备好。
4. **改配置**：把 `config/cfg-prod.example.json` 里的 `<user>` 和模型路径改成你的，核对好 `gpu` 和 `HIP_VISIBLE_DEVICES`——多卡机器上两者要对齐到 RX 7900 XTX 的编号，示例里写的是 `0`，按你的机器改。
5. **启动**：跑 `bash config/run-strata-rdna3.example.sh`，或者配 systemd 开机自启。冷加载大概要 25 秒，等 `curl http://127.0.0.1:8080/health` 返回 `ok` 就能用了。接口兼容 OpenAI 格式，model id 填 `qwen4-35b-a3b-ud-iq4xs-uncensored-rdna3`。

**磁盘空间记得先算账**：最终跑起来占的是 `trunk`（约 19GB）+ `PLE shard2`（约 11GB）+ `pack`。提取完 trunk 后，原始下载的 shard1 可以删掉回血。删旧模型腾地方前先算好余量。

## 调优记录（21 组扫参）

全表放在 `benchmarks/sweep-2026-12-20.csv`。折腾完一圈，真正算得上硬结论的就这几条：

* **GR 优化别关**：关掉后中文从 163 掉到 151，整体慢约 13%。上游社区报过双卡 TP2 下 GR reduction 的正确性问题，但我单卡没复现过，输出抽查也正常；实在介意就关掉，接受这 13% 的掉速。
* **`--prefill 16384` 是个坑**：uncensored 轮 prefill 直接从 ~5,400 腰斩到 2,342。定版老老实实用 `8192`，`4096` 表现也不差。
* **`--draft-conf 0.65` 最稳**：`0.35` 时中文偏低，`0.8` 时英文和代码开始回落。`--spec` 选 8 和 10 差不多，6 明显拉胯，最后定在 `8`。
* **`conversation-cache` 放心开**：对重复 prompt 很有用，开着也不拖慢冷启动，直接给了 `8192MiB` / `8 slots`。
* **去拒绝版不掉速**：原版和 abliterated 权重速度在同一档，几轮测下来那点差异基本是投机接受率的随机波动，跟权重本身没关系。

![调优关键结论](assets/tuning-conclusions.png)

## 已知局限

* **±10% 的正常波动**：单轮跑分别当真理，定版数字是两轮均值。你自己复现如果差在 10% 以内，基本就算对上了。
* **中文是短板**：168 tok/s，而且对 `draft-conf` 最敏感。中文为主的场景，预期按中文这档算。
* **只支持单流**：Strata 跑 Qwen4 目前一次只能处理一个流，并发请求得排队，不适合多人共用。
* **超长上下文没压测过**：ctx 虽然开到了 `262144`，但实测 prompt 只有 9.4K 左右。上游提过单卡跑超长 prompt（约 500K）会有主机内核问题，我这边没测到那个量级。
* **无鉴权**：见上文安全提醒。
* **数字只认当下环境**：这组数据只对这张卡、这个 commit 和这套量化成立。换卡（哪怕同为 RDNA3）或升级引擎，都建议重测。

## 仓库结构

```text
README.md / README.zh-CN.md / README.ja.md / README.ko.md / README.es.md /
README.de.md / README.fr.md / README.ru.md / README.pt-BR.md   （多语言版）
config/       脱敏配置、启动脚本、systemd unit 示例
benchmarks/   扫参全表 CSV、三引擎对比数据
assets/       图表、竞速 GIF
```

## References

### 引擎

- [nicejunjie/Strata-rdna3](https://github.com/nicejunjie/Strata-rdna3) — 实测所用的引擎，Strata 的 RDNA3 fork，定版配置和扫参都基于它（commit `7f59195`）。
- [Niko1221/Strata](https://github.com/Niko1221/Strata) — Strata-rdna3 和 Carnelian 的共同上游。
- [kazuho/citron](https://github.com/kazuho/citron) — 横评对手之一，Ruby + Vulkan，专为单张 7900 XTX 跑 Qwen4 写死；现已改名 Citri，旧链接会跳转到 `citri-qwen4-rx7900xtx`。
- [android-imdad/Carnelian](https://github.com/android-imdad/Carnelian) — 对比基线，Strata 的 ROCm/HIP 7900 XTX 定制 fork，横评里用的是它的 MTP 模式。

### 模型与量化

- [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) — 基础模型，35B MoE、每 token 激活约 3B。
- [lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) — 实测用的去拒绝版权重，取其中的 `UD-IQ4_XS` 两个分片。
- [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) — `UD-IQ4_XS` 量化的原版来源；不需要去拒绝特性时换这份，速度同量级。
- [ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) — Citron 横评用的 GSQ-RCO `Q4_K_S` 量化来源，均分 79.91 出自这张模型卡。

### 投机解码

- [z-lab/dflash](https://github.com/z-lab/dflash) — DFlash/DFlash2 的官方仓库；这里用的是 DFlash2 草稿 + `zh60k` draft vocab。
- [DFlash: Block Diffusion for Flash Speculative Decoding](https://arxiv.org/abs/2602.06036) — DFlash 论文（arXiv:2602.06036）。
- [incoai/Qwen4-35B-A3B-DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) — Qwen4-35B-A3B 的 DFlash2 草稿模型卡。


*如果这份配置帮你省了调参时间，点个 ⭐ star，能让更多 RDNA3 用户找到它。*

## License

本仓库的配置和文档采用 MIT 协议。引擎和模型权重各自遵循上游 license（`Strata-rdna3` 为 MIT，Qwen4 基础模型为 Apache 2.0，abliterated 版本见对应模型卡）。
