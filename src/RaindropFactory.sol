// SPDX-License-Identifier: AEL
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/access/Ownable.sol";
import {RainDrop} from "./Raindrop.sol";

contract RainDropFactory is Ownable {
    error RainDropFactory_InvalidIndex();

    struct Vault {
        address vaultAddress;
        string name;
        address coin;
        string symbol;
    }

    mapping(uint256 => Vault) public vaults;
    mapping(address => address[]) public creatorToVaults;
    uint256 public vaultId;

    event VaultCreated(
        address indexed vaultAddress,
        address indexed creator,
        address indexed coin
    );

    constructor(address _initialOwner) Ownable(_initialOwner) { }

    function createVault(
        string memory name,
        string memory symbol,
        address _coin,
        address _vaultCreator,
        address _treasury,
        uint256 _vaultCreatorFee,
        uint256 _treasuryFee
    ) external returns (address) {
        RainDrop newVault = new RainDrop(
            name,
            symbol,
            _coin,
            _vaultCreator,
            _treasury,
            _vaultCreatorFee,
            _treasuryFee
        );

        vaultId++;
        vaults[vaultId] = Vault({
            vaultAddress: address(newVault),
            name: name,
            coin: _coin,
            symbol: symbol
        });

        creatorToVaults[msg.sender].push(address(newVault));
        emit VaultCreated(address(newVault), msg.sender, _coin);
        return address(newVault);
    }

    function getVaults(address _creator) external view returns (address[] memory) {
        return creatorToVaults[_creator];
    }

    function getVaultById(uint256 id) external view returns (Vault memory) {
        Vault memory v = vaults[id];
        if (v.vaultAddress == address(0)) revert RainDropFactory_InvalidIndex();
        return v;
    }
}
