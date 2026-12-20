# dsh-Go 架构与代码地图

> 源码与测试是唯一事实源；本文与源码冲突时以源码为准。本文仅记录跨端通用结构，不写易过期的数量统计或私有环境假设。

## 给 AI Agent 的读图与改码导航协议

1. **10 秒定位垂线**：改任何功能先查 **§3 功能垂线矩阵**，直接命中 `UI 入口 → State/逻辑 → Client/Bridge/原生/云端 → 契约/生成脚本 → 最小验证命令`，只读目标垂线的真实源码与单测，不翻无关历史文档。
2. **源码优先、写短写直**：确定边界与状态归属看 **§2**；遇跨端差异看 **§0 移动端对照**；需细节契约再按 **§5** 读对应活文档。不要假设某通道三端均已注册，也不要把 `app/lib/ui_config/` 解析过的字段当成已接线。**写码拒绝把已有大文件继续塞肥（新职责按模块自然拆小），拒绝过度防御性编程与脑补需求外的严苛条件/范围校验**。
3. **跨层联动必查清单**：
   - **新页面 / 设置项**：页面放 `app/lib/ui/` 对应域目录并用 `AppPage`（`app/lib/ui/shell/page_frame.dart`）；跨页状态放 `app/lib/state/`；入口至少接一处：`app/lib/ui/shell/home_shell.dart`（抽屉 `_openDestination`）/ `app/lib/ui/settings/index/spots.dart` + `app/lib/ui/settings/index/settings_pages.dart` / `app/lib/ui/features/feature_catalog.dart`；可深链则补 `app/lib/links/page_links.dart`（必要时在 `app/lib/main.dart` 注册）。
   - **平台通道（`dsh/*`）**：核对 Android、Windows、鸿蒙的原生注册及未实现时的降级行为。
   - **改协议 / Bridge / 补丁 / 文案 / 指南**：按 **§4** 执行双端对齐与对应生成链；绝不手改生成物。
4. **完工反哺与护栏**：跑通 §3 对应最小验证；若改动顶层目录、核心入口、通道归属或新增/合并 `docs/design/` 文档，同步更新本文对应行，并运行 `python3 tooling/check_docs_hygiene.py`。

## 0. 一页全景

```mermaid
flowchart TB
    subgraph Shared["Flutter 共享层 (app/lib + packages/)"]
        Entry["启动与三模式外壳: main.dart -> app.dart -> RootGate -> ModeHome/ModeLaunch (工作 / 伙伴 / 酒馆)"]
        UI["界面层: app/lib/ui/ (按功能域分目录) · app/lib/ui/fx/ 着色器动效 · app/lib/ui/theme/ 设计系统"]
        Domain["状态与领域层: state/ · companion/ · tavern/ · plugins/ · speech/ · ui_config/"]
        Pkgs["纯 Dart 包: dsh_client (RPC/Mux/Transcript) · dsh_remote (SSH/Relay/WebRTC/Noise) · dsh_tavern · dartssh2"]
        Entry --> UI --> Domain --> Pkgs
    end

    subgraph Channels["平台通道边界 (dsh/* MethodChannel / EventChannel，按平台能力降级)"]
        Ch["runtime · phone · speech/voice · companion* · files/media · notify · pet_overlay · islands · links/share · update · guest/ohos*"]
    end

    subgraph Hosts["三端原生宿主"]
        Android["Android (Kotlin, app/android/): DshFlutterEngine + MainActivity · PRoot/direct/tawcroot · 无障碍/Shizuku/ADB · APK 自更新"]
        Windows["Windows 桌面宿主 (app/windows/)"]
        OHOS["HarmonyOS (ArkTS, app/ohos/): EntryAbility + libdsh_host.so · 同进程 Node --jitless · 虚拟进程/TinyEMU · 系统操作 · Form 卡片"]
    end

    subgraph Runtime["主机服务"]
        Host["独立 Agent Host (runtime/agent-host/)"]
        DSH["外部 DSH 主机"]
    end

    subgraph Cloud["云端与外部生态"]
        Worker["Cloudflare Worker (services/share-worker/): 托管分享 · 下载/Beta · 市场/工坊 · 伴侣盲信箱/海洋脉冲 · 鲸屿认领 · 统计"]
        Eco["Remote Relay/TURN · 插件市场 (market/) · 官网 (site/) · Discourse 论坛 (infra/forum/)"]
    end

    Domain <--> Ch
    Ch <--> Android
    Ch <--> Windows
    Ch <--> OHOS
    Pkgs <-->|"HTTP+WS /api/* & /dsh-go/v1/* (直连 / SSH / Noise 隧道)"| Runtime
    Domain <-->|HTTPS| Worker
    Pkgs <-->|信令与中继| Eco
```

### 移动端原生架构对照

| 维度 | Android（Kotlin） | HarmonyOS（ArkTS / oh-flutter） |
|---|---|---|
| **宿主入口** | `app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/DshFlutterEngine.kt`（单例引擎与插件注册）+ `MainActivity.kt` | `app/ohos/entry/src/main/ets/entryability/EntryAbility.ets` |
| **运行时输入** | APK 构建不再准备内置 rootfs | HAP 打包需要另行提供运行时和原生库 |
| **手机操控** | `PhoneGuest.kt` 注入 MCP → `PhoneCore`/`SafetyGate` → `a11y/`（无障碍+OCR）/ `background/`（Shizuku/ADB）/ `shell/` | `app/ohos/entry/src/main/ets/phone/` 系统操作（应用/系统页/提醒/剪贴板），无跨 App 读屏与悬浮窗 |
| **系统外设与更新** | 悬浮桌宠、桌面小组件、通知监听、常驻保活、APK 自更新（`dsh/update`） | `CompanionFormAbility` 桌面卡片、HMS 分享、系统流式字幕；Dart AOT 由 macOS Actions 编译，HAP 打包需要外部运行时 |
| **权威参考** | `app/android/app/build.gradle.kts` | [`app/ohos/README.md`](../app/ohos/README.md)、[`docs/design/harmonyos/README.md`](design/harmonyos/README.md) |

> Flutter、Node 与 Gradle 版本见 `.github/workflows/ci.yml`，Dart SDK 约束见 `app/pubspec.yaml`。

## 1. 仓库顶层地图

