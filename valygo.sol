// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

// ========================================================
//               VALYGO (VYO) Smart Contract 
// ========================================================
// TOKEN INFO:
//   // Name:       VALYGO
//   // Symbol:     VYO
//   // Decimals:   18
//   // Total Supply: 100,000,000 VYO (fixed)
//
// FEATURES:
//   // Fixed supply (no minting, no burning)
//   // Anti-whale protection (maxTxAmount, maxWalletAmount)
//   // enableTrading() — irreversible (trading can’t be disabled)
//   // USDT / USDC presale (buyWithUSDT, buyWithUSDC)
//   // Price adjustable via setTokenPrices() until lockPrice()
//   // ONLY FULL USDT/USDC AMOUNTS (no decimal stables)
//   // Reentrancy protection on buy functions
//   // Safe low-level calls with contract existence check
//   // Ownable2Step-style ownership transfer
// ========================================================


// ================== IERC20 Interface ==================
interface IERC20 {
    function totalSupply() external view returns (uint256);
    function balanceOf(address) external view returns (uint256);
    function transfer(address, uint256) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);
}


// ================== Ownable2Step-style ====================
contract Ownable2Step {
    address private _owner;
    address private _pendingOwner;

    event OwnershipTransferStarted(address indexed previousOwner, address indexed newOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    constructor() {
        _owner = msg.sender;
        emit OwnershipTransferred(address(0), msg.sender);
    }

    modifier onlyOwner {
        require(msg.sender == _owner, "Not owner");
        _;
    }

    function owner() public view returns (address) {
        return _owner;
    }

    function pendingOwner() public view returns (address) {
        return _pendingOwner;
    }

    // Start ownership transfer (step 1)
    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "Zero address");
        _pendingOwner = newOwner;
        emit OwnershipTransferStarted(_owner, newOwner);
    }

    // Accept ownership (step 2) – must be called by pending owner
    function acceptOwnership() external {
        require(msg.sender == _pendingOwner, "Not pending owner");
        address oldOwner = _owner;
        _owner = _pendingOwner;
        _pendingOwner = address(0);
        emit OwnershipTransferred(oldOwner, _owner);
    }

    // Optional: fully renounce ownership
    function renounceOwnership() external onlyOwner {
        address oldOwner = _owner;
        _owner = address(0);
        _pendingOwner = address(0);
        emit OwnershipTransferred(oldOwner, address(0));
    }
}


// ================== Reentrancy Guard ==================
contract ReentrancyGuard {
    uint256 private constant _NOT_ENTERED = 1;
    uint256 private constant _ENTERED     = 2;
    uint256 private _status;

    constructor() {
        _status = _NOT_ENTERED;
    }

    modifier nonReentrant() {
        require(_status != _ENTERED, "Reentrancy");
        _status = _ENTERED;
        _;
        _status = _NOT_ENTERED;
    }
}


