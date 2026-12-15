# A13 多画面界面

多画面页（多个直播同时看，选中格的控制、选台、沉浸和全屏）。

## 范围

- 包括：
  - 多画面（A13.2）：`features/multiview/` 的界面——四种布局（单个、左右两格、2×2、1+3）、格子的编号和状态、选中格的控制（清晰度、线路、暂停、刷新、换台、进入直播间、关闭、房间音量）、选台、工具条（布局、弹幕、弹幕设置、全部静音、小格省流）、恢复上次的提示、沉浸和全屏、1+3 大格控制条、格子面板、弹幕设置面板、返回和 Esc 链。
- 不包括（归哪里）：
  - 多画面的播放会话、格数、声音来源、省流、弹幕连接（`logic/multiview_controller.dart` 的行为）→ [N01 多画面](../../N-多画面和投屏/N01-多画面/README.md)；多画面飞行弹幕的帧率 → N01.2。直播间的清晰度、线路小菜单（`StreamMenuButton`）、面板外壳（`RoomSidePanel`）、弹幕设置内容（`DanmakuSettingsContent`）是 A07.6、A08 的组件，A13.2 把它们挪到共用位置后直接用。
  - 多画面开关 `enableMultiView` → [A11](../A11-设置界面/README.md)；首页的多画面入口按钮 → A06。
  - SwipeWorld_TV 没有多画面，电视不做。

## 现状：做到哪、怎么工作的

- 用户看得到的（A13.2 登记为完成，2026-10-01 合并；**没有 K90 结果**，见“已知问题”）：
  - **多画面**（首页的“多画面”按钮，设置 `enableMultiView` 打开时才有，`features/home/menu_button.dart:103`、`:118`）：三种排法按页面宽高定（`_arrangementOf` `multiview_page.dart:437-442`）：
    - 竖屏：工具条一行（布局只写文字），格子按 16:9 在上（最多占页面一半，1+3 大格在上、三小格一排），下面是选中格的控制和选台（`_portraitBody` `:547`）。
    - 横屏手机（高 <480 且横向）：工具条并进顶栏，右栏宽 = 页面宽 − 画面区宽（256～360，`:575-604`），平时放控制，点空格或“换台”换成选台（选完一个目标跳到下一个空格），右栏能收起（`_FoldHandle` `:908`）。
    - 宽屏（宽 ≥840）：布局带图标，右栏 360 同时放控制和选台（`_wideBody` `:606`）。
    - 格子（`MultiviewCellView` `widgets/cell_view.dart:15`）：编号、声音来源 2 像素描边和角标、选台目标虚线框（`_DashedFrame` `:445`）、省流标（`:117-123`）、暂停压暗写“已暂停”、空格 / 解析中 / 未开播 / 出错都是黑底白字（`_Placeholder` `:246`，出错原因 `cellFailureText` `:358`）；电脑 1+3 末尾“添加画面”槽（`AddCellSlot` `:473`）。点格子 = 选中并成为声音来源（附录 A 第 13 条）；1+3 点小格晋升大格；普通模式长按 / 右键 = 选中（不换声音），沉浸和全屏下打开格子面板（`_onCellTap` `multiview_page.dart:270`、`_onCellLongPress` `:309`）。
    - 选中格的控制（`MultiviewCellControls` `widgets/cell_controls.dart:46`）：房间行和“原画 ⌄”“线路1 ⌄”两个小菜单按钮（`_StreamButtons` `:248`）、五个按钮（暂停、刷新、换台、进入直播间、关闭这一格，圆 40、点击区 48，`_Buttons` `:307`）、房间音量（窄于 384 时换到下一行，`_VolumeRow` `:386`，松手保存到 `roomVolumes`）。
    - 选台（`MultiviewRoomPicker` `widgets/room_picker.dart:128`）：关注 / 历史记录、搜索、开播的在前，已在格子里的标“第 N 格”排最后、点了选中那一格（`pickerRooms` `:40`）；格子都满时标题写“第 N 格换台”。
    - 工具条（`widgets/toolbar.dart`）：布局分段（`LayoutSegments` `:10`）、弹幕开关、弹幕设置、全部静音、小格省流（只在 1+3）（`ToolbarToggles` `:75`，圆 38、点击区 48）。弹幕设置是 A07.6 的面板（竖屏画面下方、横屏和宽屏右侧 360，`_danmakuPanel` `multiview_page.dart:716`），标题旁写“只在声音来源这一格显示 · 改动立即生效”。上次看过的格子在格子上方提示“上次看了 N 个直播间，要恢复吗？”（`_restoreBar` `:739`）。
    - 沉浸和全屏（`_bare` `:779`）：只有格子；退出按钮同一位置和样子（左上角安全区内 12、48 圆形，`_ExitButton` `:939`），16:9 屏幕没有黑边时被盖住的格子把编号和名字右移（`nameInset`）；1+3 大格控制条只在这两种模式出现（`FocusControlBar` `widgets/focus_bar.dart:15`：暂停、刷新、弹幕、弹幕设置、原画 ⌄、线路1 ⌄、音量、全屏，放不下横向滑动）；长按格子的面板横屏在右侧、竖屏在下方（`_overlayPanel` `:814`）。返回和 Esc：先关面板，再退沉浸 / 全屏，最后停掉所有格子再退出（`PopScope` `:445`、`_onBack` `:417`、Esc `:380`）。
