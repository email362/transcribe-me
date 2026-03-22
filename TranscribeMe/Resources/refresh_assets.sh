#!/bin/bash
# Script to refresh bundled whisper assets

MODEL_URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.bin"
WHISPER_REPO="https://github.com/ggerganov/whisper.cpp.git"
WHISPER_VERSION="v1.5.0" # Using a version with a simple Makefile and Metal support

# Download model
echo "Downloading model..."
curl -L -o ggml-tiny.bin $MODEL_URL

# Build whisper-cli
echo "Building whisper-cli from $WHISPER_REPO @ $WHISPER_VERSION..."
mkdir -p temp_whisper
pushd temp_whisper
git clone --depth 1 --branch $WHISPER_VERSION $WHISPER_REPO
cd whisper.cpp
make main
popd
cp temp_whisper/whisper.cpp/main whisper-cli
cp temp_whisper/whisper.cpp/ggml-metal.metal ggml-metal.metal
rm -rf temp_whisper

echo "Done. Bundled assets refreshed."
