# AGENTS.md

Guidance for coding agents working in this repository.

This repository is the public CloudX Unity demo. It bundles the released CloudX
Unity SDK under `Assets/CloudXSdk` and publishes each SDK release as a
`.unitypackage` on its GitHub Releases page. Publishers build this project from
the Unity Editor; `scripts/` holds internal build helpers (see
`scripts/README.md`).

## Updating the bundled SDK after a release

Do this after a new `vX.Y.Z` release with `CloudXSdk-X.Y.Z.unitypackage` is
published on this repository. Work on a new branch; never push to `main`.

1. **Download the package and check it.** Download the release asset and
   compare its SHA-256 with the digest GitHub reports for the asset:

   ```bash
   gh release download vX.Y.Z --repo cloudx-io/cloudx-unity \
       --pattern 'CloudXSdk-X.Y.Z.unitypackage' --dir /tmp/cloudx-unity-X.Y.Z
   gh api repos/cloudx-io/cloudx-unity/releases/tags/vX.Y.Z \
       --jq '.assets[] | {name, digest}'
   shasum -a 256 /tmp/cloudx-unity-X.Y.Z/CloudXSdk-X.Y.Z.unitypackage | awk '{print $1}'
   ```

   The digest must equal `sha256:` plus the hash that last command prints
   (`shasum` alone also prints the file name, so compare only the hash). Stop
   if they do not match.

2. **Extract the package and copy the SDK files.** A `.unitypackage` is a gzip
   tar archive with one folder per asset GUID, holding `pathname`, `asset` and
   `asset.meta`. Copy every changed file under `Assets/CloudXSdk` together with
   its `.meta` file, so the GUIDs stay the same as in the release. Check that
   `git diff` shows only the files the release changed.

3. **Keep the floating core pins.** `Assets/CloudXSdk/Editor/CloudXDependencies.xml`
   keeps `io.cloudx:sdk:4.+` (Android) and, on the `CloudXCore` Swift package
   entry (iOS), `upToNextMajor="true"`, instead of the exact versions in the
   package, so the demo picks up compatible native releases. On a major
   version bump, ask the maintainer before changing them.

   The demo's own adapters are in
   `Assets/Scripts/Editor/CloudXDemoDependencies.xml`. Android adapters float
   (`N.+`). iOS adapters are Swift packages and cannot float, because a CloudX
   adapter package carries its whole version in the major number. Set each
   enabled iOS adapter, and the vendor SDK package listed with it, to the
   version in the commented entry for that adapter in the new
   `CloudXDependencies.xml`. Do not enable the same Swift package in both
   files.

4. **Do not add the package's `Assets/ExternalDependencyManager` folder.** The
   demo resolves External Dependency Manager through its own packages.

5. **Set the version file.** Set `Assets/StreamingAssets/CloudX/sdkInfo.json`
   to `{"Version": "X.Y.Z"}`.

6. **Build both platforms** with the repository's scripts
   (`scripts/build-and-run-android.sh` and `scripts/build-and-run-ios.sh`, see
   `scripts/README.md`). The project targets the iOS Simulator SDK, so switch
   Target SDK in Player Settings before using `--device`, and do not commit that
   switch.

7. **Open a pull request** titled `Update the bundled SDK to X.Y.Z`. In the
   body, link the release, give the SHA-256 you checked, list each changed file
   with a one-line reason, and say what you built and ran, and what you skipped.

Keep everything in this repository public-safe: no internal paths, hostnames,
tools or ticket links.
