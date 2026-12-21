#!/bin/bash
# Strata-rdna3 Qwen4-35B-A3B UD-IQ4_XS + DFlash2 zh60k on RX 7900 XTX, port 8080
# Tuned 2026-12-20: spec8 draft-conf0.65 prefill8192 kv int8 kv-grow
# vram-reserve512 conversation-cache 8192MiB/8slots, GR defaults on
# 改 <user> 和路径为你的实际值；serve.server 来自 Strata-rdna3 上游
if curl -s -m 3 -o /dev/null http://127.0.0.1:8080/health; then echo already-running; exit 0; fi
cd /home/<user>/strata-rdna3
nohup /home/<user>/venv/bin/python -m serve.server --engine strata \
  --config /home/<user>/models/qwen4-ud-iq4xs-uncensored/cfg-prod.json \
  --host 0.0.0.0 --port 8080 \
  > /home/<user>/models/qwen4-ud-iq4xs-uncensored/strata-rdna3-server.log 2>&1 < /dev/null &
echo started pid=$!
