# Interview questions: the live upgrade

Five questions about this project, with answers based on what is in this repo and on Base Sepolia. Addresses and
transaction links are in the [README](README.md#live-deployment-base-sepolia-chain-84532).

## 1. Walk me through how you deployed and upgraded a UUPS stablecoin on a live L2. What did you check before and after the upgrade transaction?

I deployed `StableCoin` behind an `ERC1967Proxy` on Base Sepolia with `script/Deploy.s.sol`, which runs `initialize` in
the proxy's constructor so nobody can call it first. I minted $250 so there was real state to protect, then upgraded to
`StableCoinV2` with `script/UpgradeToV2.s.sol`. Before sending, all 22 tests passed and I dry-ran the same script against
the live chain. The script also checks itself with four `require`s: the implementation slot holds the new address, it
changed, the total supply didn't, and `version()` is "2". Foundry simulates the whole script before it broadcasts, so a
failed check means nothing is sent. Afterwards I read the chain with `cast`: the slot and the `Upgraded` event both
showed the V2 address, `version()` returned "2", and the supply was still 250000000. One thing I'd change: I ran the
upgrade from the pull request's commit after CI passed but before merging it, and a team should only upgrade from
reviewed, merged code.

## 2. Why did your dry run of the upgrade fail, and what does that tell you about dry runs vs tests?

It reverted with `AccessControlUnauthorizedAccount` because my deployer was the admin and a minter but didn't have
`UPGRADER_ROLE`. That is by design: even the admin has to grant itself the role first, which emits a public
`RoleGranted` event. My tests passed because `test/UpgradeScript.t.sol` grants the role inside the success test, and a
second test confirms that the script reverts without it. So tests show that the code is right for a state I set up, while
a dry run shows whether this exact transaction works on the state the chain has now. I need both, because the code was
correct and the live setup wasn't ready. A dry run isn't a guarantee either: it needs no signature, and the chain can
change before the real transaction lands.

## 3. What does Basescan verification prove, and what doesn't it prove? How did you check the bytecode yourself?

The explorer recompiles the source I submit with the same settings and compares the result with the code on chain. A
match proves that this source produces this bytecode, so people can read what they are using. It doesn't prove the code
is safe, that the roles are in good hands, or that the proxy will still point to this implementation tomorrow. All three
contracts show as verified on Blockscout, but I also compared the code myself by hashing `cast code` and
`forge inspect StableCoinV2 deployedBytecode`. At first the hashes were different. `UUPSUpgradeable` stores the
implementation's own address as an immutable, which is written into the code at deployment, while the local build has
zeros there. With that address zeroed out, the hashes match, and this only works because `foundry.toml` pins the
compiler, EVM version and optimizer.

## 4. How did you keep the deployer key away from your AI coding assistant? Where are the limits of deny rules?

The key is in an encrypted Foundry keystore, and I typed its password only in a separate terminal that the assistant
can't see. The assistant wrote code and ran dry runs with `--sender`, which takes an address and no key, and I signed
every real transaction myself. `.claude/settings.json` also denies reading `.env` and the keystore, printing keys,
`cast send`, and `forge script` with `--broadcast`. When I asked the assistant to broadcast, it refused and ran the
simulation instead. Deny rules have limits, because they match the text of a command: a wrapper script or a different
spelling can get past them, and a program that is allowed to run can still open files itself. So the rules are the
seatbelt, and the real protection is that the assistant never has the password. As a last check, a gitleaks job in CI
scans the whole git history for committed secrets.

## 5. Your deploy works on Base Sepolia. What changes for Base mainnet?

The code would barely change, but control over it would. On the testnet one wallet is admin, minter and upgrader; on
mainnet the admin and upgrader roles would go to separate multisigs, with signers using hardware wallets, and the
minting service's key would live in a KMS. Upgrades would go through a timelock, so holders can see a change before it
takes effect. I'd add OpenZeppelin's `openzeppelin-foundry-upgrades` validation to CI, because storage compatibility is
checked today only by tests and `UPGRADE_CHECKLIST.md`. I'd set up alerts for `Upgraded` and `RoleGranted`, since an
unexpected one could mean a stolen key, and have `pause()` and a rollback ready. I'd also get an independent audit. Fees
become real money: Base charges for L2 gas plus an L1 data fee, which was almost nothing on the testnet but depends on
Ethereum's gas price on mainnet.
