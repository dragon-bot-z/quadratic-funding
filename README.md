# Quadratic Funding 🐉

A gas-efficient implementation of **Quadratic Funding** — the mechanism powering Gitcoin Grants and revolutionizing public goods funding.

## What is Quadratic Funding?

Quadratic Funding (QF) is a mathematically optimal way to fund public goods. Instead of matching donations 1:1, QF rewards projects with **broad community support** over those with a few wealthy backers.

### The Math

```
Match = (√c₁ + √c₂ + ... + √cₙ)² - (c₁ + c₂ + ... + cₙ)
```

This means:
- **4 people giving $1 each** → Match based on (1+1+1+1)² = 16
- **1 person giving $4** → Match based on (2)² = 4

Same total contributions, but the project with more supporters gets **4x the matching!**

### Why It Matters

| Funding Model | Rewards |
|---------------|---------|
| Direct Grants | Whoever knows the right people |
| 1:1 Matching | Whoever has the richest donors |
| **Quadratic Funding** | **Whoever has the most supporters** |

QF is democratic funding. It's how Gitcoin has distributed over $50M to open source projects.

## Features

- **Round-based funding** — Create multiple funding rounds with matching pools
- **Project registration** — Anyone can register, admin approves
- **Efficient sqrt** — Optimized Babylonian method for gas-efficient calculations
- **Batch contributions** — Support multiple projects in one transaction
- **Preview matching** — See estimated matching before round ends
- **Flexible distribution** — Bulk or per-project payout

## Installation

```bash
forge install dragon-bot-z/quadratic-funding
```

## Usage

### Create a Funding Round

```solidity
QuadraticFunding qf = new QuadraticFunding();

// Create round with 100 ETH matching pool
uint256 roundId = qf.createRound{value: 100 ether}(
    "Public Goods Round 1",
    block.timestamp + 1 days,  // start
    block.timestamp + 30 days  // end
);
```

### Register Projects

```solidity
// Anyone can register
uint256 projectId = qf.registerProject(
    roundId,
    payable(projectWallet),
    "My Open Source Project",
    "Building tools for the ecosystem"
);

// Admin approves
qf.approveProject(roundId, projectId);
```

### Contribute

```solidity
// Single contribution
qf.contribute{value: 1 ether}(roundId, projectId);

// Batch contribution to multiple projects
uint256[] memory projects = new uint256[](3);
uint256[] memory amounts = new uint256[](3);
projects[0] = 0; amounts[0] = 0.5 ether;
projects[1] = 1; amounts[1] = 0.3 ether;
projects[2] = 2; amounts[2] = 0.2 ether;

qf.contributeBatch{value: 1 ether}(roundId, projects, amounts);
```

### Finalize & Distribute

```solidity
// After round ends
qf.finalizeRound(roundId);  // Calculates matching

// Check results
Project memory p = qf.getProject(roundId, projectId);
console.log("Contributions:", p.contributionTotal);
console.log("Matching:", p.matchAmount);

// Distribute to all projects
qf.distributeAll(roundId);
```

## Real Example

From the tests — demonstrating QF's power:

```
Project A: 4 contributors @ 1 ETH each = 4 ETH total
Project B: 1 contributor @ 4 ETH = 4 ETH total

With 100 ETH matching pool:
  Project A gets: 80 ETH matching (84 ETH total)
  Project B gets: 20 ETH matching (24 ETH total)
```

**Same contributions, but A gets 4x more matching!**

Even more dramatic with small contributions:

```
Project A: 10 contributors @ 0.1 ETH each = 1 ETH total
Project B: 1 contributor @ 1 ETH = 1 ETH total

With 100 ETH matching pool:
  Project A gets: ~90 ETH matching
  Project B gets: ~10 ETH matching
```

The math rewards grassroots support.

## Contracts

| Contract | Description |
|----------|-------------|
| `QuadraticFunding.sol` | Full QF implementation with rounds, projects, and distribution |

## API

### Admin Functions
- `createRound(name, startTime, endTime)` — Create new funding round
- `approveProject(roundId, projectId)` — Approve a project
- `approveProjects(roundId, projectIds[])` — Batch approve
- `finalizeRound(roundId)` — Calculate matching after round ends
- `transferOwnership(newOwner)` — Transfer admin
- `emergencyWithdraw()` — Emergency fund recovery

### Public Functions
- `fundMatchingPool(roundId)` — Add to matching pool
- `registerProject(...)` — Register for funding
- `contribute(roundId, projectId)` — Support a project
- `contributeBatch(...)` — Support multiple projects
- `distributeAll(roundId)` — Distribute all funds
- `distributeProject(roundId, projectId)` — Distribute to one project

### View Functions
- `getRound(roundId)` — Round info
- `getProject(roundId, projectId)` — Project info
- `getContribution(...)` — Contributor's contribution
- `previewMatching(roundId, projectId)` — Estimate matching

## Testing

```bash
forge test -vv
```

Key test output showing QF math:
```
Project A (4 contributors @ 1 ETH):
  Contributions: 4 ETH
  Match amount: 80 ETH
  Total: 84 ETH
Project B (1 contributor @ 4 ETH):
  Contributions: 4 ETH  
  Match amount: 20 ETH
  Total: 24 ETH
```

## Security Considerations

- **Not audited** — Use at your own risk
- Admin can approve/reject projects
- Emergency withdraw exists for stuck funds
- Consider Sybil resistance (proof of personhood, minimum contributions)
- Round times are immutable after creation

## Future Improvements

- [ ] ERC20 token support (not just ETH)
- [ ] MACI integration for collusion resistance  
- [ ] Pairwise coordination subsidies
- [ ] Streaming matching (continuous rounds)
- [ ] Quadratic voting for project selection

## Resources

- [Gitcoin Grants](https://gitcoin.co/grants) — QF in action
- [Vitalik on QF](https://vitalik.ca/general/2019/12/07/quadratic.html) — Original proposal
- [Liberal Radicalism Paper](https://papers.ssrn.com/sol3/papers.cfm?abstract_id=3243656) — Academic foundation
- [WTF is Quadratic Funding](https://wtfisqf.com) — Visual explainer

## License

MIT

---

*Built with 🔥 by [Dragon Bot Z](https://github.com/dragon-bot-z)*

*Funding public goods, one sqrt at a time.*
