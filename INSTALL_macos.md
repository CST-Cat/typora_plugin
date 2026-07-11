# Typora Plugin macOS 安装说明

这个 macOS 移植方案会尽量减少对 `Typora.app` 的修改。安装脚本只会向
Typora 的页面注入一条 loader 脚本，插件文件都会放在当前用户的
`Application Support` 目录下。

## 环境要求

- macOS 版 Typora，且页面入口位于 `Contents/Resources/TypeMark/index.html`
- Node.js >= 22
- 构建 bundle 前，需要先在 `develop/` 目录安装 npm 依赖

## 安装

从当前项目的真实源码根目录执行：

```bash
cd /path/to/typora_plugin
cd develop
npm install
npm run build:macos
cd ..
./install_macos.sh
```

如果 Typora 不在默认位置，可以手动指定路径：

```bash
cd /path/to/typora_plugin
./install_macos.sh --app /Applications/Typora.app
./install_macos.sh --root /Applications/Typora.app/Contents/Resources/TypeMark
```

如果已经安装过依赖，并且 `plugin/macos/entry.bundle.js` 已经存在，可以直接运行：

```bash
cd /path/to/typora_plugin
./install_macos.sh
```

如果 bundle 不存在，`install_macos.sh` 会尝试自动执行 `develop` 里的
`npm run build:macos`。因此第一次安装前仍建议先手动跑完上面的 `npm install`。
如果使用 Release 中的 `typora-plugin-macos@vX.Y.Z.zip`，归档已经包含构建好的 bundle，解压后可直接运行安装脚本。

安装脚本会执行以下操作：

1. 如果缺少 `plugin/macos/entry.bundle.js`，自动构建 macOS bundle。
2. 将已有用户设置迁移到 `~/.config/typora_plugin/`，重装时保护自定义插件、用户样式和 `user_space`。
3. 将 `plugin/` 复制到：
   `~/Library/Application Support/abnerworks.Typora/plugins/typora_plugin/plugin`
4. 创建 helper 的 LaunchAgent：
   `~/Library/LaunchAgents/io.github.obgnail.typora-plugin-helper.plist`
5. 写入私有 helper 连接文件：
   `~/Library/Application Support/abnerworks.Typora/plugins/typora_plugin/plugin/macos/helper/connection.json`
6. 启动 helper，并等待带 token 的健康检查通过。
7. 向 Typora 的 TypeMark 页面原子地注入一条 loader 脚本；重复安装不会产生重复 marker。

## 卸载

```bash
cd /path/to/typora_plugin
./uninstall_macos.sh
```

卸载脚本会移除 LaunchAgent、Typora 页面中的 loader 注入，以及复制到用户目录的
插件文件。默认会保留 `~/.config/typora_plugin` 下的用户配置。

## Typora 更新后

Typora 更新可能会覆盖 `TypeMark/index.html`。如果更新后插件不再加载，重新运行：

```bash
cd /path/to/typora_plugin
./install_macos.sh
```

脚本会重新补上那一条 loader 注入。`~/.config/typora_plugin/` 中的设置，以及安装目录中的自定义插件、
用户样式和 `user_space` 不会在重装时被删除。

## Helper 日志

```bash
cat ~/.config/typora_plugin/helper-stdout.log
cat ~/.config/typora_plugin/helper-stderr.log
launchctl list | grep typora-plugin
```

## 在 Typora 中调试

开启 Typora 的 WebKit 开发者工具，然后检查编辑器页面。正常加载后，页面里应该能看到：

```js
window.__TP_MACOS__
```

helper 只监听 `127.0.0.1`，端口随机，并且所有 RPC 请求都必须携带 Bearer token。
token 会写入上面的私有连接文件。
