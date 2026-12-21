<p align="center">
  <img src="assets/banner.png" alt="rx7900xtx-qwen4-strata-rdna3-recipe" width="720">
</p>

# rx7900xtx-qwen4-strata-rdna3-recipe

[English](README.md) | [简体中文](README.zh-CN.md) | [日本語](README.ja.md) | **한국어** | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Русский](README.ru.md) | [Português](README.pt-BR.md)

RX 7900 XTX 24GB(RDNA3) 한 장에서 Qwen4-35B-A3B를 돌린 로컬 LLM 추론 실측 기록: Strata-rdna3 + UD-IQ4_XS + DFlash2 추측 디코딩, 컨텍스트 262K.

**Prefill ~5,400 tok/s · Decode ~267 tok/s (EN/CODE 평균) · 262K ctx** (800토큰 디코딩, 2회 실행 평균, 단일 실행 변동 ±10%)

가장 눈에 띄는 건 프리필이다. 약 9.4K토큰 프롬프트를 약 1.7초 만에 읽어 들인다. 같은 카드의 Carnelian(3,726 tok/s)의 약 1.45배이고 Citron의 4,101도 앞선다. 투기를 끄면 6,361 tok/s(Carnelian의 약 1.71배)까지 오른다.

![엔진 3종 디코딩 레이스](assets/decode-race.gif)

