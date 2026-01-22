# VALYGO (VYO) ERC-20 Smart Contract

This repository contains the **VALYGO (VYO)** token smart contract written in Solidity.

It is a **fixed-supply ERC-20 token** with built-in **anti-whale protection**, an **irreversible trading enable switch**, and a **USDT/USDC presale module** with adjustable pricing (until permanently locked).

---

## Token Details

- **Name:** VALYGO  
- **Symbol:** VYO  
- **Decimals:** 18  
- **Total Supply:** 100,000,000 VYO (fixed)

The full supply is assigned to the deployer at deployment.

---

## Key Features

### Fixed Supply
- No minting functions
- No burning functions
- Total supply never changes

### Anti-Whale Protection
The contract includes:
- **Max transaction limit** (`maxTxAmount`)
- **Max wallet limit** (`maxWalletAmount`)
- Exclusion list (`isExcludedFromLimits`) for owner/contract/sale wallets

Default values on deployment:
- **Max Tx:** 0.25% of total supply  
- **Max Wallet:** 2% of total supply

### Trading Control (One-Way)
Trading is **disabled by default**.

Before trading is enabled, transfers are only allowed if:
- sender OR receiver is excluded from limits

Enable trading:
- `enableTrading()` can be called **only once**
- Trading **cannot be disabled again**

### USDT / USDC Presale
Users can buy VYO using:
- `buyWithUSDT(uint256 amount)`
- `buyWithUSDC(uint256 amount)`

Presale wallets:
- `fundsWallet` receives stablecoins (USDT/USDC)
- `saleWallet` provides VYO tokens to buyers

### Integer Pricing + Price Lock
Owner sets pricing as:

- `tokensPerUSDT` = VYO amount (18 decimals) per **1 full USDT**
- `tokensPerUSDC` = VYO amount (18 decimals) per **1 full USDC**

Set prices:
- `setTokenPrices(perUSDT, perUSDC)`

Lock prices permanently:
- `lockPrice()`

### Full USDT/USDC Only (No Decimals)
USDT and USDC use **6 decimals**, but this contract accepts **only full units**.

Examples:
- ✅ 1 USDT = 1,000,000
- ❌ 1.5 USDT = 1,500,000 (rejected)

This prevents fractional stablecoin purchases and keeps pricing simple.

### Reentrancy Protection
Presale buy functions are protected with `nonReentrant`.

### Safe Stablecoin Transfers
Stablecoin transfers use a safe low-level call with:
- contract existence check
- success + return-value validation

### Ownable2Step Ownership
Ownership transfers happen in two steps:
1. `transferOwnership(newOwner)`
2. `acceptOwnership()` (called by pending owner)

Optional:
- `renounceOwnership()` removes ownership permanently

---

## Contract Structure

- `IERC20` → ERC-20 interface
- `Ownable2Step` → 2-step ownership transfer
- `ReentrancyGuard` → reentrancy protection
- `VALYGO` → main ERC-20 token + presale + anti-whale logic

---

## Deployment Behavior

On deployment:

- 100% supply is assigned to the deployer
- trading is disabled
- deployer is excluded from limits
- contract is excluded from limits
- `fundsWallet = deployer`
- `saleWallet = deployer`
