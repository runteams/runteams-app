# RunTeams iOS 公开版

公开版可直接连接 RunTeams 桌面端。桌面端和手机都在同一个 IPv4 局域网时，在桌面端打开「设置 → 移动设备」，选择「连接手机」，在 App 中扫描。若要用手机回复、审批和终止任务，在生成二维码前启用「允许手机处理任务」。

App 通过二维码验证电脑的证书。配对凭据保存在手机钥匙串，任务内容使用与 RunTeams Relay 相同的加密格式。需要从外网连接时，在桌面端选择「在外网连接」，首次保存自建 RunTeams Relay 的 HTTPS 地址。手机扫码即可连接。

## 构建

打开 `RunTeamsMobile.xcodeproj`，选择 `RunTeamsMobile` scheme 和 iPhone 模拟器，运行 App。修改 `project.yml` 后，用 XcodeGen 在仓库根目录重新生成工程。

公开版默认使用 `ai.runteams.companion`，在真机上构建时可为 App 和 Live Activity 扩展选择自己的团队和 Bundle ID。局域网连接在未启用 APNs 的构建中可用。锁屏远程推送需要启用 APNs 的发行构建以及相应的推送服务。

客户端通用实现归本仓库。Official 工程从独立仓库引用这里的 `Sources`、`Shared` 和 UI 资源。

授权条件见 [LICENSE](LICENSE)。

## 连接联调

在已安装本次桌面 Core 构建的 Python 3.12 环境运行 `python QA/lan_fixture.py`，再在 iOS 模拟器运行 `RunTeamsLocalIntegration` scheme 的测试。测试使用临时资料库，通过桌面应用的局域网 TLS 监听完成配对、同步、回复和审批。

在公网中转上复测同一条链路时，给测试服务传入 `--relay-url https://你的中转域名`。测试结束后，服务会撤销临时配对。
