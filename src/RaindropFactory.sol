// SPDX-License-Identifier: AEL
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/access/Ownable.sol";
import {RainDrop} from "./Raindrop.sol";

contract RainDropFactory is Ownable {
    error RainDropFactory_InvalidIndex();
    error RainDropFactory_UnauthorizedInteraction();
    error RainDropFactory_InvalidVault();

    struct Vault {
        address vaultAddress;
        string name;
        address coin;
        string symbol;
    }

    uint256 public vaultId;
    mapping(uint256 => Vault) public vaults;
    mapping(address => bool) public isValidVault;
    mapping(address => address[]) public creatorToVaults;
    mapping(address => uint256) public creatorVaultCount;
    mapping(address => mapping(address => bool)) public hasUserInteracted;
    mapping(address => address[]) public userVaultHistory;

    event VaultCreated(address indexed vaultAddress, address indexed creator, address indexed coin);
    event UserVaultInteracted(address indexed user, address indexed vault);
    event UserVaultInteractionRemoved(address indexed user, address indexed vault);

    constructor(address _initialOwner) Ownable(_initialOwner) {}

    function createVault(
        string memory name,
        string memory symbol,
        address _coin,
        address _vaultCreator,
        uint256 _vaultCreatorFee,
        uint256 _treasuryFee
    ) external returns (address) {
        RainDrop newVault = new RainDrop(name, symbol, _coin, _vaultCreator, _vaultCreatorFee, _treasuryFee);

        vaultId++;
        isValidVault[address(newVault)] = true;
        vaults[vaultId] = Vault({vaultAddress: address(newVault), name: name, coin: _coin, symbol: symbol});

        creatorToVaults[msg.sender].push(address(newVault));
        creatorVaultCount[msg.sender]++;
        emit VaultCreated(address(newVault), msg.sender, _coin);
        return address(newVault);
    }

    function addInteraction(address user, address vault) external {
        if (msg.sender != vault && msg.sender != user) revert RainDropFactory_UnauthorizedInteraction();
        if (!isValidVault[vault]) revert RainDropFactory_InvalidVault();
        if (!hasUserInteracted[user][vault]) {
            hasUserInteracted[user][vault] = true;
            userVaultHistory[user].push(vault);
            emit UserVaultInteracted(user, vault);
        }
    }
    
    function removeInteraction(address vault) external {
        if (!isValidVault[vault]) revert RainDropFactory_InvalidVault();
        if (hasUserInteracted[msg.sender][vault]) {
            hasUserInteracted[msg.sender][vault] = false;
            _removeVaultFromUserArray(msg.sender, vault);
            emit UserVaultInteractionRemoved(msg.sender, vault);
        }
    }

    function _removeVaultFromUserArray(address user, address vault) internal {
        address[] storage userVaults = userVaultHistory[user];
        for (uint256 i = 0; i < userVaults.length; i++) {
            if (userVaults[i] == vault) {
                userVaults[i] = userVaults[userVaults.length - 1];             // Move the last element to the position of the element to be removed
                userVaults.pop();
                break;
            }
        }
    }

    function getCreatorVaultsSlice(address creator, uint256 start, uint256 end) external view returns (address[] memory) {
        address[] storage creatorVaults = creatorToVaults[creator];
        if (creatorVaults.length == 0) return new address[](0);
        if (end >= creatorVaults.length) end = creatorVaults.length - 1;
        _checkIndices(start, end);
        uint256 len = end - start + 1;
        address[] memory slice = new address[](len);
        for (uint256 i = 0; i < len; i++) {
            slice[i] = creatorVaults[start + i];
        }
        return slice;
    }

    function getUserVaultHistorySlice(address user, uint256 start, uint256 end) external view returns (address[] memory) {
        address[] storage userVaults = userVaultHistory[user];
        if (userVaults.length == 0) return new address[](0);
        _checkIndices(start, end);
        if (end >= userVaults.length) end = userVaults.length - 1;
        uint256 len = end - start + 1;
        address[] memory slice = new address[](len);
        for (uint256 i = 0; i < len; i++) {
            slice[i] = userVaults[start + i];
        }
        return slice;
    }

    function getVaultsSlice(uint256 start, uint256 end) external view returns (Vault[] memory) {
        _checkIndices(start, end);
        if (end > vaultId) end = vaultId;
        uint256 len = end - start + 1;
        Vault[] memory slice = new Vault[](len);
        for (uint256 i = 0; i < len; i++) {
            slice[i] = vaults[start + i];
        }
        return slice;
    }

    function getVaults(address _creator) external view returns (address[] memory) {
        return creatorToVaults[_creator];
    }

    function getVaultById(uint256 id) external view returns (Vault memory) {
        Vault memory v = vaults[id];
        if (v.vaultAddress == address(0)) revert RainDropFactory_InvalidIndex();
        return v;
    }

    function getUserVaultHistoryLength(address user) external view returns (uint256) {  return userVaultHistory[user].length; }
    function _checkIndices(uint256 start, uint256 end) internal pure {  if (start > end) revert RainDropFactory_InvalidIndex(); }
}