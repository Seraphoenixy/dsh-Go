---
name: upstream-sync
description: Track, triage, merge, and guard against DSH regressions when syncing changes from upstream (ccch1mneyyy/dsh-Go) into this fork. Use when checking upstream updates, merging an upstream release, updating tooling/upstream/policy.json, or running the no-DSH regression guard.
---

执行本仓库从上游 `upstream`（`ccch1mneyyy/dsh-Go`）的增量同步与防回流校验。策略配置与脚本真源为 [policy.json](../../../tooling/upstream/policy.json) 与 [upstream_sync.py](../../../tooling/upstream_sync.py)。

## 前置条件

1. 工作树无未提交改动；若存在未提交改动，先完成分批提交固定当前 fork 基线。
2. 仓库启用 `blob:none` partial clone 与 `sparse-checkout`。对比阶段仅使用 `git diff --name-only` 与 `upstream_sync.py --dry-run`，避免拉取已删除平台目录的大文件对象。
3. 首次同步前建议启用：`git config rerere.enabled true` 与 `git config merge.conflictStyle zdiff3`。

## 同步流程

1. **拉取上游并预演分类**
   ```powershell
   git fetch upstream
   python -B tooling/upstream_sync.py --dry-run
   ```
   按输出核对四类变更：
   - `removed`：已彻底删除的 DSH 专属或平台目录/文件，合并时自动丢弃。
   - `fork_owned`：入口、交叉文件及 fork 独占修改，按 hunk 人工审查，仅保留非 DSH 改动。
   - `shared`：保留的通用模块，正常三方合并。
   - `unclassified`：确认归属，必要时补充至 `tooling/upstream/policy.json`。

2. **创建同步分支并合并**
   - 常规同步使用 `merge --no-ff`（保留真实 `merge-base`，配合 `rerere` 复用冲突解析）；`cherry-pick` 仅用于紧急安全修复。
   ```powershell
   $sha = (git rev-parse --short upstream/main)
   $date = Get-Date -Format "yyyyMMdd"
   git checkout -b "sync/upstream-$date-$sha" main
   git merge --no-ff upstream/main
   ```

3. **清理已删除路径冲突并人工审查交叉改动**
   - 先预览待删除项，确认无误后执行清理：
   ```powershell
   python -B tooling/upstream_sync.py --apply-removed --dry-run
   python -B tooling/upstream_sync.py --apply-removed
   ```
   - `removed_keep` 白名单中的纯通用助手文件不会被自动删除。
   - 手动解决 `fork_owned` / `shared` 冲突；不自动重新引入已删除的 DSH 专属能力或对已删目录设置宽泛 `merge=ours`。
   - 若上游新增了 DSH 专属目录/模块且需移除，同步更新 `tooling/upstream/policy.json` 的 `removed` 与 `removed_import_patterns`。
   - 第三方依赖（`pubspec.lock`、`package-lock.json`）升级时仅审阅本项目实际调用的公开接口变化。

4. **更新基线 SHA**
   - 合并完成后，将 `tooling/upstream/policy.json` 中的 `last_synced_upstream_sha` 更新为本次合并的 `upstream/main` 短 SHA。

5. **验收门禁（合并回 `main` 前执行）**
   ```powershell
   python -B tooling/test_upstream_sync.py
   python -B tooling/upstream_sync.py --check-guard
   python -B app/tool/l10n_merge.py --check
   ```
   - Dart / Flutter 静态检查与受影响单测（本机 SDK 路径若不在 `PATH`，使用 `D:\projects\clash-halo\.tools\flutter\bin\`）：
     - `app/`：`flutter analyze --no-pub lib` 及受影响 `flutter test --no-pub ...`
     - `packages/dsh_client/`：`dart analyze`
   - Node 测试（无 `bridge` parity 测试）：
     - `node --test runtime/tests/agent-host-*.test.mjs`（定向受影响集）
   - 若涉及 `app/lib/l10n/parts/*.arb` 变更，先重跑 `app/tool/l10n_merge.py` 再校验。
   - 若涉及打包脚本或依赖升级，补跑 Windows / Android 构建验证。

6. **合并提交信息**
   - 在合并提交说明中记录以下三项事实：
     - `Upstream-Sha: <sha>`
     - 未纳入的 DSH 专属上游改动摘要
     - 实际执行的验证命令与结果

## 禁用项

- 不向 `upstream` 推送。
- 不将全量 `rebase` 或常态 `cherry-pick` 作为上游同步主线。
- 不在未确认前恢复已删除的 DSH 运行时、补丁链或平台构建目录。
