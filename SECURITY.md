# Security

Security notes for the BotPass contracts: what each does, the trust model, the
adversarial review, and the pattern-level review notes. Written for a reviewer, not as
marketing.

- **Scope:** the five first-party contracts under [`src`](src) — `BotPass` (v1, ETH),
  `BotPassERC20` (v2, pay-in-ERC20), `BotPassTiers` (v3, tiered plans),
  `BotPassReferral` (v4, referral + pull payments), `BotPassNFT` (v5, the pass IS an
  ERC-721). Dependencies (`lib/`) are out of scope.
- **Last reviewed:** F1 pass, 2026-07-08.
- **Prior hardening:** F0 added fuzz + invariant tests, coverage and CI.

> ⚠️ **Portfolio / testnet posture.** These are learning/portfolio contracts. The
> `owner` is fully trusted (sets price, withdraws funds). Not audited for mainnet value.

## Verification performed

| Check | Result |
|---|---|
| `forge test` | **76 passed, 0 failed** (unit + fuzz + 3 invariants) |
| Automated static analysis (Slither, etc.) | **Not run** — no report exists for this repo; manual review only |
| Manual adversarial review (5 contracts) | No High/Medium |

## Trust model

- **`owner`** is trusted: it sets `price`/plans and withdraws the accumulated funds.
  It cannot touch a subscriber's access rights or steal a referrer's accrued balance
  (referral balances live in a per-address `pending` map, withdrawn by pull).
- **Subscribers** only ever pay for their own access; overpayment (`msg.value > price`)
  is kept by the contract and withdrawn by the owner — a documented, intentional choice,
  not a loss vector for third parties.

## Adversarial review

- **Payment / access accounting.** Every variant computes the new expiry as
  `max(currentExpiry, block.timestamp) + period`, so paying while still active *extends*
  (never truncates) and paying after expiry restarts from now. No path lets a subscriber
  get access without paying `>= price`.
- **Reentrancy.** `BotPassReferral.claim()` is the only value-out path reachable by a
  non-owner. It follows checks-effects-interactions (`pending[msg.sender] = 0` **before**
  the external `call`) **and** carries a `nonReentrant` lock — belt and suspenders. The
  In `BotPassReferral` the owner collects its share through the same `claim()` (there is
  no separate `withdraw()`); in the other contracts the owner `withdraw()` paths send to a
  trusted `owner` and hold no post-call state.
- **ERC-20 leg (`BotPassERC20`).** Uses `SafeERC20` (`safeTransferFrom`/`safeTransfer`),
  so non-standard tokens (USDT-style, no bool returned) work, and a token that returns
  `false` reverts the whole call — the v2.1 fix over the earlier hand-rolled `bool ok`
  check, which would have reverted on USDT-style tokens. Covered by
  `test_SafeERC20_WorksWithNoReturnValueToken` and `test_SafeERC20_RevertsOnFalseReturn`.
- **Referral math.** `commission = msg.value * referralBps / 10000`, `referralBps`
  hard-capped at 5000 (50%) in `_setBps`, self-referral blocked
  (`referrer != msg.sender`), rounding dust flows to the owner — no way to mint free
  commission or over-credit.
- **NFT variant.** `renew` uses OZ v5 `_requireOwned` (reverts on nonexistent token);
  access travels with the token on transfer, by design.

## Pattern-level review notes

No automated static analysis (Slither, Mythril) has been run on these contracts. These
are the patterns such tools typically flag, reviewed manually and accepted by design:

| Pattern | Verdict |
|---|---|
| `block.timestamp` comparisons (subscription/expiry comparisons) | **Accepted by design.** Subscription windows are hour-to-day scale; ~12s validator drift is irrelevant to "is this pass still valid". |
| Low-level `call` (`owner.call{value:}` / `msg.sender.call{value:}` in withdraw/claim) | **Intentional.** The recommended ETH-send pattern with an explicit success check; the reentrancy-sensitive one (`claim`) is CEI + `nonReentrant`. |
| State variables that could be `immutable` (`owner`, `period`, `token`) | **Gas optimization, not a defect.** These are set once and never change; marking them `immutable` would save gas. **Not applied** — the contracts are already verified on Sepolia and this pass does not re-cut verified bytecode for a gas nitpick. |
| Underscore-prefixed parameter names (`_newPrice`, `_bps`) | Cosmetic. |

## Residual risks (known, accepted)

1. **Owner trust** — full administrative/withdrawal power sits with `owner`; a compromised
   owner key can drain accumulated fees (never subscriber access or referral balances).
2. **Overpayment** — `msg.value > price` is retained; front-ends should send exact value.

## Reporting

Personal portfolio project — open an issue or contact the author rather than disclosing
publicly.
