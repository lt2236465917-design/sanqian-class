# 三千上课当前 App

- 本仓库是 App 开发、打包和备案信息来源。以当前仓库根目录为准。2026-10-14 确认的历史路径为 `/Users/zhuanzmima0000/Desktop/NJU-Class-Shedule-Flutter-visual`。
- Android applicationId 与上架用的 iOS Bundle ID 为 `love.sanqian.schedule`。真机签名前核对 `ios/Flutter/PersonalDevice.xcconfig`、可选的 `PersonalDevice.local.xcconfig` 和生效的签名、entitlements。2026-10-16 的免费 Personal Team 方案供李滔安装，使用 `love.sanqian.dev`，不带 App Group。禁止将 `love.sanqian.schedule` 或 `group.love.sanqian.schedule` 交给免费团队或旧团队 ZPAU8L65J4。付费团队通过后，真机 ID 和 entitlements 再改回上架配置。旧的 `local.sanqian.schedule` 留在李新宇的 Apple 团队。
- Android release 签名从本地 `android/key.properties` 读取。备案公钥和证书指纹应从实际交付的 release APK 提取并与签名配置核对，不从旧副本或 debug 包提取。
- 已核对的 iOS 归档使用开发描述文件；正式分发证书及 App Store Connect 标识尚未核验，不能将开发签名视为正式上架签名。
- 本机此副本的 Git 公共目录在仓库内的 `.git`。迁移或清理前用 `git rev-parse --absolute-git-dir --git-common-dir` 复核当前副本。历史 linked worktree 的公共目录为 `/Users/zhuanzmima0000/Desktop/课表/NJU-Class-Shedule-Flutter/.git`，原迁移及依赖未核验前继续保留旧目录。
