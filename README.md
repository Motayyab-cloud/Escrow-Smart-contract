# Escrow Smart Contract Using the UUPS Upgradeable Proxy Pattern

**Student name:** _[Enter your name]_  
**Student ID:** _[Enter your student ID]_

## 1. Project introduction

This project is a small Ethereum escrow application written in Solidity. A buyer locks ETH into an escrow, the seller accepts the agreement, and the buyer can release payment after acceptance. If the parties disagree, an arbitrator decides who receives the locked ETH.

The implementation uses OpenZeppelin's UUPS upgrade pattern. The ERC-1967 proxy keeps a stable address while its implementation can be upgraded from `EscrowV1` to `EscrowV2`.

## 2. What is escrow?

Escrow is an arrangement in which a neutral third party holds assets until agreed conditions are met. Here, the smart contract holds the buyer's ETH. The contract, rather than a person, enforces the allowed state transitions and transfers.

## 3. Participant roles

- **Buyer:** creates the escrow and deposits the exact agreed amount. The buyer can release funds after seller acceptance, raise a dispute, or reclaim funds before the seller accepts.
- **Seller:** accepts a funded escrow and can raise a dispute.
- **Arbitrator:** resolves a dispute by directing the funds to either the buyer or seller.
- **Administrator/upgrader:** the account passed to `initialize` receives the default admin and `UPGRADER_ROLE`. Keep this account secure.

## 4. Escrow workflow

1. The buyer calls `createEscrow(seller, arbitrator, amount)`.
2. The buyer calls `deposit(escrowId)` with exactly `amount` wei. The escrow status becomes `Funded`.
3. The seller calls `acceptEscrow(escrowId)`. The status becomes `Accepted`.
4. The buyer may call `releaseFunds(escrowId)` to pay the seller.
5. Before acceptance, the buyer may call `refundBuyer(escrowId)`.
6. Either party may raise a dispute while funds are held. The arbitrator resolves it with `resolveDispute(escrowId, releaseToSeller)`.

Each escrow can be paid out only once. The contract updates its status before making an external ETH transfer and guards transfer functions against reentrancy.

## 5. What is a smart contract?

A smart contract is a program deployed to a blockchain. Its code executes when a transaction calls it, and its state and transaction history are recorded on-chain. Contract calls may cost gas, and deployed transactions are generally irreversible.

## 6. What is a proxy?

A proxy is a contract that stores application state and forwards calls to another contract, called an implementation. Users keep interacting with the proxy address. Because the implementation contains the logic, that logic can be replaced while the proxy's address and storage remain.

## 7. What is UUPS?

UUPS means **Universal Upgradeable Proxy Standard**. In this pattern, upgrade logic lives in the implementation. OpenZeppelin's `UUPSUpgradeable` verifies that an upgrade is called through a compatible proxy and delegates authorization to `_authorizeUpgrade`.

This project restricts `_authorizeUpgrade` to `UPGRADER_ROLE`. The deployment script grants that role to the deployer through initialization. A compromised upgrader can replace the contract logic, so this role should be protected and ideally assigned to a multisig for real deployments.

## 8. V1 and V2

- **V1** provides escrow creation, exact-value deposits, seller acceptance, release, disputes, arbitrator decisions, and pre-acceptance buyer refunds.
- **V2** inherits V1, reports `"V2"` from `version()`, and lets a buyer or seller attach up to 256 bytes of metadata to an active escrow.

V2 appends a new mapping after V1's state variables and does not reorder or modify V1 storage. The metadata is stored on-chain and should not contain private information.

## 9. Project structure

```text
Escrow-Upgradeable/
├── src/
│   ├── EscrowV1.sol
│   └── EscrowV2.sol
├── script/
│   ├── Deploy.s.sol
│   └── Upgrade.s.sol
├── test/
│   └── Escrow.t.sol
├── foundry.toml
├── .env.example
├── .gitignore
└── README.md
```

