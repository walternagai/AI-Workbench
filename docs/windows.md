# AI-Workbench no Windows (WSL2)

O produto AI-Workbench é uma ferramenta bash para Linux (Ubuntu, Pop!_OS,
Linux Mint — validados por `lib/validation.sh`). Em uma máquina Windows, o
formato suportado é **WSL2 + Ubuntu**, que dá ao framework um userland Linux
real (apt, sudo, systemd, `/proc`) com comportamento idêntico ao Linux. Este
guia cobre a preparação da base, o uso da CLI e as **limites de aceleração**
que o Windows impõe — que são reais e conhecidos, não surpresas.

## Início rápido (PowerShell)

```powershell
# 1. Prepado do ambiente: instala/valida WSL2 + Ubuntu 24.04, clona o repo
#    dentro do HOME do WSL (nunca /mnt/c) e é idempotente a reboots.
.\scripts\windows\setup-awb.ps1

# 2. (Opcional) rodar o instalador completo dentro do WSL agora:
.\scripts\windows\setup-awb.ps1 -Install

# 3. CLI passthrough — os mesmos comandos de awb, do PowerShell:
.\scripts\windows\awbw.ps1 doctor
.\scripts\windows\awbw.ps1 info
.\scripts\windows\awbw.ps1 model list

# 4. Camada Python nativa (sem WSL): benchmarks + pytest no Windows:
.\scripts\windows\pyenv-awb.ps1              # venv em %LOCALAPPDATA%\awb\venv
.\scripts\windows\pyenv-awb.ps1 -DirectML    # variante com iGPU (ver abaixo)

# Benchmarks nativos:
.\scripts\windows\awbw.ps1 benchmark embeddings --native
.\scripts\windows\awbw.ps1 benchmark vision --native model.onnx
```

Notas de operação:

- **Reboot**: o primeiro `wsl --install` pode exigir reiniciar o Windows. O
  bootstrap detecta isso, avisa em texto forte e retoma de onde parou na
  segunda execução (idempotência por design).
- **`/mnt/c` deliberadamente evitado**: o clone fica no ext4 do
  `~/work/AI-Workbench` — drvfs é ~10x mais lento e não aplica os
  `chmod 600` que `config.local.env` exige (`lib/utils.sh load_local_env`
  rechaza um arquivo de segredos legível por outros).
- **CRLF**: `.gitattributes` fixa `eol=lf` para `*.sh`, `scripts/awb`,
  `Makefile` e `*.bats`. Sem isso, um clone com `core.autocrlf=true` no
  Windows roda `bash` com `\r` nos scripts e quebra tudo silenciosamente.
- O wrapper `awbw` usa `--cd ~/work/AI-Workbench` e argv puro (sem
  intermediação de shell), então argumentos não precisam de escaping.

## Matriz de aceleração por caminho de execução

| Caminho | Framework shell (`awbw`/`doctor`) | iGPU Intel Arc | NPU (Intel AI Boost) | Camada Python |
|---|---|---|---|---|
| **Windows nativo** | não roda (é bash/Linux) | **sim**, via wheels: `onnxruntime-directml` (DirectML) e OpenVINO-Windows pip, usando o driver Intel do Windows | sim (para apps Windows) | **sim, nativa** (`pyenv-awb.ps1`) |
| **WSL2 / Ubuntu** | **sim** (caminho suportado) | **não** — sem `/dev/dri`, Level Zero GPU inexistente no WSL2 | **não** — sem `/dev/accel` no WSL2 | sim (tanto dentro do WSL quanto nativa) |
| **Linux nativo (dual boot)** | **sim** (alvo declarado do produto) | **sim, completo** — `platforms/intel/{gpu,vulkan,opencl,oneapi}.sh`; llama.cpp compila com Vulkan | **sim** — `platforms/intel/npu.sh` (libze1 + driver), validado pelo `doctor.sh` | sim (venvs do projeto) |

Tradução prática para um notebook Meteor Lake (ex.: Core Ultra 7 155H com
"Intel Arc Graphics" e "Intel AI Boost"):

- **Aceleração máxima = boot Linux nativo.** O instalador existente já
  suporta iGPU (Vulkan/OpenCL/oneAPI) e NPU sem nenhum código a mais;
  `doctor.sh` valida o par (checagens Intel dedicadas).
- **WSL2 é conveniência, não aceleração**: esperado e correto que
  `awbw detect` resulte `PLATFORM_TARGET=cpu` nesta forma¹. O `doctor.sh`
  avisa explicitamente ("WSL2: iGPU/NPU are not usable here") quando roda
  dentro do subsistema.
- **Windows nativo ganha a camada Python**: com `pyenv-awb.ps1 -DirectML`
  (troca `onnxruntime` por `onnxruntime-directml`), `bench_onnx.py` usa a
  Arc via `DmlExecutionProvider` — o código do benchmark é o mesmo
  (`ort.get_available_providers()`); a seleção é do driver.

¹ Dentro do WSL2 **com** GPU NVIDIA o roteamento é `nvidia` de novo
(CUDA-on-WSL; `detect_gpu` usa `nvidia-smi` quando `lspci` não vê nada).

## Limites conhecidos (não surpresas)

- `monitoring/temperature.sh` e `lm-sensors` **não existem** no WSL2
  (não há `/sys/class/hwmon` completo); `awbw monitor` reporta o que dá.
- `services/` (Docker compose) pode usar Docker Desktop com integração WSL
  ou `docker-ce` dentro do distro (o instalador instala este último).
- NPU/iGPU **dentro do WSL2 não é uma limitação deste repo** — é limitação
  do WSL2 (sem device passthrough para aceleradores Intel). Não abra issue
  pedindo isso; use o boot nativo.
- `make`/`bats`/`shellcheck` rodam no CI e dentro do WSL (apt), não no
  Windows host.
- Verificação CI: a suíte pytest roda em `ubuntu-latest` **e**
  `windows-latest` para travar regressões so-Windows na camada Python
  (job `python-tests-windows` em `.github/workflows/ci.yml`).
