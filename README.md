# BotPass — On-chain subscription passes for trading-signal bots

> Pay in crypto → get a time-based access pass → your off-chain bot checks
> `isActive()` on-chain before sending signals. The pass is an **ERC-721 NFT**,
> so access is transferable and resellable.

A from-scratch Solidity project built in five incremental versions (native ETH →
ERC-20 → tiered plans → referrals → NFT passes), each one adding a real concept and
its own test suite. **76 Foundry tests, all green** — unit, fuzz, reentrancy-attack
simulations and stateful **invariant** tests. Includes a deploy script for Ethereum +
L2 testnets, CI, and a zero-build dApp frontend.

| | |
|---|---|
| **Language** | Solidity `0.8.24` |
| **Tooling** | Foundry (forge), OpenZeppelin v5, SafeERC20 |
| **Tests** | 76 passing — unit, fuzz, reentrancy sims, 3 stateful invariants |
| **Coverage** | ~90% functions, 100% on the payment-splitting contract |
| **CI** | GitHub Actions — build, full test suite, gas snapshot, coverage |
| **Networks** | Sepolia (verified) · Base Sepolia · Arbitrum Sepolia |
| **Frontend** | Single-file dApp, ethers.js v6 (CDN + SRI), no build step |

---

## Why this exists

I build off-chain trading/signal bots (Telegram). Gating them with a database +
manual payments is fragile and centralized. BotPass moves the **access control
on-chain**: the customer pays the contract, the contract is the source of truth,
and the bot just asks `isActive(tokenId)` before doing anything. No payment
processor, no trust in my own DB. This is the **on-chain contract + off-chain
agent** combo — the part most signal-bot sellers don't have.

## Architecture

```
   Customer wallet                BotPassNFT (on-chain)             Off-chain bot
  ───────────────                ────────────────────             ─────────────
   subscribe() + ETH  ───────▶   mint ERC-721 pass
                                 expiresAt[tokenId] = now+period
                                                                   isActive(id)? ──┐
   owns NFT  ◀──────────────────  (access lives in the NFT)                        │
                                 isActive(id) / timeLeft(id)  ◀────────────────────┘
                                                                   true → send signal
   owner: withdraw()  ◀────────  accumulated ETH
```

Access is keyed by **`tokenId`, not wallet** — so a pass can be transferred or sold
on a secondary market and the access travels with it.

## Contracts (incremental versions)

| Version | File | Concept introduced | Tests |
|---|---|---|---|
| v1 — Native ETH | [`src/BotPass.sol`](src/BotPass.sol) | payments, mappings, time, modifiers, events | 13 |
| v2 — ERC-20 (USDT) | [`src/BotPassERC20.sol`](src/BotPassERC20.sol) | `IERC20`, `approve` + `transferFrom`, `SafeERC20` (USDT-safe) | 12 |
| v3 — Tiered plans | [`src/BotPassTiers.sol`](src/BotPassTiers.sol) | `enum` + `struct`, per-tier pricing | 13 |
| v4 — Referrals | [`src/BotPassReferral.sol`](src/BotPassReferral.sol) | pull-payment, Checks-Effects-Interactions, `nonReentrant` | 15 + 2 attack sims + 1 invariant |
| v5 — NFT pass | [`src/BotPassNFT.sol`](src/BotPassNFT.sol) | OpenZeppelin `ERC721` + `Ownable` inheritance | 18 + 2 invariants |

## Security & threat model

Security was treated as a day-one requirement, not an afterthought:

- **Reentrancy (v4).** The referral payout is the dangerous path. It uses the
  **pull-payment pattern** (`claim()`), **Checks-Effects-Interactions** ordering, and
  a `nonReentrant` guard. [`test/ReentrancyAttack.t.sol`](test/ReentrancyAttack.t.sol)
  proves it: a malicious contract **drains a deliberately-vulnerable vault** but is
  **blocked** against BotPass.
- **Access control.** Admin functions (`withdraw`, `setPrice`, `setBaseURI`) are
  gated by `onlyOwner` (custom modifier in v1, OpenZeppelin `Ownable` in v5).
- **Safe ETH transfers.** Withdrawals use `.call{value:}` with a checked return,
  not the deprecated `transfer`/`send`.
- **Non-standard ERC-20 compatibility (v2.1).** v2 now uses OpenZeppelin's
  **`SafeERC20`** instead of a hand-rolled `bool ok = token.transferFrom(...)`.
  Real USDT on mainnet doesn't return a `bool` from `transfer`/`transferFrom`, which
  broke the naive version; `safeTransferFrom`/`safeTransfer` handle tokens that
  return `bool`, return nothing, or return `false`, correctly in every case.
  [`test/BotPassERC20.t.sol`](test/BotPassERC20.t.sol) proves both directions:
  a no-return-value mock (mimicking real USDT) now works, and a token that
  explicitly returns `false` correctly reverts the whole transaction.
- **Audited base.** v5 inherits battle-tested OpenZeppelin v5 implementations
  instead of re-rolling ERC-721.

