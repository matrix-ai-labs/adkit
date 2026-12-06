# Server-Side Verification (S2S)

**English** | [简体中文](zh-CN/server_side_verification.md)

`RewardEarned` indicates that the client SDK fired its reward callback. For tamper-resistant rewards, verify a one-time ticket on your backend via ad network S2S callbacks.

## Recommended Flow

1. **Issue ticket**: Before showing an ad, your app requests a one-time `ticket_id` from your backend (enforcing daily limits).
2. **Pass via SSV**: Pass `ServerSideVerification(userId: uid, customData: ticketId)` to `AdKit.instance.showRewarded(...)`.
3. **Verify callback**: The ad network sends an S2S callback to your backend containing `trans_id`, `user_id`, `customData` (`ticket_id`), and a cryptographic signature.
4. **Idempotent grant**: Your backend verifies the signature, deduplicates by `(network, trans_id)`, transitions the ticket from `issued` to `granted`, and credits the user.
5. **Confirm on client**: When `session.outcome` returns `RewardEarned`, the app polls your backend for the ticket status.