- 内部怎么工作：
  - 多画面：`MultiviewController`（`logic/multiview_controller.dart:146`）管格子（`MultiviewCell` `:78`、阶段 `CellStage` `:48`）、布局（`MultiviewLayout` `:19`、`setLayout` `:407`、`promote` `:436`）、声音来源和房间音量（`_roomVolume` `:766`）；格数 `maxCells`（手机 4，`:155-162`；电脑按处理器数，`multiviewMaxCells` `logic/multiview_geometry.dart:10`）；格子位置 `WallGeometry`（`:43`，16:9，1+3 在“小格在下”和“小格在右”里取大格更大的一种）；每格只挂一次画面（`GlobalKey`，`widgets/wall.dart:16`）；看不见的格（1+3 滚出视野、应用隐藏）`setOffscreen`（`:623`）关视频解码只留声音；上次的画面存在 `multiview.session`（`logic/multiview_session.dart:10`）。
- 完成度（和 3.x 对照）：
  - 一致的：多画面的入口、四种布局（默认 2×2）、点格子换声音、1+3 晋升、长按 / 右键、点空格选台、选台内容、沉浸和全屏（手机全屏自动横屏）、返回和 Esc 先退模式、弹幕只在声音来源格、格数上限、小格省流、房间音量记住。
  - 确认过的改动：A13.2 c1～c15（W1～W4 按建议 A），按 D-003。
  - 还缺：没有 K90 结果；多画面飞行弹幕不跟弹幕帧率设置（N01.2）。

## 代码地图


多画面（`apps/swipe_world/lib/features/multiview/`）：

| 文件 | 职责 | 设计 |
|---|---|---|
| `multiview_page.dart`（962） | `MultiviewPage`（`:41`）；显示模式（`:58`）、排法（`:62`）、浮层（`:76`）、右栏宽 360 / 最小 256（`:92`、`:96`）；选台和选中（`_pick` `:217`、`_select` `:241`、`_openPicker` `:257`、`_onCellTap` `:270`、`_onCellLongPress` `:309`）、进入直播间（`:327`）、看不见的格（`:343`、`:352`）、Esc（`:380`）、模式切换（`:385`）、返回链（`:417`、`:424`）、排法判断（`:437`）、三种排法（`:547`、`:575`、`:606`）、弹幕设置面板（`:716`）、恢复提示（`:739`）、沉浸和全屏（`:779`、`:814`）、弹幕层（`:873-878`）；收起把手 `_FoldHandle`（`:908`）、退出按钮 `_ExitButton`（`:939`） | A13.2 c1～c3、c5、c11～c13、c15 |
| `logic/multiview_controller.dart`（952） | `MultiviewLayout`（`:19`）、`CellStage`（`:48`）、`MultiviewCell`（`:78`）、`MultiviewController`（`:146`：格数 `:155-162`、`setLayout` `:407`、`promote` `:436`、`setOffscreen` `:623`、房间音量 `:766`） | N01.1（逻辑）；A13.2 加了 `setOffscreen` |
| `logic/multiview_geometry.dart`（160）、`multiview_session.dart`（45） | 格数 `multiviewMaxCells`（`:10`）、1+3 可见范围 `visibleRailRange`（`:21`）、`cellAspect` 16:9（`:37`）、格子位置 `WallGeometry`（`:43`）；上次的画面 `multiview.session` 的读写（`:10-31`） | A13.2 c2、c3；N01.1 |
| `widgets/wall.dart`（191）、`cell_view.dart`（514） | 画面区 `MultiviewWall`（`:16`，每格一个 `GlobalKey`）；一格 `MultiviewCellView`（`:15`：角标 `_CornerMarks` `:175`、占位和各状态 `_Placeholder` `:246`、重试 `:334`、`cellFailureText` `:358`、播放层 `:364`、虚线框 `:445`、`AddCellSlot` `:473`） | A13.2 c6～c8 |
| `widgets/cell_controls.dart`（451） | 选中格的控制 `MultiviewCellControls`（`:46`）：按钮 40、点击区 48（`:16-24`）、房间行 `_RoomRow`（`:180`）、清晰度和线路 `_StreamButtons`（`:248`）、五个按钮 `_Buttons`（`:307`）、音量 `_VolumeRow`（`:386`） | A13.2 c4 |
| `widgets/toolbar.dart`（183）、`focus_bar.dart`（159） | 布局分段 `LayoutSegments`（`:10`）、开关 `ToolbarToggles`（`:75`）、`ToolbarToggle`（`:146`，圆 38 `:136`、点击区 48）；1+3 大格控制条 `FocusControlBar`（`:15`） | A13.2 c10、c14 |
| `widgets/room_picker.dart`（363） | `PickerSource`（`:11`）、排序 `compareMultiviewRooms`（`:21`）、`pickerRooms`（`:40`，“第 N 格”排最后）、标题 `PickerHeader`（`:70`）、`MultiviewRoomPicker`（`:128`）、一行 `_RoomTile`（`:256`）、开播状态 `_LiveStatus`（`:336`） | A13.2 c9 |

