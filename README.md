# build/tensorfold-iphone

A build recipe. It is not part of GameWatch and shares no files with `main`.

## What it does

On a GitHub-hosted Mac it compiles the unsigned iPhone app from two public repositories at fixed commits:

| Part | Repository | Commit | Licence |
| --- | --- | --- | --- |
| App | ThinkOffApp/tensorfold-iphone | `062cc60acd3b6079c9c17ba644f9cf6bb7349fd6` | AGPL-3.0-only |
| Engine | ThinkOffApp/TensorFold, branch `phone-preview` | `dfc9e456ce80a58ead9449ee56116dc331431ce5` | Apache-2.0 |

No source from those repositories is stored here and none is changed. The steps are the ones their own documents give:
`tools/ios/zig_lib_ios.sh`, `zig build qwen4-app-lib`, `xcodegen generate`, `xcodebuild ... CODE_SIGNING_ALLOWED=NO`.

## What comes back

`result/` holds the app file in two forms, each encrypted to one key (`build/tower_cert.pem`; the private half is on
the repository owner's own computer), with sizes and SHA-256 values in `manifest.txt` and a short stage log:

- `TensorFold-plain`: exactly what `xcodebuild` made, no signature at all.
- `TensorFold-entitled`: the same files plus a placeholder signature (ad hoc, no certificate) that carries the app's own
  entitlements file, so a tool that re-signs the app can see that it asks for the increased memory limit.

It is a personal build for the owner's own phone. It is not a release and not a download for anyone else: the names and
logos inside the app belong to ThinkOff and to the TensorFold project (see `TRADEMARKS.md` in the app repository).

## Other files

`vercel.json` on this branch only tells Vercel not to deploy this branch.
