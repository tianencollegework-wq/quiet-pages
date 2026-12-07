# iOS 构建与 TestFlight

## 现在的情况

- 当前开发机是 Windows，没有 Mac，也没有 Apple Developer 账号。
- iOS 工程、Bundle ID、品牌图标、通知权限和本地系统通知代码已经在 `ios/` 里。
- 现在可以用 GitHub 的 macOS runner 做**无签名构建**，用来验证 iOS 是否能编译；这不是可安装的 IPA。
- 圣诞节购买开发者账号后，在 GitHub 填好 secrets，就可以用预置的 TestFlight 流程签名并上传；这条流程尚未在真实账号上实跑。
- 当前没有远程推送（APNs/FCM）；新内容通知只在 App 在线时由本地系统通知弹出。

## 第一次：把 App 放到 GitHub

把 **`qingjiaowei` 目录本身**作为 GitHub 仓库根目录上传（不要只上传 `lib/`，也不要把 `build/` 或 `.dart_tool/` 传上去）。然后：

1. 打开仓库的 **Actions** 页面，允许 Actions 运行。
2. 手动运行 **iOS build (unsigned)**。
3. 它会执行 `flutter analyze`、`flutter test`、`flutter build ios --release --no-codesign`，并上传一个 `Runner-unsigned.zip`。

这一步不需要 Apple 账号，也不需要 Mac。它只能说明 iOS 能编译，不能装到 iPhone 上。

## 圣诞节后：准备 Apple 侧

购买 Apple Developer Program 后：

1. 在 Apple Developer → Certificates, Identifiers & Profiles 创建 App ID：`cc.gracelink.qingjiaowei`。
2. 在 App Store Connect 创建同名 App 记录。
3. 在 App Store Connect → Users and Access → Integrations → App Store Connect API 创建 API Key。
   - 角色选 **Admin**，这样 Xcode 自动签名才能创建分发证书和描述文件。
   - `.p8` 只能下载一次，先保存好。
4. 记下 **Team ID**、**Key ID**、**Issuer ID**。

## 填 GitHub Secrets

在仓库 **Settings → Secrets and variables → Actions** 添加：

| Secret | 内容 |
| --- | --- |
| `APPLE_TEAM_ID` | Apple Developer Team ID |
| `ASC_KEY_ID` | App Store Connect API Key ID |
| `ASC_ISSUER_ID` | App Store Connect Issuer ID |
| `ASC_KEY_P8_BASE64` | `AuthKey_XXXX.p8` 文件的 base64 内容 |

生成 base64 时不要把结果发到聊天里，直接填进 GitHub Secrets：

```bash
base64 -w 0 AuthKey_XXXXXXXXXX.p8
```

macOS 上如果没有 `-w`，用：

```bash
base64 AuthKey_XXXXXXXXXX.p8 | tr -d '\n'
```

## 打包上传

> 这条 TestFlight 流程目前是预置的，还没有用真实 Apple 账号运行过。第一次跑的时候重点看 archive 签名步骤；如果报没有签名证书，按下面 fallback 补证书/描述文件。

在 Actions 里手动运行 **iOS TestFlight**。它会：

1. 用 `flutter build ios --no-codesign` 生成 Flutter 产物。
2. 用 Xcode 自动签名和 App Store Connect API Key archive。
3. 用 `ios/ExportOptions.plist` 导出 App Store IPA。
4. 把 IPA 作为 Actions artifact 保留。
5. 用 `xcrun altool` 上传 App Store Connect / TestFlight。

每个 workflow run 会自动生成不同的 build number，不需要每次手改 `pubspec.yaml`。版本号仍然来自 `pubspec.yaml` 的 `version:`。

## 如果自动签名失败

优先检查：

- App ID 是否已创建，Bundle ID 是否完全一致；
- API Key 是否是 Admin 角色；
- `APPLE_TEAM_ID` 是否填对；
- App Store Connect 是否已经有这个 App 记录。

如果 Apple 侧仍不允许自动创建证书，再改为在 Apple Developer 生成 Apple Distribution 证书和 App Store 描述文件，把它们也放进 GitHub Secrets；这属于账号到手后的后续配置，不是现在没有 Mac 能验证的部分。