共用（A13.2 从直播间挪出来的）：`apps/swipe_world/lib/shared/panels/side_panel.dart`（209：`roomSidePanelWidth` 360 `:13`、`RoomSidePanel` `:24`、`PanelLink` `:180`）、`shared/danmaku/danmaku_settings_content.dart`（`DanmakuSettingsContent`，直播间、多画面、设置的弹幕页共用）、`packages/live_ui/lib/src/widgets/stream_menu_button.dart`（清晰度、线路小菜单按钮）、`packages/live_ui/lib/src/theme/live_colors.dart`（`OnVideoColors` `:9` 的 `accent`、`error`；`LiveSemanticColors` `:160` 的暖色容器 `:213-219`）。

测试：

| 测试文件 | 覆盖什么 |
|---|---|
| `apps/swipe_world/test/features/multiview/multiview_page_test.dart`（7） | 竖屏（工具条、16:9 格子、编号、选台和声音、控制、“第 N 格”、清晰度小菜单、已暂停、关闭这一格、弹幕设置面板、沉浸退出）；暂停时的弹幕（A07.10）；点击区 48（A07.9 收尾）；竖屏 1+3；横屏手机；宽屏和全屏大格控制条；格子状态（深色主题） |
| `apps/swipe_world/test/features/multiview/multiview_geometry_test.dart`（4）、`multiview_controller_test.dart`（6） | 格数按设备、可见范围、格子位置 16:9；选台和声音、未开播和失败、布局、弹幕跟着选中格、保存和恢复、看不见的格只有声音（N01.1、A13.2） |
| `apps/swipe_world/test/features/multiview/multiview_support.dart` | 假会话和假房间（测试共用），不是测试用例 |

## 3.x 基线

文件都在 `git show v3.2.11:lib/` 下：

- 多画面：`modules/multiview/multiview_page.dart`（1390 行：显示模式 `:22-27`、`:353-419`，返回和 Esc `:131-169`，顶栏 `:360-375`，工具条 `:436-556`，格子 `:576-698`、`:933-1220`，1+3 控制条 `:700-790`，各底部面板 `:249-339`、`:793-883`，沉浸恢复按钮 `:1360-1390`）、`multiview_controller.dart`（1424 行，默认 2×2 `:291`，手机 4 格、电脑 9 格 `:73`、`:84`）、`widgets/multiview_room_picker.dart`、`widgets/multiview_fullscreen_surface.dart`（全屏退出按钮 `:30-56`）、`widgets/focus_rail_visibility.dart`；入口 `common/widgets/common_appbar_actions.dart:56-66`、`tablet_view.dart:109-118`。
- 必须保留（[specs/UI.md](../../specs/UI.md) 附录 A）：第 13 条（点格子切换声音焦点；一大多小中点小格晋升；长按或右键打开格子操作——现在普通模式是选中、沉浸和全屏是格子面板；点空格选直播间）；第 7 条（返回和 Esc 先关面板、先退沉浸和全屏）。

