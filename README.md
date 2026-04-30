# harness

> A Claude Code skill that applies **harness engineering** — Constitution + verification gates + silent context management — via `/harness`.

[![version](https://img.shields.io/badge/version-1.0.1-blue)](https://github.com/wenyupapa-sys/harness/releases)
[![tests](https://img.shields.io/badge/bats-40%2F40-green)](#testing)
[![license](https://img.shields.io/badge/license-MIT-green)](LICENSE)

---

## 为什么有这个 skill

长会话 Claude Code 会**漂移**：忘记原始目标 / 累积未验证的声明 / 上下文爆掉后质量崩塌。

这个 skill 把 agent-harness 工程文献（Anthropic / Cognition / AutoHarness / learn-harness-engineering）里的三件方法论封装成一份**会话契约**：

1. **① Constitution 声明** — 显式 goal / context 预算 / verification 标准 / 升级规则，写盘锁定
2. **③ Verification 强制门** — 任何"测试过了 / 文件写了 / bug 修了"都必须有 evidence 命令支撑，失败必须 STOP
3. **④' 静默 context 管理** — 每个里程碑外置状态到磁盘，~75% context 静默 flush + `/compact`

设计哲学：**evidence before assertions**，不允许 hallucinated success。

---

## 快速开始

### 安装

```bash
git clone https://github.com/wenyupapa-sys/harness ~/.claude/skills/harness
```

**v1.1 sibling skill setup**: `harness-restore` ships as a sibling skill outside `harness/`. After cloning, link it:

```bash
ln -s ~/.claude/skills/harness/sibling-skills/harness-restore ~/.claude/skills/harness-restore
```

或者直接 cp（如果不想要 symlink）：

```bash
cp -R ~/.claude/skills/harness/sibling-skills/harness-restore ~/.claude/skills/harness-restore
```

This makes `/harness-restore` available as a Claude Code slash command.

依赖：`bash 3.2+`、[`bats-core`](https://github.com/bats-core/bats-core)（仅测试需要）、[`shellcheck`](https://www.shellcheck.net/)（仅开发需要）、`timeout`（GNU coreutils；macOS `brew install coreutils` 后用 `gtimeout` 自动 fallback）。

### 使用

新开 Claude Code 会话，输入：

```
/harness
```

Claude 会问 4 个 Constitution 问题（每个都有默认，按 Enter 5 秒过完），然后整个会话都会按契约工作。会话状态落盘到 `~/.harness/sessions/<session-id>/`。

### 查看会话健康度

```bash
~/.claude/skills/harness/bin/harness-status
```

输出 session id / goal / 里程碑数 / verification 通过率 / drift 状态。

---

## 当前能力（v1.0.1）

- `SKILL.md` —— 5 步操作契约（preamble / Constitution 提问 / 稳态规则 5 条 / 失败模式 / 会话收尾）
- `bin/` 5 个强制点脚本（共 333 行 bash）：

| 脚本 | 作用 |
|---|---|
| `harness-init` | 创建会话目录 + 4 个空状态文件 |
| `harness-checkpoint <summary>` | 追加里程碑到 `timeline.jsonl` |
| `harness-verify <claim> <evidence-cmd>` | 跑证据命令，记录 PASS/FAIL，**透传退出码**（fail 必须 STOP） |
| `harness-compact-prep` | compact 前合并 policy + 最近 20 milestones + 最近 3 verifications 到 `externalized.md` |
| `harness-status` | 会话健康摘要（含 drift 检测） |

- `templates/policy.md.tmpl` —— Constitution 模板（6 个占位符）
- `test/` —— 40 个 bats 单元测试 + 1 个 smoke 端到端
- `docs/v1-ship-evidence.md` —— 真实生产会话当 ship evidence（4.5 小时 BIRD SQL 研究 / 11 milestones / 4 verifications）

### 状态文件目录结构

```
~/.harness/sessions/<id>/
├── policy.md          # ① Constitution（写完即 read-only）
├── timeline.jsonl     # 每个里程碑一行 JSON（append-only）
├── verifications.md   # 每个证据一段 markdown（append-only）
├── externalized.md    # compact 恢复包（每次 compact-prep 覆写）
└── .session-start     # Constitution 锁定时间戳（v1.0.1: SKILL.md 在 policy.md 写完后才打）
```

### 退出码契约（`harness-verify` 是关键）

| Exit | 含义 | Claude 应做 |
|---|---|---|
| 0 | PASS | continue |
| 1 | session dir / IO 错 | retry once；仍失败 STOP |
| 65 | `harness-verify` 自身参数错（EX_DATAERR） | STOP，问用户 |
| 124 | evidence-cmd 超时（30s） | 当 FAIL，STOP |
| 127 | evidence-cmd 不存在 | log + STOP |
| 其它 | evidence-cmd 自身非 0 | FAIL，STOP，记 blocker checkpoint |

---

## 路线图

### ✅ v1.0.1（2026-04-30 ship）

- 显式 `/harness` 触发
- 4 问 Constitution + 默认值
- 5 个 bash 脚本 + 40 个 bats 测试
- drift detection（v1.0.1 修复假阳性）
- append-only timeline / verifications
- 静默 `/compact` via `harness-compact-prep`
- 真实生产会话作为 ship evidence

### ✅ v1.1.0（2026-04-30 ship）

- `/harness-restore <old-id>` —— 跨会话 fork（新 session-id，引用旧的 Constitution + 旧的 last state 当 starter pack）
- `harness-status --rubric` —— 自动算 2 维客观分（verification rigor / reliability），无主观打分
- 真实生产会话作为 ship evidence（fork 自 54915-1777521757 BIRD 会话）
- 新增 sibling skill 目录 `~/.claude/skills/harness-restore/`
- 49/49 bats（v1.0.1 40 + restore 6 + rubric 3）

### 🟡 v1.2（计划）

- [ ] LLM-judge eval（v1.1-B was cut；恢复并完善）
- [ ] git branch mismatch warning（gstack 同款；harness-restore 检测到旧 session 的 branch ≠ 当前时提醒）
- [ ] `harness-status --rubric --json` 输出（供工具消费）
- [ ] 多跳 fork 链（A→B→C 跟踪 `restored-from-restored-from-...`）—— 仅在 dogfood 反馈需要时做

### 🔵 v2.0（计划）

- [ ] **PreCompact hook** —— Claude Code hooks API 原生注入"Read externalized.md"指令（去掉对 Claude 自律的依赖）
- [ ] **自动触发**（Q2-B 路线）—— 检测到长任务 / 多文件改动 / agent 代码 / skill 设计时自动 `/harness`，不再依赖用户手动调用
- [ ] **Constitution amendment** —— 会话内修订 Constitution（当前必须重新跑 `/harness` 开新会话）

### ⚪ 已知 v1 限制（spec §11）

- DQ1: context ≈ 75% 是 Claude 的自我估算（看 system reminder 信号），等 Anthropic ship token-count API 后切换
- DQ2: `harness-verify` 只支持单证据命令；多证据 OR 等 dogfood 反馈
- DQ3: Constitution 中途无法修订；要修就 `/harness` 开新会话
- DQ5: "milestone" 由 Claude 主观判断（"任何值得 checkpoint 的 sub-task"）；没有强制粒度

---

## 借鉴归属（pattern only，无代码 fork）

| 来源 | License | 借了什么 |
|---|---|---|
| [walkinglabs/learn-harness-engineering](https://github.com/walkinglabs/learn-harness-engineering) | 未验证（仅借结构 + 字段名） | `policy.md` 四节布局；status 枚举（`not_started / in_progress / blocked / passing`）；"一次只一个 in_progress" 不变量；`externalized.md` 借鉴 `session-handoff.md` |
| [aiming-lab/AutoHarness](https://github.com/aiming-lab/AutoHarness) | MIT | "Constitution" 命名 + read-only 不变量 |
| [obra/superpowers](https://github.com/obra/superpowers) | Apache 2.0 | YAML frontmatter 格式；evidence-before-claim 哲学；plan/policy 结构 |
| [garrytan/gstack](https://github.com/garrytan/gstack)（社区版） | MIT | bash 脚本风格；append-only JSONL；`~/.gstack/sessions/` 目录布局 |
| Anthropic engineering blog（[harnesses](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents) / [context engineering](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents)） | n/a | session policy + verification + context budget 概念框架 |

NotebookLM 上还有 36 份 source（包括 SWE-agent / OpenHands / 12-factor-agents / Cognition / Augment Code / Cursor / Aider 等论文与博客）做思路对照，但**没有代码 fork**，全是 pattern-only。

---

## 测试

```bash
bats test/unit/    # 40 单元测试，~30s
test/smoke.sh      # 端到端，~10s
shellcheck bin/*   # 零 finding
```

ship-gate（spec §9.4，5/5 全过）：

1. ✅ bats 40/40 pass
2. ✅ smoke.sh exit 0
3. ✅ shellcheck 零 error
4. ✅ `docs/v1-ship-evidence.md`（真实生产会话）
5. ✅ SKILL.md frontmatter 解析 + `/harness` trigger 在

---

## 项目历史 / 怎么造出来的

整个 skill 在一个 Claude Code 会话里走完 **brainstorm → spec → plan → 实施 → ship → push** 全链路：

1. **brainstorming**（superpowers skill）→ 442 行 spec 落到 `docs/2026-04-30-harness-skill-design.md`，含 10 条锁定决策 + 5 处自审 fix
2. **writing-plans**（superpowers skill）→ 1100 行 12-task TDD 计划落到 `docs/2026-04-30-harness-skill-plan.md`
3. **subagent-driven-development**（superpowers skill）→ 4 次 batched 实施 dispatch（haiku + sonnet 混搭），13 个 commit
4. **真实 dogfood**（4.5 小时 BIRD SQL 研究）→ 抓出 drift detection 假阳性 → v1.0.1 修复

实际开发耗时：约半天。所有 verification gate 真实运行，无 hallucinated success。

---

## License

MIT © 2026 wenyupapa. See [LICENSE](LICENSE).
