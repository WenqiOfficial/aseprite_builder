# Aseprite Actions Builder

English · [简体中文](./README-chs.md)

Build Aseprite from its official source releases on GitHub Actions. The workflow packages Windows x64, Linux x64, macOS Apple Silicon, and macOS Intel builds. The Windows ZIP is portable, the macOS ZIP contains `Aseprite.app`, and the Linux ZIP contains `aseprite` and its data directory. Linux packages are built on Ubuntu 24.04.

## Run a build

1. Fork or clone this repository and enable **Build Aseprite** under **Actions** on GitHub.
2. Select **Run workflow**. Leave `tag` blank for the latest stable release, or enter a release tag such as `v1.3.18.6`. Older releases need an official source ZIP with LAF and must support the current build tools.
3. Select platforms with a comma-separated list such as `windows-x64,macos-arm64`. Use `all` for all four platforms. Select `force_rebuild` to build platforms whose ZIP files already exist.

The workflow checks upstream daily at 00:37 UTC and on pushes to `master` or `fix` that change the workflow, build scripts, or release notes.

## Repository defaults

Set these in **Settings → Secrets and variables → Actions → Variables**. Values entered when running the workflow take precedence.

| Variable | Default | Values |
| --- | --- | --- |
| `ASEPRITE_PLATFORMS` | `all` | `all` or a comma-separated list of `windows-x64`, `linux-x64`, `macos-arm64`, and `macos-x64` |
| `ASEPRITE_DELIVERY` | `draft` | `draft`, `release`, or `artifacts` |

| Delivery | Where to download and what to expect |
| --- | --- |
| `draft` | Find the ZIPs under **Releases** in the `aseprite-draft-<version>` draft. Users with push access can open it. Each platform uploads its ZIP as it finishes. |
| `release` | Find the ZIPs under **Releases** on the upstream version tag. New releases go public once all selected ZIPs are available. Missing ZIPs can be added to an existing public release. |
| `artifacts` | Download the ZIPs from the workflow run’s **Artifacts** section. Repository readers can download them until the retention period expires. Automatic checks rebuild missing or expired artifacts. |

The standard Aseprite license allows personal builds and restricts redistribution to third parties. Readers of a public repository can also download its Actions artifacts. Use public delivery only when you have permission to distribute the binaries. [Aseprite licensing FAQ](https://www.aseprite.org/faq/#can-i-redistribute-aseprite)

## Build and packaging details

- The workflow checks actual ZIPs for the selected version and builds only the missing platforms unless forced. Successful uploads are reused after a partial failure.
- The release’s LAF script selects the matching Skia archive. The workflow caches prebuilt Skia by version and platform, and uses a compiler cache on Linux and macOS.
- Windows uses native Schannel and CNG. Packaging checks the executable’s imports and fails if it detects an OpenSSL crypto or TLS DLL.
- Packages include a pinned set of official translations with the CC BY 4.0 license and contributor credits. Choose a language in **Edit → Preferences → General → Language**. Missing translations fall back to the English strings shipped with the selected Aseprite release. [Aseprite translations](https://github.com/aseprite/strings)

[Upstream build instructions](https://github.com/aseprite/aseprite/blob/main/INSTALL.md) · [Buy Aseprite](https://www.aseprite.org/#buy)
