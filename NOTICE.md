# Wealthfolio @VERSION@ — notice

This program directory holds a build of **Wealthfolio** (the web server
`bin/wealthfolio-server` and the web frontend `dist/`), made by the Gaia
platform for macOS arm64. Upstream publishes no macOS server, so it was
built by us; it is not an official Wealthfolio build.

| | |
|---|---|
| Upstream | Wealthfolio |
| Version | @VERSION@ |
| Commit | `@COMMIT@` |
| Source | @REPO@ |
| Licence | GNU Affero General Public License v3.0 (`LICENSE`, unchanged from upstream) |

Built from unmodified source, without Wealthfolio Connect (no Connect build
parameters were given).

Corresponding source: published at https://github.com/junpang10/plutus, and
also in `source/` of this package: the public upstream commit above, plus the
files in `source/`: `build.sh` (the script that built this program, following
upstream's `Dockerfile` without cross-compiling), `upstream.toml` (the
pinned version) and `brand.sh` (see below). No patches were applied to the
source. After the build, `source/brand.sh` replaced files in `dist/`: the web
page title and the web app manifest's names say Plutus, the seven logo and
icon images are Plutus's icon, and five unused upstream brand images were
deleted; it also appended two style rules to the end of `dist/splash.css`, so
that the logo in the collapsed sidebar is not shown mirrored. The text inside
the pages still says Wealthfolio.

Wealthfolio is a trademark of Teymz Inc.

## Plutus

`Plutus.app` (installed to `~/Applications/Plutus.app`) is a small window
program written by us for the Gaia platform: one window with a WebKit view
that shows this Wealthfolio server at `http://127.0.0.1:8080/`. It contains
no upstream code. It is distributed with this package under the same
GNU Affero General Public License v3.0 (AGPL-3.0); its complete source is in
`source/shell/` (Swift, built by `source/shell/build.sh`). Its name and icon
are ours, not Wealthfolio's; Plutus is not a Wealthfolio product. Forked
from Wealthfolio (https://wealthfolio.app).

Wealthfolio is a trademark of Teymz Inc.

---

本目录是 **Wealthfolio** 的一份构建（服务端 `bin/wealthfolio-server` 和前端 `dist/`），由 Gaia 平台为 macOS arm64 编出。上游不发 macOS 的服务端，所以由我们自己编，不是 Wealthfolio 的官方构建。

从未修改的源码编出，没有 Wealthfolio Connect（没有给 Connect 的构建参数）。对应的源码公开在 https://github.com/junpang10/plutus，也随包在 `source/` 里：上面那个公开的上游提交，加上 `source/` 里的文件：编它的脚本 `build.sh`、钉住的版本 `upstream.toml` 和 `brand.sh`。源码没有打补丁。构建之后由 `source/brand.sh` 替换了 `dist/` 里的文件：网页标题和 web app manifest 的名字是 Plutus，7 张标志和图标图片是 Plutus 的图标，删了 5 张没有用到的上游品牌图片；还在 `dist/splash.css` 末尾补了两条样式规则，让侧边栏收起时的标志不再左右镜像。页面里的文字仍是 Wealthfolio。

Wealthfolio is a trademark of Teymz Inc.


## Plutus

`Plutus.app`（装在 `~/Applications/Plutus.app`）是我们为 Gaia 平台写的一个小窗口程序：一个窗口、一个 WebKit 视图，显示本机 `http://127.0.0.1:8080/` 上的这个 Wealthfolio。它不含上游的代码，随这个包一起发，同样按 GNU Affero General Public License v3.0（AGPL-3.0）提供；完整的源码在 `source/shell/`（Swift，由 `source/shell/build.sh` 编）。名字和图标是我们自己的，不是 Wealthfolio 的；Plutus 不是 Wealthfolio 的产品。Forked from Wealthfolio（https://wealthfolio.app）。

Wealthfolio is a trademark of Teymz Inc.
