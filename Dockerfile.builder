FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    gcc-10 \
    clang-12 \
    lld-12 \
    llvm-12 \
    bc \
    bison \
    flex \
    libssl-dev \
    libelf-dev \
    python2 \
    python3 \
    git \
    cpio \
    gzip \
    lz4 \
    xz-utils \
    kmod \
    device-tree-compiler \
    debootstrap \
    debian-archive-keyring \
    e2fsprogs \
    busybox-static \
    dropbear-bin \
    ca-certificates \
    curl \
    rsync \
    file \
    && rm -rf /var/lib/apt/lists/* \
    && ln -sf /usr/bin/clang-12 /usr/local/bin/clang \
    && ln -sf /usr/bin/ld.lld-12 /usr/local/bin/ld.lld \
    && ln -sf /usr/bin/llvm-ar-12 /usr/local/bin/llvm-ar \
    && ln -sf /usr/bin/llvm-nm-12 /usr/local/bin/llvm-nm \
    && ln -sf /usr/bin/llvm-objcopy-12 /usr/local/bin/llvm-objcopy \
    && ln -sf /usr/bin/llvm-objdump-12 /usr/local/bin/llvm-objdump \
    && ln -sf /usr/bin/llvm-strip-12 /usr/local/bin/llvm-strip

WORKDIR /work
