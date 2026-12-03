# Two targets: "clean" has everything but ssh-pq; "installed" adds ssh-pq,
# installed through install.sh as a user would.

FROM alpine:3.25 AS clean

# Every shell the installer supports that Alpine packages, so the checks can
# use ssh through each one.
RUN apk add --no-cache bash zsh fish mksh tcsh curl openssh-client-default openssh-keygen su-exec \
 && adduser -D -u 1000 -s /bin/bash demo

# A local release directory, like the files of a GitHub release. The
# installer and `ssh-pq --update` read from it through SSH_PQ_DOWNLOAD_URL.
COPY ssh-pq install.sh /opt/ssh-pq/release/
RUN cd /opt/ssh-pq/release && sha256sum ssh-pq install.sh >SHA256SUMS

ENV HOME=/home/demo \
    PATH=/home/demo/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    SHELL=/bin/bash \
    SSH_PQ_DOWNLOAD_URL=file:///opt/ssh-pq/release

RUN install -d -m 700 -o demo -g demo /home/demo/.ssh
COPY --chown=demo:demo --chmod=600 docker/client/ssh_config /home/demo/.ssh/config
COPY docker/client/entrypoint.sh /usr/local/bin/entrypoint.sh
COPY docker/client/check.sh /usr/local/bin/check
COPY docker/client/check-install.sh /usr/local/bin/check-install
WORKDIR /home/demo
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["bash"]

FROM clean AS installed

USER demo
RUN sh /opt/ssh-pq/release/install.sh --no-auto-update
USER root
