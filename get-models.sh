#!/bin/zsh
# Downloads the speech models. "./get-models.sh large" also gets the 874 MB high-accuracy model.
set -euo pipefail
cd "${0:A:h}"
mkdir -p Models
base=https://raw.githubusercontent.com/dkaraush/tinyasr/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/models
check() { [[ "$(shasum -a 256 "$1" | cut -d' ' -f1)" == "$2" ]] || { print -u2 "Checksum mismatch: $1"; exit 1; } }
small() {
  [[ -f Models/$1 ]] && return
  curl -fL --progress-bar -o Models/$1.gz $base/$1.gz
  check Models/$1.gz $2
  gunzip -f Models/$1.gz
}
small en-ru-uk.tzf 5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53
small silero_vad.onnx 4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13
small tinylid.bin 3c5a84e8ef21c8245f07a9fe1f3ea2c0bf1366b2a2db7ecc26668d491ecf8e79
small tinypar.tpar e8b35212b43fd673de7fd86ced813fe44a2b126132a52b1c394d227e04917f4c
if [[ "${1:-}" == large ]]; then
  dir="$HOME/Library/Application Support/Echo/Models"
  file=thewhisper-large-v3-turbo-q8_0.bin
  mkdir -p "$dir"
  if [[ ! -f "$dir/$file" ]]; then
    curl -fL --progress-bar -C - -o "$dir/$file.part" https://huggingface.co/cstr/thewhisper-large-v3-turbo-GGML/resolve/6ca65424f45f7b73365e2808cfa74d7d62cc3be8/$file
    check "$dir/$file.part" 7607eb47d5fe50ff9a5994cbbb3e585649ff77536471df29314a46cbac6aef2e
    mv "$dir/$file.part" "$dir/$file"
  fi
fi
echo "Models ready"