| 路径 | 职责 | 关键入口 |
|---|---|---|
| `app/lib/` | Flutter 共享界面、状态与业务领域（Dart） | `app/lib/main.dart`、`app/lib/app.dart`、`app/lib/ui/`、`app/lib/state/` |
| `app/android/` | Android Kotlin 原生宿主、PRoot/引擎管理、手机操控、自更新 | `app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/DshFlutterEngine.kt`、`app/android/app/build.gradle.kts` |
| `app/windows/` | Windows 桌面宿主 | `app/windows/runner/` |
| `app/ohos/` | 鸿蒙 ArkTS 宿主工程、C++ N-API 宿主与桌面卡片（Android 不读） | `app/ohos/entry/src/main/ets/entryability/EntryAbility.ets`、`app/ohos/entry/src/main/cpp/` |
| `packages/dsh_client/` | 纯 Dart DSH Web API 客户端（连接/RPC/mux/事件/各域 API/Transcript） | `packages/dsh_client/lib/dsh_client.dart` |
| `packages/dsh_remote/` | 远程传输栈（账号、Relay WS、WebRTC、Noise IK、`RemoteTunnelCarrier`、备份、远程 WebUI） | `packages/dsh_remote/lib/dsh_remote.dart` |
| `packages/dsh_tavern/` | SillyTavern 兼容纯 Dart 酒馆引擎（角色卡/世界书/宏/正则；AGPL 上游见 `THIRD_PARTY_NOTICES.md`） | `packages/dsh_tavern/lib/dsh_tavern.dart` |
| `packages/dartssh2/` | vendored SSH 客户端与压缩补丁 | `packages/dartssh2/VENDORED.md` |
| `runtime/tests/` | Agent Host、网关、蜂巢及 Android 启动策略测试 | `runtime/tests/direct/startup-policy.py`、`runtime/tests/agent-host-*.test.mjs` |
| `runtime/agent-host/` | 独立外部 agent 进程；自己的端口、鉴权和 `~/.dsh-go/agents` 数据目录，DSH 为可选对端 | `runtime/agent-host/bin/dsh-go-agents.js`、`runtime/agent-host/lib/server.js`、`runtime/agent-host/lib/service/`（安装、守护、自启）、`runtime/agent-host/lib/agents/` |
| `examples/plugins/` | 原生插件示例包与 `e2e/` 宿主端到端测试 | `examples/plugins/e2e/host-e2e.mjs` |
| `services/share-worker/` | Cloudflare Worker：托管分享、下载/Beta、市场/工坊、伴侣盲信箱/海洋脉冲、鲸屿认领、统计 | `services/share-worker/src/index.ts`、`services/share-worker/README.md` |
| `market/` | 官方插件市场目录源码、Schema 审核与索引构建 | `market/scripts/check.mjs`、`market/schema/plugin.schema.json` |
| `site/` | 官网与托管分享页静态站 | `site/home/`、`site/share/` |
| `infra/forum/` | Discourse 社区部署配置与主题 | `infra/forum/containers/app.yml` |
| `tooling/` | 打包、热重载、上游同步与检查 | `tooling/build-apk.sh`、`tooling/build-desktop.ps1`、`tooling/ohos/`、`tooling/upstream_sync.py` |
| `docs/` | 架构地图（本文）、设计规范、用户指南、插件/宠物/Live2D 指南、发版说明 | `docs/architecture.md`、`docs/release.md`（详见 §5） |
| `.github/workflows/` | 通用 CI、三端构建、发布与门禁工作流 | `.github/workflows/ci.yml`、`.github/workflows/pr-gate.yml` |
| `.agents/skills/` | 内部流程技能（`pr` / `review` / `audit` / `bug` / `vuln-check` / `flutter-motion`） | `.agents/skills/review/SKILL.md` |

## 2. 六条核心数据流与事实源

### 2.1 启动链、三模式外壳与平台通道分组

```text
app/lib/main.dart (帧探针 -> 并行加载语言/LaunchController/LocalPaths -> Feel.load -> 注册许可与 tavernPageLink -> 唯一 ProviderScope)
  -> app/lib/app.dart (唯一 MaterialApp; _themesFor 缓存 7 键; 首帧后预热 DistortionWave/MetalShader)
  -> app/lib/ui/shell/root_gate.dart (initialOnboardingStep() 单一判据: 本机并行解压 / 远程主机 / 酒馆零运行时)
  -> app/lib/ui/web/mode_home.dart + app/lib/ui/modes/mode_switch.dart (ModeLaunch 三模式: 工作 / 伙伴 / 酒馆)
       ├─ 工作默认首页: HomeShell (ChatScreen + SessionsDrawer + QuickPanel + SystemEntryHost/LinkHost) 或 WebHome (官方 Web)
       └─ 伙伴 / 酒馆: 通过 DistortionWaveRoute 推在首页之上，返回总是落回工作首页
```

- 路由为分散式（页面自行 `Navigator.of(context).push`，转场走 `app/lib/ui/theme/page_transitions.dart`），仅深链（`app/lib/links/page_links.dart`）、设置索引（`app/lib/ui/settings/index/spots.dart`）和功能目录（`app/lib/ui/features/feature_catalog.dart`）有集中表。
  -> app/lib/ui/modes/mode_switch.dart (工作 / 伙伴 / 酒馆)
       ├─ 工作默认首页: HomeShell (ChatScreen + SessionsDrawer + SystemEntryHost/LinkHost)
  - **Android 专有/特权**：`dsh/phone`（+ `/events`、`/preview`、`/operator`、`/trace`）、`dsh/update`、`dsh/pet_overlay`、`dsh/dynamic_color`、`dsh/companion`、`dsh/companion/always_on`、`dsh/companion_embeddings`、`dsh/companion_maps`、`dsh/companion_reminders`、`dsh/companion_screen/state`、`dsh/feel`（iOS 亦有）、`dsh/media_video`（OHOS 亦有）、`dsh/picture_shortcut`（OHOS 亦有）、`dsh/web-files`（OHOS 亦有），以及 `io.github.ccch1mneyyy.dsh_app/remote_background`。
  - **HarmonyOS 专有**：`dsh/attachment-files`、`dsh/authorized-workspaces`、`dsh/paste`、`dsh/secrets`、`dsh/streaming_asr`。

### 2.2 统一连接装配与对话事件流

```mermaid
flowchart LR
    Host["hosts_state.dart (ActiveHostController)"] --> Conn["connection_state.dart (_connectionForHost)"]
    Conn -->|本机| Local["127.0.0.1 token -> cookie (DshHttpCarrier)"]
    Conn -->|SSH| SSH["dartssh2 本地转发 (DshHttpCarrier)"]
    Conn -->|Relay| Relay["dsh_remote: Relay WS + WebRTC + Noise IK (RemoteTunnelCarrier)"]
    Local & SSH & Relay --> Carrier["统一 DshCarrier -> DshClient"]
    Carrier -->|POST /api/session/prompt| RPC["DshRpc (unary)"]
    Carrier -->|WS /api/remote.mux $events| Mux["DshMux -> watch() -> ChatTranscript -> ChatState -> ChatRowsCache"]
```

DeepSeek 对话导入由 `packages/dsh_client/lib/src/deepseek_import_api.dart` 提供：`deepSeekImportLimits()` 探测 `deepseekChatImport/limits`，只有精确接口缺失或不支持 HTTP 流的承载返回 null。账户导入和已知长度归档上传通过现有 `DshHttpCarrier`（本机、SSH）访问 `/api/deepseek-chat-import/account` 与 `/api/deepseek-chat-import/archive`，按 NDJSON 解析进度及终末结果；普通 HTTP/权限/业务错误原样暴露。

`RemoteTunnelCarrier` 尚无这两条 HTTP 流式通路，limits 返回 null，强行导入返回 unsupported。取消订阅撤销本次上传来源和响应读取，不回滚 Host 已写成的 Session，也不自动重试导入。

### 2.3 六条贯穿主线与不可破契约

