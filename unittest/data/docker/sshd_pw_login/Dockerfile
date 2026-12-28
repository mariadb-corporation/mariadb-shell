# SSH target for the shell_ssh_*_norecord.py tests: sshd on port 2222 in front
# of a MariaDB server that listens on the container's loopback.
#
# Build from unittest/data/docker, so the test keys are in the context:
#   docker build -f sshd_pw_login/Dockerfile -t shell-ssh-target unittest/data/docker
#   docker run -d --name shell-ssh-target -p 2222:2222 shell-ssh-target
# then, for the tests:
#   SSH_URI=root:root@127.0.0.1:2222
#   SSH_USER_URI=testuser:testuser@127.0.0.1:2222
#   MYSQL_OVER_SSH_URI=root:sandbox@127.0.0.1:3306
ARG MARIADB_IMAGE=mariadb:11.4
FROM ${MARIADB_IMAGE}

RUN apt-get update \
 && apt-get install -y --no-install-recommends openssh-server tcsh \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /var/run/sshd

# Password logins for root and testuser, keyboard-interactive too, on 2222.
RUN echo 'root:root' | chpasswd \
 && useradd -ms /bin/bash testuser \
 && echo 'testuser:testuser' | chpasswd \
 && sed -i -e 's/^#*PermitRootLogin .*/PermitRootLogin yes/' \
           -e 's/^#*Port 22$/Port 2222/' \
           -e 's/^#*PasswordAuthentication .*/PasswordAuthentication yes/' \
           -e 's/^#*KbdInteractiveAuthentication .*/KbdInteractiveAuthentication yes/' \
           /etc/ssh/sshd_config \
 && sed -i 's@session\s*required\s*pam_loginuid.so@session optional pam_loginuid.so@' /etc/pam.d/sshd

# Key logins for root, with the two test keys (one has a passphrase), and
# for cshuser, whose login shell is tcsh.
COPY keys/no_password.pub keys/with_password.pub /tmp/keys/
RUN mkdir -m 700 /root/.ssh \
 && cat /tmp/keys/*.pub > /root/.ssh/authorized_keys \
 && chmod 600 /root/.ssh/authorized_keys \
 && useradd -ms /usr/bin/tcsh cshuser \
 && install -d -m 700 -o cshuser -g cshuser /home/cshuser/.ssh \
 && install -m 600 -o cshuser -g cshuser /root/.ssh/authorized_keys \
      /home/cshuser/.ssh/authorized_keys \
 && rm -r /tmp/keys

# The tests log in to the server as root with this password.
ENV MARIADB_ROOT_PASSWORD=sandbox

# Start sshd, then hand over to the image's own entrypoint.
RUN printf '#!/bin/sh\n/usr/sbin/sshd || exit 1\nexec docker-entrypoint.sh "$@"\n' \
      > /usr/local/bin/ssh-entrypoint.sh \
 && chmod 755 /usr/local/bin/ssh-entrypoint.sh

EXPOSE 2222
ENTRYPOINT ["ssh-entrypoint.sh"]
CMD ["mariadbd"]