## 不要提交

- `AuthKey_*.p8`
- `.p12`、`.mobileprovision`
- `build/`
- `ios/Flutter/ephemeral/`
- 任何 App Store Connect 私钥

## 目前还不需要

这次只做本地系统通知，不需要 APNs、Push Notifications capability 或 `aps-environment`。等以后要做 App 关闭也能收到内容通知时，再单独加远程推送。

## 提交前必须人工确认（2026-12）

- **Xcode 26 / iOS 26 SDK**：Apple 从 2026-04-28 起要求上传必须用 Xcode 26+ 和 iOS 26 SDK。两个 workflow 已改为 `macos-26`，并加了 `xcodebuild -version` 步骤；第一次跑先看这一行是不是 26。
- **年龄分级**：App 里有 AI 助手，App Store Connect 的分级问卷要如实回答 AI 相关项，不能按普通读经 App 给 4+。
- **隐私标签**：至少列 Name、Phone Number、Other User Contact Info、User Content、Device ID、Product Interaction、**Precise Location、Photos or Videos**；捉迷藏会把实时位置和任务照片传到游戏服务器，报名联系方式会保存，且小青会把问题发给第三方 AI（Z.ai GLM / DeepSeek）。`PrivacyInfo.xcprivacy` 已同步声明精确位置和照片。
- **相机 / 定位用途**：相机用于扫小组码、扫签到码、捉迷藏任务拍照；定位只在主动加入捉迷藏后读取，并显示给同房间成员；中英文 `InfoPlist.strings` 已同步。
- **iOS 17 日历**：`Info.plist` 已加 `NSCalendarsFullAccessUsageDescription` 和 `NSCalendarsWriteOnlyAccessUsageDescription`，否则点「添加到日历」可能闪退。
- **审核员要能进 App**：App 只接受邀请，必须准备一个演示小组邀请。见下面的备注模板。
- **iPad**：`TARGETED_DEVICE_FAMILY = "1,2"`，是通用 App，需要 iPad 截图并确认布局。
- **上传方式**：workflow 里仍是 `altool`，没有在真实账号跑过；如果 Xcode 26 下报错，改用 Transporter 或 Xcode Organizer 上传。

## App Review 备注模板

把下面几段填好粘到 App Store Connect → App Review Information → Notes：

```
This app serves one private group. Joining requires an invite from the group admin.

Demo invite (paste it into “Paste invite”):
<在这里放一段可用的演示邀请文本>

Steps:
1. On the first screen, tick the agreement checkbox.
2. Tap “Paste invite”, paste the text above, tap “Connect”.
3. If the camera is inconvenient, the same invite can be scanned as a QR code; pasting is the fallback.

Xiaoqing (AI assistant):
- It only answers questions about the group’s public information.
- Before the first third-party AI request, the app shows a consent sheet listing what is sent and to whom; consent can be withdrawn in Settings.
- Every AI answer has a “Report” action. Reports are stored server-side and reviewed within 24 hours; contact: contact@gracelink.cc.
- Suicide/self-harm messages get a fixed safety reply and are not sent to the model.
- The app does not store chat history.

Check-in / tickets:
- Attendees show a QR ticket; staff can also check people in by name. Camera and photo library are used for scanning the group invite and check-in codes.

City Hide & Seek:
- The player opens it from the classroom page and chooses a role. A notice states that others in the same room can see their live location on the map, and that sharing stops when they leave.
- Location is read only while the player is in the room (foreground). Task photos are uploaded to the game server and deleted when the host ends the round.
- The host console is a separate web page used by the group organizer; this app only joins an open room.

Calendar:
- “Add to calendar” opens the system event editor (EKEventEditViewController). Nothing is saved unless the reviewer taps Save in that editor.

Other:
- Background audio is for sermon playback (UIBackgroundModes=audio).
- There is no account system. “Sign out and clear data” removes data on the phone; server-side deletion can be requested at contact@gracelink.cc.
- The app supports iPhone and iPad.
```
