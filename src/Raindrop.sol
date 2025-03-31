// SPDX-License-Identifier: AEL
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract RainDrop is ERC20 {
    using SafeERC20 for IERC20;
    IERC20 public coin; // the token that users stake
    address public immutable vaultCreator;
    address public immutable treasury;

    uint256 public immutable vaultCreatorFee; // Numerator for fee that is sent to the vault creator
    uint256 public immutable treasuryFee;     // Numerator for fee that is sent to the treasury
    uint256 public constant DENOMINATOR = 100000;

    event Stake(address indexed staker, uint256 amount);
    event Unstake(address indexed unstaker, uint256 amount);
    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Drop(address indexed dropper, uint256 amount, address token, uint256 deadline);
    event Claim(address indexed claimer, uint256 dropId, uint256 amount);
    event Recover(address indexed recoverer, uint256 dropId, uint256 amount);

    struct Drop {
        address token; // token dropped
        uint256 amount; // total amount dropped
        uint256 amountRemaining; // amount that has not been claimed yet
        uint256 balanceStaked; // total amount of coin staked at the moment of the drop
        uint256 deadline; // timestamp of the block after which recovering the Drop is allowed
        address recoverer; // address that is allowed to recover the drop after the deadline
    }

    uint256 public dropCounter = 0; 
    mapping(uint256 => Drop) public drops;
    mapping(address => uint256) public stakerCounterstamp; // records the dropCounter at the moment when the staker staked.

    constructor(string memory name, string memory symbol, address _coin, address _vaultCreator, 
      address _treasury, uint256 _vaultCreatorFee, uint256 _treasuryFee
    ) ERC20(name, symbol) {
        coin = IERC20(_coin); vaultCreator = _vaultCreator; treasury = _treasury; vaultCreatorFee = _vaultCreatorFee;
        treasuryFee = max(max(_treasuryFee, 300), divUp((_vaultFee + _vaultCreatorFee), 10)); // treasuryFee is max of 0.3%, 10% of other fees or _treasuryFee
    }

    function stake(uint256 amount) external { 
        coin.safeTransferFrom(msg.sender, address(this), amount);
        _mint(to, amount);
        stakerCounterstamp[msg.sender] = dropCounter;
        emit Stake(msg.sender, amount);
    }

    function unstake(uint256 amount) external returns (uint256 amountCoin) { 
        _burn(from, amount);
        coin.safeTransfer(msg.sender, amount);
        emit Unstake(msg.sender, amount);
    }

    function transfer(address to, uint256 value) public override returns (bool) {
        stakerCounterstamp[to] = dropCounter;
        super.transfer(to, value);
        emit Transfer(msg.sender, to, value);
        return true;
    }

    function drop(uint256 amount, address token, uint256 deadline) external {
        (uint256 treasuryAmount, uint256 vaultCreatorAmount) = feeAmounts(amount);
        amountAfterFees = amount - treasuryAmount - vaultCreatorAmount; 
        IERC20(token).safeTransfer(treasury, treasuryAmount);
        IERC20(token).safeTransfer(vaultCreator, vaultCreatorAmount);
        IERC20(token).safeTransferFrom(msg.sender, address(this), amountAfterFees);
        Drop memory d = Drop(token, amountAfterFees, amountAfterFees, coin.balanceOf(address(this)), deadline, msg.sender);
        drops[dropCounter] = d;
        emit Drop(msg.sender, amount, token, deadline);
    }

    function claim(uint256 dropId) external {
        require(stakerCountertamp[msg.sender] <= dropId, "Staker not eligible to claim this drop");
        Drop d = drops(dropId);
        uint256 amount = d.amount * balanceOf(msg.sender) / d.balanceStaked;
        d.amountRemaining -= amount;
        IERC20(d.token).transfer(msg.sender, amount);
        emit Claim(msg.sender, dropId, amount);
    }

    function recover(uint256 dropId) external {
        Drop d = drops(dropId);
        require(d.recoverer == msg.sender, "Recoverer unauthorized");
        require(d.deadline < block.timestamp, "Recovery only authorized after deadline");
        uint256 amount = d.amountRemaining;
        d.amountRemaining = 0;
        IERC20(d.token).transfer(msg.sender, amount);
        emit Recover(msg.sender, dropId, amount);
    }

    function feeAmounts(uint256 amount) public view returns (uint256 treasuryAmount, uint256 vaultCreatorAmount) {
        uint256 totalFeeAmount = _feeAmount(amount, treasuryFee + vaultCreatorFee);
        treasuryAmount = _feeAmount(amount, treasuryFee);
        vaultCreatorAmount = totalFeeAmount - treasuryAmount;
    }

    function _feeAmount(uint256 amount, uint256 feeNumerator) internal pure returns (uint256) {
        return divUp((amount * feeNumerator), DENOMINATOR);
    }

    function divUp(uint256 a, uint256 b) internal pure returns (uint256) { return (a + b - 1)/b; } // Rounding up division. (For example, `divUp(5, 2) = 3`.)
    function max(uint256 a, uint256 b) internal pure returns (uint256) { return (a > b) ? a : b; }
}
