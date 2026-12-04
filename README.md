# RunTeams iOS 公开版

在 RunTeams 桌面端打开「设置 → 设备」，生成配对二维码，再用公开版 App 扫描。若要用手机处理任务选项、审批并暂停或继续任务，在生成二维码前启用「允许手机处理任务」。

App 通过二维码获取配对凭据，并将凭据保存在手机钥匙串。任务内容通过 RunTeams Relay 加密传输。

## 构建

打开 `RunTeamsMobile.xcodeproj`，选择 `RunTeamsMobile` scheme 和 iPhone 模拟器，运行 App。修改 `project.yml` 后，用 XcodeGen 在仓库根目录重新生成工程。

公开版默认使用 `ai.runteams.companion`，在真机上构建时可为 App 和 Live Activity 扩展选择自己的团队和 Bundle ID。扫码配对与任务同步在未启用 APNs 的构建中可用。锁屏远程推送需要启用 APNs 的发行构建以及相应的推送服务。

客户端通用实现归本仓库。Official 工程从独立仓库引用这里的 `Sources`、`Shared` 和 UI 资源。

授权条件见 [LICENSE](LICENSE)。

## 连接联调

在已安装 RunTeams Core 和 RunTeams Relay 的 Python 3.12 环境中启动测试中转和桌面夹具。

```sh
python -m runteams_relay --port 18792 --database /tmp/runteams-ios-qa.sqlite3
python QA/pairing_fixture.py
```

两条命令各自在一个终端运行。然后在 iOS 模拟器运行 `RunTeamsLocalIntegration` scheme 的测试。测试使用临时资料库，通过中转完成配对、同步、回复和审批。使用其他 HTTPS 中转时，向夹具传入 `--relay-url`。退出夹具时会撤销临时配对。
