# 甜蜜三连 / Candy House（Godot 4.7.2）

- 开发流程照 docs/dev_process.md：`claude/<主题>-<月日>` 分支 → PR → CI 绿 → squash 合并；问题走 GitHub issue；送审打 tag 发 Release。不再按工作室手册的旧规矩。
- 设计与数值：docs/full_game_plan.md（经济、广告、新手期）、docs/candy_house_design.md（糖果屋与庭院）、docs/baseline-audit.md（工作室基准 61/62 自查）。
- 美术一律交 Codex 用 image_gen 出图，不用代码画图；视觉以主人验收为准。
- 出图模型一律 `gpt-6-luna`、推理档 `low`（命令加 `-m gpt-6-luna -c model_reasoning_effort=low`；gpt-6.2-sol、astra 作废，主人 2026-12-06）。提示词用英文，Codex 回复用中文。
- 桌面试玩交付规则见 AGENTS.md。
