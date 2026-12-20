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

Built from modified source, without Wealthfolio Connect (no Connect build
parameters were given). The modifications are the patch files in
`source/patches/` (also in `patches/` of the public repository), applied to
the upstream commit above before compiling. Last modified 2026-12-20. They
change fifteen files (four, plus one sentence in each of eleven translation
files) and add one, `apps/frontend/src/plutus-brand.ts`:

- The About page in the settings shows the name Plutus, links to the public
  repository and to the Plutus website instead of the Wealthfolio website,
  documentation, support address and legal pages, has no "Check for updates"
  button, and states that Plutus is based on Wealthfolio
  (`apps/frontend/src/pages/settings/about/about-page.tsx`).
- The name shown in the sidebar and on the sign-in page is Plutus
  (`apps/frontend/src/pages/layouts/navigation/app-sidebar.tsx`,
  `apps/frontend/src/pages/auth/login-page.tsx`).
- The web frontend does not ask for upstream updates
  (`apps/frontend/src/adapters/web/settings.ts`).
- The message shown when the saved profile information cannot be read gives
  the Plutus support address instead of Wealthfolio's (one sentence in each
  translation file, `apps/frontend/src/i18n/locales/*/common.json`).

Corresponding source: published at https://github.com/junpang10/plutus, and
also in `source/` of this package: the public upstream commit above, plus the
files in `source/`: `build.sh` (the script that built this program, following
upstream's `Dockerfile` without cross-compiling), `upstream.toml` (the
pinned version), `patches/` (above) and `brand.sh` (see below). After the build, `source/brand.sh` replaced files in `dist/`: the web
page title and the web app manifest's names say Plutus, the seven logo and
icon images are Plutus's icon, and five unused upstream brand images were
deleted; it also appended two style rules to the end of `dist/splash.css`, so
that the logo in the collapsed sidebar is not shown mirrored. Other text inside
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

从修改过的源码编出，没有 Wealthfolio Connect（没有给 Connect 的构建参数）。改动就是 `source/patches/` 里的补丁文件（公开仓库的 `patches/` 里也有），编译之前打在上面那个上游提交上，最后修改日期 2026-12-20。补丁改了 15 个文件（4 个，加 11 个翻译文件里各一句）、新增 1 个（`apps/frontend/src/plutus-brand.ts`）：

- 设置里的 About 页显示 Plutus 的名字，原来指向 Wealthfolio 网站、文档、支持邮箱和法律页面的链接改为指向公开仓库和 Plutus 的网站，去掉了「Check for updates」按钮，并写明 Plutus 基于 Wealthfolio（`apps/frontend/src/pages/settings/about/about-page.tsx`）。
- 侧边栏和登录页显示的名字是 Plutus（`apps/frontend/src/pages/layouts/navigation/app-sidebar.tsx`、`apps/frontend/src/pages/auth/login-page.tsx`）。
- 网页前端不再向上游查询更新（`apps/frontend/src/adapters/web/settings.ts`）。
- 个人资料读不出来时显示的那句话里，支持邮箱换成 Plutus 的（每个翻译文件各一句，`apps/frontend/src/i18n/locales/*/common.json`）。

对应的源码公开在 https://github.com/junpang10/plutus，也随包在 `source/` 里：上面那个公开的上游提交，加上 `source/` 里的文件：编它的脚本 `build.sh`、钉住的版本 `upstream.toml`、补丁 `patches/` 和 `brand.sh`。构建之后由 `source/brand.sh` 替换了 `dist/` 里的文件：网页标题和 web app manifest 的名字是 Plutus，7 张标志和图标图片是 Plutus 的图标，删了 5 张没有用到的上游品牌图片；还在 `dist/splash.css` 末尾补了两条样式规则，让侧边栏收起时的标志不再左右镜像。页面里其余的文字仍是 Wealthfolio。

Wealthfolio is a trademark of Teymz Inc.


## Plutus

`Plutus.app`（装在 `~/Applications/Plutus.app`）是我们为 Gaia 平台写的一个小窗口程序：一个窗口、一个 WebKit 视图，显示本机 `http://127.0.0.1:8080/` 上的这个 Wealthfolio。它不含上游的代码，随这个包一起发，同样按 GNU Affero General Public License v3.0（AGPL-3.0）提供；完整的源码在 `source/shell/`（Swift，由 `source/shell/build.sh` 编）。名字和图标是我们自己的，不是 Wealthfolio 的；Plutus 不是 Wealthfolio 的产品。Forked from Wealthfolio（https://wealthfolio.app）。

Wealthfolio is a trademark of Teymz Inc.
