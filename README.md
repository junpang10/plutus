# Plutus

Plutus is a macOS (Apple silicon) build of [Wealthfolio](https://wealthfolio.app), the open-source investment tracker, wrapped in a small native window. This repository is the complete corresponding source of the Plutus package, published under the GNU Affero General Public License v3.0 (see `LICENSE`).

Based on Wealthfolio (https://wealthfolio.app). Plutus is not an official Wealthfolio build and is not affiliated with, sponsored by or endorsed by the Wealthfolio project. Wealthfolio is a trademark of Teymz Inc. Please do not send questions about Plutus to the Wealthfolio project; open an issue in this repository instead.

## What is here

| Path | What it is |
|---|---|
| `wealthfolio/` | The complete, unmodified Wealthfolio source at the commit pinned in `upstream.toml`. |
| `patches/` | Our changes to that source, as patch files. `build.sh` applies them before compiling. |
| `upstream.toml` | The pinned upstream version and commit. |
| `build.sh` | Builds the Wealthfolio server and web frontend for macOS arm64, lays out the program directory and smoke-tests it. |
| `brand.sh` | Runs after the build. Replaces the page title, the web app manifest names and seven logo and icon images in the built `dist/`, deletes five unused upstream brand images, and appends two style rules to `dist/splash.css`. |
| `wf-env.txt` | The list of `WF_` environment variables the smoke test compares against the source. |
| `shell/` | The Plutus window program (Swift): one window with a WebKit view that shows the local server at `http://127.0.0.1:8080/`. Written by Jun Pang, AGPL-3.0. It contains no upstream code. |
| `NOTICE.md` | The notice shipped with the program; `build.sh` fills in the version. |

## What was changed

Plutus is built from modified source. The modifications are the patch files in `patches/`, applied to the pinned upstream commit before compiling:

- The About page in the settings shows the name Plutus, links to this repository and to the Plutus website instead of the Wealthfolio website, documentation, support address and legal pages, has no "Check for updates" button, and states that Plutus is based on Wealthfolio.
- The name shown in the sidebar and on the sign-in page is Plutus.
- The web frontend does not ask for upstream updates.
- The message shown when a profile cannot be read gives the Plutus support address instead of the Wealthfolio one (one sentence in each translation file).

After the build, `brand.sh` changes the build output as listed above. Other text inside the pages still says Wealthfolio. Wealthfolio Connect is not included: no Connect build parameters are given. `NOTICE.md` lists the changed files and the date of the last change.

The directory `wealthfolio/` itself is the unmodified upstream source; our changes are only in `patches/`. You can check this. Its git tree hash equals the tree hash of the upstream commit:

```sh
git rev-parse HEAD:wealthfolio
git -C <a clone of https://github.com/wealthfolio/wealthfolio> rev-parse <commit from upstream.toml>^{tree}
```

## Build

Requirements: a Mac with Apple silicon, Xcode command line tools, `git`, `curl`, `rustup`, about 10 GB of free disk space and a network connection.

```sh
./build.sh          # server and frontend, into target/app
./shell/build.sh    # Plutus.app, into target/Plutus.app (ad hoc signed)
```

`build.sh` clones the pinned tag from the upstream repository and refuses to build if its commit is not the one in `upstream.toml`; that commit is the same source as `wealthfolio/` here. It then applies `patches/` and stops if any patch does not apply. It installs the Rust and Node versions the upstream source asks for into its own build directory (`~/.gaia/build/wealthfolio/<version>/` by default; set `GAIA_WF_BUILD` to use another place) and installs nothing globally. A cold build takes a few minutes.

To run the server by hand, start `target/app/bin/wealthfolio-server` with `target/app` as the working directory and the environment that the `start` function in `build.sh` uses for its smoke test (`WF_LISTEN_ADDR`, `WF_DB_PATH`, `WF_STATIC_DIR`, `WF_SECRET_KEY`, `WF_AUTH_PASSWORD_HASH` and so on).

Comments in the scripts mention "Gaia", RFC numbers and spec files. Gaia is the installer that distributes Plutus; those documents are not part of Plutus and are not needed to build or run it.

## Licence

Wealthfolio is licensed under AGPL-3.0 by its authors. The Plutus window program and the scripts in this repository are copyright © 2026 Jun Pang and are provided under the same licence. There is no warranty; see sections 15 and 16 of the licence.

---

# Plutus（中文）

Plutus 是开源投资记账软件 [Wealthfolio](https://wealthfolio.app) 在 macOS（Apple 芯片）上的一份构建，外面套了一个原生的小窗口。这个仓库是 Plutus 安装包的完整对应源码，按 GNU Affero 通用公共许可证第 3 版（AGPL-3.0，见 `LICENSE`）公开。

基于 Wealthfolio（https://wealthfolio.app）。Plutus 不是 Wealthfolio 的官方构建，和 Wealthfolio 项目没有隶属关系，也没有得到它的赞助或认可。Wealthfolio 是 Teymz Inc. 的商标。Plutus 的问题请在这个仓库提 issue，不要去问 Wealthfolio 项目。

## 这里有什么

- `wealthfolio/`：`upstream.toml` 钉住的那个提交的 Wealthfolio 完整源码，没有改动。
- `patches/`：我们对这份源码的改动，补丁文件。`build.sh` 在编译之前应用。
- `upstream.toml`：钉住的上游版本和提交。
- `build.sh`：为 macOS arm64 编出服务端和网页前端，排好程序目录并做冒烟测试。
- `brand.sh`：构建之后运行。替换构建产物 `dist/` 里的网页标题、web app manifest 的名字和 7 张标志、图标图片，删掉 5 张没有用到的上游品牌图片，并在 `dist/splash.css` 末尾补两条样式规则。
- `wf-env.txt`：冒烟测试用来和源码比对的 `WF_` 环境变量名单。
- `shell/`：Plutus 窗口程序（Swift），一个窗口、一个 WebKit 视图，显示本机 `http://127.0.0.1:8080/` 上的服务。作者 Jun Pang，AGPL-3.0，不含上游的代码。
- `NOTICE.md`：随程序分发的说明，版本由 `build.sh` 填入。

## 改了什么

Plutus 由修改过的源码编出。改动就是 `patches/` 里的补丁，编译之前打在钉住的上游提交上：

- 设置里的 About 页显示 Plutus 的名字，原来指向 Wealthfolio 网站、文档、支持邮箱和法律页面的链接改为指向这个仓库和 Plutus 的网站，去掉了「Check for updates」按钮，并写明 Plutus 基于 Wealthfolio。
- 侧边栏和登录页显示的名字是 Plutus。
- 网页前端不再向上游查询更新。
- 个人资料读不出来时显示的那句话里，支持邮箱由 Wealthfolio 的换成 Plutus 的（每个翻译文件各一句）。

构建之后 `brand.sh` 再改构建产物，如上所列。页面里其余的文字仍是 Wealthfolio。不含 Wealthfolio Connect。`NOTICE.md` 列出改过的文件和最后修改日期。

`wealthfolio/` 目录本身是未修改的上游源码，我们的改动只在 `patches/` 里；它的 git 树哈希等于上游那个提交的树哈希，可以用上面英文部分的两条命令核对。

## 构建

需要：Apple 芯片的 Mac、Xcode 命令行工具、`git`、`curl`、`rustup`、约 10 GB 空闲磁盘和网络。

```sh
./build.sh          # 服务端和前端，输出到 target/app
./shell/build.sh    # Plutus.app，输出到 target/Plutus.app（临时签名）
```

`build.sh` 从上游仓库克隆钉住的标签，提交号和 `upstream.toml` 不一致就不编；那个提交和这里的 `wealthfolio/` 是同一份源码。然后应用 `patches/`，有一个补丁对不上就停。它把上游要求的 Rust 和 Node 版本装在自己的构建目录里（默认 `~/.gaia/build/wealthfolio/<版本>/`，可以用 `GAIA_WF_BUILD` 换地方），不往系统里装任何东西。

脚本的注释里提到的 Gaia、RFC 编号和规格文件：Gaia 是分发 Plutus 的安装程序，那些文档不是 Plutus 的一部分，构建和运行都用不到。

## 许可

Wealthfolio 由其作者按 AGPL-3.0 授权。这个仓库里的 Plutus 窗口程序和脚本版权归 Jun Pang 所有（© 2026），按同一许可证提供。不附带任何保证，见许可证第 15、16 条。
