# 开发规范（2026-12-04 起，主人定）

照标准 GitHub 流程走，替换以前工作室手册里的 GitHub 规矩。

## 1. 仓库
- 私有仓库 gaohaijuan/sweet-triple（本机 /home/dev/sweet-triple 的远端叫 sweet）。master 是唯一主干，始终能跑。
- 远端 github（gaohaijuan/candyhouse）是公开仓库，不往里推私有内容。

## 2. 一件事一个分支、一个 PR
- 从最新 master 开 `claude/<主题>-<月日>` 分支 → 提交 → `git push -u sweet <分支>` → `gh pr create`。
- PR 标题写 `类型(范围): 说明`（中文）；正文写“改了什么 / 怎么验证的（命令和数字）/ Closes #n”。
- CI 绿了 `gh pr merge --squash --delete-branch`，本地 master `git pull`。
- 一件能单独验收的事做完就开 PR 合并，不攒大 PR，不混无关改动；规则或数值的文档和代码放同一个 PR。

## 3. 检查
- CI（.github/workflows/ci.yml）只在向 master 提 PR 时跑 8 组秒级逻辑测试，3 分钟内。
- 合并前本地全量 39 组测试必须全绿（splash_tests 偶发超时按惯例单独重跑）。

## 4. Issue
- 审查、回归、真机测试发现的问题开 issue，标题前标 [P1]/[P2]/[P3]，写现象、复现、期望、验收标准，附带提交号的源码链接。
- PR 用 `Closes #n` 关闭。

## 4a. 测试归 Dots 机器人（主人 2026-12-06 定，各游戏统一）
- 试玩、真机、回归、点测一律由主人安排本机 Codex 的 Dots 机器人做，测完把问题写进本仓库 GitHub issue。
- 不再派 Orca 里的 Codex 测试，也不让 AI 一关一关点着玩。
- 要测什么，就开一个「测试请求」issue（模板 .github/ISSUE_TEMPLATE/test.md），写清楚：
  - 测试目标；
  - 版本号、versionCode 和提交号；
  - 关卡或页面，并附一个新档能到的备选；
  - 按重要程度排好的指标；
  - 规则：用不用道具、能不能点付费和广告、不登录、不清档；
  - 报告格式。
- Dots 回报后照 issue 修，提交或 PR 用 `Closes #n` 关闭。
- 本地全量测试和 CI 照旧由开发者跑。改画面时出网页包截图自查一眼可以，不算测试。

## 5. 发版
- 送审的包打 tag `v主.次.修`，GitHub Release 写构建号（versionCode）和这一版改了什么。
- versionCode 每次打包 +1；版本号规则见 AGENTS.md。

## 6. 不提交
- 构建产物、.godot 缓存、原图、任何密钥和签名文件（签名密码在 Windows DPAPI，从不打印）。