1. **对话流**：UI → `app/lib/state/chat_state.dart`（`autoDispose.family(sessionId)`）→ `DshClient.prompt`（`POST /api/session/prompt`）；下行由引擎 `$events` 经 `DshMux`（首帧必为 `ready`）→ `DshClient.watch()` → `ChatTranscript.apply()` → `ChatState` → `ChatList` + `ChatRowsCache`。
   - 失败回合继续：`session/control` → 共享 `SessionControlHub` → `SessionPanelsController` → `ChatState.conversationContinuation`；control 变化不重启 follow，延迟的 follow 快照不覆盖实时资格。`DshClient.continueConversation` 经 `conversation_continuation_api.dart` 发送空 `session/prompt`，主机复核队列与可继续性，拒绝仍保留原错误。
   - *不变量*：业务错误走 HTTP 200 + `result.ok:false`（区分 `DshRemoteException` 与管道故障 `DshCarrierRefusedException`）；每世代先快照、durable 事件 `seq` 严格连续；审批/提问经 `$events/result` 应答并按 `eventId` 去重，发送结果未知重发复用 `requestId`。**流式性能红线**：`ChatScreen.build` 仅 watch 单个 `select` 元组，全量 `ChatState` 仅在 `ChatList.build` watch；`ChatRowsCache` 仅 draft 变化不清 `_built`；抽屉滑动时聊天不得重建。
2. **外部 Agent**：`runtime/agent-host/lib/server.js` 接收请求，`runtime/agent-host/lib/agents/hub.js` 管理后端与会话。
3. **手机操控流**：引擎发出 MCP 工具调用 → 分平台执行并按任务所有者结算，**失败结果不自动跨路线重放**：
   - Android：`PhoneGuest.kt` 写入 `/opt/dsh-app/phone/{relay.cjs,phone.patch.yml}` 挂载 MCP → `McpServer`/`PhonePlugin`（`dsh/phone`）→ `PhoneCore`/`PhoneTasks` → **`SafetyGate`（最终审批门）** → `a11y/`（无障碍+OCR+浮层）/ `background/`（Shizuku/ADB 虚拟屏）/ `shell/`。诊断预设按 `/opt/dsh` 中实际安装的包选择原生工具注册器或旧执行器，升级与回退均保留禁用继承工具、完整 persona 和不注入运行时上下文的约束。
   - HarmonyOS：`app/ohos/entry/src/main/ets/phone/` 系统操作（应用/系统页/提醒/剪贴板），无跨 App 读屏。
4. **伙伴与社交**：`app/lib/ui/companion/` → `app/lib/companion/` → `packages/dsh_client/lib/src/companion_api.dart`。
5. **多主机与远程传输流**：`app/lib/state/hosts_state.dart` + `app/lib/state/connection_state.dart` 统一收口到 `activeConnectionProvider`。登录、设备身份与刷新留在账号主站；`RemoteAccount` 校验 Host 后按目标发现网关，控制 WS 和 TURN 凭据走同一入口。精确迁移提示先于旧租约恢复，旧站仍可使用主站。
   - **隧道调用**：`packages/dsh_remote/lib/src/carrier/remote_endpoints.dart` 分开一次调用、订阅与允许重读的端点。只有明确只读请求在 Host 响应超限后可重读；附件先选会话回执或工作区路径，结果未知不切路重传。大消息按 Noise 会话协商，文件二进制读、下载和 1 MiB 分块分别判断能力。
   - **会话**：`listSessions()` 保留全量；`app/lib/state/session_list_refresh.dart` 在缺事件时仅前台可见且就绪的列表补读。`app/lib/state/chat_compaction.dart` 以原请求 ID 恢复普通 `/compact`，取得操作 ID 后只查状态或主动取消。
   - **备份与网页**：`RemoteSessionTransfer` 通过 `session.transfer.*` 导入，`app/lib/remote/session_backup/backup_store.dart` 加密保存成功或待核对的部分结果。`RemoteDshWeb` 使用当前 Noise 的 `dsh.web.open` 分配的 HTTPS 根地址，`app/lib/ui/remote/remote_web/` 按协议、主机与端口同源换票和导航；票据禁入 URL、日志或持久化。
   - **已登录设备**：`packages/dsh_client/lib/src/device_hub_api.dart` 通过 `deviceHub/list`、`deviceHub/requestLogout` 与 `deviceHub/presence` 读取设备、请求各凭据签发者注销和订阅在线状态；同一 API 经 HTTP 或 `RemoteTunnelCarrier` 传输。端点缺失或远程隧道明确返回 `METHOD_NOT_ALLOWED` 时隐藏设备能力，本机/直连的同码错误以及权限、临时错误保持可见；注销不乐观删除行，未知结果及响应过大均不自动重放。取消订阅直接关闭本次逻辑流，重连由调用方决定。
6. **语音 / 媒体 & 本地引擎生命周期**：
   - 语音：`app/lib/ui/speech/` + `app/lib/ui/chat/voice/` → `app/lib/speech/` + `app/lib/voice/` + `app/lib/state/streaming_asr_state.dart` ↔ 原生 `dsh/voice`、`dsh/speech`（OHOS 另有 `dsh/streaming_asr`）与 Bridge `/dsh-go/v1/speech/{tts,asr}`。
   - Android 的运行状态由原生层提供，Flutter 通过 `app/lib/runtime/` 读取。
   - **后台作业与终端**：作业所有者销毁并移除记录时，`follow` 以最后终态投影结束；取消观察者只结束订阅。后台终端发送的一次成功取消只向发送操作转发一次，同步抛错仍允许重试；终端就绪等待按单调时钟计时。回归入口为 `runtime/tests/job-follow-removal.test.mjs`、`runtime/tests/terminal-job-cancel-live.test.mjs` 和 `runtime/tests/terminal-readiness-clock.test.mjs`。

### 2.4 独立 Agent Host

`runtime/agent-host/` 提供独立的 `dsh-go-agents serve` 入口，直接持有 AgentHub；连接关闭解除观察，会话是否回收由主机的空闲策略决定。服务仅监听指定 host，启动输出登录 URL，HTTP/WS 使用自己的 cookie 或 Bearer 鉴权；WS 只接受同源或无 Origin 请求。手机本机的 hub 挂在桥里，电脑上的是这个独立主机，同一台机器上只有一种（见 [独立 Agent 主机](design/agent-host.md)）。App 经 SSH 安装并直连它：`app/lib/remote/ssh/agent_host_package.dart`（随 App 带的程序文件，`runtime/agent-host` 本身就是资源包）、`agent_host_link.dart`（查找、安装、启动、转发）、`app/lib/state/agent_host_state.dart`（开关、自动更新）、`app/lib/ui/remote/agent_host_card.dart`；接上后 `DshClient.agentHost` 让所有外部 Agent 请求改走它。回归见 `runtime/tests/agent-host-service.test.mjs`、`agent-host-instance.test.mjs` 和 `app/test/remote/agent_host_*_test.dart`。

