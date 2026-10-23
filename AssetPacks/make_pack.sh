#!/bin/zsh
# Packs AssetPacks/BirdPhotos (the 4,637 "More looks" photos) into build/BirdPhotos.aar for App Store Connect
# (Apple-hosted Background Assets, on-demand). Upload it with Transporter, or serve it locally with ba-serve to test.
set -e
cd "${0:A:h}/BirdPhotos"
mkdir -p ../../build
xcrun ba-package package Manifest.json --output-path ../../build/BirdPhotos.aar
ls -lh ../../build/BirdPhotos.aar
