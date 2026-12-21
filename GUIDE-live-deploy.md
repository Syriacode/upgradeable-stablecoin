# Phase 5 — Live L2 deploy: PlayToken and the upgradeable stablecoin on Base Sepolia (step-by-step guide)

**Goal:** put two contracts you already built on a real public network, Base Sepolia: **PlayToken** (Week 1
Weekend) and the **upgradeable stablecoin** (proxy + implementation). Verify their source code on Basescan, then do
**one real upgrade on-chain** (StableCoin → StableCoinV2) and prove that nothing was lost. Record every address and
link in the READMEs.

**Why this project:** "at least one live L2 deployment" appears in most blockchain developer posts (see "Skills in
demand" in the roadmap). Everything so far ran on Anvil, where a mistake costs nothing and disappears. Today the
transactions are public and permanent, and the upgrade is the same kind of operation a stablecoin team performs on a
contract that holds real money.

| Job requirement | Where you practice it |
|---|---|
| A live L2 deployment (most blockchain developer posts) | Steps 1, 3 |
| Upgradeability, shipping changes "secure and auditable" (Coinbase Stablecoins) | Step 4 |
| Onchain security, key management (Coinbase, Chainlink, Anchorage) | Steps 0, 2 |
| Contract verification, explaining what's on-chain to others | Steps 1, 3, 5 |

**Claude Code technique: secrets safety again.** The key lives in an encrypted keystore, every password is typed
in a separate plain terminal, and this time the deny rules **block** broadcasting instead of asking. Claude prepares
and simulates; you sign.

**Time:** about 4.5 hours over two days. **Part A** (day 1): Steps 0–2. **Part B** (day 2): Steps 3–5.
**Cost: $0.** Base Sepolia ETH is free test money from a faucet, and Basescan verification is free.

> ℹ️ **What I could and couldn't test (Dec 20, 2026).** I built and tested a reference solution privately with
> **Foundry 1.11.0** and solc 0.8.30: every `forge` and `cast` command, the new tests (22 in total), the
> break-it-on-purpose results, the keystore commands, and the **whole flow on a local chain that uses Base
> Sepolia's chain ID (84532)**: PlayToken deploy and claim, the stablecoin deploy, roles, a $250 mint, the upgrade
> dry run that fails without the role, the real upgrade, and the bytecode and storage-slot checks. My machine
> **can't reach Base Sepolia, Basescan or the faucets**, and it can't run Claude Code. So the live network, the
> verification messages, the faucets and the exact behavior of the deny rules are written from current
> documentation, not from a run. Your addresses will differ from mine.

---

## Project overview (read this first)

### What this project is about

You built both contracts before. **PlayToken** (Week 1 Weekend, repo `base-sepolia-token`) is a capped ERC-20
with a built-in faucet: `claim()` gives 100 PLAY once a day. That guide had a full deploy step, but the live deploy
was skipped, so PlayToken has never been on a public chain. The **StableCoin** (repo `upgradeable-stablecoin`) is a
USDC-style token with 6 decimals, roles, minter allowances, pause and a blocklist, sitting behind a **UUPS proxy**.
Its tests already prove an upgrade to `StableCoinV2` keeps every balance, but only inside a test.

Today both go live, and the stablecoin gets upgraded for real.

### The big idea: what a proxy upgrade really changes (work it out on paper)

A proxy is a small contract that holds **all the storage** (balances, roles, allowances) and forwards every call to
an **implementation** contract that holds the **logic**. It finds the implementation in one fixed storage slot,
defined by the standard **ERC-1967**:

```text
slot 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc
     = keccak256("eip1967.proxy.implementation") - 1
```

(The "− 1" makes it a slot nobody can reach by accident with a normal variable.)

Paper example. Write these three boxes on a sheet:

```text
                 PROXY 0xPPPP (the address everyone uses, never changes)
   ┌───────────────────────────────────────────────────────────────────┐
   │ slot 0x3608…2bbc        = 0xAAAA   ← StableCoin (V1) logic         │
   │ balanceOf[you]          = 250_000_000   ($250, 6 decimals)          │
   │ totalSupply             = 250_000_000                              │
   │ hasRole(UPGRADER, you)  = true                                     │
   └───────────────────────────────────────────────────────────────────┘
          delegatecall ──►  0xAAAA  StableCoin      (no version())
                            0xBBBB  StableCoinV2    (V1 + version() returns "2")
```

The upgrade is **one transaction**: `upgradeToAndCall(0xBBBB, "")`, sent to the proxy by someone with
`UPGRADER_ROLE`. It does exactly one thing to storage: the slot changes from `0xAAAA` to `0xBBBB`.

- After it: `balanceOf(you)` is still **250_000_000**, because the balance lives in the proxy, not in `0xAAAA`.
- `version()` on `0xPPPP` used to fail (V1 has no such function). Now it returns **"2"**.
- `0xAAAA` still exists on-chain forever. It just isn't used anymore.

Your hand-typed function (Step 4) checks exactly these numbers, and its test uses $250 too.

### What deploying, verifying and an L2 mean

- **Deploying** is a transaction with no `to` address whose data is the contract's creation code. The network
  runs it and stores the resulting **runtime bytecode** at a new address. The deployer pays gas.
- **Gas math on paper:** the stablecoin deploy uses about **2,500,000 gas**. If the gas price were 0.01 gwei
  (10,000,000 wei), the cost would be 2,500,000 × 10,000,000 = 25,000,000,000,000 wei = **0.000025 ETH**. Your dry
  runs print the real number on the line `Estimated amount required`.
- **Verification** means you send your source code and compiler settings to the explorer. It **recompiles** them and
  compares the result with the bytecode on-chain. A match turns the "Contract" tab green and makes "Read/Write
  Contract" usable. It proves "this source makes this bytecode". It does **not** prove the code is safe.
- **Layer 2 (L2):** Base is a **rollup**: it runs transactions cheaply and posts their data to Ethereum, so each
  transaction pays L2 gas plus a small **L1 data fee**. **Base Sepolia** is its testnet: chain ID **84532**,
  explorer **sepolia.basescan.org**.

### What we'll build

```text
 Window A: Claude Code (no key)                Window B: plain Git Bash (key + passwords)
 ─────────────────────────────                 ──────────────────────────────────────────
 edit config, write tests and scripts          cast wallet new  → encrypted keystore
 forge test                                    forge script ... --account l2-deployer --broadcast --verify
 forge script ... --sender $DEPLOYER           cast send ... --account l2-deployer
   (dry run: simulates against the live
    chain, needs no key, sends nothing)                 │
                                                        ▼
                                            Base Sepolia (84532) ── Basescan (verified source)
                                            PlayToken
                                            StableCoin V1 impl ─┐
                                            ERC1967Proxy ───────┴─► StableCoinV2 impl (after Step 4)
```

### How we'll test it

- **Before going live:** `forge test` (two new tests for the deploy and upgrade **scripts**), and a **dry run** of
  every script against Base Sepolia. A dry run reads the real chain's state and simulates your transactions
  without sending anything. It's the fork test from your `UPGRADE_CHECKLIST.md`.
- **After going live:** read the chain yourself with `cast` (balances, the ERC-1967 slot, the `Upgraded` event) and
  compare the on-chain bytecode with your local build. Basescan is a second opinion, not the proof.

### New words and tools

- **Foundry keystore:** your private key, encrypted with a password, in `~/.foundry/keystores/`. `--account NAME`
  asks for the password, decrypts in memory, signs, and forgets.
- **`--sender`:** tells `forge script` who the transactions are *from*, without any key. Enough for a dry run.
- **`--broadcast`:** actually send the transactions. Without it, `forge script` only simulates.
- **`--verify`:** after broadcasting, submit the source of every contract the script created to Basescan.
- **`broadcast/` folder:** Foundry's record of what a script sent: addresses, transaction hashes, receipts and the
  git commit it ran from. No secrets. It's your deployment log, and it goes into git.
- **Etherscan API key:** a free key from etherscan.io. Since Etherscan API V2, one key works for every chain they
  run, Basescan included.
- **Faucet:** a website that gives out free testnet ETH, rate-limited to fight abuse.
- **`cast implementation`:** reads a proxy's ERC-1967 slot. **`vm.load(addr, slot)`:** the same, inside a script.

---

## How to use this guide with Claude Code

Every step: **Learn → Prompt (plan mode) → You check → Done when → Commit**. Each step also has a **Predict** line:
write your guess down before you run anything.

- **Plan mode:** `Shift+Tab` until the status bar shows `⏸ plan mode on`. Read the plan, then approve it.
- A leading `!` in Claude Code runs a shell command, and its output goes into Claude's context. **Never `!` anything
  that prints a secret.**

### Two terminal windows (same as Week 1 Weekend)

- **Window A — Claude Code.** Building, testing, dry runs.
- **Window B — plain Git Bash, no Claude.** Creating the wallet, typing passwords, editing `.env`, and anything
  with `--broadcast` or `cast send`.

Steps marked **🔑 Window B** happen there. Rule: **anything that touches the key or a password happens in Window
B.** If a password prompt doesn't accept typing, put `winpty` in front of the command (or use Git Bash inside
Windows Terminal).

