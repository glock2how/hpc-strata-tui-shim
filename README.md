# hpc-strata-tui-shim — strata TUI ↔ ruby g9-server (HPC)

Связка, позволяющая strata TUI показывать прод HPC (ruby g9-server v2.1.1, Swift Qwen4-35B-A3B).

## Как всё связано

```
PC:  ~/.local/bin/strata-hpc            # ssh -t hpc, запуск ~/strata/tui.sh
HPC: ~/strata/tui.sh                    # интерактивный monitor / status / monitor --once
     └─ strata CLI → http://127.0.0.1:9932/v1/{status,telemetry}   (schema v1)
        └─ telemetry-adapter.py         # systemd ruby-telemetry-adapter.service, порт 9932
           └─ ruby /metrics + /v1/models + /slots (порт 9931, Bearer ключ ~/strata/apikey-q4.txt)
GNOME-панель: voxtype-indicator@local   # опрашивает демон :9935 (hpc-metrics.py, /opt/hpc-metrics)
```

- **ruby отдаёт только** Prometheus `/metrics` + `/v1/models` — strata-контракт не поддерживает;
  поэтому нужен адаптер, переводящий метрики в schema v1 (`/v1/status`, `/v1/telemetry`, `/health`).
- **Скорость декода — из `/slots`, не из `/metrics`** (фикс 2026-12-16): у ruby счётчики декода в
  `/metrics` (`tokens_predicted_total` и проч.) **заморожены во время генерации** и двигаются разово
  при завершении запроса, поэтому живой decode-rate из них не получить. Адаптер считает его как
  windowed-дельту per-slot `n_decoded` из `/slots` (этот счётчик растёт во время декода, ~125 tok/s).
  Отсюда `rates.answer_tok_s` («Answer tok/s» в TUI) и `output_tokens_server_counter` (монотонный,
  для hero «ALL REQUESTS» / `aggregate_output_tok_s` в monitor.py). Префилл — по-прежнему из живой
  гауги `ruby_prefill_tok_s`. Ложный всплеск на завершении запроса убран (старый fallback по
  заморозившемуся счётчику). Проверено: decode 112–128 tok/s обновляется каждый замер.
- **Патч g9-server** (ветка `patch/prefill-progress` в форке `glock2how/ruby-gfx906`):
  гауги `ruby_prefill_progress/tokens_done/tokens_total/tok_s/slot` в `/metrics`;
  плюс per-slot labeled-гауги `ruby_prefill_*{slot="N"}` и хуки `pf_begin/pf_end`
  в reader-пути (G9_OVERLAP), чтобы индикация работала при SLOTS>1.
  `tok_s` — окно чанка (windowed rate), не кумулятивное среднее от начала префилла
  (фикс 2026-12-14: раньше gauge занижал до 600–800 tok/s; теперь ~1200, паритет со сквозным замером).
  Также в образе: cancel-фикс «клиент отключился» (ветка `patch/cancel-read`, PR #31
  https://github.com/G0ldd1/ruby-gfx906/pull/31) — чтение прерывается по `yield_want`-проверке.
  Образ: `ruby-prefill:local` = официальный `ghcr.io/g0ldd1/ruby-gfx906:2.1.1` + патч-бинарник
  (сборка: cmake `-DGGML_HIP=ON` в контейнере `ruby-dev`, `build2/bin/g9-server`, НЕ scripts/build.sh).
- **Демон :9935** (`/opt/hpc-metrics/hpc-metrics.py`, systemd `hpc-metrics.service`): кеш + фоновое
  обновление каждые 2 с (GET отвечает <1 мс); VRAM через sysfs (`mem_info_vram_total/used`);
  per-slot строки `slots[]` из labeled-гаугей (`state: reading/generating/idle`).
- **voxtype-indicator** (`~/git/gnome-ext/voxtype-indicator`, приватный репо `glock2how/gnome-ext`):
  секция HPC справа от часов; бары слотов — символьные (`█`/`░`), цвет через отдельный Label на слот:
  чтение — белый fill по прогрессу + тусклый `░`-хвост; генерация — голубой `#6ea8fe` на всю ширину;
  idle — тусклые `░`. Унифицировано с PC-секцией (тот же рендер).

## Прод-конфиг HPC (финал 2026-12-14)

-ruby v2.1.1 + патч-образ, **SLOTS=4**, KV q8_0 в host RAM (`G9_KV_HOST=1`), 370K контекст.
- Бэкапы: `~/strata/ruby-q4-service.sh.bak-pre-{kvhost,slots4}`, образы `ruby-prefill:bak-pre-{readerpf,perslot}`.
- Замеры (standard suite): decode ~172 tok/s, prefill 16K ~1190; TTFT reused 614→~50 мс (KV-host);
  агентный тест `bench/agent_slots.py` (3 субагента): main ~72 tok/s, AGENT PASS.
  4-parallel префилл-стрим: ~600 tok/s суммарно (чтения сериализуются) — не сценарий прода.

## Ключи

Bearer = ключ ruby из `~/strata/apikey-q4.txt` (на HPC; не печатать/не копировать).