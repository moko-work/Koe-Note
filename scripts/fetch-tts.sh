#!/bin/sh
# chibi-runtimeとモデルを固定リビジョンで取得し、ハッシュを確認して同梱用に配置する
set -eu
cd "$(dirname "$0")/.."

ENGINE=KoeNote/Resources/engine
MODELS=KoeNote/Resources/models
mkdir -p "$ENGINE/js" "$ENGINE/dist" "$MODELS"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# ランタイム取得
npm pack chibi-runtime@0.4.0 --pack-destination "$WORK" >/dev/null
tar -xzf "$WORK"/chibi-runtime-0.4.0.tgz -C "$WORK"
for file in tts.mjs yomi.mjs load.mjs fetch.mjs catalog.mjs frontend.js layer1.mjs; do
  cp "$WORK/package/js/$file" "$ENGINE/js/"
done
rm -rf "$ENGINE/dist/tts" "$ENGINE/dist/yomi"
cp -R "$WORK/package/dist/tts" "$ENGINE/dist/tts"
cp -R "$WORK/package/dist/yomi" "$ENGINE/dist/yomi"
cp "$WORK/package/LICENSE" "$ENGINE/LICENSE-chibi-runtime"

# モデル取得
fetch() {
  url=$1
  out=$2
  sha=$3
  curl -fsSL "$url" -o "$out"
  if command -v shasum >/dev/null 2>&1; then
    echo "$sha  $out" | shasum -a 256 -c -
  else
    echo "$sha  $out" | sha256sum -c -
  fi
}
fetch "https://huggingface.co/simulacra-inc/chibi-tts/resolve/f1d97065f3bd87586e2af41aef24e9acc8569c95/chibi-runtime/chibi-tts-int4.gguf" \
  "$MODELS/chibi-tts-int4.gguf" \
  1679d028b8a70e3fe5838b1b96be94ec3f97dd375dfd7122b038b9cdd1004fe2
fetch "https://huggingface.co/simulacra-inc/chibi-yomi/resolve/d76d99c3c193db5bdd3086cb1723e80fb70749fd/chibi-runtime/chibi-yomi-int4.gguf" \
  "$MODELS/chibi-yomi-int4.gguf" \
  a3257c28c7c8666c9918bcd59e9865098d94382af58bb515198816bade85a873
fetch "https://huggingface.co/simulacra-inc/chibi-yomi/resolve/d76d99c3c193db5bdd3086cb1723e80fb70749fd/words.tsv" \
  "$MODELS/words.tsv" \
  81fe65501b38d1428b8b23b721163d4cd80a2add9789f30fa1b66f799c0e5c3e

echo "取得完了"
ls -la "$MODELS"