外部 agent 的 live 列表提供 `startedAt`、`lastActive`（毫秒时间戳）与 `clients`（观察者数）；`startedAt` 是本次 live 实例的创建时间。`close-all {backend?}` 关闭调用时匹配的所有 live，包括忙会话，等待这些实例的清理后返回 `{closed:n}`；单个 `close {key}` 保持原行为。完整语义见 [桥契约](design/bridge-contract.md#外部-agent-会话状态与批量关闭)，回归见 `runtime/tests/agent-host-session-controls.test.mjs`。

外部 agent 会话目录的 WS `sessions` 命令可用 `cached:true` 先取最近成功值，再由原通道接收后台刷新结果；缓存归 hub，通知归请求通道，旧值回包先于刷新推送。HTTP 与 Remote 保持现读；范围、失效与关闭规则见 [目录缓存契约](design/bridge-contract.md#外部-agent-会话目录缓存)。两个入口的 hub、命令校验和 WS 处理保持同一语义；回归见 `runtime/tests/agent-host-catalog-cache.test.mjs` 与 `agent-host-catalog-lifecycle.test.mjs`。

同一主机、同一用户的 Claude Code 与 Codex 按工作目录和原生会话 ID 共享历史。Codex 使用 App Server 的线程目录。Windows 使用默认 Claude 配置且只有一个可识别的桌面账号目录时，[Claude Desktop 适配](../runtime/agent-host/lib/agents/claude-desktop.js) 按 `cliSessionId` 关联 Code 侧栏和 SDK 记录，只显示仍有有效桌面索引的本地会话。归档、移除、删除标记均生效，最后一条记录移除后目录为空。仅 DSH Go 新建的会话在首个主回合结束后补充桌面索引，恢复已有会话不补写。没有唯一桌面配置时使用 SDK 目录，读取已选索引失败时报告错误。回归见 `runtime/tests/agent-host-claude-desktop.test.mjs`。

Claude Code、Codex 的[侧栏](../app/lib/ui/shell/drawer/agent_session_list.dart)与[历史搜索](../app/lib/ui/chat/agent/agent_history_sheet.dart)展示原生目录，不持久化单独的工作区或列表。[分组](../app/lib/ui/shell/drawer/agent_workspaces.dart)只使用会话工作目录。应用恢复前台时刷新，已经移除的空闲对话从当前视图退出。组内新建对话仅在当前主机和 Agent 上选择目录。[删除操作](../app/lib/ui/shell/drawer/agent_session_delete.dart)经用户确认后由主机调用原生后端。[生成器](../runtime/lib/vendor-agent-backends.mjs)为 Codex 目录增加同一 App Server 上的 `thread/delete` 调用。回归见 `app/test/desktop/desktop_agent_switch_test.dart`。

外部 agent 的资源默认值在 hub 构造时按宿主启动标记选择：`DSH_GO_RUNTIME_ROOT`（Android）或 `DSH_GO_OHOS_NATIVE_LIBRARY_DIR`（OHOS）非空时，最多 2 个会话、空闲阈值 10 分钟；电脑仍为 4 个、30 分钟。owner 可通过 `settings` 读取和保存 `idleMinutes` / `maxLive`，数据由两份 `agents/session-settings.js` 存在各自 host 的数据目录，保存成功后应用；新开会话先读取保存的限制，调低 `maxLive` 不直接关闭已有忙会话，见 [资源设置契约](design/bridge-contract.md#外部-agent-资源设置)。手机 ACP 后端的检测等待上限为 45 秒，其他检测仍为 20 秒；这是主机等待上限，超时不表示已终止后端探测。非零阈值每 60 秒检查，仅处理无观察者且 idle/disposed 的会话；0 在空闲且无人观察时立即关闭，包括第一次 attach 前的空档。满了再开新会话时先关最久没动的空闲会话，旧实例清理完才复用容量。此策略依据实际承载 hub 的宿主，与观察者 App 的平台无关；回归见 `runtime/tests/agent-host-settings.test.mjs`、`runtime/tests/agent-host-limits.test.mjs`、`runtime/tests/agent-host-phone-defaults.test.mjs`。

`ask_dsh` 的 MCP 配置在外部 agent 打开时提供；首次打开的调用标识绑定到公开 hub key，同一 Hub 中关闭后恢复继续使用它，host 重启不保留此映射。同一 Hub 会话的稳定 MCP key 上的调用依次执行，默认续用该 key 上次用过的 DSH 会话，显式 `session_id` 会成为之后的默认。DSH 会话有运行中的回合、排队或待审批的输入时，新问题返回 busy，空 prompt 可以继续等。单次默认等 150 秒，到点正常返回 `still-running`，DSH 继续执行；同 key、同会话的空 prompt 沿未完成问题的原游标续等，用本次 wait 游标限定终态检查，取得终态后清记录。agent 真正放弃调用时撤回本次排队的输入，找不到该排队项则取消会话。工具请求带 `_meta.progressToken` 时每 30 秒发一次 MCP progress（只是等待计数）。审批仍由普通 DSH 会话处理，用宿主默认预设和策略。

插件配置的准入失败由 WebServer 原生鉴权决定。仅当 `/dsh-go/v1/plugin-config` 或其子路径被原生鉴权拒绝为 503 时，响应提供 `host-unavailable` 业务错误，让客户端与 App 保持“主机暂不可用”的分类；HEAD 保留响应头而不发送正文。`x-dsh-go-guard: reject` 仅兼容现有诊断探针，不参与准入。401/403、其他路径、业务 handler 自己返回的 503 及 upgrade 响应保持各自语义；服务恢复后由下一请求重新执行原生鉴权。

## 3. 按功能找文件 & 改法速查矩阵

| 功能垂线 | UI 入口 | State / 核心逻辑 | Client / Bridge / 原生 / 云端 | 关键契约 / 生成脚本 | 最小验证命令 |
|---|---|---|---|---|---|
| **外壳、三模式与深链** | `app/lib/ui/shell/root_gate.dart`、`app/lib/ui/shell/home_shell.dart`、`app/lib/ui/modes/mode_switch.dart`、`app/lib/ui/features/feature_catalog.dart`、`app/lib/ui/settings/slim_mode_section.dart`、`app/lib/ui/onboarding/slim_step.dart` | `app/lib/main.dart`、`app/lib/app.dart`、`app/lib/state/app_mode_state.dart`、`app/lib/state/ui_mode_state.dart`、`app/lib/state/slim_mode_state.dart`、`app/lib/links/page_links.dart`、`app/lib/ui_config/` | `dsh/app`、`dsh/links`、`dsh/shortcuts` | 新页用 `AppPage`；守 `app/test/arch/import_direction_test.dart` 与 `app/test/ui_config/schema_sync_test.dart` | `(cd app && flutter test test/arch/ test/ui_config/schema_sync_test.dart)` |
| **对话页与流式渲染** | `app/lib/ui/chat/chat_screen.dart`、`app/lib/ui/chat/chat_list.dart`、`app/lib/ui/chat/chat_rows.dart`、`app/lib/ui/chat/chat_rows_cache.dart`、`app/lib/ui/chat/render/` | `app/lib/state/chat_state.dart`、`app/lib/state/reply_versions_state.dart`、`app/lib/state/cot_translation_state.dart` | `packages/dsh_client/lib/src/session_api.dart`、`packages/dsh_client/lib/src/messages_api.dart`、`packages/dsh_client/lib/src/transcript.dart`、`packages/dsh_client/lib/src/mux.dart` | 守 §2.3 流式性能契约；改行模型必跑 chat 行缓存与几何回归 | `(cd app && flutter test test/chat/chat_rows_test.dart test/chat/chat_rows_cache_test.dart test/chat/stream_geometry_test.dart)` |
| **会话列表、搜索与安全删除** | `app/lib/ui/shell/sessions_drawer.dart`、`app/lib/ui/shell/session_search_page.dart`、`app/lib/ui/session/`、`app/lib/ui/replay/` | `app/lib/state/sessions_state.dart`、`app/lib/state/session_deletion_state.dart`、`app/lib/state/session_export.dart`、`app/lib/state/session_search.dart` | `packages/dsh_client/lib/src/session_deletion_api.dart` | 删除前读取主机能力并确认支持 | `(cd packages/dsh_client && dart test)` |
| **模型与供应商** | `app/lib/ui/providers/providers_page.dart` | `app/lib/state/providers_state.dart`、`app/lib/state/models_state.dart` | `packages/dsh_client/lib/src/providers_api.dart` | 密钥只走安全存储 | `(cd packages/dsh_client && dart test)` |
| **技能目录与变更通知** | `app/lib/ui/features/skills_page.dart`、`app/lib/ui/chat/slash_palette.dart` | `app/lib/state/features_state.dart`、`app/lib/state/commands_state.dart` | `packages/dsh_client/lib/src/features_api.dart` | 按主机能力加载技能 | `(cd packages/dsh_client && dart test)` |
| **外部 Agent 交接包** | 客户端确认后自行提交 | `runtime/agent-host/lib/agents/handoff.js` | `runtime/agent-host/lib/agents/hub.js`、`routes.js` | [桥契约](design/bridge-contract.md#外部-agent-交接包)：只读保留日志，有结构出处，不自动执行 | `node --test runtime/tests/agent-host-handoff.test.mjs` |
| **外部 Agent 清单与指令文件** | `app/lib/ui/remote/agent_inventory_pages.dart`、`agent_instruction_file_page.dart` | `runtime/agent-host/lib/agents/instruction-files.js` | `agents/hub.js`、`commands.js`；清单来自 bundled dsh-TUI 的 `inventory(session)` | [桥契约](design/bridge-contract.md#外部-agent-清单与指令文件)：逐 live 最近成功清单授权路径，临时写后 rename | `node --test runtime/tests/agent-host-inventory.test.mjs` |
| **外部 Agent 诊断日志** | 后端 debug / warn / stderr 和 SDK 安装输出 | `runtime/agent-host/lib/agents/diagnostics.js` | `runtime/agent-host/lib/agents/hub.js`、`claude-sdk.js` | 只在日志入口清理已知凭据格式与 URL 路径/查询，事件原文不改 | `node --test runtime/tests/agent-host-diagnostics.test.mjs runtime/tests/agent-host-claude-install.test.mjs` |
| **自定义 ACP 后端** | owner Agent channel；已有后端列表 | `runtime/agent-host/lib/agents/custom-acp.js` | `runtime/agent-host/lib/agents/hub.js`、`routes.js` | [桥契约](design/bridge-contract.md#自定义-acp-后端)：持久化命令与 argv，删配置不关闭已运行会话 | `node --test runtime/tests/agent-host-custom.test.mjs` |
| **外部 Agent API Key** | `app/lib/ui/remote/agent_api_keys_page.dart`、`agent_api_key_form_page.dart`（Key 列表与添加/编辑）、`agent_sign_in_page.dart`（登录方式） | `runtime/agent-host/lib/agents/api-keys.js` | `runtime/agent-host/lib/agents/hub.js`、`commands.js`；Claude/Codex 使用 dsh-TUI 渠道，agy 使用独立 metadata 和启动环境；共用 DSH 凭据库 | [桥契约](design/bridge-contract.md#外部-agent-api-key)：Key 只回末四位，新进程生效；`keyId:null` 解除主机覆盖，agy 保留父 `GEMINI_API_KEY` | `node --test runtime/tests/agent-host-api-keys.test.mjs runtime/tests/agent-host-agy-api-keys.test.mjs`；`(cd packages/dsh_client && dart test test/agent_backend_ops_test.dart)` |
| **外部 Agent 模型渠道** | `app/lib/ui/remote/model_channels_page.dart`、`model_channel_page.dart`、`app/lib/ui/remote/channels/`（一等官方 OAuth 行、渠道表单、快速切换弹层 `agent_channel_sheet.dart`、`agent_route_chip.dart`）及侧栏/聊天 `/channel`/模型弹窗入口 | `app/lib/state/model_channels_state.dart`、`model_channel_presets.dart`、`agent_channel_switch.dart`；`runtime/agent-host/lib/agents/channels.js`、`gateway.js`、`gateway-translate.js`、`acp-env.js`、`oauth-detect.js` | `packages/dsh_client/lib/src/agent_backends_channels_api.dart`、`agent_host_ops.dart`；`api-keys.js`、`login.js`、`hub.js`、`commands.js`；登记 `model-channels.json` 与 `<dataRoot>/channel-homes/` 隔离目录，Key 在 DSH 凭据库 | [桥契约](design/bridge-contract.md#外部-agent-模型渠道)：覆盖 Claude/Codex/agy/Pi/Gemini/OpenCode/Qwen/Custom ACP；直连与 `127.0.0.1` 四协议互转网关并存，独立探测本机 OAuth 且不覆写 OAuth 凭据，首字节前 Failover | `node --test runtime/tests/agent-host-gateway-translate.test.mjs runtime/tests/agent-host-gateway-server.test.mjs runtime/tests/agent-host-all-backends-channels.test.mjs runtime/tests/agent-host-channels.test.mjs`；`(cd packages/dsh_client && dart test test/agent_backend_ops_test.dart)`；`(cd app && flutter test test/remote/model_channels_ui_test.dart)` |
| **失败回合继续接口** | 界面读取 `ChatState.conversationContinuation` 或 `SessionPanels.conversationContinuation` | `app/lib/state/chat_state.dart`、`app/lib/state/session_detail_state.dart`、`app/lib/state/session_control_stream.dart` | `packages/dsh_client/lib/src/conversation_continuation_api.dart`、`packages/dsh_client/lib/src/models.dart` | baseline 缺键清除；delta 缺键保留；control cut 失效清资格；不以旧 follow 快照覆盖实时值 | `(cd packages/dsh_client && dart test test/conversation_continuation_test.dart)`；`(cd app && flutter test test/chat/conversation_continuation_state_test.dart)` |
| **重启恢复决定** | 恢复提示入口接入 | Host 全局恢复报告 | `packages/dsh_client/lib/src/session_auto_resume_api.dart` | `sessionAutoResume/watch` 全量视图，`decide` 接收会话决定与旧运行回执；不重放决定 | `(cd packages/dsh_client && dart test test/session_auto_resume_api_test.dart)` |
| **蜂巢：Agent 互通、群和看板** | `app/lib/ui/hive/`（蜂巢页、群页、看板、拉群）、`app/lib/ui/chat/widgets/peer_message.dart`（对话里的来往）、`app/lib/ui/remote/agents_page.dart` 与功能页的入口 | `app/lib/state/hive_state.dart`、`packages/dsh_client/lib/src/hive/`、`hive_watch.dart`、`peer_message.dart` | `runtime/agent-host/lib/hive/`、`lib/agents/peers.js`、`rooms.js` | [设计](design/agent-hive.md)：五种帧、提问成树、群由记录算出 | `node --test runtime/tests/hive-*.test.mjs runtime/tests/room-conformance.test.mjs runtime/tests/agent-peers.test.mjs`；`(cd app && flutter test test/hive)` |
| **外部 Agent 后端与 Relay** | `app/lib/ui/remote/agent_backend_section.dart`、`app/lib/ui/remote/agent_settings_page.dart`（Agent 设置；`agent_inventory_pages.dart`、`agent_instruction_file_page.dart` 看 MCP/技能/子代理、改指令文件）、`app/lib/ui/chat/agent_chat_screen.dart`（`agent/` 下模型、权限模式、用量弹层与 `agent_commands.dart` 指令面板）、`app/lib/ui/session/agent_conversation_panel.dart`（对话详情：页、半屏或侧栏） | `app/lib/state/agent_backend_state.dart`、`app/lib/state/agent_settings_state.dart`（新对话默认值按主机+Agent 存本机，开新会话时套用）、`packages/dsh_client/lib/src/agent_transcript.dart` | `packages/dsh_client/lib/src/agent_backends_api.dart`、`packages/dsh_client/lib/src/agent_backends_remote.dart`；`packages/dsh_remote/lib/src/carrier/remote_endpoints.dart`；`runtime/agent-host/lib/agents/` | `docs/design/bridge-contract.md`；[选择性后端检测](design/bridge-contract.md#外部-agent-后端检测) 的 `list.only` 只探测点名后端，其余沿用上次结果，从未检测的行带 `unknown:true`；正式 call/watch/image 端点，外部 Host allowlist 仍是部署依赖，输入不自动重发；会话级 `inventory`、`instruction-file`、`instruction-file-save` 带 `{key}`，旧主机回 `unknown-op`/`unsupported` 时界面只提示更新主机 | `node --test runtime/tests/agent-host-backends.test.mjs`；`(cd packages/dsh_remote && dart test test/agent_backends_endpoints_test.dart)` |
| **远程主机、备份与远程 WebUI** | `app/lib/ui/remote/remote_screen.dart`、`app/lib/ui/remote/session_backup_page.dart`、`app/lib/ui/remote/remote_web/` | `app/lib/state/hosts_state.dart`、`app/lib/state/connection_state.dart`、`app/lib/state/session_backup_state.dart`、`app/lib/state/remote_web_state.dart`、`app/lib/remote/` | `packages/dsh_remote/`、`packages/dartssh2/`、`app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/remote/`、`app/ohos/entry/src/main/ets/plugins/RemoteBackgroundPlugin.ets` | 新增远程端点先核 `harnessRemoteAllowlist`；访问票据禁落盘/禁进 URL | `(cd packages/dsh_remote && dart test)` + `(cd app && flutter test test/remote/ test/remote_web/)` |
| **手机操控与系统操作** | `app/lib/ui/phone/phone_control_screen.dart`、`app/lib/ui/phone/system_actions_page.dart`、`app/lib/ui/phone/dnd_mode_page.dart` | `app/lib/state/phone_state.dart`、`app/lib/state/phone_skills_state.dart`、`app/lib/state/phone_operator_state.dart`、`app/lib/phone/` | `app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/phone/`；`app/ohos/entry/src/main/ets/phone/` | 必须过 `SafetyGate`/任务授权；桌面单测不可替代真机 | `(cd app && flutter test test/phone/)` + `(cd app/android && gradle :app:testArm64DebugUnitTest)` + 真机验收 |
| **市场** | `app/lib/ui/plugins/engagement_widgets.dart` | `app/lib/state/market_stats.dart` | `market/`、`services/share-worker/src/market.ts` | 市场索引由脚本构建 | `(cd market && npm test)` |
| **伙伴小屋、记忆、通知与小组件** | `app/lib/ui/companion/companion_page.dart`、`app/lib/ui/companion/companion_memory_page.dart`、`app/lib/ui/companion/companion_notices_page.dart`、`app/lib/ui/companion/companion_tasks_page.dart` | `app/lib/state/companion_agent_state.dart`、`app/lib/companion/` | `packages/dsh_client/lib/src/companion_api.dart`、`app/ohos/entry/src/main/ets/companion/` | 核对前台与后台生命周期 | `(cd app && flutter test test/companion/companion_page_test.dart)` |
| **酒馆 Roleplay（Tavern）** | `app/lib/ui/tavern/tavern_home_page.dart`、`app/lib/ui/tavern/tavern_chat_page.dart` | `app/lib/tavern/` | `packages/dsh_tavern/` | 零本机运行时可独立工作；宿主契约见 `packages/dsh_tavern/docs/SPRESET-HOST.md` | `(cd packages/dsh_tavern && dart test)` + `(cd app && flutter test test/tavern/)` |
| **时间线编辑** | 会话页接入 | 会话 `timeline` 投影与代理 admission | `packages/dsh_client/lib/src/timeline_api.dart`、`packages/dsh_client/lib/src/timeline_models.dart` | owner 的 `/timeline/edit` 通道；control 保存与普通 prompt 交付分开，未启用返回 null | `(cd packages/dsh_client && dart test test/timeline_api_test.dart)` |
| **子代理团队、工作区与终端** | `app/lib/ui/agents/team_page.dart`、`app/lib/ui/workspace/workspaces_page.dart`、`app/lib/ui/terminal/terminal_page.dart`、`app/lib/ui/features/jobs_page.dart` | `app/lib/state/agents_state.dart`、`app/lib/state/workspaces_state.dart`、`app/lib/state/workspace_state.dart`、`app/lib/state/terminal_state.dart` | `packages/dsh_client/lib/src/agents_api.dart`、`packages/dsh_client/lib/src/agent_team_api.dart`、`packages/dsh_client/lib/src/workspaces_api.dart`、`packages/dsh_client/lib/src/terminal_api.dart`、`app/ohos/entry/src/main/ets/plugins/AuthorizedWorkspacesPlugin.ets`、`packages/dsh_client/lib/src/exec_hosts_api.dart` | 任务板按根会话读取 `agentTeam`，模式经 `agentTeams/setEnabled` 写入，变化走 `session/control`；Remote 允许开关但不在响应超大后重派；`xterm` 在 OHOS 经 `tooling/ohos/vendor_platform_switches.py` 适配 | `(cd app && flutter test test/agents/ test/terminal/ test/workspace/)`；`(cd packages/dsh_client && dart test test/agent_team_api_test.dart test/agent_team_toggle_test.dart test/exec_hosts_api_test.dart)`；`(cd packages/dsh_remote && dart test test/agent_team_endpoints_test.dart)` |
| **语音输入、实时通话与朗读** | `app/lib/ui/speech/voice_call_page.dart`、`app/lib/ui/chat/voice/` | `app/lib/speech/`、`app/lib/voice/`、`app/lib/state/voice_state.dart`、`app/lib/state/streaming_asr_state.dart` | `packages/dsh_client/lib/src/speech_api.dart`、`app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/speech/`、`app/ohos/entry/src/main/ets/plugins/SpeechPlugin.ets` | 音频焦点由原生协调器管理 | `(cd app && flutter test test/speech/ test/voice/)` |
| **创意工坊、主题包、特效与桌宠** | `app/lib/ui/workshop/workshop_screen.dart`、`app/lib/ui/workshop/workshop_theme_preview_sheet.dart`、`app/lib/ui/pets/pet_settings_page.dart`、`app/lib/ui/fx/`、`app/lib/ui/theme/`、`app/lib/ui/wallpaper/` | `app/lib/workshop/`、`app/lib/state/market_stats.dart`、`app/lib/themes/`、`app/lib/pets/`、`app/lib/feel/`、`app/lib/state/appearance_state.dart` | `services/share-worker/src/workshop.ts`、`services/share-worker/src/pet-market.ts`、`app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/pet/`、`app/shaders/fx/` | 主题缓存键见 `app/lib/app.dart`；动效遵 `.agents/skills/flutter-motion/SKILL.md`；打包脚本 `app/tool/make_pet_pack.py` | `(cd app && flutter test test/workshop/ test/pets/ test/theme/ test/fx/)` |
| **文件与附件预览** | `app/lib/ui/files/files_page.dart` | `app/lib/state/attachments.dart`、`app/lib/media/` | `packages/dsh_client/lib/src/files_api.dart` | 本地文件路径由当前主机提供 | `(cd app && flutter test test/files/)` |
| **分享、论坛与匿名统计** | `app/lib/ui/share/`、`app/lib/ui/share_code/`、`app/lib/ui/share_hosted/`、`app/lib/ui/forum/forum_home_page.dart`、`app/lib/ui/community/` | `app/lib/share_code/conversation_redact.dart`、`app/lib/share_hosted/hosted_client.dart`、`app/lib/forum/`、`app/lib/usage/`、`app/lib/diagnostics/` | `services/share-worker/src/index.ts`、`infra/forum/` | 导出前必经脱敏打码；托管链接端到端加密（密钥仅在 `#k=`） | `(cd services/share-worker && npm test)` + `(cd app && flutter test test/share/ test/share_code/ test/share_hosted/ test/usage/)` |
| **自更新、打包构建与 CI** | `app/lib/ui/update/update_sheet.dart`、`app/lib/ui/update/update_launch_check.dart`、`app/lib/desktop/ui/first_run.dart`、`app/lib/desktop/ui/desktop_sidebar.dart` | `app/lib/state/update_state.dart`、`app/lib/update/` | `app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/update/`、`app/windows/runner/windows_installer.cpp`、`tooling/build-apk.sh`、`tooling/build-desktop.ps1`、`tooling/desktop/installer.iss`、`tooling/dev-run.sh`、`tooling/ohos/`、`.github/workflows/` | Android `targetSdk=28` + `useLegacyPackaging=true`；Windows 桌面端走 `assets["windows-x64"]` + Inno Setup 静默覆盖重启 | `python3 -m unittest discover -s tooling -p 'test_*.py'` + `(cd app && flutter test test/update/ test/desktop/)` + 看 `CI OK` |
| **多语言文案与用户指南** | 全局 `context.l10n` / `appL10n` | `app/lib/l10n/parts/` → `app/lib/l10n/gen/` | `docs/guide/`（含 `docs/guide/harmony/`）→ `app/assets/skills/dsh-go-guide/` | 内置 6 语（`zh`/`en`/`ja`/`ru`/`es`/`ko`）与三端原生同步，用户指南保持中英（非中文回退英文）；严禁手改生成物 | `python3 app/tool/l10n_merge.py --check && python3 app/tool/guide_sync.py --check` |

## 4. 架构护栏、生成链与 CI 分工

### 4.1 六条架构硬护栏

1. **状态单一 Owner 与语言/主题约束**：全局跨页状态一律放在 `app/lib/state/`，UI 仅通过 `ref.read(x.notifier).method()` 修改，不在 `ui/` 新造跨页状态。`appL10n` 非 `InheritedWidget`，widget 内优先用 `context.l10n`，不得在 `initState`/const 中缓存；新增主题维度须同步扩 `app/lib/app.dart` 的 `_themesFor` 缓存键。
2. **`ui/` 依赖方向棘轮**：`app/lib/ui/`（含 `app/lib/desktop/ui/`）可 import 任意目录；**UI 目录以外禁止 import `ui/` 或 `desktop/ui/`**（`app/lib/main.dart` 与 `app/lib/app.dart` 除外）。`app/test/arch/import_direction_test.dart` 维护只减不增的历史白名单，查看当前边运行 `cd app && dart run tool/import_graph.dart --edges`。
3. **生成物禁手改与按序生成链**：严禁手改 `app/lib/l10n/gen/`、`app/assets/skills/` 及 `app/tool/make_*.py` 产物。修改输入后运行对应生成器：
   - 界面文案：`app/lib/l10n/parts/`（`*_{zh,en,ja,ru,es,ko}.arb` 同步）→ `python3 app/tool/l10n_merge.py`（校验 `--check`）
   - 用户指南：`docs/guide/`（含 `docs/guide/harmony/`）→ `python3 app/tool/guide_sync.py`（校验 `--check`）
   - 回放查看器：`site/share/` → `python3 app/tool/make_replay_viewer.py`（校验 `--check`）
4. **三端平台分支与运行时边界**：
   - `androidSystemFeaturesProvider`（`app/lib/state/android_features.dart`）在鸿蒙上为 `false`；仅鸿蒙分支须判断 `operatingSystemProvider == 'ohos'`，iOS 共用安卓设置项用 `SettingSpot.iosToo`。
   - 鸿蒙改动**不得改变 Android 运行时字节与行为**（门禁 `tooling/ohos/run-gates.sh` 对照主线）；ArkTS 按严格模式写，改 `app/ohos/` 必跑 `tooling/ohos/check-arkts.sh`。
   - 新增共享通道时核对各平台的原生注册、系统能力和降级行为。
5. **协议双端对齐与危险操作**：改客户端、Bridge 或插件协议须同时检查对端与旧版本兼容；删除会话、权限、凭据等危险操作以 Host/引擎实际返回为准，失败返回稳定错误码，不静默吞掉；新增 Bridge 路由须同步 （分派 + `CAPABILITIES`）、[`docs/design/bridge-contract.md`](design/bridge-contract.md) 与 `packages/dsh_client/`。
6. **真机验证边界与文档防腐烂**：
   - 手机操控、PRoot/直接启动、APK 自更新、鸿蒙 HMS/后台/语音/卡片均须真机验证，桌面测试与 CI 不可替代。

### 4.2 CI 工作流分工（`.github/workflows/`）

| 分组 | 工作流 | 职责 |
|---|---|---|
| **通用 CI 与准入** | `ci.yml`、`pr-gate.yml`、`goldens.yml` | PR 按路径选择任务，主分支执行全部保留任务，由 `CI OK` 汇总。Flutter 用例范围见 `app/tool/ci_tests.py` 和伙伴分片。外部 PR 定时检查，截图按指定路径手动生成。 |
| **Android** | `release-apk.yml`、`phone-delay-benchmark.yml` | 手动构建 arm64 Release APK、可选 Debug APK 与 SHA256SUMS。手机操控延迟基准单独触发。 |
| **Windows** | `release-windows.yml` | 手动运行 `tooling/build-desktop.ps1`，生成 x64 便携 ZIP 与 Inno Setup 安装程序。 |
| **Agent Host 与上游同步** | `publish-agent-host.yml`、`upstream-watch.yml` | 发布独立主机包、检查上游更新 |
| **HarmonyOS** | `ohos-compile.yml` | 在 macOS 编译并上传 Dart AOT 产物。HAP 打包所需的运行时不在本仓库内。 |

在 GitHub Actions 中选择 **Build Android APK** 或 **Build Windows**，点击 **Run workflow**。版本号留空时使用 `app/pubspec.yaml`。两端均使用 GitHub 托管的 Runner，产物可从运行页面的 **Artifacts** 分别下载，保留 14 天。

Android 构建不嵌入仓库外的授权伙伴包。正式签名使用仓库 Secrets 中的 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS` 和 `ANDROID_KEY_PASSWORD`。四项均未配置时，使用 `ANDROID_DEBUG_KEYSTORE_BASE64` 或本次运行生成的临时调试签名。不同签名的 APK 无法互相覆盖安装。仅勾选 `upload_release` 且提供正式签名时才向已有的 `v<版本号>` Release 上传并替换同名文件。

> 完整本地验证命令见 [`CONTRIBUTING.md`](../CONTRIBUTING.md)。

## 5. 权威活文档索引

> 本节统一登记仓库长期维护的活文档。**`docs/design/` 根目录下的全部一级设计规范均在此登记**；鸿蒙专题规范统一登记在 [`docs/design/harmonyos/README.md`](design/harmonyos/README.md)。

### 5.1 工程、平台、运维与维护参考
- [`CONTRIBUTING.md`](../CONTRIBUTING.md) · [`docs/release.md`](release.md) · [`docs/changelog.md`](changelog.md) — 贡献与验证、发版流程、版本变更记录
- [`docs/i18n.md`](i18n.md)（[`i18n.en.md`](i18n.en.md)）— 界面文案与静态/增量国际化流程
- [`app/ohos/README.md`](../app/ohos/README.md) · [`tooling/ohos/README.md`](../tooling/ohos/README.md) · [`tooling/ohos/GATES.zh.md`](../tooling/ohos/GATES.zh.md) — 鸿蒙工程与全量门禁
- [`docs/maintenance/provider-quirks.md`](maintenance/provider-quirks.md) · [`docs/maintenance/runtime-invariants.md`](maintenance/runtime-invariants.md) · [`docs/maintenance/dsh022-saved-preset-migration.md`](maintenance/dsh022-saved-preset-migration.md) — 上游模型兼容怪癖、跨层运行时不变量与历史预设迁移
- [`docs/testing/device-probes.md`](testing/device-probes.md) · [`docs/phone-eval/README.md`](phone-eval/README.md) — 真机探针说明与手机操控评测基准
- [`docs/forum/deploy.md`](forum/deploy.md) · [`docs/ops/workshop-deploy.md`](ops/workshop-deploy.md) · [`services/share-worker/README.md`](../services/share-worker/README.md) · [`services/share-worker/docs/workshop-api.md`](../services/share-worker/docs/workshop-api.md) — 论坛、工坊与 Worker 运维部署

### 5.2 对外用户与生态作者指南
- [`docs/guide/README.md`](guide/README.md) · [`docs/guide/harmony/README.md`](guide/harmony/README.md) — App 双语用户指南（常规版与鸿蒙版，内置教学技能真源）
- [`docs/plugins/README.md`](plugins/README.md) · [`market/README.md`](../market/README.md) — 插件作者教程与插件市场
- [`docs/pets/README.md`](pets/README.md) · [`docs/live2d/README.md`](live2d/README.md) — 宠物包与 Live2D 伙伴素材作者指南
- [`packages/dsh_client/README.md`](../packages/dsh_client/README.md) · [`packages/dsh_remote/README.md`](../packages/dsh_remote/README.md) · [`packages/dsh_tavern/README.md`](../packages/dsh_tavern/README.md) — 核心包入口

### 5.3 设计与协议规范登记表（`docs/design/` 全量登记）
- **桥接与原生插件**：
  - [`docs/design/bridge-contract.md`](design/bridge-contract.md) — Bridge `/dsh-go/v1/*` HTTP/WS 协议契约
  - [`docs/design/multi-backend-agents.md`](design/multi-backend-agents.md) — 外部 Agent 的主机所有权、事件顺序、输入与取消、ask_dsh
  - [`docs/design/native-plugins-protocol.md`](design/native-plugins-protocol.md) — 原生插件协议 v1（清单/调用/流/媒体/文件）
  - [`docs/design/native-plugins-views.md`](design/native-plugins-views.md) — 声明式插件视图 DSL、组件与预算规格
  - [`docs/design/dsh-ui-live-cards.md`](design/dsh-ui-live-cards.md) — 模型交互卡（dsh-ui v2）：本地重算、公式、函数图、题目、表单、计时器与清单
  - [`docs/design/dsh-ui-rich-replies.md`](design/dsh-ui-rich-replies.md) — 可视化回复：流式出卡、散点/雷达/仪表/热力/堆叠图、全屏放大、HTML 小应用（dsh-app）
  - [`docs/design/plugin-seams.md`](design/plugin-seams.md) — 原生插件座位规划、Web 岛屿与插件市场集成
  - [`docs/design/plugin-config.md`](design/plugin-config.md) — 插件配置 Schema 读写与安全字段编辑
- **手机操控与跨端**：
  - [`docs/design/phone-control.md`](design/phone-control.md) — 手机操控安全门、浮层、特权背景屏与技能录放
  - [`docs/design/phone-runtime.md`](design/phone-runtime.md) — 手机操控运行时契约（含 Kotlin 单测解析的可执行 JSON 示例）
  - [`docs/design/desktop.md`](design/desktop.md) — Windows 桌面版架构、独立主机、Noise 网关配对、防火墙与宽屏界面
  - [`docs/design/harmonyos/README.md`](design/harmonyos/README.md) — 鸿蒙宿主、运行时、平台通道与语音专题总索引
- **伙伴、社交、酒馆与桌宠**：
  - [`docs/design/companion.md`](design/companion.md) — 伙伴小屋、记忆、通知留意、常驻与适配契约
  - [`docs/design/companion-social.md`](design/companion-social.md) — 伙伴门廊社交、盲信箱与串门协议
  - [`docs/design/whale-island.md`](design/whale-island.md) — 鲸屿 3D 盒庭与认领机制
  - [`docs/design/roleplay.md`](design/roleplay.md) — 酒馆 Roleplay 兼容、代理与界面规格
  - [`docs/design/pets.md`](design/pets.md) — 桌宠精灵包格式、动作与悬浮交互
- **语音、媒体、外观与动效**：
  - [`docs/design/voice-speech.md`](design/voice-speech.md) — 语音输入、实时通话、TTS/ASR 与流式字幕
  - [`docs/design/media-generation.md`](design/media-generation.md) — 媒体生成模型目录、协议头与预算规格
  - [`docs/design/theme-packs.md`](design/theme-packs.md) — 主题包、字体与外观扩展规格
  - [`docs/design/libraries-fx.md`](design/libraries-fx.md) · [`docs/design/polish-guide.md`](design/polish-guide.md) — 着色器特效库与界面动效/打磨规范
- **分享、工坊、更新与统计**：
  - [`docs/design/sharing.md`](design/sharing.md) — 分享码脱敏导出与端到端加密托管链接
  - [`docs/design/workshop.md`](design/workshop.md) — 创意工坊客户端与 Worker 接口设计
  - [`docs/design/delta-update.md`](design/delta-update.md) — Android 增量更新包与自更新安装校验
  - [`docs/design/usage-metrics.md`](design/usage-metrics.md) — 匿名使用统计日账本与 Worker 上报报表