## 10. Install Foundry and project dependencies

Install Foundry using the instructions at [getfoundry.sh](https://getfoundry.sh/). Open a terminal in this project folder, then install the pinned libraries:

```powershell
forge install OpenZeppelin/openzeppelin-contracts@v5.3.0 --no-commit
forge install OpenZeppelin/openzeppelin-contracts-upgradeable@v5.3.0 --no-commit
forge install foundry-rs/forge-std@v1.9.7 --no-commit
```

The project uses Solidity `0.8.24` and explicit remappings in `foundry.toml`. Copy `.env.example` to `.env` and set values only when deploying or upgrading. Never commit `.env` or share a real private key.

## 11. Compile

```powershell
forge build
```

## 12. Test

Run the complete test suite with verbose output:

```powershell
forge test -vv
```

The tests cover escrow state transitions, access control, exact deposits, both dispute outcomes, refunds, repeated-withdrawal prevention, and V1-to-V2 storage and feature behavior.

## 13. Local deployment

Start a local node in one terminal:

```powershell
anvil
```

In another terminal, copy `.env.example` to `.env`. For a local-only exercise, use an Anvil development key as `PRIVATE_KEY` (never use a wallet holding real assets). Then run:

```powershell
forge script script/Deploy.s.sol:Deploy --rpc-url http://127.0.0.1:8545 --broadcast
```

The script prints the V1 implementation and proxy addresses. Save the **proxy address** as `PROXY_ADDRESS` in `.env`; all normal application interactions should use this address.

## 14. Upgrade to V2

With the same authorized upgrader key and local node, run:

```powershell
forge script script/Upgrade.s.sol:Upgrade --rpc-url http://127.0.0.1:8545 --broadcast
```

The script deploys V2, invokes `upgradeToAndCall` through the existing proxy, checks that the proxy now reports `"V2"`, and prints both addresses. The proxy address does not change.

## 15. Example transaction workflow

After deployment, call the proxy as each participant. For example, using Foundry's `cast` CLI:

```powershell
# Buyer creates an escrow for 1 ether.
cast send $PROXY_ADDRESS "createEscrow(address,address,uint256)" $SELLER $ARBITRATOR 1000000000000000000 --private-key $BUYER_PRIVATE_KEY --rpc-url $RPC_URL

# Buyer deposits exactly 1 ether into escrow ID 1.
cast send $PROXY_ADDRESS "deposit(uint256)" 1 --value 1ether --private-key $BUYER_PRIVATE_KEY --rpc-url $RPC_URL

# Seller accepts, then buyer releases payment after acceptance.
cast send $PROXY_ADDRESS "acceptEscrow(uint256)" 1 --private-key $SELLER_PRIVATE_KEY --rpc-url $RPC_URL
cast send $PROXY_ADDRESS "releaseFunds(uint256)" 1 --private-key $BUYER_PRIVATE_KEY --rpc-url $RPC_URL
```

The `$...` values are shell environment variables; set them in your terminal before running the examples. Use participant keys only on a local development chain. A dispute workflow is `raiseDispute(uint256)` from either party followed by `resolveDispute(uint256,bool)` from the arbitrator.

## 16. Security considerations and limitations

- This is an educational example, not an audited production escrow.
- The administrator's upgrade role is highly privileged. Secure it; consider role transfer to a multisig before handling real value.
- The escrow uses exact fixed deposits and only permits refunds before seller acceptance. After acceptance, funds can be released by the buyer or resolved by the arbitrator if disputed.
- ETH transfers use a low-level call, check its result, update state first, and are protected by a reentrancy guard.
- Direct ETH transfers are not supported; use `deposit(escrowId)` with the exact agreed value.
- There is no timeout, cancellation process, fee mechanism, token support, or on-chain verification of off-chain delivery.
- On-chain data is public, including V2 metadata. Do not put personal, confidential, or secret data in metadata.
- Test thoroughly and obtain a professional security review before any real-world deployment.
