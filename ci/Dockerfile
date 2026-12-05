ARG HHVM_IMAGE
FROM ${HHVM_IMAGE}
RUN apt-get update && apt-get install -y --no-install-recommends make python3 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
