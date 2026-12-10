# ComfyUI para a RTX 5060 Ti (Blackwell, compute capability sm_120).
#
# Base: imagem oficial pytorch/pytorch:2.7.1-cuda12.8-cudnn9-runtime — a
# mesma torch 2.7.1+cu128 que o setup anterior usava (Blackwell/sm_120 OK),
# agora vinda de um registry em vez do snapshot local `seiryu/comfyui:0.42.1`.
# As bases seiryu antigas foram removidas e não existem em registry, então o
# build foi reescrito como single-stage sobre a base oficial.
#
# Modelos NÃO ficam na imagem: eles vivem no volume `comfyui_data` montado em
# /workspace (layout herdado do ai-dock) e são mapeados por
# extra_model_paths.yaml. Assim rebuilds não perdem checkpoints/VAEs/CLIPs e a
# imagem final fica ~15-20 GB em vez de ~76 GB. Só os pesos pequenos de
# restauração (DDColor/Real-ESRGAN/GFPGAN/LaMa) são embutidos, por serem
# pinados por sha256.
#
# Build:
#   docker build -t seiryu/comfyui:0.48.0-cu128 services/comfyui/

FROM pytorch/pytorch:2.7.1-cuda12.8-cudnn9-runtime

ENV DEBIAN_FRONTEND=noninteractive \
    PIP_NO_CACHE_DIR=1 \
    PYTHONUNBUFFERED=1

