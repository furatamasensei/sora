# The runner's base packages, installed once so local CI reruns never wait on apt.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get -o Acquire::Retries=5 update -qq \
 && apt-get -o Acquire::Retries=5 install -y -qq --no-install-recommends \
    ca-certificates curl git unzip xz-utils zip python3 jq build-essential clang cmake ninja-build pkg-config \
 && rm -rf /var/lib/apt/lists/*
