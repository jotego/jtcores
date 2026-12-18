FROM ubuntu:24.04 AS base

# Vivado 2025.2 Linux x86-64, plus the Game Bub framework's Mill and Python tools.
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates curl git make openjdk-21-jdk-headless python-is-python3 python3-venv unzip \
    file fontconfig libasound2t64 libfontconfig1 libglib2.0-0t64 libgtk-3-0t64 libncurses6 \
    libnss3 libtinfo6 libusb-1.0-0 libxext6 libxi6 libxrender1 libxtst6 locales perl \
    procps xz-utils zip \
    && rm -rf /var/lib/apt/lists/* \
    && locale-gen en_US.UTF-8
ENV LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
WORKDIR /work

# Ubuntu 24.04 no longer includes the ABI 5 libraries required by Vivado (UG973).
# Use the signed Jammy index just for these two libraries.
RUN echo 'deb https://archive.ubuntu.com/ubuntu jammy universe' > /tmp/jammy.list \
    && apt-get -o Dir::Etc::sourcelist=/tmp/jammy.list -o Dir::Etc::sourceparts=- update \
    && apt-get -o Dir::Etc::sourcelist=/tmp/jammy.list -o Dir::Etc::sourceparts=- \
        install -y --no-install-recommends libtinfo5 libncurses5 \
    && rm -rf /var/lib/apt/lists/* /tmp/jammy.list

# Preload the JVM launcher used by gamebub/core-example. Other versions still
# download normally via the project's own ./mill wrapper.
ENV MILL_FINAL_DOWNLOAD_FOLDER=/opt/mill
RUN mkdir -p /opt/mill \
    && curl -fsSL --retry 3 https://repo.maven.apache.org/maven2/com/lihaoyi/mill-dist/1.4.1/mill-dist-1.4.1.exe -o /opt/mill/1.4.1 \
    && echo '8f35933b3734c5591504bbb239feec5830904fc1f5a397cdeac972fe377a0855  /opt/mill/1.4.1' | sha256sum -c - \
    && chmod +x /opt/mill/1.4.1
ENV PATH=/opt/Xilinx/2025.2/Vivado/bin:${PATH}
