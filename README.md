# SimpleLendingPool

A pooled, overcollateralized lending protocol built in Solidity — the same core model used by Aave and Compound (share-based accounting, utilization-derived interest, health-factor-triggered liquidation) — implemented and tested from first principles.

This project was built independently, with an AI assistant used strictly in a **guide/reviewer role**: explaining concepts, reviewing code I wrote, and asking questions to check my understanding. All Solidity in the contract and test suite was written by me.

---

## Deployment

**Sepolia Testnet (verified):**
- SimpleLendingPool : [`0x7e3E874d17056F9ba91F8f25227CFe0b5c620f24`](https://sepolia.etherscan.io/address/0x7e3e874d17056f9ba91f8f25227cfe0b5c620f24)
- Mock borrow token (MockERC20): [`0x3beDb684D5231cD90BBbabFb3e4BF4Cb1D9E4031`](https://sepolia.etherscan.io/address/0x3bedb684d5231cd90bbbabfb3e4bf4cb1d9e4031)
- Collateral token: [`0xB2FaDEf887079EA7a849E3ffFDF71e45Dd068bd7`](https://sepolia.etherscan.io/address/0xb2fadef887079ea7a849e3fffdf71e45dd068bd7)

All contracts verified on Etherscan — source code is publicly readable.

---

## What this contract does

Lenders deposit an ERC20 asset into a shared pool and earn interest. Borrowers lock a separate ERC20 as collateral and borrow against it, up to a loan-to-value (LTV) limit. If a borrower's position becomes undercollateralized — because of a price move — any third party can liquidate it: repay the debt and receive the borrower's collateral plus a bonus.

Core actions:

| Function | Who calls it | What it does |
|---|---|---|
| `deposit(amount)` | Lender | Supplies liquidity, earns interest via share accounting |
| `withdraw(amount)` | Lender | Withdraws supplied liquidity + accrued interest |
| `depositCollateral(amount)` | Borrower | Locks collateral |
| `borrow(amount)` | Borrower | Borrows against locked collateral, up to LTV |
| `repay(amount)` | Borrower | Pays down debt (principal + accrued interest) |
| `withdrawCollateral(amount)` | Borrower | Withdraws collateral, blocked if it would break the LTV cover on existing debt |
| `liquidate(borrower, repayAmount)` | Anyone | Repays an unhealthy position's debt, seizes collateral + bonus |

---

## Design decisions (and why)

### Share-based accounting, not raw balances

Interest can't be applied by looping over every depositor on every block — that's an unbounded gas cost. Instead, `depositions[user]` stores **shares**, and a single global `supplyIndex` tracks how much one share is worth. A user's real balance is computed on demand as `shares × supplyIndex`. Growing `supplyIndex` by one number implicitly grows everyone's balance proportionally, with zero per-user iteration. The same pattern (`borrowIndex`) is used for debt, so interest compounds on what borrowers owe.

### LTV vs. Liquidation Threshold — two different numbers, on purpose

`LTV` (70%) is the most a borrower can take out relative to their collateral. `LIQUIDATION_THRESHOLD` (80%) is the point at which a position becomes liquidatable. The gap between them is a deliberate safety buffer: a liquidator needs time (to see the price move, submit a transaction, get it mined) before a position becomes truly unrecoverable. Setting LTV equal to the liquidation point would mean *any* price movement immediately breaks a position, with zero reaction time.

### Supply interest is derived from real borrower activity — not a flat promised rate

**This is the most important fix in the project, and it came from a bug I found in my own first version.**

My first implementation grew `supplyIndex` off a hardcoded `Supply_Rate` constant, purely as a function of elapsed time — regardless of whether anyone had actually borrowed anything. I wrote a fuzz test to check full withdrawals after a year had passed with zero borrowers in the pool, and it failed: the contract promised depositors more tokens (via `balanceOf()`) than it actually held, because no real interest had ever been collected to back that promised growth. Depositors were being shown a number the contract couldn't pay out — a real insolvency bug, not just a rounding edge case.

The fix: `supplyIndex`'s growth is now **derived** from `borrowIndex`'s growth, scaled by utilization:

```
utilization = totalBorrowed / totalSupplied
supplyRate  = borrowRate × utilization
```

If nobody is borrowing, `utilization = 0`, and depositors correctly earn nothing — because there's no real economic activity generating yield. If half the pool is borrowed, suppliers earn interest on that half, diluted across everyone's shares. This guarantees the contract can never promise more than it has actually collected from borrowers.

### Withdrawing collateral is blocked by a live solvency check, not a time lock

There's no loan duration or due date in this design — positions can stay open indefinitely as long as they remain healthy. `withdrawCollateral()` recomputes, on every call, whether the *remaining* collateral would still cover *existing* debt at the required LTV. If a borrower has no debt, the check trivially passes and they can withdraw freely — same formula, no special-casing needed.

### Liquidation is price-triggered, not deadline-triggered

There's no "grace period" before liquidation becomes possible. I initially considered giving borrowers a window to self-repair an unhealthy position before liquidators could act, but rejected it: once a position is underwater, a rational borrower has no incentive to add more value to a losing position (this is the well-documented "strategic default" behavior seen in real DeFi). A grace period mostly just delays the moment a liquidator can act, while price keeps moving — increasing the odds of bad debt rather than reducing it.

### Liquidation seizes collateral, never returns it to the borrower mid-default

I initially explored letting an underwater borrower withdraw their remaining collateral rather than lose it to a liquidator — reasoning that "at least they walk away with something." Working through the numbers showed this is exactly backwards: if a borrower withdraws remaining collateral while still holding debt, they walk away *ahead* (holding both the borrowed funds and the reclaimed collateral) while the pool absorbs a full, unrecoverable loss. Collateral belongs to the lenders' safety net the moment it's locked against active debt — it can only be used to make a liquidator (and by extension, the pool) whole, never returned to the defaulting borrower.

---

## Known limitations (deliberate scope decisions, not oversights)

- **Full liquidation only.** A liquidator must repay a borrower's entire debt in one call; partial liquidation (closing only enough of a position to restore health, as Aave V2+ does) is a natural next step, deliberately deferred to keep the first version's logic — and its test suite — provable and simple.
- **No reserve/insurance fund.** In a severe, fast price crash, it's possible for a position to become liquidatable at a price where liquidation is no longer profitable for anyone (collateral value has fallen below debt value). This produces genuine bad debt, silently absorbed by depositors' share value. This is an acknowledged, unsolved-in-general problem across DeFi lending (Aave addresses it with a Safety Module reserve). Designing that reserve is a planned next milestone, not something this version claims to solve.
- **Mock price feed.** `setPrice()` is an unrestricted setter used to simulate price movement for testing. A production version would replace this with a Chainlink price feed, including staleness checks.
- **No access control on admin functions.** `setPrice()` has no `onlyOwner` restriction yet — acceptable for a testing-stage contract, not for deployment.

---

## Testing

Built with Foundry. Every function has three tiers of coverage:

1. **Happy path** — correct behavior under valid inputs
2. **Revert cases** — every custom error is triggered and asserted specifically (not just "any revert"), including checks for the *right* reason for a failure, not just *a* failure
3. **Fuzz tests** — invariants checked across a wide range of randomized inputs, e.g.:
   - Borrowing can never exceed the LTV-derived maximum, for any collateral amount, price, or borrow amount
   - Withdrawing collateral can never leave a position under-collateralized, across randomized borrow/repay/withdraw sequences
   - A pool with zero borrowers can never be forced to pay out interest it never collected

Run the suite:

```bash
forge test -vvv
```
---

## What I'd build next

1. **Partial liquidation** — cap how much of a position a single liquidator can close (Aave's `closeFactor` pattern), so borrowers aren't fully wiped out in one liquidation event when only a fraction was needed to restore health.
2. **Reserve fund** — divert a portion of borrower interest into a protocol-owned buffer to absorb bad debt from extreme price moves, reducing direct exposure for depositors.
3. **Chainlink price feed integration**, replacing `setPrice()`, with staleness and deviation checks.
4. **Utilization-based rate curve** — a more realistic rate model (base rate + slope, with a steeper "kink" at high utilization) rather than a flat linear relationship to utilization.

---

## Static Analysis

Ran Slither against the full codebase — 33 findings across 6 contracts (including
OpenZeppelin dependencies).

**Fixed:**
- `token` and `collateralToken` marked `immutable` (set once in constructor, never
  reassigned) — saves gas on every read.
- `setPrice`'s `_price` parameter renamed to follow mixedCase convention.

**Reviewed, not changed:**
- `divide-before-multiply` (9 instances) — flagged in interest/utilization math.
  Reviewed each at WAD (1e18) scale; rounding loss from division-before-multiplication
  is negligible at this precision and reordering risks introducing overflow instead.
- `incorrect-equality` / `timestamp` detectors — flagging intentional exact-value
  checks (e.g. `currentDebt == 0`, `elapsed == 0`) on non-manipulable values, not
  exploitable comparison surfaces.
- `assembly`, `pragma`, `solc-version` findings — all in OpenZeppelin's vendored
  library code, out of scope for this project's own contracts.

Full raw output available on request / in commit history.

---

## A note on how this was built

I want to be direct about process, since it's relevant to how this project should be read: I designed the pooled lending model, wrote every line of Solidity and every test, and made every architectural call in this document myself. An AI assistant was used the way a senior engineer doing code review would be used — pointing out bugs I'd introduced (a WAD-scaling error in the collateral valuation formula, a Checks-Effects-Interactions ordering mistake, incorrect unit comparisons in `withdraw()`), asking me to explain my reasoning before accepting a fix, and pushing back on architectural ideas (a P2P loan-matching marketplace I initially scoped, then deliberately cut for being too large for a first version) — but it did not write the contract logic for me. The insolvency bug described above, and its fix, were things I found and reasoned through, not something handed to me.
