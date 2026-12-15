# E03 海外平台

2 个海外平台的适配器：Twitch、YouTube。在国内要用户开代理（应用代理走请求，播放代理走媒体，`apps/swipe_world/lib/app/platforms.dart:13-48`）；几个平台的取流是“配方”（会话型输入）而不是地址。

## 范围

- 包括：`packages/live_core/lib/src/sites/{twitch,youtube}/`，它们在 `platforms.dart` 的构造，样本和测试；3.x 关注身份的迁移规则（YouTube 按主播，`platforms.dart:265-277`）。
- 不包括（归哪里）：
  - 弹幕协议 → [D01](../../D-弹幕/D01-平台弹幕协议/README.md)（D01.9 Twitch、D01.20 YouTube）。
  - 会话型输入的打开在 `packages/live_media/lib/src/inputs/recipes.dart` → G 组；录制 → H 组；Twitch 的 Android TLS 和浏览器令牌后备 的原生 HTTP 通道（`apps/swipe_world/lib/platform/native_http.dart:16`）→ Q 组。
  - 平台层新数据接到界面（Twitch Cookie 提示和编码 实际档名 控制连接接手 名字颜色和徽章）→ [E06.2](../E06-平台层升级/E06.2-平台层新数据接到界面/README.md)； 的 Windows 通道 → X01.2。

## 现状：做到哪、怎么工作的

- 用户看得到的（[FEATURES.md](../../inventory/FEATURES.md) 第 14 节）：2 个平台的播放、清晰度、弹幕、搜索、关注都完成，**都没有在 K90 上专门看过**（要代理）；Twitch 的真机验证归 S02.4。

| 平台 | 搜索 | 分区 | 关注身份 | 特有的 |
|---|---|---|---|---|
| Twitch | 直播和未开播 | 完成 | 登录名（不分大小写） | GraphQL 有 Android TLS、浏览器两个后备；按语言筛选（`twitchLanguages`） |
| YouTube | 只搜直播中 | 无（推荐是“直播”频道页） | 频道（23-1） | 3.x 的视频号关注启动时迁移 |

- 内部怎么工作：和 E01、E02 一样分解析、编排两层。取流有三种：普通线路（地址 + 请求头 + 租期）；带中转的 HLS（播放层的 `LoopbackRelay` 加每个路径的 Cookie）；配方 `LivePlayUrlResolution.owned(...)`（：平台层只给参数，播放和录制各自用 `RecipeOpener` 打开，`apps/swipe_world/lib/app/recording.dart:31-36`）。代理：请求按平台走应用代理，媒体走播放代理（3.x 同样分开） 的 WebSocket 按 `proxy` 策略连。
- 完成度（和 3.x 对照）：3.x 的功能都在；UPGRADES 第 8 节在 2026-09-29～10-01 落地；

## 代码地图

| 平台 | 代码（两到三个文件合计行数） | 测试 api / site（`test(` 写法） | 接口样本 | 3.x 行数 | 任务 |
|---|---|---|---|---|---|
| Twitch | `twitch/`（1569） | 56 / 55 | 26 | 1029 | [E03.2](E03.2-Twitch/README.md) |
| YouTube | `youtube/`（2160） | 46 / 56 | 27 | 1020 | [E03.10](E03.10-YouTube/README.md) |

应用：`apps/swipe_world/lib/app/platforms.dart`（构造、代理策略 `:13-48`、`PlatformDeps.twitchFallbacks:121`、 `:126`）；`apps/swipe_world/lib/app/bootstrap.dart:175-179`（Twitch 后备 的原生通道在启动时给）；`packages/live_media/lib/src/inputs/recipes.dart`（配方打开器）。

## 3.x 基线

- `git show v3.2.11:lib/core/site/<平台>/`（合计行数见上表）。3.x 3.2.11 删掉了 （Cloudflare 拦 dart:io），只在 `lib/core/sites.dart` 的已下线列表里留着 。
- 3.x 已经不能构建，除 Twitch（`legacy_expected.py`）外各平台的 `expected.json` 由 `fixtures/<平台>/legacy_expected.dart` 生成。
- 必须保留：清晰度名称和 id、房间身份（YouTube 的身份变化有迁移规则）、3.x 的设置键名（`twitchLanguages`、`youtubeShowAllChat` 等，D-018）。

## 已知问题和限制

