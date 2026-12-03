FROM python:3.11-slim-trixie AS build

RUN python -m venv /opt/venv
ENV PATH=/opt/venv/bin:$PATH

COPY requirements.txt .
#DL wanted version of torch specifically
RUN pip install --no-cache-dir torch --index-url https://download.pytorch.org/whl/cpu && \
    pip install --no-cache-dir -r requirements.txt

# kokoro (via misaki) pip-installs this spaCy model on first start, which a
# non-root runtime cannot do; install it here at the exact version it fetches,
# checked against a pinned sha256.
ARG SPACY_EN_SM_VERSION=3.8.0
ARG SPACY_EN_SM_SHA256=1932429db727d4bff3deed6b34cfc05df17794f4a52eeb26cf8928f7c1a0fb85
RUN whl="/tmp/en_core_web_sm-${SPACY_EN_SM_VERSION}-py3-none-any.whl" \
    && python -c "import sys, urllib.request; urllib.request.urlretrieve(sys.argv[1], sys.argv[2])" \
      "https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-${SPACY_EN_SM_VERSION}/en_core_web_sm-${SPACY_EN_SM_VERSION}-py3-none-any.whl" \
      "$whl" \
    && echo "${SPACY_EN_SM_SHA256}  $whl" | sha256sum -c - \
    && pip install --no-cache-dir --no-deps "$whl" \
    && rm -f "$whl"

FROM python:3.11-slim-trixie

# aplay (alsa-utils) plays the synthesized audio on the host sound card.
RUN apt-get update && apt-get install -y --no-install-recommends \
    alsa-utils \
    && rm -rf /var/lib/apt/lists/*

# The user joins the image's audio group; compose also adds it (group_add) so
# the passed-through /dev/snd nodes (root:audio 0660) stay usable without root.
RUN groupadd --system --gid 10001 app \
    && useradd --system --uid 10001 --gid 10001 --groups audio --no-create-home --shell /usr/sbin/nologin app

COPY --from=build /opt/venv /opt/venv
ENV PATH=/opt/venv/bin:$PATH \
    HF_HOME=/tmp/huggingface

WORKDIR /app

COPY main.py .

USER 10001:10001

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8765"]