![GPU](https://img.shields.io/badge/GPU-RX%207900%20XTX%2024GB-red) ![Model](https://img.shields.io/badge/Model-Qwen4--35B--A3B-blue) ![Context](https://img.shields.io/badge/Context-262144-green)

[측정 속도](#측정-속도) · [엔진 3종 비교](#엔진-3종-비교) · [최종 설정](#최종-설정) · [재현 방법](#재현-방법) · [튜닝 노트](#튜닝-노트-21회-스윕) · [알려진 한계](#알려진-한계) · [참고 자료](#참고-자료)

> **TL;DR:** RX 7900 XTX 24GB 한 장에서 [`Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3)로 [`Qwen4-35B-A3B`](https://huggingface.co/Qwen/Qwen4-35B-A3B)(abliterated `UD-IQ4_XS` + [`DFlash2`](https://github.com/z-lab/dflash) `zh60k` 드래프트)를 돌린 실측 설정이다. 프리필은 ~5,400 tok/s(약 9.4K 프롬프트를 약 1.7초에, 같은 카드 Carnelian 3,726의 약 1.45배. 투기 끄면 6,361), 800토큰 디코딩은 약 ~267 tok/s(EN/CODE 평균), 컨텍스트 262K. 정제된 설정, systemd 유닛, 21회 튜닝 스윕, 같은 카드에서 [Citron](https://github.com/kazuho/citron) 및 [Carnelian](https://github.com/android-imdad/Carnelian)과의 맞대결이 들어 있다. 단일 실행 변동은 약 ±10%이니, 이 숫자를 인용하기 전에 한계부터 확인할 것.

## 이게 뭔가요?

RX 7900 XTX 한 장이 들어 있는 평범한 데스크톱에서, 이 35B MoE 모델(토큰당 활성 파라미터 약 3B)을 VRAM에 상주시켜 로컬 추론 서비스로 돌리는 구성이다.

이 저장소는 엔진 선정, 파라미터 스윕, 최종 설정 확정까지 하룻저녁 작업의 기록이다(2026-12-20): 왜 `Q4_K_S`가 아니라 `UD-IQ4_XS`인지, 추측 디코딩 노브 중 실제로 먹히는 건 뭔지, 플라시보는 뭔지, 켜는 순간 속도가 폭락하는 건 뭔지.

분명히 해두자면 **이건 추론 엔진 자체가 아니다**. 엔진은 [`nicejunjie/Strata-rdna3`](https://github.com/nicejunjie/Strata-rdna3)다([`Niko1221/Strata`](https://github.com/Niko1221/Strata)의 RDNA3 포크; 커밋 `7f59195`에서 측정). 여기 있는 건 튜닝된 설정과 실측 숫자다.


## 측정 속도

조건: RX 7900 XTX 24GB 한 장, 컨텍스트 `262144`로 설정. EN / ZH / CODE 프롬프트는 각각 800토큰을 디코딩하고, 프리필은 ~9.4K토큰 프롬프트를 쓴다. 최종 숫자는 2회 실행의 평균이다 — 추측 수락(speculative acceptance)에 어느 정도 무작위성이 있어서 실행마다 ±10%는 정상이다.

| 설정 | EN | ZH | CODE | 프리필 |
| --- | ---: | ---: | ---: | ---: |
| **Strata-rdna3 최종** (UD-IQ4_XS + DFlash2 zh60k, spec8 / conf 0.65) | **~206** | **~168** | **~328** | **~5,400** |
| Strata-rdna3, 추측 디코딩 없음 | 134.7 | 132.9 | 138.8 | 6,361 |
| Citron Q4_K_S + DFlash2 | 178 | 146 | 288 | 4,101 |
| Citron, 추측 디코딩 없음 | 164 | 165 | 170 | — |
| Carnelian MTP | 148.5 | 113.7 | 210.4 | 3,726 |

단위는 전부 `tok/s`다. 헤더의 ~267은 EN(~206)과 CODE(~328)만의 평균이다 — ZH는 포함되지 않는다. 원본 숫자 세 개는 위 표에 다 있다.

![엔진 3종 디코딩 비교](assets/decode-comparison.png)

![엔진 3종 프리필 비교](assets/prefill-comparison.png)

같은 프롬프트로 겨루는 디코딩 레이스 GIF는 이 페이지 맨 위에 있다(CODE, 800토큰, 위 실측 속도에 맞춰 스케일링, 0.5× 슬로모션; 완주 시간은 실제 경과 시간이다).

알아둘 만한 디테일 몇 가지:

- **코드가 훨씬 빠르다**: CODE가 EN과 ZH를 크게 앞선다. 코드가 규칙적이고 반복적이라 DFlash2가 잘 맞히기 때문이다. 중국어는 수락률이 가장 낮고 속도도 가장 낮다.
- **추측 디코딩은 프리필을 조금 깎는다**: 끄면 프리필이 6,361까지 나오고, 켜면 약 5,400이다. 추측 디코딩은 생성만 빠르게 하지 프리필은 아니다 — 거대한 프롬프트에 짧은 답변이 붙는 워크로드라면 계산은 직접 해볼 것.
- **원시 숫자만 보고 엔진을 고르지 말 것**: 추측 디코딩을 끄면 Citron(164/165/170)이 실제로 Strata보다 빠르지만, 추측 디코딩을 제대로 켜면 Strata가 앞선다. 중요한 건 실제로 돌릴 구성의 엔드투엔드 속도다.

## 엔진 3종 비교

같은 카드, 같은 모델 계열, 같은 날 측정:

| 항목 | Strata-rdna3 | Citron | Carnelian |
| --- | --- | --- | --- |
| 양자화 | UD-IQ4_XS (4.569 bpw, 20.5GB) | Q4_K_S (4.50 bpw, 20.92GB) | — |
| 추측 디코딩 | DFlash2 zh60k | DFlash2 | MTP |
| EN / ZH / CODE | 206 / 168 / 328 | 178 / 146 / 288 | 148.5 / 113.7 / 210.4 |
| 프리필 | ~5,400 | 4,101 | 3,726 |
| 여기서의 역할 | 권장 설정 | 폴백 | 비교 기준선 |

양자화 품질은 사실상 비등하다: [GSQ-RCO](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) `Q4_K_S`는 평균 79.91이고, `UD-IQ4_XS`는 정확도 95.2%(BF16은 95.3%)에 KLD 0.04755다. `UD-IQ4_XS`가 이긴 건 품질 때문이 아니라 abliterated 빌드가 기성품으로 존재하고, Strata의 프리필 + DFlash2 조합이 그냥 더 빠르기 때문이다.

## 최종 설정

```bash
--spec 8 --draft-conf 0.65 --prefill 8192 --kv int8 --kv-grow
--vram-reserve-mib 512 --conversation-cache-mib 8192 --conversation-cache-slots 8
```

컨텍스트 `262144`, GR 최적화는 기본값(켜짐) 그대로, 모든 전문가(expert) 레이어가 VRAM에 상주한다.

정제된 전체 설정은 `config/cfg-prod.example.json`에 있고, 실행 스크립트와 systemd 유닛 예시는 `config/run-strata-rdna3.example.sh`와 `config/strata-rdna3.service.example`이다. 경로는 플레이스홀더이니 자기 머신에 맞게 바꿀 것.

> **보안 주의**: 이 설정은 API 키를 설정하지 않고, 서비스는 인증 없이 `0.0.0.0:8080`에 바인딩된다. 신뢰할 수 있는 LAN에서는 괜찮지만 그 밖에서는 안 된다. 외부에 노출하려면 인증이 붙은 리버스 프록시를 앞에 둘 것.

## 재현 방법

1. **엔진 빌드**: `nicejunjie/Strata-rdna3`의 `rdna3/README.md`를 따를 것(`gfx1100` + `rocWMMA` + TheRock ROCm 휠). 커밋 `7f59195`에서 측정했다; 업스트림이 나중에 플래그 이름을 바꿀 수 있으니, 내용이 어긋나면 업스트림 문서가 우선이다.
2. **모델 받기**: [`lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF`](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF)에서 `UD-IQ4_XS`를 다운로드한다 — 샤드 두 개, 총 약 32GB(shard1 20.52GB + PLE shard2 11.52GB). 이 저장소에는 가중치가 없다. 주의: 이건 abliterated 빌드라 유해한 요청에도 응하니, 대중 앞에 내놓지 말 것. 그게 필요 없다면 순정 가중치를 쓰면 된다 — 속도 등급은 같다(스윕 표의 "stock" 행 참고).
3. **패킹하기**: Strata-rdna3의 Qwen4 문서를 따라 GGUF를 `pack + trunk` 형태로 패킹하고, DFlash2 드래프트 팩과 `zh60k` 드래프트 어휘를 준비할 것.
4. **설정 편집**: `config/cfg-prod.example.json`의 `<user>`와 모델 경로를 자기 것으로 바꾸고, `gpu`가 `HIP_VISIBLE_DEVICES`와 맞는지 확인할 것 — 멀티 GPU 머신에서는 둘 다 RX 7900 XTX를 가리켜야 한다. 예시는 `0`으로 되어 있으니 자기 머신에 맞게 바꿀 것.
5. **실행하기**: `bash config/run-strata-rdna3.example.sh`를 실행하거나, 부팅 시 자동 시작용으로 systemd 유닛을 설정할 것. 콜드 로드는 약 25초 걸린다; `curl http://127.0.0.1:8080/health`가 `ok`를 반환하면 준비 완료다. API는 OpenAI 호환이고, 모델 id는 `qwen4-35b-a3b-ud-iq4xs-uncensored-rdna3`이다.

**디스크 계산부터 할 것**: 실제로 디스크에 남는 건 `trunk`(~19GB) + `PLE shard2`(~11GB) + `pack`이다. trunk를 추출한 뒤에는 다운로드한 shard1을 지워 공간을 회수할 수 있다. 공간을 만들려고 옛 모델을 지우기 전에 여유 용량부터 확인할 것.

## 튜닝 노트 (21회 스윕)

전체 표는 `benchmarks/sweep-2026-12-20.csv`에 있다. 하룻저녁 내내 스윕한 뒤 실제로 버틴 결론은 이렇다:

* **GR을 끄지 말 것**: 중국어가 163에서 151로 떨어졌고, 전체적으로 약 13% 느려졌다. 업스트림에는 듀얼 GPU TP2에서 GR 리덕션 정확성 문제가 있다는 보고가 있는데, 단일 카드에서는 재현하지 못했고 출력 샘플 확인도 괜찮아 보였다. 거슬린다면 끄고 13%를 감수하면 된다.
* **`--prefill 16384`는 함정이다**: abliterated 실행에서 프리필이 ~5,400에서 2,342로 절벽처럼 떨어졌다. 최종 설정은 `8192`를 쓰고, `4096`도 괜찮았다.
* **`--draft-conf 0.65`가 스위트 스폿이다**: `0.35`에서는 중국어가 처졌고, `0.8`에서는 영어와 코드가 후퇴하기 시작했다. `--spec` 8과 10은 비슷했고 6은 확실히 나빴으니 8로 간다.
* **`conversation-cache`는 공짜로 켤 수 있다**: 반복 프롬프트에서 크게 도움이 되고 콜드 스타트를 느리게 하지 않는다. `8192MiB` / `8 slots`를 줬다.
* **abliterated라고 속도가 깎이지 않는다**: 순정과 abliterated 가중치는 같은 구간에서 돌았다; 실행 간 작은 차이는 가중치가 아니라 추측 수락 노이즈였다.

![핵심 튜닝 결론](assets/tuning-conclusions.png)

## 알려진 한계

* **±10%는 정상적인 노이즈다**: 단일 실행을 진실로 취급하지 말 것; 최종 숫자는 2회 실행 평균이다. 재현 결과가 10% 안에 들어오면 맞춘 것이다.
* **중국어가 약점이다**: 168 tok/s이고 `draft-conf`에 가장 민감하다. 워크로드가 대부분 중국어라면 그 등급으로 예산을 잡을 것.
* **단일 스트림만 된다**: Qwen4를 돌리는 Strata는 한 번에 스트림 하나만 처리한다; 동시 요청은 큐에 쌓인다. 멀티유저 서빙용이 아니다.
* **아주 긴 컨텍스트는 테스트하지 않았다**: 컨텍스트는 `262144`로 설정했지만 측정 프롬프트는 ~9.4K뿐이었다. 업스트림은 단일 카드에서 아주 긴 프롬프트(~500K)일 때 호스트 커널 문제를 언급하는데, 그 근처까지는 테스트하지 않았다.
* **인증 없음**: 위 보안 주의를 참고할 것.
* **숫자는 이 구성에 묶여 있다**: 이 카드, 이 커밋, 이 양자화. GPU를 바꾸거나(다른 RDNA3 카드라도) 엔진을 업그레이드하면 다시 측정해야 한다.

## 저장소 구조

```text
README.md, README.zh-CN.md, README.ja.md, README.ko.md, README.es.md, README.de.md, README.fr.md, README.ru.md, README.pt-BR.md  번역본
config/              정제된 설정, 실행 스크립트, systemd 유닛 예시
benchmarks/          전체 스윕 CSV, 엔진 3종 비교 데이터
assets/              차트, 디코딩 레이스 GIF
```

## 참고 자료

### 엔진

- [nicejunjie/Strata-rdna3](https://github.com/nicejunjie/Strata-rdna3) — 여기서 측정한 엔진으로, Strata의 RDNA3 포크다; 최종 설정과 스윕은 이것을 기반으로 한다(커밋 `7f59195`).
- [Niko1221/Strata](https://github.com/Niko1221/Strata) — Strata-rdna3와 Carnelian의 공통 업스트림.
- [kazuho/citron](https://github.com/kazuho/citron) — 비교 엔진 중 하나. Ruby + Vulkan으로, 단일 7900 XTX에서 Qwen4용으로 하드코딩되어 있다; 이후 Citri로 이름이 바뀌었고, 옛 링크는 `citri-qwen4-rx7900xtx`로 리다이렉트된다.
- [android-imdad/Carnelian](https://github.com/android-imdad/Carnelian) — 비교 기준선으로, Strata의 ROCm/HIP 7900 XTX 포크다; 여기서는 MTP 모드로 측정했다.

### 모델과 양자화

- [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) — 베이스 모델. 35B MoE에 토큰당 활성 파라미터 약 3B.
- [lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) — 여기서 측정한 abliterated 가중치; `UD-IQ4_XS` 샤드 두 개를 받을 것.
- [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) — `UD-IQ4_XS` 양자화의 순정 출처; abliterated 빌드를 원하지 않으면 이걸로 교체하면 되고, 속도 등급은 같다.
- [ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) — Citron 비교에 쓴 GSQ-RCO `Q4_K_S`의 출처; 평균 79.91은 이 모델 카드에서 왔다.

### 추측 디코딩

- [z-lab/dflash](https://github.com/z-lab/dflash) — 공식 DFlash/DFlash2 저장소; 여기서는 `zh60k` 드래프트 어휘를 쓰는 DFlash2 드래프트다.
- [DFlash: Block Diffusion for Flash Speculative Decoding](https://arxiv.org/abs/2602.06036) — DFlash 논문(arXiv:2602.06036).
- [incoai/Qwen4-35B-A3B-DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) — Qwen4-35B-A3B용 DFlash2 드래프트 모델 카드.

*이 레시피 덕분에 튜닝 시간을 아꼈다면 ⭐ Star 하나 눌러 주세요. 다른 RDNA3 사용자들에게도 닿는 데 도움이 됩니다.*

## 라이선스

이 저장소의 설정과 문서는 MIT다. 엔진과 모델 가중치는 각 업스트림 라이선스를 따른다(`Strata-rdna3`는 MIT, Qwen4 베이스 모델은 Apache 2.0, abliterated 빌드는 해당 모델 카드의 적용을 받는다).
