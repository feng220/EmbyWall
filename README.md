# EmbyWall

一个原生 macOS Emby 客户端，用 SwiftUI 写成。打开就是整屏的电影海报墙，而不是文件列表。

无 Electron、无 WebView、无第三方依赖，单个可执行文件约 1 MB 级别，冷启动即出海报。

> **当前状态：浏览可用，播放尚未打通。** 详见下方「已知限制」——这是一个诚实的进度说明，不是免责声明。

## 功能

- **应用内登录**：填服务器地址、用户名、密码，走 `/Users/AuthenticateByName`，凭据存本地 UserDefaults
- **海报墙首页**：最新入库、继续观看两行横向海报流，顶部大幅 backdrop 主视觉轮播
- **搜索**：按片名检索电影与剧集
- **详情页**：剧情简介、评分、年份、时长、演职员，剧集支持季/集切换
- **收藏**：一键标记喜欢，同步回服务器
- **播放进度回传**：播放中每 10 秒上报一次进度，退出时上报停止位置
- **深色全屏窗口**：无标题栏，1340×860，海报和 backdrop 异步加载并带内存缓存

## 环境要求

- macOS 13 或更高
- Swift 5.9+（Xcode 或 Command Line Tools 均可）

## 构建

```bash
git clone https://github.com/feng220/EmbyWall.git
cd EmbyWall
bash Scripts/build-app.sh --install
```

产物在 `build/EmbyWall.app`，`--install` 会同时装到 `/Applications`。应用用 ad-hoc 签名，首次打开若被 Gatekeeper 拦，右键「打开」即可。

只想编译不打包：

```bash
swift build -c release
```

### 关于 SDK 的一个坑

只装 Command Line Tools（没有完整 Xcode）时，用最新 macOS SDK 编译 SwiftUI 会报错，找不到 `SwiftUIMacros` 插件——新版 SDK 把 `@State` 这类属性包装器改成了宏，而 CLT 不自带该插件。

`Scripts/build-app.sh` 会在纯 CLT 环境下自动回退到 26.x SDK 规避此问题。也可以手动指定：

```bash
EMBYWALL_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk bash Scripts/build-app.sh
```

注意 `swift build -Xswiftc -sdk ...` 是无效的，SwiftPM 会覆盖该参数，必须用 `SDKROOT` 环境变量。

## 已知限制

### 播放尚不可用

播放走的是 AVFoundation（`AVPlayer`），在两类 Emby 服务器上会失败：

1. **服务器禁用转码/转封装。** 部分服务器把用户策略里的 `EnableVideoPlaybackTranscoding`、`EnableAudioPlaybackTranscoding`、`EnablePlaybackRemuxing` 全部设为 `false`。此时 HLS 播放列表能拿到（`master.m3u8` 返回 200），但取分片会返回：

   ```
   HTTP 400  User does not have video remuxing permission.
   ```

2. **片源是 MKV。** AVFoundation 不支持 Matroska 封装，也不支持 EAC3 等音轨。即便服务器放行直连、字节能拿到，`AVPlayer` 仍然播不出来。

此外，部分服务器对客户端做白名单校验，未识别的客户端请求直连会被 302 重定向到一个提示视频，而非真实媒体流。

**结论**：要在这个项目里实现通用播放，必须换掉播放内核（libmpv 或 VLCKit），只靠 AVFoundation 做不到。这是下一步的主要工作。

### 其他

- 应用图标尚未制作（`Info.plist` 已指向 `AppIcon`，但 `Resources/` 下没有 `.icns`）
- 字幕与音轨切换、倍速、自动连播尚未实现
- 仅测试过 Emby 4.x 服务端，未适配 Jellyfin

## 目录结构

```
Sources/EmbyWall/
├── main.swift      应用入口、窗口与菜单
├── Emby.swift      数据模型 + Emby API 客户端
├── Store.swift     应用状态、图片缓存、远程图片视图
├── Views.swift     登录页、海报墙、顶栏、主视觉、搜索、详情
└── Player.swift    播放器视图与播放控制浮层
Resources/Info.plist
Scripts/build-app.sh
```

## 路线图

- [ ] 接入 libmpv / VLCKit，支持 MKV、HEVC 10bit HDR、EAC3
- [ ] 播放前走 `/Items/{id}/PlaybackInfo` 拿 `PlaySessionId`，按服务端能力选择直连或转码
- [ ] 字幕与音轨选择
- [ ] 自动连播下一集
- [ ] 应用图标
- [ ] Jellyfin 兼容

## 许可

MIT