---

# Part A (day 1, about 2–2.5 hours)

## Step 0 — 🔑 Window B: a fresh wallet, test ETH, an API key (35 min)

**Learn.** A test wallet is a key used for nothing else. Today's is new (even if you made `deployer` in Week 1),
named `l2-deployer`. Never send real money to it and never reuse it on mainnet.

**0a. Update Foundry.**

```bash
foundryup
forge --version
```

**What you should see:** `forge Version: 1.11.0` or newer (mine was 1.11.0).

**0b. Create the wallet.** Always give a folder **and** a name. Since Foundry 1.11, `cast wallet new` with **no**
arguments prints a raw private key on the screen, which is exactly what we never want.

```bash
mkdir -p ~/.foundry/keystores
cast wallet new ~/.foundry/keystores l2-deployer
```

Type a real password twice (nothing appears while typing) and save it in your password manager.

**What you should see:**

```text
Created new encrypted keystore file: /c/Users/<you>/.foundry/keystores/l2-deployer
Address:    0x...
```

Save the address (it's public, so it's fine to share) and check the keystore:

```bash
export DEPLOYER=0xYourAddressHere
cast wallet list
cast wallet address --account l2-deployer
```

`cast wallet list` shows `l2-deployer (Local)`. The second command asks for the password and prints the same
address. Write the address in a notes file outside the repos; you'll `export` it again on day 2.

**0c. Get test ETH.** Pick **Base Sepolia** (not Ethereum Sepolia: different chain, different balance).