**Known limitations (honest scope):** `isActive` uses `block.timestamp`, which
validators can nudge by a few seconds — irrelevant at the 30-day granularity here.
No upgradeability proxy (intentional: immutable is simpler and safer for this scope).
No pausing/circuit-breaker. These are documented, not hidden.

## Stateful invariant testing

Unit tests check one scenario at a time; **invariants** run hundreds of randomized
*sequences* of calls (via a bounded "handler" contract over fixed actors) and assert
a property holds after *every single one*:

- [`test/BotPassReferralInvariant.t.sol`](test/BotPassReferralInvariant.t.sol) —
  **solvency**: `address(this).balance >= sum(pending[all actors])` always holds.
  This is the real security property behind "the pull-payment pattern is implemented
  correctly" — if it ever breaks, someone can't get paid what they're owed.
- [`test/BotPassNFTInvariant.t.sol`](test/BotPassNFTInvariant.t.sol) — **mint/supply
  integrity**: `sum(balanceOf(actors)) == nextId - 1` and every minted `tokenId` has
  a valid, non-zero owner, across randomized `subscribe`/`renew` sequences.

`forge test` runs 256 randomized sequences per invariant (configured in
`foundry.toml`, tuned to depth 50 for a fast CI run — full-depth runs locally take
a few minutes and were used to validate the properties before tuning down).

Deliberately **not** invariant-tested: `BotPass`, `BotPassERC20`, `BotPassTiers` —
they're simple wallet-keyed models without a pull-payment or supply-counter
property worth a stateful invariant; unit + fuzz tests cover them well. Two solid
invariants beat five shallow ones.

## Design tradeoffs

- **NFT vs wallet-mapping for access.** v1–v4 key access by wallet; v5 keys it by
  `tokenId`. NFT wins for transferability/resale and composability, at the cost of
  needing event-log lookups to find a user's token (plain ERC-721 isn't enumerable).
  The frontend resolves this by querying the indexed `PassMinted` event.
- **ETH vs ERC-20.** Native ETH (v1) is simplest; stablecoins (v2) remove price
  volatility for the customer but add the `approve` UX step. Both are shipped.
- **Extend-on-renew.** Renewing while still active **adds** to the current expiry
  instead of resetting it — customers never lose paid time.

## Gas report (`forge test --gas-report`, BotPassNFT)

| Function | Avg gas |
|---|---|
| `subscribe` (mint pass) | 94,653 |
| `renew` | 30,906 |
| `withdraw` | 27,308 |
| `setPrice` | 24,260 |
| `isActive` (view) | 2,873 |
| `timeLeft` (view) | 3,125 |

Running on an L2 (Base/Arbitrum Sepolia) makes these fractions of a cent.

## Deployments

Same address on all three chains (CREATE with deployer nonce 0):
`0x39D0AE0B7eeEEf371D209453F0c81D75bCA02dEc`

| Network | Explorer | Status |
|---|---|---|
| Ethereum Sepolia | [Etherscan](https://sepolia.etherscan.io/address/0x39D0AE0B7eeEEf371D209453F0c81D75bCA02dEc) | ✅ verified |
| Base Sepolia (L2) | [Basescan](https://sepolia.basescan.org/address/0x39D0AE0B7eeEEf371D209453F0c81D75bCA02dEc) | ✅ verified |
| Arbitrum Sepolia (L2) | [Arbiscan](https://sepolia.arbiscan.io/address/0x39D0AE0B7eeEEf371D209453F0c81D75bCA02dEc) | ✅ verified |

## Quickstart

### Tests
```bash
forge build
forge test -vv                    # 76 tests (unit + fuzz + invariant)
forge test --gas-report           # gas table above
forge coverage --report summary   # ~90% functions, 100% on the payment-splitting contract
forge snapshot --no-match-contract Invariant   # regenerate .gas-snapshot after a change
```
(Git Bash, if `forge` isn't on PATH: `export PATH="$HOME/.foundry/bin:$PATH"`.)

### Deploy to a testnet
1. `cp .env.example .env` and fill `PRIVATE_KEY` (a throwaway test wallet),
   the RPC URL for your target network, and `ETHERSCAN_API_KEY`.
2. Get testnet ETH from a faucet, then:
```bash
forge script script/Deploy.s.sol:Deploy --rpc-url base_sepolia --broadcast --verify -vvvv
```
3. Copy the printed address into `frontend/index.html` (`NETWORKS`) and the table above.

### Run the dApp
Open [`frontend/index.html`](frontend/index.html) in a browser with MetaMask
(or serve it on GitHub Pages). Connect → it reads `price`, your pass and
`timeLeft`; **the padlock opens (🔓) when your pass is active.** Subscribe/Renew
sends the ETH and updates state live, with a link to the block explorer.

## Solidity glossary (for newcomers)

- **wei** — smallest ETH unit, `1 ETH = 1e18 wei`.
- **msg.sender / msg.value** — caller address / ETH sent with a `payable` call.
- **block.timestamp** — current block time (Unix seconds).
- **mapping** — key→value table; unset entries are `0` / `false`.
- **view** — read-only function, free to call externally.
- **event / emit** — cheap logs off-chain apps can subscribe to.
- **modifier** — reusable check (e.g. `onlyOwner`) run before a function body.

## License

MIT.