// ================== MAIN CONTRACT ======================
contract VALYGO is IERC20, Ownable2Step, ReentrancyGuard {

    // ERC20 metadata
    string private constant _NAME   = "VALYGO";
    string private constant _SYMBOL = "VYO";
    uint8  private constant _DECIMALS = 18;
    uint256 public constant TOTAL_SUPPLY = 100_000_000 * 1e18;

    // ERC20 storage
    mapping(address => uint256) private _balances;
    mapping(address => mapping(address => uint256)) private _allowances;

    // Anti-whale
    uint256 public maxTxAmount;
    uint256 public maxWalletAmount;
    mapping(address => bool) public isExcludedFromLimits;
    bool public tradingEnabled = false;

    // Stablecoin presale
    IERC20 public usdt;
    IERC20 public usdc;
    address public fundsWallet;   // receives USDT/USDC
    address public saleWallet;    // holds VYO for sale
    bool public priceLocked;
    uint256 public tokensPerUSDT; // VYO (18 decimals) per 1 full USDT
    uint256 public tokensPerUSDC; // VYO (18 decimals) per 1 full USDC
    uint256 private constant STABLE_DECIMALS = 1_000_000; // USDT/USDC 6 decimals

    // Events
    event TradingEnabled();
    event PriceLocked();
    event StableTokensUpdated(address usdt, address usdc);
    event TokenPricesUpdated(uint256 usdtPrice, uint256 usdcPrice);
    event TokensPurchased(address buyer, address paymentToken, uint256 stableAmount, uint256 vyoAmount);
    event MaxTxAmountUpdated(uint256 oldAmount, uint256 newAmount);
    event MaxWalletAmountUpdated(uint256 oldAmount, uint256 newAmount);
    event ExcludedFromLimits(address account, bool isExcluded);
    event FundsWalletUpdated(address indexed oldWallet, address indexed newWallet);
    event SaleWalletUpdated(address indexed oldWallet, address indexed newWallet);
    event ContractDeployed(address indexed owner);


    // -------- Constructor --------
    constructor() {
        _balances[msg.sender] = TOTAL_SUPPLY;
        emit Transfer(address(0), msg.sender, TOTAL_SUPPLY);

        maxTxAmount     = (TOTAL_SUPPLY * 25) / 10000; // 0.25%
        maxWalletAmount = (TOTAL_SUPPLY * 2)  / 100;   // 2%

        isExcludedFromLimits[msg.sender] = true;
        isExcludedFromLimits[address(this)] = true;

        fundsWallet = msg.sender;
        saleWallet  = msg.sender;

        emit ContractDeployed(msg.sender);
    }


    // ===== ERC20 metadata getters =====
    function name() external pure returns (string memory) { return _NAME; }
    function symbol() external pure returns (string memory) { return _SYMBOL; }
    function decimals() external pure returns (uint8) { return _DECIMALS; }

    // ===== ERC20 standard logic =====
    function totalSupply() external pure override returns (uint256) { return TOTAL_SUPPLY; }
    function balanceOf(address a) external view override returns (uint256) { return _balances[a]; }
    function allowance(address a, address s) external view override returns (uint256) { return _allowances[a][s]; }

    function approve(address s, uint256 amt) external override returns (bool) {
        _allowances[msg.sender][s] = amt;
        emit Approval(msg.sender, s, amt);
        return true;
    }

    function transfer(address t, uint256 amt) external override returns (bool) {
        _transfer(msg.sender, t, amt);
        return true;
    }

    function transferFrom(address f, address t, uint256 amt) external override returns (bool) {
        uint256 allowed = _allowances[f][msg.sender];
        require(allowed >= amt, "Allowance too low");
        _allowances[f][msg.sender] = allowed - amt;
        emit Approval(f, msg.sender, _allowances[f][msg.sender]);
        _transfer(f, t, amt);
        return true;
    }


    // ===== Internal transfer logic =====
    function _transfer(address f, address t, uint256 amt) internal {
        require(f != address(0) && t != address(0), "Zero address");
        require(_balances[f] >= amt, "Balance too low");

        if (!tradingEnabled) {
            require(isExcludedFromLimits[f] || isExcludedFromLimits[t], "Trading disabled");
        }

        if (!isExcludedFromLimits[f] && !isExcludedFromLimits[t]) {
            require(amt <= maxTxAmount, "Exceeds max tx");
        }

        _balances[f] -= amt;

        if (!isExcludedFromLimits[t]) {
            uint256 newBal = _balances[t] + amt;
            require(newBal <= maxWalletAmount, "Exceeds max wallet");
            _balances[t] = newBal;
        } else {
            _balances[t] += amt;
        }

        emit Transfer(f, t, amt);
    }


    // ===== Trading control =====
    function enableTrading() external onlyOwner {
        require(!tradingEnabled, "Already enabled");
        tradingEnabled = true;
        emit TradingEnabled();
    }


    // ===== Anti-whale config =====
    function setMaxTxAmount(uint256 amt) external onlyOwner {
        require(amt != 0, "Zero amount");
        emit MaxTxAmountUpdated(maxTxAmount, amt);
        maxTxAmount = amt;
    }

    function setMaxWalletAmount(uint256 amt) external onlyOwner {
        require(amt != 0, "Zero amount");
        emit MaxWalletAmountUpdated(maxWalletAmount, amt);
        maxWalletAmount = amt;
    }

    function setExcludedFromLimits(address a, bool ex) external onlyOwner {
        isExcludedFromLimits[a] = ex;
        emit ExcludedFromLimits(a, ex);
    }


    // ===== Stablecoin setup =====
    function setStableTokens(address _usdt, address _usdc) external onlyOwner {
        require(_usdt != address(0) && _usdc != address(0), "Zero address");
        usdt = IERC20(_usdt);
        usdc = IERC20(_usdc);
        emit StableTokensUpdated(_usdt, _usdc);
    }

    function setFundsWallet(address w) external onlyOwner {
        require(w != address(0), "Zero address");
        address old = fundsWallet;
        fundsWallet = w;
        emit FundsWalletUpdated(old, w);
    }

    function setSaleWallet(address w) external onlyOwner {
        require(w != address(0), "Zero address");
        address old = saleWallet;
        saleWallet = w;
        isExcludedFromLimits[w] = true;
        emit ExcludedFromLimits(w, true);
        emit SaleWalletUpdated(old, w);
    }


    // ===== Price control =====
    // tokensPerUSDT / tokensPerUSDC:
    //   amount of VYO (18 decimals) per 1 full USDT/USDC
    function setTokenPrices(uint256 perUSDT, uint256 perUSDC) external onlyOwner {
        require(!priceLocked, "Price locked");
        tokensPerUSDT = perUSDT;
        tokensPerUSDC = perUSDC;
        emit TokenPricesUpdated(perUSDT, perUSDC);
    }

    function lockPrice() external onlyOwner {
        require(!priceLocked, "Already locked");
        priceLocked = true;
        emit PriceLocked();
    }


    // ===== Internal Safe Transfer Helper for ERC20 =====
    function _safeTransferFrom(IERC20 token, address from, address to, uint256 amount) internal {
        require(address(token) != address(0), "Zero token");
        require(address(token).code.length > 0, "Not a contract");

        (bool success, bytes memory data) =
            address(token).call(abi.encodeWithSelector(token.transferFrom.selector, from, to, amount));
        require(success && (data.length == 0 || abi.decode(data, (bool))), "Token transferFrom failed");
    }


    // ===== Presale logic – FULL USDT/USDC ONLY =====

    function buyWithUSDT(uint256 amt) external nonReentrant {
        require(tokensPerUSDT != 0, "Price not set");
        require(address(usdt) != address(0), "USDT not set");
        require(amt != 0, "Zero amount");
        require(amt % STABLE_DECIMALS == 0, "Full USDT only");

        uint256 fullUnits = amt / STABLE_DECIMALS;         // full USDT units
        uint256 vyo = fullUnits * tokensPerUSDT;           // integer-based price

        require(vyo != 0, "Too small");
        require(_balances[saleWallet] >= vyo, "Not enough VYO");

        _transfer(saleWallet, msg.sender, vyo);
        _safeTransferFrom(usdt, msg.sender, fundsWallet, amt);

        emit TokensPurchased(msg.sender, address(usdt), amt, vyo);
    }

    function buyWithUSDC(uint256 amt) external nonReentrant {
        require(tokensPerUSDC != 0, "Price not set");
        require(address(usdc) != address(0), "USDC not set");
        require(amt != 0, "Zero amount");
        require(amt % STABLE_DECIMALS == 0, "Full USDC only");

        uint256 fullUnits = amt / STABLE_DECIMALS;         // full USDC units
        uint256 vyo = fullUnits * tokensPerUSDC;           // integer-based price

        require(vyo != 0, "Too small");
        require(_balances[saleWallet] >= vyo, "Not enough VYO");

        _transfer(saleWallet, msg.sender, vyo);
        _safeTransferFrom(usdc, msg.sender, fundsWallet, amt);

        emit TokensPurchased(msg.sender, address(usdc), amt, vyo);
    }
}