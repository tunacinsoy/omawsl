# The image tests/run runs the bats suite in: the Ubuntu release omawsl
# targets, with the real tools the tests call. Built from scratch on every
# host and in CI, so a laptop and GitHub run the suite the same way.
FROM ubuntu:26.04

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      bats ca-certificates curl git jq util-linux \
 && rm -rf /var/lib/apt/lists/*

# Not root: a root run would hide permission bugs (owner-only dirs, a
# sudo that's meant to fail).
RUN useradd --create-home tester
USER tester
WORKDIR /home/tester
RUN git config --global user.name tester \
 && git config --global user.email tester@example.invalid
