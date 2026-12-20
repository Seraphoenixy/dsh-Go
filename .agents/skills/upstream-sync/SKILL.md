---
name: upstream-sync
description: Track and integrate upstream changes into the standalone Agent Host fork, then verify the merge base, excluded paths and imports.
---

从 `upstream`（`ccch1mneyyy/dsh-Go`）同步到本项目。路径规则见 [policy.json](../../../tooling/upstream/policy.json)，分类与检查见 [upstream_sync.py](../../../tooling/upstream_sync.py)。

## 基线与范围

工作树有未提交改动时保留原状，在独立工作树操作。未经授权不提交、不推送。仅评估时执行以下命令中的抓取、查询和预演，跳过切换、快进、建分支及合并。

```powershell
git fetch --filter=blob:none origin main
git fetch --filter=blob:none upstream main
git switch main
git merge --ff-only origin/main
$target = git rev-parse upstream/main
$base = git merge-base HEAD $target
python -B tooling/upstream_sync.py --dry-run --target $target
git log --reverse --oneline "$base..$target"
git diff --no-renames --name-only $base $target
```

快进失败时先处理分叉，保留本地领先提交。默认预演要求策略基线等于实际合并基点。基线不符时检查抓取深度、分支与历史，禁止改写策略绕过检查。`--base` 仅用于复查历史区间。预演输出截断，完整路径以 Git 为准。目标已是祖先时无需再次合并。

## 先审提交，再审路径

逐提交确认功能、依赖和对应测试。优先纳入独立 Agent Host、外部 Agent、通用客户端、受支持平台和安全修复。DSH 账号与引擎专属改动单独评估。跳过依赖已移除的 Bridge、插件、插件门控 Root、插件 MCP 共享和已撤销的构建链。检查共享入口、依赖、资源、测试和生成物中的连带变更。

- `removed` 路径禁止回流。`removed_keep` 中的保留文件优先，按 `fork_owned` 审查。路径以斜杠结尾时匹配目录，含星号时使用区分大小写的通配匹配。
- `fork_owned` 按差异块适配。保留 Claude Desktop 与 Codex 原生会话目录、删除与归档语义、按 cwd 分组、独立 Host 目录来源及 Windows/Android 托管构建。后端包从本项目脚本再生成。翻译仅合并分片后再生成。
- `shared` 仅在所属功能及依赖均纳入时执行三方合并。`unclassified` 逐项判定。新增排除范围时更新路径、导入规则和测试，保留仍在使用的通用代码。

## 合并与验收

```powershell
git switch -c "codex/upstream-$(git rev-parse --short $target)" main
git merge --no-ff --no-commit $target
```

常规合并保留两个父提交。若多数提交内容需排除，先确定每个提交的取舍，改用 `git merge --no-ff --no-commit -s ours $target` 建立待合并状态，再按时间顺序应用获准差异。此方式初始树不含任何上游改动，必须逐项核对纳入清单。对交叉文件使用 `git diff --full-index <父提交> <提交> -- <明确路径>` 的原始字节交给 `git apply --3way`，避免整文件覆盖。禁止常规 rebase、cherry-pick 或目录级自动取本地版本。

```powershell
python -B tooling/upstream_sync.py --apply-removed --dry-run
git diff --name-only --diff-filter=U
git diff --cached --name-status HEAD
```

确认预览只包含应排除的已跟踪文件后，按需执行 `--apply-removed`。手动处理冲突并按明确路径暂存。核对所有暂存项、未暂存改动及稀疏检出范围外的文件。将 `last_synced_upstream_sha` 更新为 `git rev-parse MERGE_HEAD` 的完整值，与本次合并一起提交。该值表示已审查到的提交，暂缓项需要按原提交另行评估。

```powershell
python -B tooling/test_upstream_sync.py
python -B tooling/upstream_sync.py --check-guard
python -B app/tool/l10n_merge.py --check
python -B tooling/check_docs_hygiene.py
git diff --cached --check
```

翻译变动先运行 `python -B app/tool/l10n_merge.py`。按改动范围运行 Flutter 分析与相关测试、Dart 包分析与相关测试、Agent Host 定向测试。修改打包脚本或依赖时补验受影响平台构建。CI 在完整检出中执行路径和导入检查。

合并提交记录 `Upstream-Sha: <完整 SHA>`、纳入、暂缓及排除项、验证命令和结果。提交后检查 `git merge-base HEAD $target` 等于目标，运行 `python -B tooling/upstream_sync.py --dry-run --target $target` 确认零差异。快进本地 main 后清理本次同步分支。仅在用户授权后推送 origin，禁止推送 upstream。
