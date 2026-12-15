# E02 其他国内平台

猫耳 FM 的适配器。不需要代理；这里按平台能做到的给全。

## 范围

- 包括：`packages/live_core/lib/src/sites/{missevan}/` 的全部代码（推荐、分类和分区、搜索、详情、清晰度和线路、链接），它们在 `apps/swipe_world/lib/app/platforms.dart` 的构造（ `:151:160:161`、猫耳 `:164:165:166:167:169:180:181:182:183:184`），样本 `fixtures/<平台>/` 和测试。
- 不包括（归哪里）：
  - 弹幕协议 → [D01](../../D-弹幕/D01-平台弹幕协议/README.md)： 、猫耳 D01.13 。没有弹幕（ 匿名加入不回应、C-22 未排；匿名拿不到连接地址；评论要签名；匿名没有实时评论通道），应用不登记（`platforms.dart:190-195`），直播间照 3.x 提示一次“未接入”。
  - 模型和框架 → [E05](../E05-平台框架和模型/README.md)；链接公共部分 → [E04](../E04-链接解析和分享口令/README.md)；巡检 → [E07](../E07-平台巡检/README.md)。

## 现状：做到哪、怎么工作的

- 用户看得到的（[FEATURES.md](../../inventory/FEATURES.md) 第 14 节）：

| 平台 | 播放 | 弹幕 | 搜索（`search_capability.dart`） | 分区 | 关注 | 特有的 |
|---|---|---|---|---|---|---|
| 猫耳 FM | 完成 | 新增 | 直播和未开播 | 完成 | 完成 | 音频直播；默认灰猫图当作没有封面 |

- 内部怎么工作：和 E01 一样分 `*_api.dart`（纯解析）和 `*_site.dart`（请求编排、会话、链接）两层；几个平台用“看到过的卡片”补详情回答里没有的名字、封面，占位名字（“JD Live”“Baidu Live”）一律留空（UPGRADES X-2）。
- 完成度（和 3.x 对照）：3.x 的功能都在，行为以 3.x 冻结输出为准（猫耳 FM 的 `expected.json` 由各平台目录的 `legacy_expected.dart` 生成，见 `fixtures/README.md`“自己补的期望值”）；UPGRADES 第 6、9、10、13～16、18、28～32 节的条目在 2026-09-29 落地；弹幕：3.x 只有 有，D01 给 猫耳 新增了 8 个。

## 代码地图

| 平台 | 代码（`packages/live_core/lib/src/sites/`，两个文件合计行数） | 测试 `*_api_test.dart` / `*_site_test.dart`（`test(` 写法） | 接口样本 `fixtures/<平台>/S*` | 任务 |
|---|---|---|---|---|
| 猫耳 FM | `missevan/`（927） | 38 / 27 | 14 | [E02.4](E02.4-猫耳FM/README.md) |

应用里和这些平台有关的：`apps/swipe_world/lib/features/search/search_capability.dart:75-141`（每个平台的搜索能力和说明键）、`apps/swipe_world/lib/shared/rooms/play_quality.dart:7`（按名字选默认画质）、`apps/swipe_world/lib/shared/rooms/room_feed.dart:475-487`（列表翻页和去重）。

## 3.x 基线

- `git show v3.2.11:lib/core/site/<平台>/`（合计行数）：（792）、（542）、（793）、`missevan/`（534）、（518）、（913）、（642）、（631）、（727）、（913）、（995）、（910）、（730）。3.x 已经不能构建，期望值由各平台的 `fixtures/<平台>/legacy_expected.dart` 把 3.x 解析代码搬出来生成。
- 3.x 里除 外都是 `EmptyDanmaku`； 的 stream-manager 请求一直是坏的，用户实际看的是移动 HLS。
- 必须保留：清晰度名称和 id、房间身份、分区 id、3.x 的设置键名（D-018）。

## 已知问题和限制

| 问题 | 位置 | 影响 | 处理 |
|---|---|---|---|
| 平台层给的中文（公告、画质名、分区名）在英文界面仍是中文（29-6、30-10 等） | 各 `*_api.dart` | 英文界面混中文 | [Z05.2](../../Z-工程文档和维护/Z05-多语言/Z05.2-英文界面里平台给的中文/README.md) |

## 相关决定和规范

- D-001、D-017、D-018；[specs/UPGRADES.md](../../specs/UPGRADES.md) 第 6、9、10、13～16、18、28～32 节和 X-2（占位值）、A-6（未开播显示）。

## 测试和验证

- 自动测试：`cd packages/live_core && dart test test/sites/<平台>_api_test.dart test/sites/<平台>_site_test.dart`（2 个文件）；样本逐键对照 3.x 冻结输出。
- 真实接口：各平台 record.md 的“真实环境检查”（2026-09-28～10-01）；以后由 [E07.1](../E07-平台巡检/E07.1-平台巡检工具/README.md) 的工具定期跑。
- 真机：只有 的播放在 K90 上看过（2026-10-01）；[S02 的 CHECKLIST.md](../../S-质量和验证/S02-真机验证/CHECKLIST.md) 第 1 节第 1 条把 列进“各进一个直播间”，其余 11 个平台没有真机条目。

## 路线

1. ： FLV 优先（第二档，小）。
2. [E07.1](../E07-平台巡检/E07.1-平台巡检工具/README.md)：工具做好后猫耳 FM 一起巡检，失效的在这里开修复任务（标题写“接 E07.1”）。
3. 上面“已知问题”里的几条 2026-10-07 已登记：默认 HEVC → ；列表到底 搜索说明 → ；占位值 → J06.2（表在 ）。新想法写进 V01 提议，不直接加任务。

<!-- docs:生成开始（下面由 tools/docs/docs.py 根据 docs/tasks.toml 生成，不要手改） -->

## 登记的任务和进度

属于 [E 直播平台](../README.md)。

- 代码：`packages/live_core/lib/src/sites/`
- 进度：`████████████████████` 100%


| 编号 | 任务 | 类型 | 状态 | 日期 | 提交 | 资料 |
|---|---|---|---|---|---|---|
| E02.4 | 猫耳 FM | 平台 | 完成 | 2026-09-28 | 8674cb62f | [设计或说明](E02.4-猫耳FM/README.md)、[记录](E02.4-猫耳FM/record.md) |

<!-- docs:生成结束 -->
