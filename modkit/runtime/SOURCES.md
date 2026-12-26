# Offline test tool sources

| Tool | Source commit | SHA-256 of the source archive |
| --- | --- | --- |
| VISE 0.9.9 | `76e5dab6a5d1f429a4323a86f4b5f10b5ce341d9` | `c9b01afcf7c8ff267e7b80950f4ebc5dcb691a560cde86f6294c78b2d255efe7` |
| Luau 0.751 | `658989e5a686c2983fc47bbf28c20a4733aef232` | `0a57088d6fae0e1cad01fc7de6f8dfc0dafbeece10253c240549afeedfbea1f1` |

Use the GitHub source archives for those commits. From the top of the extracted VISE source tree, apply `macos-offline-runner.patch` with `patch -p1`. Build on Apple Silicon with Apple's command-line tools, CMake, and Ninja.

```sh
cmake -S vise-source -B vise-build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DBUILD_TESTING=OFF \
  -DVISE_BUILD_HOSTS=ON -DVISE_BUILD_LUAU_PLUGIN=ON
cmake --build vise-build --target vise_mod_test

cmake -S luau-source -B luau-build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DLUAU_BUILD_TESTS=OFF -DLUAU_BUILD_WEB=OFF
cmake --build luau-build --target Luau.Repl.CLI
```

The packaged files are `vise-build/hosts/mod-test/vise-mod-test`, `vise-build/plugins/luau/libvise-luau.so`, and `luau-build/luau`. The fake-game profile and `vise_test.luau` come from the same VISE source commit. VISE's CMake file pins its own embedded Luau dependency separately from the standalone interpreter. [VISE source archive](https://codeload.github.com/letilav0/VISE/tar.gz/76e5dab6a5d1f429a4323a86f4b5f10b5ce341d9) · [Luau source archive](https://codeload.github.com/luau-lang/luau/tar.gz/658989e5a686c2983fc47bbf28c20a4733aef232)

`profiles/scripthook-vi.1.0.2.1.json` holds the signature and confidence of each native, converted from the GTA VI NativeDB of [ScriptHook VI](https://github.com/modpapi/scripthook-vi), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). It was read from the C++ header Kerosene generates from it. Changed: parameter types written as VISE signature letters, names left out.
