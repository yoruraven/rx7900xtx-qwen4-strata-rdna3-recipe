<p align="center">
  <img src="assets/banner.png" alt="rx7900xtx-qwen4-strata-rdna3-recipe" width="720">
</p>

# rx7900xtx-qwen4-strata-rdna3-recipe

[English](README.md) | [简体中文](README.zh-CN.md) | **日本語** | [한국어](README.ko.md) | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Русский](README.ru.md) | [Português](README.pt-BR.md)

RX 7900 XTX 24GB（RDNA3）1枚で Qwen4-35B-A3B を回したローカルLLM推論の実測記録：Strata-rdna3 + UD-IQ4_XS + DFlash2 投機的デコーディング、262Kコンテキスト。

**Prefill ~5,400 tok/s · Decode ~267 tok/s（EN/CODE平均）· 262K ctx**（800トークンdecode、2回計測の平均、単発では±10%ブレる）

一番の見どころはprefillで、約9.4Kトークンのプロンプトを約1.7秒で読み切る。同じカードのCarnelian（3,726 tok/s）の約1.45倍、Citronの4,101も上回る。投機を切ると6,361 tok/s（Carnelianの約1.71倍）まで伸びる。

![3エンジンのデコードレース](assets/decode-race.gif)

![GPU](https://img.shields.io/badge/GPU-RX%207900%20XTX%2024GB-red) ![Model](https://img.shields.io/badge/Model-Qwen4--35B--A3B-blue) ![Context](https://img.shields.io/badge/Context-262144-green)

[計測した速度](#計測した速度) · [3エンジン比較](#3エンジン比較) · [最終構成](#最終構成) · [再現手順](#再現手順) · [チューニングメモ](#チューニングメモ21回スイープ) · [既知の制限](#既知の制限) · [参考リンク](#参考リンク)

> **TL;DR:** RX 7900 XTX 24GB 1枚で [`Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3) を使って [`Qwen4-35B-A3B`](https://huggingface.co/Qwen/Qwen4-35B-A3B)（abliterated `UD-IQ4_XS` + [`DFlash2`](https://github.com/z-lab/dflash) `zh60k` draft）を回す、実測済みの構成。prefillは~5,400 tok/s（約9.4Kプロンプトを約1.7秒、同じカードのCarnelian 3,726の約1.45倍。投機オフで6,361）、800トークンdecodeは約~267 tok/s（EN/CODE平均）、コンテキストは262K。サニタイズ済み設定、systemd unit、21回のチューニングスイープ、そして同じカードでの [Citron](https://github.com/kazuho/citron) と [Carnelian](https://github.com/android-imdad/Carnelian) との直接比較入り。単発の計測は~±10%ブレるので、この数字を引用する前に制限事項を確認してほしい。

## これは何か

普通のデスクトップに RX 7900 XTX が1枚入っていて、この35B MoEモデル（1トークンあたり約3Bがアクティブ）をVRAMに常駐させてローカル推論サービスとして回している、という話。

このリポジトリは、ある晩にエンジン選定とパラメータスイープをやって最終構成に落ち着くまでの記録（2026-12-20）：なぜ `Q4_K_S` ではなく `UD-IQ4_XS` なのか、投機的デコーディングのつまみのうち本当に効くのはどれか、どれがプラセボか、そしてどれを触ると一気に遅くなるか。

はっきりさせておくと、**これは推論エンジンそのものではない**。エンジンは [`nicejunjie/Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3)（[`Niko1221/Strata`](https://github.com/Niko1221/Strata) のRDNA3フォーク。計測はcommit `7f59195`）。ここにあるのは、チューニング済みの設定と実測値だ。


## 計測した速度

条件：RX 7900 XTX 24GB 1枚、コンテキストは `262144` に設定。EN / ZH / CODE の各プロンプトで800トークンをdecodeし、prefillは約9.4Kトークンのプロンプトを使用。最終値は2回計測の平均で、投機的デコーディングの受理率には多少ランダム性があるため、実行ごとに±10%ブレるのは普通。

| 構成 | EN | ZH | CODE | Prefill |
| --- | ---: | ---: | ---: | ---: |
| **Strata-rdna3 最終構成**（UD-IQ4_XS + DFlash2 zh60k、spec8 / conf 0.65） | **~206** | **~168** | **~328** | **~5,400** |
| Strata-rdna3、投機なし | 134.7 | 132.9 | 138.8 | 6,361 |
| Citron Q4_K_S + DFlash2 | 178 | 146 | 288 | 4,101 |
| Citron、投機なし | 164 | 165 | 170 | — |
| Carnelian MTP | 148.5 | 113.7 | 210.4 | 3,726 |

単位はすべて `tok/s`。冒頭の~267はEN（~206）とCODE（~328）だけの平均で、ZHは入っていない。生の3つの数字は上の表にある。

![3エンジンのデコード比較](assets/decode-comparison.png)

![3エンジンのPrefill比較](assets/prefill-comparison.png)

同じプロンプトでのdecodeレースGIFはこのページの冒頭にある（CODE、800トークン、上の実測速度に合わせてスケール、0.5×スローモーション。フィニッシュタイムは実際の経過時間）。

知っておく価値のある細かい話：

- **コードは圧倒的に速い**：CODEがENやZHを大きく上回るのは、単にコードが規則的で繰り返しが多いので、DFlash2の予測がよく当たるから。中国語は受理率が一番低く、速度も一番低い。
- **投機的デコーディングはprefillを少し犠牲にする**：なしだとprefillは6,361に届く（ありだと約5,400）。投機的デコーディングが速くするのは生成だけで、prefillではない。巨大なプロンプトに短い返答、というワークロードなら、自分で計算してほしい。
- **生の数字だけでエンジンを選ぶな**：投機を切るとCitron（164/165/170）の方が実はStrataより速いが、投機をフルに効かせるとStrataが前に出る。大事なのは、実際に回す構成でのエンドツーエンドの速度だ。

## 3エンジン比較

同じカード、同じモデルファミリー、同じ日に計測：

| 項目 | Strata-rdna3 | Citron | Carnelian |
| --- | --- | --- | --- |
| 量子化 | UD-IQ4_XS (4.569 bpw, 20.5GB) | Q4_K_S (4.50 bpw, 20.92GB) | — |
| 投機的デコーディング | DFlash2 zh60k | DFlash2 | MTP |
| EN / ZH / CODE | 206 / 168 / 328 | 178 / 146 / 288 | 148.5 / 113.7 / 210.4 |
| Prefill | ~5,400 | 4,101 | 3,726 |
| ここでの位置づけ | 推奨構成 | 代替 | 比較用ベースライン |

量子化の品質はほぼ互角：[GSQ-RCO](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) `Q4_K_S` は平均79.91、`UD-IQ4_XS` は精度95.2%（BF16の95.3%に対して）でKLD 0.04755。`UD-IQ4_XS` が勝ったのは品質ではなく、abliterated版が既製品として存在することと、Strataのprefill + DFlash2の組み合わせが単に速いからだ。

## 最終構成

```bash
--spec 8 --draft-conf 0.65 --prefill 8192 --kv int8 --kv-grow
--vram-reserve-mib 512 --conversation-cache-mib 8192 --conversation-cache-slots 8
```

コンテキスト `262144`、GR最適化はデフォルトのまま（オン）、全expertレイヤーをVRAMに常駐。

サニタイズ済み設定の全文は `config/cfg-prod.example.json` にある。起動スクリプトとsystemd unitの例は `config/run-strata-rdna3.example.sh` と `config/strata-rdna3.service.example`。パスはプレースホルダーなので、自分のマシンに合わせて直してほしい。

> **セキュリティ注意**：この設定ではAPIキーを設定しておらず、サービスは認証なしで `0.0.0.0:8080` にバインドする。信頼できるLAN内なら問題ないが、それ以外ではダメ。外に出すなら、認証付きのリバースプロキシを前に置くこと。

## 再現手順

1. **エンジンをビルドする**：`nicejunjie/Strata-rdna3` の `rdna3/README.md` に従う（`gfx1100` + `rocWMMA` + TheRock ROCm wheels）。計測はcommit `7f59195`。上流でフラグ名が変わることもあるので、食い違ったら上流のドキュメントが正。
2. **モデルを入手する**：[`lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF`](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) から `UD-IQ4_XS` をダウンロードする。2シャードで合計約32GB（shard1 20.52GB + PLE shard2 11.52GB）。このリポジトリに重みはない。注意：これはabliterated版で、有害なリクエストにも従ってしまうので、公開サーバーに置かないこと。それが不要なら通常版の重みを使えばいい。速度クラスは同じ（スイープ表の「stock」の行を参照）。
3. **パックする**：Strata-rdna3のQwen4ドキュメントに従ってGGUFを `pack + trunk` 形式にパックし、DFlash2 draft packと `zh60k` draft vocabを用意する。
4. **設定を編集する**：`config/cfg-prod.example.json` の `<user>` とモデルパスを自分のものに置き換え、`gpu` が `HIP_VISIBLE_DEVICES` と合っているか確認する。マルチGPU環境では、どちらもRX 7900 XTXを指していないといけない。例では `0` になっているので、自分のマシンに合わせて変えること。
5. **起動する**：`bash config/run-strata-rdna3.example.sh` を実行するか、起動時自動開始用にsystemd unitを設定する。コールドロードは約25秒。`curl http://127.0.0.1:8080/health` が `ok` を返せば準備完了。APIはOpenAI互換で、モデルidは `qwen4-35b-a3b-ud-iq4xs-uncensored-rdna3`。

**先にディスク容量を計算しておくこと**：実際にディスクに残るのは `trunk`（約19GB）+ `PLE shard2`（約11GB）+ `pack`。trunkを展開したあとは、ダウンロードしたshard1を消して容量を戻せる。場所を作るために古いモデルを消す前に、空き容量を確認しておくこと。

## チューニングメモ（21回スイープ）

全データは `benchmarks/sweep-2026-12-20.csv` にある。一晩スイープして、実際に裏付けが取れた結論はこれ：

* **GRを切るな**：中国語が163から151に落ち、全体で約13%遅くなった。上流にはデュアルGPU TP2でのGRリダクションの正確性問題の報告があるが、シングルカードでは再現できず、出力のスポットチェックも問題なかった。気になるなら切って13%を食えばいい。
* **`--prefill 16384` は罠**：abliterated版の計測では、prefillが約5,400から2,342へ崖落ちした。最終構成は `8192` を使っている。`4096` も問題なかった。
* **`--draft-conf 0.65` がスイートスポット**：`0.35` では中国語が落ち込み、`0.8` では英語とコードが下がり始めた。`--spec` は8と10がほぼ互角、6は明らかに悪かったので、8に決めた。
* **`conversation-cache` はタダで有効化できる**：繰り返しのプロンプトでは大きく効き、コールドスタートを遅くしない。`8192MiB` / `8 slots` にした。
* **abliteratedでも速度は落ちない**：通常版とabliterated版の重みは同じ帯域で走った。実行ごとの小さな差は投機的デコーディングの受理率のノイズで、重みのせいではない。

![チューニングの主な結論](assets/tuning-conclusions.png)

## 既知の制限

* **±10%は普通のノイズ**：単発の計測を真実だと思うな。最終値は2回計測の平均。再現結果が10%以内に入っていれば、一致したと言える。
* **中国語が弱点**：168 tok/sで、`draft-conf` に一番敏感。ワークロードの大半が中国語なら、その水準で見積もること。
* **シングルストリームのみ**：Qwen4を回すStrataは一度に1ストリームだけ処理し、同時リクエストはキューに入る。マルチユーザー向けのサービングには向かない。
* **超長コンテキストは未検証**：コンテキストは `262144` に設定してあるが、計測したプロンプトは約9.4Kだけ。上流では、シングルカードでの超長プロンプト（約500K）でhost-kernelの問題が言及されている。そのあたりは一切テストしていない。
* **認証なし**：上のセキュリティ注意を参照。
* **数字はこの構成に紐づいている**：このカード、このcommit、この量子化。GPUを変えたり（別のRDNA3カードでも）、エンジンをアップグレードしたりしたら、測り直すべき。

## リポジトリ構成

```text
README.md, README.zh-CN.md, README.ja.md, README.ko.md, README.es.md, README.de.md, README.fr.md, README.ru.md, README.pt-BR.md  翻訳版
config/              サニタイズ済み設定、起動スクリプト、systemd unitの例
benchmarks/          スイープ全データCSV、3エンジン比較データ
assets/              チャート、デコードレースGIF
```

## 参考リンク

### エンジン

- [nicejunjie/Strata-rdna3](https://github.com/nicejunjie/Strata-rdna3) — ここで計測したエンジン。StrataのRDNA3フォークで、最終構成とスイープはこれがベース（commit `7f59195`）。
- [Niko1221/Strata](https://github.com/Niko1221/Strata) — Strata-rdna3とCarnelianの共通上流。
- [kazuho/citron](https://github.com/kazuho/citron) — 比較エンジンのひとつ。Ruby + Vulkan、シングル7900 XTX上のQwen4専用にハードコード。その後Citriに改名され、旧リンクは `citri-qwen4-rx7900xtx` にリダイレクトする。
- [android-imdad/Carnelian](https://github.com/android-imdad/Carnelian) — 比較用ベースライン。StrataのROCm/HIP 7900 XTXフォークで、ここではMTPモードで計測。

### モデルと量子化

- [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) — ベースモデル。35B MoEで、1トークンあたり約3Bがアクティブ。
- [lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) — ここで計測したabliterated版の重み。`UD-IQ4_XS` の2シャードを取ること。
- [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) — `UD-IQ4_XS` 量子化の通常版の入手先。abliterated版が不要ならこちらに差し替えればいい。速度クラスは同じ。
- [ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) — Citron比較で使ったGSQ-RCO `Q4_K_S` の入手先。平均79.91はこのモデルカードから。

### 投機的デコーディング

- [z-lab/dflash](https://github.com/z-lab/dflash) — DFlash/DFlash2公式リポジトリ。ここでは `zh60k` draft vocab付きのDFlash2 draft。
- [DFlash: Block Diffusion for Flash Speculative Decoding](https://arxiv.org/abs/2602.06036) — DFlashの論文（arXiv:2602.06036）。
- [incoai/Qwen4-35B-A3B-DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) — Qwen4-35B-A3B向けDFlash2 draftのモデルカード。

*このレシピで調整の手間が省けたら、⭐ Star を付けてもらえると、他の RDNA3 ユーザーにも見つけてもらいやすくなります。*

## ライセンス

このリポジトリの設定とドキュメントはMIT。エンジンとモデルの重みはそれぞれの上流ライセンスに従う（`Strata-rdna3` はMIT、Qwen4ベースモデルはApache 2.0、abliterated版はそのモデルカードに従う）。
