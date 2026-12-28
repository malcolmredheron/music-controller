set -euo pipefail
mkdir -p /tmp/k
openssl genrsa 4096 2>/dev/null | openssl pkcs8 -topk8 -outform DER -nocrypt -out /tmp/k/key.der
caos put /tmp/k/key.der /cas/out
