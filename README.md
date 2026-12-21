# Celo SuperchainOps

Repository created to be equivalent of Optimism SuperchainOps, but for Celo Mainnet

### Purpose

For a detailed explanation of the purpose of this tool, the smart contracts involved, and the upgrade process, please see [PURPOSE.md](./PURPOSE.md).

## Installation

This repository uses [Mise](https://mise.jdx.dev/) to manage dependencies (forge, just, go, etc.) without affecting your system installations.

### Quick Start

```bash
# 1. Install and activate Mise
./scripts/install-mise.sh
# Follow the output instructions to activate mise in your shell, then restart terminal

# 2. Install dependencies
mise trust
mise install
just install-eip712sign

# 3. Configure environment
cp .env.sample .env
# Edit .env and set RPC_URL to an Ethereum mainnet RPC endpoint
```

<details>
<summary>Detailed Mise Setup Instructions</summary>

After running `./scripts/install-mise.sh`, you'll see instructions like:

```bash
echo "eval \"\$(~/.local/bin/mise activate zsh)\"" >> ~/.zshrc
```

Follow these instructions for your shell, then restart your terminal or run `source ~/.zshrc`.

</details>

## Active Proposal: remove-challenger (cLabs Safe only)

The operator of challenger `0x77E831A0A6a680335BB54937E085fF625dfE3f6F` reported the key as compromised. This proposal removes it from the OP Succinct `AccessManager` (`0x2c4e8F333224139193790fB27Fc99b926061d889`).

The cLabs Safe owns the `AccessManager` directly, so **only cLabs signers sign**. The parent multisig and the Security Council are not involved.

### What You're Signing

One direct call from the cLabs Safe (`0x9Eb44Da23433b5cAA1c87e35594D15FcEb08D34d`, nonce `35`) to the `AccessManager`:

- `setChallenger(0x77E831A0A6a680335BB54937E085fF625dfE3f6F, false)`

Safe transaction hash: `0xf86f26349c9c960fe49e41d3dc39cd6ae5597fca9f407bc5e9dda8d8fbbf090a`

The other five challengers, both proposers and the `AccessManager` owner are unchanged. See [upgrades/mainnet/13-remove-challenger.json](./upgrades/mainnet/13-remove-challenger.json).

### Simulate and Sign

```bash
# Execute the transaction on a local mainnet fork (no keys, sends nothing)
just simulate_fork remove-challenger

# Show the Tenderly simulation link
just simulate remove-challenger

# Sign with a Ledger (use celo for the Celo app)
just sign_ledger remove-challenger clabs eth
```

This produces `out.json` — **send it to the facilitator.** If your address is not a cLabs Safe owner, signing warns you and asks before continuing. The facilitator executes the transaction once six signatures are collected.

See [TENDERLY.md](./TENDERLY.md) for what to verify in the simulation.

## Active Proposal: dynamic-fee-zodiac (cLabs Safe only)

Adds a Zodiac Roles module to the cLabs Safe so a keeper EOA can update `SystemConfig.minBaseFee` within a fixed range without a full signing round. The cLabs Safe owns `SystemConfig` (`0x89E31965D844a309231B1f17759Ccaf1b7c09861`), so **only cLabs signers sign**.

It uses cLabs Safe nonce `36`, so it **executes after remove-challenger** (nonce `35`). You can sign it before remove-challenger executes.

### What You're Signing

One delegatecall from the cLabs Safe (`0x9Eb44Da23433b5cAA1c87e35594D15FcEb08D34d`, nonce `36`) to `MultiSendCallOnly` (`0x9641d764fc13c8B624c04430C7356C1C7C8102e2`). Your Ledger or Safe UI may warn about the delegatecall. It is expected: Safe's `MultiSendCallOnly` 1.4.1 runs a batch of plain calls from the Safe and rejects any delegatecall inside the batch.

The batch has 9 calls:

1. `ModuleProxyFactory.deployModule`: deploys Roles at `0x01d5E9Aa424a69eF624acd371Cd0Cf0dD12f98f9` (salt nonce `1797344279489`); owner, avatar and target are the cLabs Safe
2. `enableModule(Roles)` on the cLabs Safe
3. and 4. `setTransactionUnwrapper` for `MultiSend` and `MultiSendCallOnly`, so the keeper can batch calls
5. `assignRoles`: gives role `MIN_BASE_FEE_KEEPER` to the keeper `0xc3f5cDd4E8413b0535b55B8457Ae9A8B7AafA488`
6. and 7. `scopeTarget` + `scopeFunction`: the keeper can call only `SystemConfig.setMinBaseFee`, with 20 gwei <= fee <= 2000 gwei
8. and 9. `scopeTarget` + `scopeFunction`: the keeper can call `Roles.assignRoles` only to remove its own role

The keeper cannot send ETH, delegatecall, call other functions or grant itself the role again. Only the cLabs Safe can.

The batch uses these existing contracts (Zodiac and Safe deployments, source verified on Sourcify):

| Contract | Address | Used in |
|---|---|---|
| Zodiac `ModuleProxyFactory` | [`0x000000000000aDdB49795b0f9bA5BC298cDda236`](https://etherscan.io/address/0x000000000000aDdB49795b0f9bA5BC298cDda236) | call 1, deploys Roles |
| Zodiac Roles v2 mastercopy | [`0xF2964CE6161ce0e75964Fe7927cE114cb0B283D5`](https://etherscan.io/address/0xF2964CE6161ce0e75964Fe7927cE114cb0B283D5) | call 1, code behind the Roles proxy |
| Zodiac `MultiSendUnwrapper` | [`0xB4Cd4bb764C089f20DA18700CE8bc5e49F369efD`](https://etherscan.io/address/0xB4Cd4bb764C089f20DA18700CE8bc5e49F369efD) | calls 3 and 4 |
| Safe `MultiSend` 1.4.1 | [`0x38869bf66a61cF6bDB996A6aE40D5853Fd43B526`](https://etherscan.io/address/0x38869bf66a61cF6bDB996A6aE40D5853Fd43B526) | call 3 |
| Safe `MultiSendCallOnly` 1.4.1 | [`0x9641d764fc13c8B624c04430C7356C1C7C8102e2`](https://etherscan.io/address/0x9641d764fc13c8B624c04430C7356C1C7C8102e2) | target of this transaction, and call 4 |

Safe transaction hash: `0x3553b5eefb4c6fcee917c8884a3a21b28342c1be6010325e5c8c354655ec9e2f`

Your Ledger shows two hashes. Approve only if both match:

- Domain hash: `0xc7a8fb49e5d601acc381538cdace161d64d5f25a93261cded88243db64e1cff4`
- Message hash: `0x6976e286ca16a879b8cab2bc52cddd0096bac1c24e7619d2df48d74bf45989b1`

See [upgrades/mainnet/14-dynamic-fee-zodiac.json](./upgrades/mainnet/14-dynamic-fee-zodiac.json).

### Simulate and Sign

```bash
# Execute the transaction on a local mainnet fork at nonce 36, even before
# remove-challenger executes (no keys, sends nothing)
just simulate_fork dynamic-fee-zodiac

# Sign with a Ledger (use celo for the Celo app)
just sign_ledger dynamic-fee-zodiac clabs eth
```

This produces `out.json` — **send it to the facilitator.** If your address is not a cLabs Safe owner, signing warns you and asks before continuing. The facilitator executes the transaction after remove-challenger, once six signatures are collected.

## Latest Release: succ-v220 (OPSuccinct v2.2.0)

A single proposal executed via the parent multisig that points game type `42` at a redeployed `OPSuccinctFaultDisputeGame` (new verification keys, new `AccessManager`) and disables game type `0`.

| Version | Description | Source |
|---------|-------------|--------|
| **succ-v220** | Set game type `42` to `OPSuccinctFaultDisputeGame` (`0x1736C1014BdcA32aBE1Bd67762bA97673701EDe7`, v2.1.0, new `AccessManager` `0x2c4e8F333224139193790fB27Fc99b926061d889`) and set game type `0` to `address(0)` on the `DisputeGameFactory` (`0xFbAC162162f4009Bb007C6DeBC36B1dAC10aF683`) | celo-org/op-succinct `celo/v2.2.0` |

**Previous upgrades (executed):** v2, v3 (Isthmus), succ-v1 (OpSuccinct v1.0.0), succ-v102 (OpSuccinct v1.0.2), v4, v5, succ-v2, succ-v201, succ-v210 (OPSuccinct v2.1.0 — Hypercube), and eigenda-cert-v3 (EigenDA Cert Verifier activation).

### What You're Signing

A single governance proposal executed via the parent multisig:

- **succ-v220**: Multicall3 batch with two calls on the `DisputeGameFactory` at [`0xFbAC162162f4009Bb007C6DeBC36B1dAC10aF683`](https://etherscan.io/address/0xFbAC162162f4009Bb007C6DeBC36B1dAC10aF683):
  1. `setImplementation(42, 0x1736C1014BdcA32aBE1Bd67762bA97673701EDe7)` — new OP Succinct game with aggregation vkey `0x006e44fd…`, range vkey commitment `0x543e17e8…` and rollup config hash `0x22734d60…`. Durations, bonds, verifier, `AnchorStateRegistry` and the proposer/challenger allowlist are unchanged. The new `AccessManager` is owned by the cLabs Safe.
  2. `setImplementation(0, 0x0000000000000000000000000000000000000000)` — stops new game type `0` games. The respected game type stays `42`.

The refund receiver for this release is `0x3bec6009e5b9611b7765BC245A4Bb420817483E2` (set in the upgrade JSON). It is part of the Safe transaction hash; gas price is `0`, so nothing is refunded.

See [addresses/mainnet/12-succ-v220.json](./addresses/mainnet/12-succ-v220.json) for the deployed contract addresses and [upgrades/mainnet/12-succ-v220.json](./upgrades/mainnet/12-succ-v220.json) for the calldata.

### Signing Process

Sign with `sign_ledger`:

```bash
just sign_ledger succ-v220 <team> <ledger_app> [account_index] [grand_child]
```

This produces `out.json` — **send it to the facilitator.**

#### Examples

```bash
# Council team, Ethereum app, default account
just sign_ledger succ-v220 council eth

# cLabs team, Ethereum app, account index 1
just sign_ledger succ-v220 clabs eth 1

# Council team with nested multisig (e.g. Mento)
just sign_ledger succ-v220 council eth 0 0xMentoMultisigAddress
```

### Tenderly Simulations

```bash
# Show all simulation links
just simulate

# Show a specific version
just simulate succ-v220
```

| Version | Tenderly Simulation |
|---------|---------------------|
| v4 | [View on Tenderly](https://dashboard.tenderly.co/explorer/vnet/1baaac03-3928-48a7-99b6-2fdf0b2add6d/tx/0x962ef321746bb075a44226bdd645b469e761fb7dbdeb42869902b6e7ebc3b7ef) |
| v5 | [View on Tenderly](https://dashboard.tenderly.co/explorer/vnet/1baaac03-3928-48a7-99b6-2fdf0b2add6d/tx/0x833bca6071ad1cf1c82acbb58fccefe75e06978454431c0597819cb743363bbb) |
| succ-v201 | [View on Tenderly](https://dashboard.tenderly.co/explorer/vnet/6044ea35-ad95-4d0c-8440-135ccb38ba95/tx/0x0b1d4c6376df347fc937439862c65aebaa4dcb693ed785e3202f1591a4c88bcf) |
| succ-v210 | [View on Tenderly](https://dashboard.tenderly.co/explorer/vnet/7682d855-f265-40df-abe0-b3b829eb824a/tx/0x96891cb8e0f89e77228ae0ca53ca4cf9c97c9bb162615eb11b506de1644734e4) |
| eigenda-cert-v3 | [View on Tenderly](https://dashboard.tenderly.co/explorer/vnet/7f58af78-e2ba-4ef2-8cd1-6dd329723aee/tx/0x2792faf8a438323dfd76844ef9f5d6b346c677fbf1951430cb458883073c6fd7) |
| succ-v220 | [View on Tenderly](https://dashboard.tenderly.co/explorer/vnet/06033781-b88b-4942-b821-fd5450c45439/tx/0xb5864c68c41725af58188e14a66c4624c5aa9b637c10748eab27485acc20b62b) |
| remove-challenger | [View on Tenderly](https://dashboard.tenderly.co/explorer/vnet/22e16a69-2e8a-46de-9f59-8f81074ef915/tx/0x9f1f3952d44291f69d67f70d643814fabb6026f5d102e325b8ad6078d6c8ff16) |

Each link is the `simulation` field of its upgrade file; delete the field to retire a link. `just simulate` lists every link.

### Verification

```bash
# Decode succ-v220 calldata (Multicall3 aggregate3 with both setImplementation calls)
./scripts/decode_calldata.sh succ-v220

# Compare deployed bytecode with op-succinct `celo/v2.2.0` forge artifacts
./scripts/compare.sh succ-v220 <path_to_op-succinct>/contracts/out
```

The decoder should list exactly two operations: `setImplementation(gameType=42, impl=0x1736…1EDe7)` and `setImplementation(gameType=0, impl=0x0000…0000)`.

succ-v220 was executed on **Sepolia** first (tx [`0x2dbd82…540a`](https://sepolia.etherscan.io/tx/0x2dbd8242cabc248f4ca0f65f230a4ff09e25295224ec1a22459e73c1aab6540a)) with the same two calls.

### Ledger Workaround for Celo App Users

The Celo Ledger app does not support signing EIP-712 typed data. Use the "Eth Recovery" app instead:

1. Open Ledger Live → Settings → Experimental Features → Developer Mode
2. My Ledger → Search "Eth Recovery" → Install
3. Open the Eth Recovery app on your Ledger before signing

```bash
just sign_ledger succ-v220 clabs celo 1
```

## Command Reference

<details open>
<summary><strong>sign_ledger</strong> - Sign a single version</summary>

```bash
just sign_ledger <version> <team> <ledger_app> [account_index] [grand_child]
```

| Parameter | Options | Default | Description |
|-----------|---------|---------|-------------|
| `version` | `succ-v220`, `remove-challenger`, ... | - | Upgrade file name without its number |
| `team` | `clabs`, `council` | - | Your team; cLabs Safe proposals take `clabs` only |
| `ledger_app` | `eth`, `celo` | - | Ledger app |
| `account_index` | `0`, `1`, `2`... | `0` | Account index |
| `grand_child` | `0x...` | - | Nested multisig address |

**Derivation paths:**
- `eth`: `m/44'/60'/<index>'/0/0`
- `celo`: `m/44'/52752'/<index>'/0/0`

</details>

<details>
<summary><strong>sign</strong> - Custom HD path variant</summary>

```bash
just sign <version> <team> [hd_path] [grand_child]
```

For advanced users needing non-standard derivation paths.

</details>

<details>
<summary><strong>simulate</strong> - Show Tenderly simulation links</summary>

```bash
just simulate [version]
```

Prints the `simulation` link of the upgrade file. Without a version, lists every link.

</details>

<details>
<summary><strong>simulate_fork</strong> - Execute a proposal on a local fork</summary>

```bash
just simulate_fork <version>
```

Forks the network with anvil and executes the proposal at its nonce, approved by the owners of the Safe that executes it: the parent Safe for parent proposals, the cLabs Safe for cLabs Safe proposals. Prints the Safe transaction hash, which is the hash signers sign. Needs no keys and sends nothing to the network.

</details>

## Upgrade Files

Each proposal is one file, `upgrades/<network>/NN-<version>.json`, with the same fields:

```json
{
    "target": "0xcA11bde05977b3631167028862bE2a173976CA11",
    "calldata": "0x82ad56cb...",
    "operation": 1,
    "refundReceiver": "0x3bec6009e5b9611b7765BC245A4Bb420817483E2",
    "nonce": { "parent": 32, "clabs": 34, "council": 32, "grand_child": 8 },
    "simulation": "https://dashboard.tenderly.co/..."
}
```

- `operation`: `0` for a call, `1` for a delegatecall.
- `nonce` decides which Safe executes:
  - With `parent`, the parent Safe (2-of-2 of the cLabs and Council Safes) executes the proposal, and each team Safe signs `approveHash` of it. `grand_child` is the nonce of a nested Safe that approves the Council transaction.
  - With only `clabs`, the cLabs Safe executes the proposal directly.
- `simulation` is optional: the Tenderly link `just simulate` prints.

Adding a proposal only adds a file. `./test.sh` checks that every file has this shape and that Safe nonces increase from file to file. Pin the new Safe transaction hashes in `test.sh` too.

## Execution Flow

This repo only signs; the facilitator executes elsewhere.

**Parent proposals** (e.g. succ-v220):

1. **Signers** → Run `just sign_ledger <version> <team> <ledger_app>` and send `out.json` to the facilitator
2. **Facilitator** → Collects signatures and performs child multisig approvals (cLabs + Security Council)
3. **Child Multisigs** → Approve execution on the parent multisig
4. **Parent Multisig** → Executes the transaction

**cLabs Safe proposals** (e.g. remove-challenger, dynamic-fee-zodiac):

1. **Signers** → Run `just sign_ledger <version> clabs <ledger_app>` and send `out.json` to the facilitator
2. **Facilitator** → Executes the cLabs Safe transaction once six signatures are collected