| 问题 | 位置 | 影响 | 处理 |
|---|---|---|---|
| 平台层新数据没接到界面：Twitch Cookie 失效提示和编码 恢复后的档名 控制连接接手 名字颜色和徽章 | `platforms.dart:152-158`、`:178`；直播间 | 已批准的升级用户看不到 | [E06.2](../E06-平台层升级/E06.2-平台层新数据接到界面/README.md) |
| Twitch 在电脑上没有 Android TLS 通道 | `platforms.dart:119-126` | Windows 上 不登记；巡检工具在电脑上可能被拒 | X01.2；巡检报告单独标（E07.1） |
| 都没有 K90 真机记录 | FEATURES 第 14 节 | 不知道真机上代理下的表现 | Twitch 在 S02.4；其余没有任务管 |

## 相关决定和规范

- D-001、D-004、D-017、D-018；[specs/UPGRADES.md](../../specs/UPGRADES.md) 第 8 节、统一原则（受限的直播仍是直播）。

## 测试和验证

- 自动测试：`cd packages/live_core && dart test test/sites/<平台>_api_test.dart test/sites/<平台>_site_test.dart`（2 个平台 4 个文件）；配方的打开在 `packages/live_media/test/`。
- 真实接口：各平台 record.md 的“真实环境检查”（2026-09-28～10-01，经代理）；以后由 [E07.1](../E07-平台巡检/E07.1-平台巡检工具/README.md) 的工具带 `--proxy` 定期跑。
- 真机：[S02 的 CHECKLIST.md](../../S-质量和验证/S02-真机验证/CHECKLIST.md) 第 5 节第 6、7 条（播放代理、Twitch 和 S02.4）；其他海外平台没有真机条目。

## 路线

1. [E06.2](../E06-平台层升级/E06.2-平台层新数据接到界面/README.md)：Twitch 的界面余项。
2. [E07.1](../E07-平台巡检/E07.1-平台巡检工具/README.md)：工具做好后经代理巡检 3 个平台，失效的在这里开修复任务（标题写“接 E07.1”）。
3. 维护者决定： 27-7 去 G 组 归档样本的隐私处理。新想法写进 V01 提议，不直接加任务。

<!-- docs:生成开始（下面由 tools/docs/docs.py 根据 docs/tasks.toml 生成，不要手改） -->

## 登记的任务和进度

属于 [E 直播平台](../README.md)。

- 代码：`packages/live_core/lib/src/sites/`
- 进度：`███████████████████░` 95%


| 编号 | 任务 | 类型 | 状态 | 日期 | 提交 | 资料 |
|---|---|---|---|---|---|---|
| E03.2 | Twitch | 平台 | 完成 | 2026-09-28 | a312c7267 | [设计或说明](E03.2-Twitch/README.md)、[记录](E03.2-Twitch/record.md) |
| E03.10 | YouTube | 平台 | 完成 | 2026-09-28 | af6e14961 | [设计或说明](E03.10-YouTube/README.md)、[记录](E03.10-YouTube/record.md) |
| E03.17 | 接 E07.1：Twitch 推荐的 GraphQL 语言参数类型变了 | 平台 | 完成 | 2026-10-08 | — | [设计或说明](E03.17-Twitch推荐语言参数/README.md)、[记录](E03.17-Twitch推荐语言参数/record.md) |
| E03.25 | 海外Kwai公开视频目录 | 平台 | 待真机 | 2026-12-09 | — | [设计或说明](E03.25-海外Kwai公开视频目录/README.md)、[任务书](E03.25-海外Kwai公开视频目录/brief.md)、[记录](E03.25-海外Kwai公开视频目录/record.md)、[真机验证](E03.25-海外Kwai公开视频目录/verify.md)、[合并审查](E03.25-海外Kwai公开视频目录/review.md) |
| E03.26 | Instagram匿名公开视频目录 | 平台 | 待真机 | 2026-12-09 | — | [设计或说明](E03.26-Instagram公开视频/README.md)、[任务书](E03.26-Instagram公开视频/brief.md)、[记录](E03.26-Instagram公开视频/record.md)、[真机验证](E03.26-Instagram公开视频/verify.md)、[合并审查](E03.26-Instagram公开视频/review.md) |
| E03.27 | 抖音分类封面字段兼容 | 平台 | 待真机 | 2026-12-09 | — | [设计或说明](E03.27-抖音分类封面字段兼容/README.md)、[任务书](E03.27-抖音分类封面字段兼容/brief.md)、[记录](E03.27-抖音分类封面字段兼容/record.md)、[真机验证](E03.27-抖音分类封面字段兼容/verify.md)、[合并审查](E03.27-抖音分类封面字段兼容/review.md) |

<!-- docs:生成结束 -->
