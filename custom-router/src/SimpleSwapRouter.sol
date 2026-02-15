// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {Currency, CurrencyLibrary} from "v4-core/types/Currency.sol";
import {CurrencySettler} from "@uniswap/v4-core/test/utils/CurrencySettler.sol";
import {IUnlockCallback} from "v4-core/interfaces/callback/IUnlockCallback.sol";
import {SwapParams} from "v4-core/types/PoolOperation.sol";
import {IMsgSender} from "v4-periphery/src/interfaces/IMsgSender.sol";

contract SimpleSwapRouter is IUnlockCallback, IMsgSender {
    using CurrencyLibrary for Currency;
    using CurrencySettler for Currency;

    IPoolManager public immutable manager;

    // Struct to pass data through the callback
    struct CallbackData {
        address sender;
        PoolKey key;
        SwapParams params;
        bytes hookData;
    }

    constructor(IPoolManager _manager) {
        manager = _manager;
    }

    error CallerNotManager();

    // IMsgSender implementation
    function msgSender() external view returns (address) {
        address stored;
        assembly {
            // Use a dedicated transient storage slot derived from keccak256("MSG_SENDER")
            // We compute the slot in assembly to avoid Solidity constant-expression
            // limitations inside inline assembly.
            mstore(0x00, 0x4d53475f53454e444552000000000000000000000000000000000000000000)
            let slot := keccak256(0x00, 10)
            stored := tload(slot)
        }
        return stored;
    }

    function unlockCallback(bytes calldata rawData) external returns (bytes memory) {
        if (msg.sender != address(manager)) revert CallerNotManager();

        // Store the original sender in transient storage
        // This will be read by msgSender() when hooks call it
        CallbackData memory data = abi.decode(rawData, (CallbackData));
        address originalSender = data.sender;
        assembly {
            mstore(0x00, 0x4d53475f53454e444552000000000000000000000000000000000000000000)
            let slot := keccak256(0x00, 10)
            tstore(slot, originalSender)
        }

        BalanceDelta delta = manager.swap(data.key, data.params, data.hookData);

        _settleBalances(data.sender, data.key, delta);

        return abi.encode(delta);
    }

    // ... rest of the contract

    function swap(PoolKey memory key, SwapParams memory params, bytes memory hookData)
        external
        payable
        returns (BalanceDelta delta)
    {
        // Unlock the PoolManager, which will trigger unlockCallback
        delta = abi.decode(
            manager.unlock(abi.encode(CallbackData({sender: msg.sender, key: key, params: params, hookData: hookData}))),
            (BalanceDelta)
        );

        // Refund any leftover ETH to the sender
        uint256 ethBalance = address(this).balance;
        // if (ethBalance > 0) {
        //     CurrencyLibrary.NATIVE.transfer(msg.sender, ethBalance);
        // }
    }

    function _settleBalances(address sender, PoolKey memory key, BalanceDelta delta) internal {
        // Handle currency0
        int256 delta0 = delta.amount0();
        if (delta0 < 0) {
            // User owes tokens to PoolManager - settle the debt
            key.currency0.settle(
                manager,
                sender,
                uint256(-delta0),
                false // not using ERC-6909 claims
            );
        } else if (delta0 > 0) {
            // PoolManager owes tokens to user - take them
            key.currency0.take(manager, sender, uint256(delta0), false);
        }

        // Handle currency1
        int256 delta1 = delta.amount1();
        if (delta1 < 0) {
            key.currency1.settle(manager, sender, uint256(-delta1), false);
        } else if (delta1 > 0) {
            key.currency1.take(manager, sender, uint256(delta1), false);
        }
    }

    receive() external payable {}
}