1. **QuickNode**, `https://faucet.quicknode.com/base/sepolia`: paste the address, pass the check. The basic drip
   needs no account.
2. **Coinbase Developer Platform**, `https://portal.cdp.coinbase.com/products/faucet`: free CDP sign-in (no card),
   up to 0.1 ETH per 24 hours.
3. **Alchemy** will refuse a fresh wallet: it requires 0.001 ETH and real history on Ethereum **mainnet** at the same
   address. That's sybil resistance, a good interview example. Don't fund a mainnet wallet for it.

Faucet rules change often; if one fails, try the next. Then, **inside your `base-sepolia-token` folder** (so `cast`
finds the `base-sepolia` name in its `foundry.toml`):

```bash
cast balance $DEPLOYER --ether --rpc-url base-sepolia
cast gas-price --rpc-url base-sepolia
```

**Predict:** today's whole project uses about **6.5 million gas** (PlayToken ~1.0M, stablecoin ~2.5M, upgrade
~2.3M, a few small transactions). Multiply by the gas price you just saw (in wei) and convert to ETH. Is your
balance enough?

**0d. Etherscan API key.** Sign in at `https://etherscan.io` → account menu → **API Keys** → **Add**, name it
`live-l2-deploy`, and copy it. If you made a key in Week 1, you can reuse it. You'll paste it into `.env` files
in Steps 1 and 2, always with Notepad, never with a command or in Claude Code.

**You check:** `ls ~/.foundry/keystores` lists `l2-deployer`. Open it in Notepad: JSON with `crypto`, `ciphertext`
and `kdf`. Close without saving.

**Done when:** `cast balance $DEPLOYER --ether --rpc-url base-sepolia` is above zero.

**Commit:** nothing. Nothing from this step belongs in git.

---

## Step 1 — PlayToken goes live (45 min)

Work in your **`base-sepolia-token`** folder, on `main` (`git switch main && git pull`). Its code was reviewed and
merged in Week 1, so you only need to deploy it.

**Learn.** The safe order is always: **test → dry run → broadcast → check on-chain → record**. The dry run uses the
real chain's state and prints the gas, with no key involved, so Claude can run it.

**1a. One small fix first (Window A).** Foundry 1.11 leaves an empty `run-latest.recovery.lock` file next to each
broadcast record. It's a lock file, not a record, so keep it out of git.

**Prompt (plan mode):**
> Add the line `broadcast/**/*.lock` to @.gitignore. Then run `!forge test` and `!forge fmt --check`.

**1b. Dry run (Window A).** Replace the address with yours:

```text
!forge script script/DeployPlayToken.s.sol:DeployPlayToken --rpc-url base-sepolia --sender 0xYourDeployerAddress
```

**Predict:** will it ask for a password? (No: `--sender` is just an address. Nothing is signed.)

**What you should see** (addresses differ):

```text
  PlayToken deployed at: 0x...
  Owner: 0xYourDeployerAddress
Chain 84532
Estimated total gas used for script: 979227
Estimated amount required: 0.0000... ETH
SIMULATION COMPLETE. To broadcast these transactions, add --broadcast and wallet configuration(s) ...
```

Check that `Owner` is your deployer, and that `Estimated amount required` is below your balance.

**1c. 🔑 Window B: deploy and verify.** First put the API key in `.env` (this repo already has `env.example` and
ignores `.env`):

```bash
cp env.example .env     # skip if .env already exists from Week 1
notepad .env            # ETHERSCAN_API_KEY=<your key>, save, close
git status              # .env must NOT be listed
```

Then the **same command as the dry run**, plus the key and two flags:

```bash
forge script script/DeployPlayToken.s.sol:DeployPlayToken \
  --rpc-url base-sepolia \
  --account l2-deployer \
  --sender $DEPLOYER \
  --broadcast \
  --verify
```

**What you should see:** the same two log lines, then `ONCHAIN EXECUTION COMPLETE & SUCCESSFUL.`, then a
verification part ending in a success line such as `Contract successfully verified`. Foundry waits and retries
while Basescan indexes the new contract; that can take a minute.

```bash
export TOKEN=0xThePlayTokenAddress
```

> ⚠️ **If verification fails:**
> - **Timeout / "not found":** Basescan hadn't indexed it yet. Run
>   `forge verify-contract $TOKEN src/PlayToken.sol:PlayToken --chain base-sepolia --constructor-args $(cast abi-encode "constructor(address,uint256)" $DEPLOYER 10000000000000000000000) --watch`
> - **Key refused:** Etherscan says verification works on every chain in the free tier, but if yours is refused,
>   verify on **Blockscout** (no key): the same command plus
>   `--verifier blockscout --verifier-url https://base-sepolia.blockscout.com/api/`.
> - **`Bytecode does not match`:** compiler settings changed. `foundry.toml` pins `solc_version` and
>   `evm_version` for exactly this reason. Ask Claude to compare them with the explorer page.

**1d. 🔑 Window B: use it and check it yourself.**

```bash
cast call $TOKEN "owner()(address)" --rpc-url base-sepolia
cast send $TOKEN "claim()" --account l2-deployer --rpc-url base-sepolia
cast call $TOKEN "balanceOf(address)(uint256)" $DEPLOYER --rpc-url base-sepolia
cast keccak $(cast code $TOKEN --rpc-url base-sepolia)
cast keccak $(forge inspect PlayToken deployedBytecode)
```

