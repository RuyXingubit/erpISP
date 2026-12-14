FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        freeradius \
        freeradius-postgresql \
        freeradius-utils \
        postgresql-client \
        ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

EXPOSE 1812/udp 1813/udp

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