## 已知问题和限制

| 问题 | 位置 | 影响 | 处理 |
|---|---|---|---|
| A13.2 登记为“完成”，记录里没有 K90 结果（S02.3 写明“多画面”没测） | 任务 `record.md`；[S02.3 记录](../../S-质量和验证/S02-真机验证/S02.3-K90验证主流程/record.md) | 不符合 PROCESS 3.2；4 路同时解码的流畅度只在测试里模拟 | 写进本单元报告；真机在 [S02.6](../../S-质量和验证/S02-真机验证/S02.6-K90补验/README.md)（CHECKLIST 第 1 节第 16 条，F-MV-06）；建议改回“待真机”或 S02.6 后补记 |
| 多画面的飞行弹幕不跟弹幕帧率设置（`DanmakuOverlay` 没传 `fps`，3.x 跟 `danmakuFps`、`danmakuAutoFps`） | `multiview_page.dart:873-878`；3.x `modules/multiview/multiview_page.dart:1306` | 多画面弹幕每个刷新周期都画，费电 | [N01.2](../../N-多画面和投屏/N01-多画面/N01.2-多画面弹幕跟随帧率设置/README.md)（未开始，V03.3 新开） |
| “小格自动降画质”按 3.x 的“小格省流”（手动开关）做，没有按格子尺寸自动选低清晰度 | `logic/multiview_controller.dart`；A13.2 记录“需要决定的事”第 1 条 | 不开省流时小格仍拉高清晰度 | 没有登记任务；要做时走 V01 提议（D-026） |
| 电脑 1+3 超过 4 格时右栏和小格一列是否太挤，只在 1280×800 测过（取“小格在下”） | `logic/multiview_geometry.dart:95-99` | 1920 宽以上没有看过 | A13.2“拿不准的地方”第 5 条；X01（Windows）验证时看 |
| 代码注释、测试名还用旧编号（`U.2f`、`U.8`、`M13`、`B02` 等），本子分类的代码和测试约 18 处 | 例如 `multiview_page.dart:79`、`:91`、`widgets/focus_bar.dart:13`、`test/features/multiview/multiview_page_test.dart:296` | 按注释找文档要先查 [MAPPING.md](../../MAPPING.md) | Z 组一次性替换 |

## 相关决定和规范

- D-003：A13.2 W1～W4 按建议 A。
- D-011：标题位置照 3.x 实际运行的样子，多画面靠左。
- D-018：`enableMultiView`、`roomVolumes`、`multiview.session` 等键不变。
- D-020：格子面板、弹幕设置面板往上甩不关闭（`RoomSidePanel`）。
- D-026：多画面的新需求（自动降清晰度、更多布局）先进 V01。
- [specs/UI.md](../../specs/UI.md) 第 5.3 节（阅读型内容最宽 720；多画面按父组件宽高排、宽屏右栏 360）、第 5.4 节（点击区域 48）、第 7 节（弹幕设置、格子面板是面板；小菜单贴着按钮）、第 8.1 节（语义色：暖色容器、“正在直播”成功绿）、第 9.3 节（多格的播放器：格数按设备、看不见的格停解码）；附录 A 第 7、13 条。

## 测试和验证

- 自动测试：`cd apps/swipe_world && flutter test test/features/multiview`（上表）。覆盖了每个确认的改动；缺的：多画面真实解码的帧时间（只用假会话）、截图对照。
- 真机：[S02 的 CHECKLIST](../../S-质量和验证/S02-真机验证/CHECKLIST.md) 第 1 节第 16 条（多画面 2×2 放 4 个国内直播、点格子换声音、沉浸和全屏进退、返回安全退出，F-MV-01～06）。还没有结果（S02.6 未开始）；S02.2、S02.3 都没有看这一块。

## 路线

1. [S02.6](../../S-质量和验证/S02-真机验证/S02.6-K90补验/README.md)（第一档，阶段 c2）：K90 上走 CHECKLIST 第 1 节第 16 条，多画面 4 路时顺带记 `dumpsys gfxinfo` 的掉帧数；结果写回 A13.2 的“实现和验证”。
2. [N01.2](../../N-多画面和投屏/N01-多画面/N01.2-多画面弹幕跟随帧率设置/README.md)（第二档，小）：多画面弹幕层接上帧率设置。
3. 多画面的新需求（自动降清晰度、更多布局）先进 [V01](../../V-需求和反馈/V01-新功能提议/README.md)。

