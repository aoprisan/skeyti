export PATH := env_var('HOME') + "/.blood/bin:" + env_var('PATH')

default: ci

# Install the pinned compiler
setup:
    curl -fsSLo /tmp/blood-install.sh https://raw.githubusercontent.com/anomalyco/blood/v0.0.23/tools/install/install.sh
    sh /tmp/blood-install.sh --version 0.0.23

check:
    blood check

test *args:
    blood test {{args}}

ci: check test

# What the pure layers cost for each message
bench:
    blood bench

# The property tests on input that nobody has tried yet, `times` as much of it
deep times="30":
    tools/deep.py {{times}}

# Memory errors, then data races; needs clang's runtime (libclang-rt-18-dev on Ubuntu)
sanitize:
    blood test --asan
    blood test --tsan

lint:
    blood lint

# Against a local Mosquitto on 127.0.0.1
interop:
    interop/run.sh

# Against a mochi-mqtt broker built here, which sends topic aliases; needs go
interop-mochi:
    interop/mochi.sh

# Enhanced authentication; needs a C compiler, mosquitto-dev, libmosquitto-dev and libssl-dev
interop-scram:
    interop/scram.sh

# The greenhouse of `showcase/`, with a broker that restarts; needs mosquitto and its clients
showcase:
    showcase/check.sh

# Does what the tutorials say; needs mosquitto, its clients, openssl 3 and python3
docs:
    docs/check.sh

# TLS; needs openssl 3
interop-tls:
    interop/tls.sh

# The Sparkplug edge node and host; needs `pip install paho-mqtt pysparkplug`
interop-sparkplug:
    interop/sparkplug.sh