# build-essential/python3-dev: o comfy_kitchen compila o backend Triton
# (cuda_utils) em runtime, então precisa de gcc disponível no container.
RUN apt-get update && apt-get install -y --no-install-recommends \
        git curl ca-certificates ffmpeg build-essential python3-dev \
        libgl1 libglib2.0-0 libsm6 libxext6 libxrender1 \
    && rm -rf /var/lib/apt/lists/*

# Garante a stack cu128 (a base já a traz; o pin evita que o pip baixe um
# torch/torchvision de CUDA diferente ao instalar requirements).
RUN pip install --no-cache-dir --index-url https://download.pytorch.org/whl/cu128 \
        torch==2.7.1 torchvision==0.22.1 torchaudio==2.7.1

ARG COMFYUI_REF=v0.48.0
RUN git clone --quiet https://github.com/comfyanonymous/ComfyUI /opt/ComfyUI \
    && git -C /opt/ComfyUI fetch --depth 1 origin "refs/tags/${COMFYUI_REF}" \
    && git -C /opt/ComfyUI checkout -q FETCH_HEAD

# requirements não pina torch; mantém o cu128 já instalado.
RUN cd /opt/ComfyUI && pip install --no-cache-dir -r requirements.txt

# ── Restauração de fotos: colorização (DDColor) e upscale (Real-ESRGAN) ──
# DDColor: node kijai/ComfyUI-DDColor (Apache-2.0) pinado no commit; pesos
# piddnad/DDColor-models (Apache-2.0). Os pesos entram na imagem com sha256
# pinado, então o container funciona sem rede e o build é reproduzível.
# Real-ESRGAN: RealESRGAN_x4plus.pth oficial (release v0.1.0 do xinntao,
# BSD-3), consumido pelo ImageUpscaleWithModel nativo do ComfyUI.
ARG DDCOLOR_NODE_REF=30d5b8e7666382a6a78404caee28dfa87f741037
ARG DDCOLOR_TINY_SHA256=81dd643904f4664c3718513e3320ae3db0c567f0d3e18398606659adee7bfc17
ARG DDCOLOR_PAPER_SHA256=789781789db1bafc2165e1cf9658580f871cce64a81901ec49127877813f10b9
ARG DDCOLOR_ARTISTIC_SHA256=a591ee5beedad36de703d8977e92d0c30c1eedc6453fd1b300f3b460842a23a9
ARG DDCOLOR_MODELSCOPE_SHA256=17c460d7e55b32a598370621d77173be59e03c24b0823f06821db23a50c263ce
ARG REALESRGAN_SHA256=4fa0d38905f75ac06eb49a7951b426670021be3018265fd191d2125df9d682f1

RUN git clone --quiet https://github.com/kijai/ComfyUI-DDColor \
        /opt/ComfyUI/custom_nodes/ComfyUI-DDColor && \
    git -C /opt/ComfyUI/custom_nodes/ComfyUI-DDColor checkout --quiet "${DDCOLOR_NODE_REF}" && \
    rm -rf /opt/ComfyUI/custom_nodes/ComfyUI-DDColor/.git

RUN set -eux; \
    dir=/opt/ComfyUI/custom_nodes/ComfyUI-DDColor/checkpoints; \
    mkdir -p "$dir"; \
    curl -fsSL -o "$dir/ddcolor_paper_tiny.pth" \
        https://huggingface.co/piddnad/DDColor-models/resolve/main/ddcolor_paper_tiny.pth; \
    echo "${DDCOLOR_TINY_SHA256}  $dir/ddcolor_paper_tiny.pth" | sha256sum -c -; \
    curl -fsSL -o "$dir/ddcolor_paper.pth" \
        https://huggingface.co/piddnad/DDColor-models/resolve/main/ddcolor_paper.pth; \
    echo "${DDCOLOR_PAPER_SHA256}  $dir/ddcolor_paper.pth" | sha256sum -c -; \
    curl -fsSL -o "$dir/ddcolor_artistic.pth" https://huggingface.co/piddnad/DDColor-models/resolve/main/ddcolor_artistic.pth; \
    echo "${DDCOLOR_ARTISTIC_SHA256}  $dir/ddcolor_artistic.pth" | sha256sum -c -; \
    curl -fsSL -o "$dir/ddcolor_modelscope.pth" https://huggingface.co/piddnad/DDColor-models/resolve/main/ddcolor_modelscope.pth; \
    echo "${DDCOLOR_MODELSCOPE_SHA256}  $dir/ddcolor_modelscope.pth" | sha256sum -c -

RUN set -eux; \
    curl -fsSL -o /opt/ComfyUI/models/upscale_models/RealESRGAN_x4plus.pth \
        https://github.com/xinntao/Real-ESRGAN/releases/download/v0.1.0/RealESRGAN_x4plus.pth; \
    echo "${REALESRGAN_SHA256}  /opt/ComfyUI/models/upscale_models/RealESRGAN_x4plus.pth" | sha256sum -c -

# ── Rosto (GFPGAN) e riscos (LaMa) ─────────────────────────────────────
# GFPGAN: node comfyorg/comfyui_gfpgan (Apache-2.0) pinado; usa
# basicsr-fixed (fork compatível com torchvision novo) e facexlib. Os pesos
# (GFPGANv1.4 + detecção + parsing) entram na imagem — o node baixaria em
# runtime. LaMa: node Acly/comfyui-inpaint-nodes (GPL-3.0) pinado; modelo
# big-lama.pt (Apache-2.0, advimman/lama) em models/inpaint.
ARG GFPGAN_NODE_REF=77577e49ae49e59e44098549d8d04ab2cba87fda
ARG INPAINT_NODE_REF=5b7681746fe19e563113d27366ba85236bc1ba5b
ARG GFPGAN_SHA256=e2cd4703ab14f4d01fd1383a8a8b266f9a5833dacee8e6a79d3bf21a1b6be5ad
ARG FACE_DETECTION_SHA256=6d1de9c2944f2ccddca5f5e010ea5ae64a39845a86311af6fdf30841b0a5a16d
ARG FACE_PARSING_SHA256=468e13ca13a9b43cc0881a9f99083a430e9c0a38abd935431d1c28ee94b26567
ARG LAMA_SHA256=344c77bbcb158f17dd143070d1e789f38a66c04202311ae3a258ef66667a9ea9

RUN git clone --quiet https://github.com/comfyorg/comfyui_gfpgan \
        /opt/ComfyUI/custom_nodes/comfyui_gfpgan && \
    git -C /opt/ComfyUI/custom_nodes/comfyui_gfpgan checkout --quiet "${GFPGAN_NODE_REF}" && \
    rm -rf /opt/ComfyUI/custom_nodes/comfyui_gfpgan/.git && \
    git clone --quiet https://github.com/Acly/comfyui-inpaint-nodes \
        /opt/ComfyUI/custom_nodes/comfyui-inpaint-nodes && \
    git -C /opt/ComfyUI/custom_nodes/comfyui-inpaint-nodes checkout --quiet "${INPAINT_NODE_REF}" && \
    rm -rf /opt/ComfyUI/custom_nodes/comfyui-inpaint-nodes/.git

# Bug do node no commit pinado: gfpganer.py usa warnings.warn sem importar
# warnings — o enhance() estoura, o node engole a exceção e devolve a imagem
# original (o "restaurar rosto" não fazia nada). Correção de uma linha.
RUN sed -i '1i import warnings' /opt/ComfyUI/custom_nodes/comfyui_gfpgan/src/comfyui_gfpgan/gfpganer.py && \
    grep -q '^import warnings' /opt/ComfyUI/custom_nodes/comfyui_gfpgan/src/comfyui_gfpgan/gfpganer.py

# basicsr-fixed evita o basicsr original (quebrado com torchvision novo);
# gfpgan entra com --no-deps para não puxar basicsr/tb-nightly. facexlib
# traz filterpy/numba.
RUN pip install --no-cache-dir "timm>=0.9.2" "basicsr-fixed==1.4.2" "facexlib==0.3.0" && \
    pip install --no-cache-dir --no-deps "gfpgan==1.3.8"

RUN set -eux; \
    mkdir -p /opt/ComfyUI/models/face_restoration \
             /opt/ComfyUI/models/face_detection \
             /opt/ComfyUI/models/inpaint; \
    curl -fsSL -o /opt/ComfyUI/models/face_restoration/GFPGANv1.4.pth \
        https://github.com/TencentARC/GFPGAN/releases/download/v1.3.0/GFPGANv1.4.pth; \
    echo "${GFPGAN_SHA256}  /opt/ComfyUI/models/face_restoration/GFPGANv1.4.pth" | sha256sum -c -; \
    curl -fsSL -o /opt/ComfyUI/models/face_detection/detection_Resnet50_Final.pth \
        https://github.com/xinntao/facexlib/releases/download/v0.1.0/detection_Resnet50_Final.pth; \
    echo "${FACE_DETECTION_SHA256}  /opt/ComfyUI/models/face_detection/detection_Resnet50_Final.pth" | sha256sum -c -; \
    curl -fsSL -o /opt/ComfyUI/models/face_detection/parsing_bisenet.pth \
        https://github.com/xinntao/facexlib/releases/download/v0.2.0/parsing_bisenet.pth; \
    echo "${FACE_PARSING_SHA256}  /opt/ComfyUI/models/face_detection/parsing_bisenet.pth" | sha256sum -c -; \
    curl -fsSL -o /opt/ComfyUI/models/inpaint/big-lama.pt \
        https://github.com/Sanster/models/releases/download/add_big_lama/big-lama.pt; \
    echo "${LAMA_SHA256}  /opt/ComfyUI/models/inpaint/big-lama.pt" | sha256sum -c -

# ── Custom nodes: ComfyUI-Manager e ComfyUI_essentials ─────────────────
# Mesmos commits que vinham na base antiga. Os imports pesados do Essentials
# (rembg/transparent-background/pixeloe/colour) são lazy, mas instalamos para
# paridade. pixeloe fica em 0.1.4: a 1.0.0 declara slangpy com marcador
# `platform_release >= "25"`, que o pip não consegue avaliar no Linux. numpy
# e torch são travados nas versões já instaladas para não desestabilizar o
# numba (facexlib) nem a stack cu128.
ARG MANAGER_REF=cb8bcd7edfeac570179a564cb2f97002d7b68dc0
ARG ESSENTIALS_REF=ef704350e7d44d3dc744d1b386cc65dd3e93a090
RUN git clone --quiet https://github.com/ltdrdata/ComfyUI-Manager \
        /opt/ComfyUI/custom_nodes/ComfyUI-Manager && \
    git -C /opt/ComfyUI/custom_nodes/ComfyUI-Manager checkout --quiet "${MANAGER_REF}" && \
    rm -rf /opt/ComfyUI/custom_nodes/ComfyUI-Manager/.git && \
    git clone --quiet https://github.com/cubiq/ComfyUI_essentials \
        /opt/ComfyUI/custom_nodes/ComfyUI_essentials && \
    git -C /opt/ComfyUI/custom_nodes/ComfyUI_essentials checkout --quiet "${ESSENTIALS_REF}" && \
    rm -rf /opt/ComfyUI/custom_nodes/ComfyUI_essentials/.git && \
    NUMPY_VER="$(python -c 'import numpy; print(numpy.__version__)')" && \
    printf 'numpy==%s\ntorch==2.7.1\ntorchvision==0.22.1\ntorchaudio==2.7.1\n' "${NUMPY_VER}" > /tmp/constraints.txt && \
    pip install --no-cache-dir -c /tmp/constraints.txt \
        -r /opt/ComfyUI/custom_nodes/ComfyUI-Manager/requirements.txt \
        colour-science rembg transparent-background "pixeloe==0.1.4"

# Verificação de build: versão do ComfyUI, torch cu128 e deps de restauração.
RUN cd /opt/ComfyUI && \
    python -c "import torch, comfyui_version; print('comfyui', comfyui_version.__version__, 'torch', torch.__version__, 'cuda', torch.version.cuda)" && \
    python -c "import basicsr, facexlib, gfpgan, cv2, spandrel; print('restore deps ok')" && \
    test -s /opt/ComfyUI/models/upscale_models/RealESRGAN_x4plus.pth && \
    test -s /opt/ComfyUI/models/face_restoration/GFPGANv1.4.pth && \
    test -s /opt/ComfyUI/models/inpaint/big-lama.pt && \
    test -d /opt/ComfyUI/custom_nodes/ComfyUI-Manager && \
    test -d /opt/ComfyUI/custom_nodes/ComfyUI_essentials

# Mapeia checkpoints/VAEs/CLIPs para o volume persistente.
COPY extra_model_paths.yaml /opt/ComfyUI/extra_model_paths.yaml

WORKDIR /opt/ComfyUI
EXPOSE 7860
CMD ["python", "main.py", "--listen", "0.0.0.0"]
