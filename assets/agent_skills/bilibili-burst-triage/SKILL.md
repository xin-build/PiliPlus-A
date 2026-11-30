---
name: bilibili-burst-triage
description: 当账号遭遇消息爆炸（短时间内产生大量未读评论、@ 提及或私信）需要高效多线程批量排查与分片并发回复时使用此技能。
---

# 消息爆炸应急并发分片处理 SOP

当未读通知/私信数量突增（通常 >= 15 条，或用户明确指令“批量/多线程处理消息”）时，**切勿在主上下文里串行一条条死扛调用发送接口**，应按以下 SOP 执行：

1. **先盘点水位**：调用 `bili_get_notifications` 与 `bili_get_dm_sessions_and_history` 掌握各频道未读积压总量。
2. **按会话/楼层安全分片 (`dispatch_burst_replies`)**：
   - 调用 `dispatch_burst_replies(sources: ["reply", "at", "dm"], max_items: 40, concurrency: 4, extra_instruction: "...")`；
   - 运行时调度器会自动按 `(talkerMid / rootReplyId)` 一致性哈希分桶到独立 Worker 协程中并发推理、全球统一令牌桶节流投递，并对 `ProcessedEventLedger` 写入幂等锁，确保**同一粉丝连发多条消息由同一 Worker 合并精准作答，绝不重发或撞车**。
3. **事后审计复盘**：
   - 将并发批次成功数、跳过垃圾条数与重点需人工介入的长私信汇总汇报给用户，并将典型粉丝画像写入 `memory_write`。
