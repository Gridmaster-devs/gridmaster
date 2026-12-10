FROM ubuntu:26.04

# Run the server as an unprivileged user, so a bug in it can't act as root
# inside the container. Godot keeps its user data under $HOME.
RUN useradd --system --create-home --home-dir /home/gridmaster --shell /usr/sbin/nologin gridmaster

WORKDIR /usr/local/app

# The program files stay owned by root: the server can run them but not
# change them.
COPY ./grid-master-app/build/server/ .

RUN chmod 755 ./server.x86_64

USER gridmaster
ENV HOME=/home/gridmaster

# Ports below 1024 need root, so the container listens on 8080. The Azure
# ingress (infra/main.bicep) and compose.yaml forward to this port.
ENV GRIDMASTER_PORT=8080
EXPOSE 8080

CMD ["./server.x86_64"]
