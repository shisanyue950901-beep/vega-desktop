# Vega 远程协助

免费、无广告的远程控制软件，基于开源项目 [RustDesk](https://github.com/rustdesk/rustdesk) 修改。目前支持 Windows（64 位）。

## 下载安装

- 下载：[Vega-Install.exe（0.7.5）](http://60.205.95.98/vega/desktop/0.7.5/Vega-Install.exe)
- 双击即安装，只需确认一次管理员权限。
- 安装包暂未做代码签名，Windows 可能提示「已保护你的电脑」：点「更多信息」→「仍要运行」。
- 装好后会自动检查更新，有新版本时首页会提示，点「查看」即可升级，不用重新下载。

## 怎么用

1. 被控的人打开 Vega，把「本设备 ID」和密码发给你（可点「复制并分享」）。
2. 你在「远程控制别人」里输入对方 ID，点「连接」，再输入密码。
3. 建议在「设置 → 安全」里设一个足够强的固定密码，不要外传。

主要功能：远程控制、剪贴板同步、文件传输、画质切换（流畅 / 均衡 / 原生 4K）、局域网远程开机。

## 更新日志

见 [CHANGELOG-Vega.md](CHANGELOG-Vega.md)。

## 许可与来源

- 本项目是 RustDesk 1.5.3 的分支，按 **AGPL-3.0** 发布，许可原文见 [LICENCE](LICENCE)，来源与修改说明见 [NOTICE-VEGA.md](NOTICE-VEGA.md) 和 [VEGA-CHANGES.md](VEGA-CHANGES.md)。
- 本项目不隶属于 RustDesk 官方，也未获其背书。上游原始说明见 [docs/README-RustDesk.md](docs/README-RustDesk.md)。
- 请勿将本软件用于未经授权的访问或任何违法用途。
