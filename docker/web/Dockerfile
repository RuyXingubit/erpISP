FROM ghcr.io/cirruslabs/flutter:stable AS flutter-builder
WORKDIR /app
COPY frontend/pubspec.yaml ./
RUN flutter pub get
COPY frontend/lib ./lib
COPY frontend/web ./web
COPY frontend/analysis_options.yaml ./
RUN flutter build web --release --no-wasm-dry-run

FROM caddy:2-alpine
COPY docker/web/Caddyfile /etc/caddy/Caddyfile
COPY --from=flutter-builder /app/build/web /srv
EXPOSE 80 443 443/udp