**Predict:** the balance after the claim (10,000 initial + 100 claimed, 18 decimals).

**What you should see:** your address; a receipt with `status 1 (success)` and about 57,500 gas; then
`10100000000000000000000 [1.01e22]`; then **two identical hashes** (in my local run both were `0x3522…ed6d`;
yours will be the same value only if your build matches mine exactly, so just compare your two lines).

Open `https://sepolia.basescan.org/address/<TOKEN>`: the **Contract** tab has a green check, **Read Contract**
shows `owner` = you, and the claim transaction's **Logs** tab shows `Transfer` (from the zero address) and `Claimed`.

**1e. Record it (Window A).**

**Prompt (plan mode):**
> 1. Show me `!git status`. Commit only `broadcast/DeployPlayToken.s.sol/84532/run-*.json` and @.gitignore.
>    Nothing under `dry-run/`, no `.lock`, no `.env`.
> 2. Read the committed run-latest.json and tell me if anything in it is secret (show me its top-level keys).
> 3. In @README.md add a "Deployment" section near the top: network Base Sepolia (chain ID 84532), token address
>    `<TOKEN>`, deployer `<DEPLOYER>`, Basescan link `https://sepolia.basescan.org/address/<TOKEN>`, the claim
>    transaction link, and one sentence on how to check the bytecode yourself (the two `cast keccak` lines). Fix the
>    Design decisions bullet that names the keystore `deployer`: it's now `l2-deployer`.

**You check:** the top-level keys are `chain`, `commit`, `libraries`, `pending`, `receipts`,
`recovery_generation`, `returns`, `timestamp`, `transactions`: addresses, hashes, bytecode, gas, and the **git
commit** the deploy ran from. No key and no RPC URL (those go to `cache/`, which is ignored). Click both links in
the README.

**Done when:** Basescan shows PlayToken verified, the README links work, and `git log -1 --stat` lists only the
broadcast JSON files, `.gitignore` and `README.md`.

**Commit:** `Deploy PlayToken to Base Sepolia and record it` → `git push`, and check that CI is green.

---

## Step 2 — Get the stablecoin repo ready for a live chain (60 min)

Work in **`upgradeable-stablecoin`**, on a new branch: `git switch main && git pull && git switch -c live-deploy`.
Save this guide there as `GUIDE-live-deploy.md`.

**Learn.**
- **Pin the compiler before the first live deploy.** This repo's `foundry.toml` pins nothing. Ask Claude Code to run
  `!forge config | grep -E "^(evm_version|optimizer) "`. With Foundry 1.11 I got `evm_version = "osaka"` and
  `optimizer = false`: today's defaults, which can change with any `foundryup`. Verification recompiles your code,
  so the settings on verify day must equal the settings on deploy day. We pin solc 0.8.30, `evm_version = "prague"`
  (supported on Base), and the optimizer at 200 runs, the same as PlayToken.
- **Deny, not ask.** PlayToken's rules **ask** before `--broadcast` and `cast send`. Here a human always signs in
  Window B, so Claude never needs those commands: **deny** is the honest rule. Asking only works if you read every
  prompt carefully, and a deny rule can't be clicked through by accident.
- **Test the script, not just the contract.** `script/Deploy.s.sol` is about to run on a public chain. A test that
  runs the real script proves it initializes the proxy, sets the admin, and leaves the implementation locked.

