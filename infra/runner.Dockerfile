FROM docker:29-cli AS dockercli
FROM ubuntu:22.04
ARG RUNNER_VERSION=2.338.2
ARG RUNNER_SHA256=baebf204307bac6193480852732f0aba2ae97b6c5597c244f4d5558390147c40
ENV DEBIAN_FRONTEND=noninteractive RUNNER_ALLOW_RUNASROOT=1
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash ca-certificates curl git openssh-client tar gzip unzip file dpkg \
    libicu70 libssl3 libkrb5-3 zlib1g liblttng-ust1 libcurl4 \
    && rm -rf /var/lib/apt/lists/*
COPY --from=dockercli /usr/local/bin/docker /usr/local/bin/docker
WORKDIR /runner
RUN curl --fail --silent --show-error --location \
    "https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-x64-${RUNNER_VERSION}.tar.gz" \
    -o /tmp/runner.tar.gz \
    && echo "${RUNNER_SHA256}  /tmp/runner.tar.gz" | sha256sum --check \
    && tar xzf /tmp/runner.tar.gz \
    && rm /tmp/runner.tar.gz
COPY run-runner.sh /usr/local/bin/run-runner.sh
CMD ["bash", "/usr/local/bin/run-runner.sh"]
