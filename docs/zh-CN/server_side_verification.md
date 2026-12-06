# 服务端回调验签（S2S）

[English](../server_side_verification.md) | **简体中文**

`RewardEarned` 仅表示客户端 SDK 触发了激励回调。为了防止客户端篡改或刷奖，建议结合广告平台的服务端回调（S2S）在你的业务后端校验一次性凭据（ticket）。

## 推荐流程

1. **签发凭据**：在展示广告前，客户端向你的业务后端请求一个一次性的 `ticket_id`（可在后端同时校验每日次数限制）。
2. **通过 SSV 透传**：将 `ServerSideVerification(userId: uid, customData: ticketId)` 传入 `AdKit.instance.showRewarded(...)`。
3. **校验回调签名**：广告平台会向你的业务后端发送 S2S 回调，其中包含 `trans_id`、`user_id`、`customData`（即 `ticket_id`）以及加密签名。
4. **幂等发放奖励**：业务后端验证签名合法性，按 `(network, trans_id)` 做幂等去重，将凭据状态从 `issued` 流转为 `granted`，并为用户发放权益。
5. **客户端确认**：当 `session.outcome` 返回 `RewardEarned` 时，客户端向业务后端轮询确认该凭据的状态。