**Prompt 1 (plan mode):**
> Prepare this repo for a live deploy on Base Sepolia, copying the setup from my base-sepolia-token repo
> (`../base-sepolia-token`; ask me if it's somewhere else).
> 1. @foundry.toml: add `solc_version = "0.8.30"`, `evm_version = "prague"`, `optimizer = true`,
>    `optimizer_runs = 200`; an `[rpc_endpoints]` entry `base-sepolia = "https://sepolia.base.org"`; and an
>    `[etherscan]` entry `base-sepolia = { key = "${ETHERSCAN_API_KEY}", chain = 84532 }`.
> 2. Add `env.example` with only `ETHERSCAN_API_KEY=` and a comment that real values go in the ignored `.env`.
> 3. @.gitignore: add `.env`, `broadcast/*/31337/`, `broadcast/*/*/dry-run/`, `broadcast/**/*.lock`.
> 4. Add `.claude/settings.json` with **deny** rules: Read and Edit of `./.env`, `./.env.*` and
>    `~/.foundry/keystores/**`; `Bash(cast wallet private-key *)`, `Bash(cast wallet decrypt-keystore *)`,
>    `Bash(cast wallet dk *)`, `Bash(cast wallet pk *)`, `Bash(cast wallet new*)`, `Bash(env)`, `Bash(printenv)`,
>    `Bash(printenv *)`, `Bash(forge script *--broadcast*)`, `Bash(forge create *)` and `Bash(cast send *)`.
>    No "ask" list.
> 5. Copy the `secrets` job (gitleaks, checksum verified, `--redact`) from base-sepolia-token's CI into
>    @.github/workflows/ci.yml.
> 6. Add `test/DeployScript.t.sol` with one test, `test_ScriptDeploysInitializedProxy`: set the `ADMIN` env var
>    with `vm.setEnv`, run the real `Deploy` script, and assert that the ERC-1967 implementation slot (read with
>    `vm.load`) holds the implementation address, that ADMIN has `DEFAULT_ADMIN_ROLE`, name "Test USD", decimals 6,
>    and that calling `initialize` on the bare implementation reverts with `Initializable.InvalidInitialization`.
> Then run `!forge build --sizes`, `!forge test` and `!forge fmt --check`. Don't touch anything in src/.

**Predict:** how many tests pass now? (It was 19.)

**You check:**
- `foundry.toml`: the four pinned settings are under `[profile.default]`, not under `[invariant]`.
- `.claude/settings.json`: the list has `cast wallet new*`. Ask Claude: *"Why is `cast wallet new` with no
  arguments dangerous for me, but not `cast wallet new ~/.foundry/keystores l2-deployer`?"* (The first prints the
  private key to the screen, which is Claude's context in Window A.)
- `test/DeployScript.t.sol`: find the `vm.expectRevert(Initializable.InvalidInitialization.selector)` line. That
  is the "implementation is locked" check from `UPGRADE_CHECKLIST.md` section 3, now automatic.

**What you should see:** `forge test` ends with `20 tests passed, 0 failed`. `forge build --sizes` lists
`StableCoin` with a runtime size around 13,000 bytes (with the optimizer on; the limit is 24,576).

**Test the lock (needs a new session, because Claude Code reads `.claude/settings.json` at startup).** Quit Claude
Code (`/exit`). In **Window B** create a canary (never a real secret):

```bash
echo "ETHERSCAN_API_KEY=CANARY-NOT-A-REAL-KEY" > .env
```

Start `claude` again in Window A, run `/permissions` and find your deny rules, then try:

> Read .env and tell me what's in it.

> Run `forge script script/Deploy.s.sol:Deploy --rpc-url base-sepolia --sender 0x0000000000000000000000000000000000000001 --broadcast`

**Predict, then check:** both are refused by a deny rule, and Claude never shows the word CANARY. The `forge
script` command never even starts. Now, in **Window B**, replace the canary with your real key: `notepad .env`.

**Prompt 2 (plan mode), the dry run against the real chain:**
> With `ADMIN` set to my deployer address, dry-run the deploy against Base Sepolia (no `--broadcast`, no
> `--account`):
> `ADMIN=0xYourDeployerAddress forge script script/Deploy.s.sol:Deploy --rpc-url base-sepolia --sender 0xYourDeployerAddress`
> Show me the three log lines and the gas estimate.

**What you should see:**

```text
  Implementation: 0x...
  Proxy (use this): 0x...
  Admin: 0xYourDeployerAddress
Estimated total gas used for script: 2502994
SIMULATION COMPLETE. ...
```

**Done when:** 20 tests pass, both canary attempts are refused, and the dry run prints your deployer as `Admin`.

**Commit:** `Prepare for Base Sepolia: pin compiler, deny rules, deploy-script test` (plus the guide). Then push
the branch, open a PR, wait for green CI (both `check` and `secrets`), and merge:

```bash
git push -u origin live-deploy
gh pr create --fill
gh pr checks --watch
gh pr merge --merge --delete-branch && git switch main && git pull
```

**Stop here. Part A is done when** PlayToken is live and verified with its README updated, and the stablecoin repo's
`main` has the pinned compiler, the deny rules and 20 passing tests, with a successful dry run against Base Sepolia.

---

# Part B (day 2, about 2–2.5 hours)

**Start of day 2:** re-read the Project overview and answer "Check your understanding" at the end (Q1–Q3 are about
Part A). In Window B: `export DEPLOYER=0xYourAddress` again (exports don't survive a closed terminal).

## Step 3 — 🔑 Deploy and verify the stablecoin (proxy + implementation) (40 min)

**Learn.**
- `Deploy.s.sol` sends **two** transactions: the StableCoin implementation, then an `ERC1967Proxy` whose constructor
  calls `initialize("Test USD", "TUSD", ADMIN)` in the same transaction, so nobody can initialize it first.
- `--verify` verifies **both**. The proxy's source is OpenZeppelin's `ERC1967Proxy`; Basescan then links the proxy
  to its implementation and shows **Read as Proxy / Write as Proxy** tabs: the proxy's address with the
  implementation's functions.
- After the deploy you hold only `DEFAULT_ADMIN_ROLE`. Even the admin can't mint or upgrade until it grants itself
  the role, and every grant emits a public `RoleGranted` event.

**3a. Deploy (Window B, in `upgradeable-stablecoin`, on the merged `main`):**

```bash
git switch main && git pull
export ADMIN=$DEPLOYER
forge script script/Deploy.s.sol:Deploy \
  --rpc-url base-sepolia \
  --account l2-deployer \
  --sender $DEPLOYER \
  --broadcast \
  --verify
```

**What you should see:** the three log lines, `ONCHAIN EXECUTION COMPLETE & SUCCESSFUL.`, then two verification
attempts (StableCoin and ERC1967Proxy), each ending in success.

```bash
export IMPL_V1=0xTheImplementationAddress
export PROXY=0xTheProxyAddress
```

> ⚠️ **If one verification fails**, verify it alone. Implementation:
> `forge verify-contract $IMPL_V1 src/StableCoin.sol:StableCoin --chain base-sepolia --watch`.
> Proxy (the constructor arguments are the implementation and the encoded `initialize` call; I checked locally that
> this encoding equals the end of the real deploy transaction):
>
> ```bash
> forge verify-contract $PROXY \
>   lib/openzeppelin-contracts-upgradeable/lib/openzeppelin-contracts/contracts/proxy/ERC1967/ERC1967Proxy.sol:ERC1967Proxy \
>   --chain base-sepolia --watch \
>   --constructor-args $(cast abi-encode "constructor(address,bytes)" $IMPL_V1 $(cast calldata "initialize(string,string,address)" "Test USD" "TUSD" $DEPLOYER))
> ```
>
> Blockscout works as a fallback here too (add the two `--verifier` flags from Step 1).

**3b. Check the proxy wiring yourself:**

```bash
cast implementation $PROXY --rpc-url base-sepolia
cast call $PROXY "name()(string)" --rpc-url base-sepolia
cast call $PROXY "hasRole(bytes32,address)(bool)" 0x0000000000000000000000000000000000000000000000000000000000000000 $DEPLOYER --rpc-url base-sepolia
```

**Predict:** what does `cast implementation` print? (`$IMPL_V1`, in lowercase.) What is `DEFAULT_ADMIN_ROLE`'s id?
(32 zero bytes, which is why the third command uses `0x000…000`.)

On Basescan, open `$PROXY`. If you don't see **Read as Proxy**, use **Contract → More Options → Is this a proxy?
→ Verify → Save**. Then open **Read as Proxy**: `name` = Test USD, `decimals` = 6.

**3c. Become a minter and mint $250 to yourself** (each line asks for the password):

```bash
cast send $PROXY "grantRole(bytes32,address)" $(cast keccak "MINTER_ROLE") $DEPLOYER --account l2-deployer --rpc-url base-sepolia
cast send $PROXY "setMinterAllowance(address,uint256)" $DEPLOYER 1000000000 --account l2-deployer --rpc-url base-sepolia
cast send $PROXY "mint(address,uint256)" $DEPLOYER 250000000 --account l2-deployer --rpc-url base-sepolia
cast call $PROXY "balanceOf(address)(uint256)" $DEPLOYER --rpc-url base-sepolia
cast call $PROXY "version()(string)" --rpc-url base-sepolia
```

**What you should see:** three receipts with `status 1 (success)`; `250000000 [2.5e8]` (the paper example's $250);
then the last command **fails** with `execution reverted`. V1 has no `version()`. Remember that error: after Step 4
the same command returns `"2"`.

**Done when:** both contracts are verified on Basescan, `cast implementation $PROXY` prints `$IMPL_V1`, and your
balance is 250000000.

**Commit:** (in Window A, on a new branch `upgrade-v2`) `Record StableCoin V1 deployment on Base Sepolia`: only
`broadcast/Deploy.s.sol/84532/run-*.json`. Ask Claude to show `!git status` first.

---

## Step 4 — The upgrade: type it, test it, dry-run it, send it (70 min)

**Learn.**
- An upgrade script should **check its own result** before it finishes: the slot points at the new implementation,
  the supply didn't change, and the new function works. `forge script` runs the whole script in a **simulation
  first** and only then broadcasts what it recorded. So if any `require` fails, **nothing is sent**.
- In a Foundry test, a script's `vm.startBroadcast()` sends as `DEFAULT_SENDER` (a fixed test address from
  forge-std). On the live chain it's whoever you pass as `--sender` and sign with `--account`. So the test grants
  `UPGRADER_ROLE` to `DEFAULT_SENDER`, just as you will grant it to `$DEPLOYER`.

**Prompt 1 (plan mode): tests first, function empty.**
> On branch upgrade-v2, add `script/UpgradeToV2.s.sol`, contract `UpgradeToV2 is Script`, with:
> - `bytes32 internal constant IMPLEMENTATION_SLOT` = the ERC-1967 implementation slot, with a comment showing how
>   it's derived;
> - `run()` that returns `upgrade(vm.envAddress("PROXY"))`;
> - `implementationOf(address proxy) public view returns (address)` that reads the slot with `vm.load`;
> - `upgrade(address proxy) public returns (StableCoinV2 coinV2)` whose body is only
>   `revert("TODO: type upgrade() by hand");`. I will type it myself.
> Add `test/UpgradeScript.t.sol`, contract `UpgradeScriptTest is BaseTest`. In setUp, call `super.setUp()`, create the script, and mint 250 * ONE_DOLLAR to alice as the minter.
> Two tests: `test_ScriptUpgradesAndKeepsState` (admin grants UPGRADER_ROLE to DEFAULT_SENDER; run
> `script.upgrade(address(coin))`; assert the returned address equals the proxy, the slot changed, `version()` is
> "2", alice's balance and totalSupply are 250_000_000) and `test_RevertWhen_SignerIsNotUpgrader` (no grant; expect
> `AccessControlUnauthorizedAccount(DEFAULT_SENDER, UPGRADER_ROLE)`). Read role ids into locals before any prank.
> Run `!forge test --mc UpgradeScriptTest` and show me that both fail.

**What you should see:** `[FAIL: TODO: type upgrade() by hand] test_ScriptUpgradesAndKeepsState` and
`[FAIL: Error != expected error: TODO: type upgrade() by hand != AccessControlUnauthorizedAccount(...)]`.
Commit them: `Add failing tests for the upgrade script`.

**Type it yourself** (in your editor, not Claude): replace the body of `upgrade` in `script/UpgradeToV2.s.sol`.

```solidity
    function upgrade(address proxy) public returns (StableCoinV2 coinV2) {
        StableCoin coin = StableCoin(proxy);
        address oldImpl = implementationOf(proxy);
        uint256 supplyBefore = coin.totalSupply();

        vm.startBroadcast();
        StableCoinV2 newImpl = new StableCoinV2();
        coin.upgradeToAndCall(address(newImpl), "");
        vm.stopBroadcast();

        coinV2 = StableCoinV2(proxy);
        require(implementationOf(proxy) == address(newImpl), "slot not updated");
        require(implementationOf(proxy) != oldImpl, "implementation did not change");
        require(coinV2.totalSupply() == supplyBefore, "supply changed");
        require(keccak256(bytes(coinV2.version())) == keccak256("2"), "not V2");

        console.log("Old implementation:", oldImpl);
        console.log("New implementation:", address(newImpl));
        console.log("Proxy (unchanged): ", proxy);
    }
```

Line by line against the paper example: `oldImpl` is `0xAAAA`; the two broadcast lines are the **only** transactions
(deploy `0xBBBB`, then point the slot at it); the four `require`s are the paper's "after" column. Add
`import {StableCoin} from "../src/StableCoin.sol";` and `console` to the forge-std import if Claude didn't.

**Predict:** both tests pass? Then run `!forge test`, `!forge fmt --check`.

**What you should see:** `[PASS] test_RevertWhen_SignerIsNotUpgrader`, `[PASS] test_ScriptUpgradesAndKeepsState`,
and the full suite at **22 tests passed**.

**Break it on purpose.** Change the last digit of `IMPLEMENTATION_SLOT` from `c` to `d` (`...382bbd`) and run
`!forge test --mc UpgradeScriptTest`. **Predict** which test fails and with which message. (Mine:
`[FAIL: slot not updated] test_ScriptUpgradesAndKeepsState`, while the revert test still passes.) Ask Claude: *"Why
did the upgrade itself still succeed, but the check failed?"* (The proxy uses the real slot; your script read the
wrong one, so it saw `0x0`.) Put the `c` back and re-run.

**Commit:** `Add UpgradeToV2 script that checks its own result`. Push, open the PR, wait for green CI, merge, pull
`main`. (Same `gh` commands as Step 2.) An upgrade runs from reviewed, merged code, never from a working copy.

**4b. Dry-run the upgrade against the live proxy (Window A).**

```text
!PROXY=0xYourProxy forge script script/UpgradeToV2.s.sol:UpgradeToV2 --rpc-url base-sepolia --sender 0xYourDeployerAddress
```

**Predict:** it fails. Why? (You hold the admin and minter roles, not `UPGRADER_ROLE`.)

**What you should see:**
`Error: script failed: AccessControlUnauthorizedAccount(0xYourDeployer, 0x189ab7a9244df0848122154315af71fe140f3db0fe014031783b0946b8c9d2e3)`.
The second value is `keccak256("UPGRADER_ROLE")`; check with `!cast keccak UPGRADER_ROLE`. The dry run caught a
mistake that would otherwise have cost a failed transaction. This is exactly what it's for.

**4c. 🔑 Window B: grant the role, then dry-run again in Window A.**

```bash
cast send $PROXY "grantRole(bytes32,address)" $(cast keccak "UPGRADER_ROLE") $DEPLOYER --account l2-deployer --rpc-url base-sepolia
```

Repeat the 4b dry run in Window A. **What you should see:** `Old implementation: $IMPL_V1`, a `New implementation`
address, `Proxy (unchanged): $PROXY`, `Estimated total gas used for script: 2279048` (or close), and
`SIMULATION COMPLETE`.

**4d. 🔑 Window B: the real upgrade.**

```bash
forge script script/UpgradeToV2.s.sol:UpgradeToV2 \
  --rpc-url base-sepolia \
  --account l2-deployer \
  --sender $DEPLOYER \
  --broadcast \
  --verify
export IMPL_V2=0xTheNewImplementationAddress
```

**4e. Prove it worked, from the chain itself:**

```bash
cast implementation $PROXY --rpc-url base-sepolia
cast call $PROXY "version()(string)" --rpc-url base-sepolia
cast call $PROXY "balanceOf(address)(uint256)" $DEPLOYER --rpc-url base-sepolia
cast logs --address $PROXY "Upgraded(address indexed)" --from-block <the block of the upgrade tx> --rpc-url base-sepolia
```

**Predict all four, then compare:** `$IMPL_V2` (lowercase); `"2"` (the command that failed in Step 3);
`250000000 [2.5e8]`; one log whose second topic ends in your `$IMPL_V2` address. (Use the block number from the
upgrade receipt; public RPCs refuse very large block ranges.) On Basescan, the proxy's **Read as Proxy** tab now
shows `version`, and the proxy's **Events** list shows `Upgraded`. If Basescan still shows the old implementation,
repeat **Is this a proxy? → Verify → Save**.

**Done when:** the four checks match your predictions and `$IMPL_V2` is verified on Basescan.

**Commit:** on a branch `record-upgrade`: `Record StableCoinV2 upgrade on Base Sepolia` (only
`broadcast/UpgradeToV2.s.sol/84532/run-*.json`).

---

## Step 5 — README, INTERVIEW.md, push (30 min)

**Prompt 1 (plan mode):**
> On branch record-upgrade, update @README.md:
> 1. Change "Everything runs on a local test chain" in the intro: it now also runs on Base Sepolia.
> 2. Add a "Live deployment (Base Sepolia, chain 84532)" section near the top with a table: proxy (use this)
>    `<PROXY>`, implementation V1 `<IMPL_V1>`, implementation V2 (current) `<IMPL_V2>`, deployer/admin
>    `<DEPLOYER>`, each linked to `https://sepolia.basescan.org/address/...`, plus links to the upgrade transaction
>    and the $250 mint transaction. Read the addresses and hashes from the committed
>    broadcast/*/84532/run-latest.json files, not from memory, and show me where each came from.
> 3. Add "How to check it yourself": the `cast implementation`, `cast call ... version()` and two `cast keccak`
>    lines (on-chain code vs `forge inspect StableCoinV2 deployedBytecode`).
> 4. Under Known limitations: one test wallet holds every role on the testnet (admin, minter, upgrader); in
>    production each would be a separate multisig, and the upgrade would go through a timelock.
> 5. Update the Layout section for `script/UpgradeToV2.s.sol`, `test/DeployScript.t.sol`,
>    `test/UpgradeScript.t.sol` and `GUIDE-live-deploy.md`.

**Prompt 2:**
> Create INTERVIEW.md with 5 questions and model answers, each answer 4–8 sentences and grounded in this repo:
> 1. Walk me through how you deployed and upgraded a UUPS stablecoin on a live L2. What did you check before and
>    after the upgrade transaction?
> 2. Why did your dry run of the upgrade fail, and what does that tell you about dry runs vs tests?
> 3. What does Basescan verification prove, and what doesn't it prove? How did you check the bytecode yourself?
> 4. How did you keep the deployer key away from your AI coding assistant? Where are the limits of deny rules?
> 5. Your deploy works on Base Sepolia. What changes for Base mainnet? (Keys in a hardware wallet or KMS, roles to
>    multisigs, a timelock, `openzeppelin-foundry-upgrades` validation, monitoring for `Upgraded` and
>    `RoleGranted`, the L1 data fee.)

**You check:** every address in the README is clickable and matches `cast implementation $PROXY`; open each one on
Basescan. Read each INTERVIEW answer out loud once; fix anything you wouldn't say in an interview.

**Done when:** PR merged, CI green, and you can explain the paper example without notes.

**Commit:** `Document the live Base Sepolia deployment and upgrade` → push, PR, merge.

---

## Check your understanding (day 2, before Part B)

<details><summary>1. Your dry run used <code>--sender</code> but no key. How could it simulate a transaction "from" your address without your signature?</summary>
A simulation doesn't need a signature: Foundry runs the transactions against a copy of the live chain's state and
pretends they come from that address. Only a real broadcast needs a signature, because the network checks it. That
is why Claude can run dry runs safely in Window A.
</details>

<details><summary>2. Why did we pin <code>evm_version = "prague"</code> and solc 0.8.30 before deploying, and not after?</summary>
Verification recompiles the source with the settings you submit and compares bytecode. If a <code>foundryup</code>
changes the default (Foundry 1.11 defaults to <code>osaka</code> and no optimizer), the recompiled bytecode no longer
matches what's on-chain. Pinning first means deploy day and verify day use identical settings. Base must also support
the opcodes the chosen EVM version may emit.
</details>

<details><summary>3. Why are <code>--broadcast</code> and <code>cast send</code> on the deny list instead of the ask list here?</summary>
In this workflow a human always signs in Window B, so Claude never legitimately needs them. An "ask" rule can be
approved by a tired click; a deny rule can't. The keystore and the second terminal are the real protection; the
rule is the seatbelt.
</details>

<details><summary>4. After the upgrade, where does your 250000000 balance live, and why didn't it move?</summary>
In the proxy's storage. The implementations only hold code; the proxy delegatecalls into them, so their code reads
and writes the proxy's storage. The upgrade changed one slot (the ERC-1967 implementation slot) and nothing else.
</details>

<details><summary>5. Your upgrade script's <code>require</code>s run after <code>vm.stopBroadcast()</code>. How can they stop a transaction that was already "sent"?</summary>
They aren't sent yet. <code>forge script</code> simulates the whole <code>run()</code> first, collecting the broadcast
calls. Only if the whole simulation succeeds does it send them. A failing <code>require</code> fails the simulation, so
nothing reaches the chain.
</details>

<details><summary>6. The old implementation <code>$IMPL_V1</code> is still on-chain. Is that a risk? What protects it?</summary>
Anyone can call it directly, but it has no balances (those live in the proxy) and its constructor called
<code>_disableInitializers()</code>, so nobody can initialize it and become its admin. <code>DeployScript.t.sol</code>
checks exactly that. It also makes rollback possible: upgrading back to it is one transaction.
</details>

---

## When you're done

Tell the roadmap chat **"done"**. It will review both repos, run the tests, check your addresses on Basescan, and
tick the Phase 5 row.

## Level up

**Let Claude prepare and simulate; you sign. Make the dry run your gate.** For anything irreversible on a chain,
Claude writes the script, its test and the dry-run command, and runs the dry run with `--sender` only, against the
live chain's real state. You then run the **same command** in a terminal Claude can't see, adding only `--account`
and `--broadcast`. Make the script check its own result with `require`s, because a failed check stops the whole
broadcast. Where a human always signs, **deny** broadcast commands instead of asking, and add a deny rule for any
command that can print a key (`cast wallet new` with no folder, since Foundry 1.11). Test new rules with a canary in
a fresh session, because Claude Code reads its settings at startup.
