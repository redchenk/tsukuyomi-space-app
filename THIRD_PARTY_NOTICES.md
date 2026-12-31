# Third-party notices

## Yachiyo Live2D Studio motion system

The native App runs 13 unchanged motion/state/rig modules from
[Yachiyo Live2D Studio](https://github.com/redchenk/yachiyo-live2d-studio),
commit `7cfc08a328be332d3b876a4257e74f8411f08d5f` (MIT, Copyright 2026 redchenk).
Source hashes and the original licenses, including uLipSync's MIT attribution,
are preserved in `third_party/yachiyo-live2d-studio/`. The reproducible bundle and
its licenses are included in `assets/live2d/`; the App's license view includes
them. Cubism rendering remains native.

QuickJS-NG 0.17.0 executes the offline motion bundle. Its amalgamated sources,
archive checksum and file hashes are under
`packages/tsukuyomi_studio_motion/src/vendor/quickjs/`; the package LICENSE
retains all upstream MIT and Unicode notices and is included in Flutter NOTICES.
No filesystem, network, libc, module loader or host callbacks are exposed to
the motion realm.

## QQ native login on Android

Android includes Tencent QQ Connect SDK 3.5.19, downloaded from Tencent's
official SDK page and pinned by SHA-256 in `tool/release/prepare_qq_sdk.py`.
Copyright Tencent. Its developer agreement and privacy statement apply:
https://wiki.connect.qq.com/开发者协议/
https://wiki.connect.qq.com/qq互联sdk隐私保护声明/
The source archive is not committed. QQ login initializes the SDK only after
the user explicitly consents. This app does not use its sharing functionality.

## HarmonyOS branch adaptation

The HarmonyOS platform project and initial plugin port were contributed by
[HelloZeroNick](https://github.com/HelloZeroNick/tsukuyomi-space-app/tree/ohos),
starting with commit `83f8a25`. Their Git history is retained in the official
`ohos` branch. CPF-Flutter and the OpenHarmony plugin ports retain their upstream
licenses; exact source revisions are recorded in
`tool/ohos/dependency_overrides.json` and the build's generated Flutter NOTICES.
The official branch rebuilds Live2D from source and does not redistribute the
contributor's precompiled native library.

This distribution includes Live2D Cubism Core and Native Framework 5 R5.
Copyright (c) Live2D Inc. All rights reserved.

- Core: https://www.live2d.com/eula/live2d-proprietary-software-license-agreement_en.html
- Framework: https://www.live2d.com/eula/live2d-open-software-license-agreement_en.html
- SDK release terms: https://www.live2d.com/en/sdk/license/

The SDK source archive is downloaded from Live2D during builds and is not redistributed here. The application embeds the runtime components required to display the character.

The character model, expressions, textures, room artwork and application launcher icon are from the owner's tsukuyomi-space project:
https://github.com/redchenk/tsukuyomi-space
The original artwork and character rights remain with their respective owners. This preview release does not grant permission to reuse those assets in other products.

The bundled Wiki artwork, Yachiyo guide sprites, game project, costumes, fonts
and audio are also taken from that original project. Their source and native
conversion details are recorded in assets/game/README.md; all original rights
remain with their respective creators.

The native WAV/MP3 envelope decoder uses dr_libs by David Reid under its MIT
license. The complete license is included in
packages/tsukuyomi_live2d/src/vendor/dr_libs/LICENSE.

Flutter, Dart and third-party Dart packages retain their respective licenses. Flutter's generated NOTICES file in the application's asset bundle contains dependency notices.

Desktop fullscreen uses window_manager 0.5.2 and its screen_retriever dependencies by LiJianying (MIT). Their full licenses are included in the generated Flutter NOTICES bundle; source: https://github.com/leanflutter/window_manager and https://github.com/leanflutter/screen_retriever.

## Desktop Agent runtimes (0.6)

Desktop distributions include unmodified [OpenCode v1.18.33](https://github.com/anomalyco/opencode/releases/tag/v1.18.33) (MIT, Copyright 2025 opencode) and [OpenAI Codex 0.159.0](https://github.com/openai/codex/releases/tag/rust-v0.159.0) (Apache-2.0, Copyright 2025 OpenAI). OpenCode's MIT license and Codex's license/NOTICE are copied into each runtime bundle's `licenses/` directory. Bundled Codex package helpers retain their upstream attribution. Upstream source and build inputs remain available at the pinned tags. The small POSIX process supervisor is project code. macOS binaries receive an ad-hoc signature for packaging; runtime-manifest.json is regenerated after signing and records the final distributed bytes.

QR.Flutter 4.1.0 and QR.dart 3.0.2 render the NetEase sign-in QR locally. Both are BSD-3-Clause; see their Flutter license entries and https://github.com/theyakka/qr.flutter and https://github.com/kevmoo/qr.dart. No third-party QR image service is used.

### qr_flutter-4.1.0

BSD 3-Clause License

Copyright (c) 2020, Luke Freeman.
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

3. Neither the name of the copyright holder nor the names of its
   contributors may be used to endorse or promote products derived from
   this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.


### qr-3.0.2

Copyright 2014, the Dart QR project authors. All rights reserved.
Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

## Website navigation icons and QQ brand asset

The native mobile navigation uses the same SVG paths as the owner's website
`src/frontend/components/TsIcon.vue`. Lucide / Feather paths retain their ISC
and MIT licenses, included in `assets/images/site-icons.LICENSE.txt` and
registered in Flutter's license view. The QQ login image is copied from the
website's `assets/icons/qq-login.png`; Tencent retains its brand rights.

Audio recording uses [record](https://github.com/llfbandit/record) (BSD-3-Clause); the HarmonyOS build pins the [CPF-Flutter port](https://gitcode.com/CPF-Flutter/fluttertpc_record) at 7dfa5d9e8dd59da1dcc9f2ec9f7fe8e4a9e3daf9. Recording is started explicitly by the user and held in memory for transcription.

## Website typography, images and entrance scene

The native application uses the website's Outfit and Noto Sans SC font
subsets converted to TrueType. The copyright statements and SIL Open Font
License 1.1 are included in `assets/site/edition-OFL.txt`. The entrance scene
contains a local build of the site's renderer with three.js. Its MIT notice
is included in `assets/site/three-LICENSE.txt`. Both notices are available in
the Flutter license view.

The portraits, backgrounds, stills, clips and other editorial images are
supplied through the owner's website project. The Google sign-in mark is
copied from the site's `src/frontend/assets/icons/google-login.png`. Google
retains the rights to its brand assets.

## System speech recognition

[speech_to_text](https://github.com/csdcorp/speech_to_text) 7.5.0 is
distributed under the BSD 3-Clause License. Copyright 2019 Corner Software
Development Corp. Its license is included in the Flutter license view.
Recognition starts on explicit request and uses the platform's speech service.
The resulting text is inserted into the local draft for review before sending.

## Gallery drag and drop

[desktop_drop 0.8.4](https://pub.dev/packages/desktop_drop/versions/0.8.4)
is distributed under the Apache License 2.0. The package license is included
in the Flutter license view. Gallery management accepts the first dropped
image on macOS, Windows and Linux and opens a review dialog before upload.
