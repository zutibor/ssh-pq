FROM alpine:3.25

RUN apk add --no-cache openssh-server \
 && adduser -D -u 1000 -s /bin/sh demo \
 && echo "demo:$(head -c 24 /dev/urandom | base64)" | chpasswd

COPY docker/server/entrypoint.sh /usr/local/bin/entrypoint.sh

EXPOSE 22 2222
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