<!-- docs:生成开始（下面由 tools/docs/docs.py 根据 docs/tasks.toml 生成，不要手改） -->

## 登记的任务和进度

属于 [A 界面设计](../README.md)。

- 代码：`multiview/`
- 进度：`█████████████████░░░` 86%


| 编号 | 任务 | 类型 | 状态 | 日期 | 提交 | 资料 |
|---|---|---|---|---|---|---|
| A13.2 | 多画面 | 界面 | 完成 | 2026-10-01 | b601b444e | [设计或说明](A13.2-多画面/README.md)、[记录](A13.2-多画面/record.md)、[评审页](A13.2-多画面/page/01-说明.jpg) |
| A13.3 | issue #21：沉浸和全屏静音入口及 M 快捷键 | 功能 | 待真机 | 2026-10-24 | 37a5f703901022cd7fcb88c0907cd3c84cd4ea68 | [设计或说明](A13.3-多画面静音入口/README.md)、[任务书](A13.3-多画面静音入口/brief.md)、[记录](A13.3-多画面静音入口/record.md)、[真机验证](A13.3-多画面静音入口/verify.md)、[合并审查](A13.3-多画面静音入口/review.md) |
| A13.4 | 接 A13.2：四路画面从上到下排列 | 界面 | 待真机 | 2026-10-24 | 528bcd023ec4d2dbfeb5d668df404f1a1e84530a | [设计或说明](A13.4-多画面竖排布局/README.md)、[任务书](A13.4-多画面竖排布局/brief.md)、[记录](A13.4-多画面竖排布局/record.md)、[真机验证](A13.4-多画面竖排布局/verify.md)、[合并审查](A13.4-多画面竖排布局/review.md) |
| A13.5 | 接 A13.2：沉浸和全屏音量下方直接换台 | 界面 | 待真机 | 2026-10-25 | f3a1f81aa9442017a0d783f81e8f07176d935418 | [设计或说明](A13.5-沉浸和全屏直接换台/README.md)、[任务书](A13.5-沉浸和全屏直接换台/brief.md)、[记录](A13.5-沉浸和全屏直接换台/record.md)、[真机验证](A13.5-沉浸和全屏直接换台/verify.md)、[合并审查](A13.5-沉浸和全屏直接换台/review.md) |
| A13.7 | 多画面主画面头部与操作栏同步显隐 | 界面 | 待真机 | 2026-11-04 | 39afec48cc9818480b9e847be43cc78321e474cb | [设计或说明](A13.7-多画面主画面头部与操作栏同步/README.md)、[任务书](A13.7-多画面主画面头部与操作栏同步/brief.md)、[记录](A13.7-多画面主画面头部与操作栏同步/record.md)、[真机验证](A13.7-多画面主画面头部与操作栏同步/verify.md)、[合并审查](A13.7-多画面主画面头部与操作栏同步/review.md) |
| A13.8 | 多屏联动记住默认显示器 | 界面 | 待真机 | 2026-11-08 | ed0e4e2daad3ee69b81576bf9a19af414fa3c8de | [设计或说明](A13.8-多屏联动记住默认显示器/README.md)、[任务书](A13.8-多屏联动记住默认显示器/brief.md)、[记录](A13.8-多屏联动记住默认显示器/record.md)、[真机验证](A13.8-多屏联动记住默认显示器/verify.md)、[合并审查](A13.8-多屏联动记住默认显示器/review.md) |
| A13.9 | TV双画面 | 界面 | 开发中 | — | — | [设计或说明](A13.9-TV双画面/README.md) |

## 还没完成的

- **A13.9 TV双画面**（开发中，第一档，规模 中）
  - 接着做：低端电视盒和长播验收
  - 分支：ai/V02.92-complete-open-scope
  - 说明：TV 首页独立双画面页，仅两个播放实例，只有一个出声。退出和进入后台释放播放器资源；墙纸保持到播放器完成清理，防止叠加占用解码器。TV 小部件及双会话回归通过，物理设备未测试。
  - 来源：GitHub #223

<!-- docs:生成结束 -->
