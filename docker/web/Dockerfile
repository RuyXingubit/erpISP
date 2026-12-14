FROM ghcr.io/cirruslabs/flutter:stable AS flutter-builder
WORKDIR /app
COPY frontend/pubspec.yaml ./
RUN flutter pub get
COPY frontend/lib ./lib
COPY frontend/web ./web
COPY frontend/analysis_options.yaml ./
RUN flutter build web --release

FROM nginx:1.27-alpine
COPY docker/web/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=flutter-builder /app/build/web /usr/share/nginx/html
EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]
