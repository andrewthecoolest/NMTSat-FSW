FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

RUN apt-get update && apt-get install -y --no-install-recommends \
    cmake \
    ninja-build \
    gcc \
    g++ \
    make \
    gcc-arm-linux-gnueabihf \
    g++-arm-linux-gnueabihf \
    python3 \
    python3-pip \
    python3-venv \
    git \
    curl \
    ca-certificates \
    clang-format \
    && rm -rf /var/lib/apt/lists/*

RUN pip3 install --no-cache-dir \
    fprime-tools \
    fprime-gds

WORKDIR /workspace

CMD ["bash"]
