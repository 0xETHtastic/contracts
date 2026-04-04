// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {
    AdvancedStrings
} from "@evvm/testnet-contracts/library/utils/AdvancedStrings.sol";
import {EvvmService} from "@evvm/testnet-contracts/library/EvvmService.sol";

/**
 * @title CCTP Service
 * @notice EVVM service that lets any user initiate a Circle CCTP cross-chain transfer
 *         without holding native gas on the destination chain. A trusted operator
 *         executes the actual CCTP call on behalf of the user, covering gas costs,
 *         and is compensated through EVVM's payment layer.
 * @dev Deployed on Arc, where USDC is the native chain coin. Inherits `EvvmService`
 *      which provides `requestPay` and `makeCaPay` for interacting with EVVM's Core
 *      contract. The service flow is:
 *      1. Validate and consume the service-level nonce (replay protection).
 *      2. Pull the USDC bridge amount (plus executor priority fee) from the user's EVVM balance.
 *      3. Forward the USDC amount to `trustedEOA` via EVVM's CA-pay so the operator
 *         can fund the CCTP deposit and cover destination-chain gas.
 */
contract CctpService is EvvmService {
    /*
     * @notice Trusted externally-owned account that executes the CCTP bridge call
     *         and is compensated for gas costs through the EVVM priority-fee mechanism.
     */
    address private trustedEOA;

    /**
     * @notice Initializes the CCTP service
     * @param _coreAddress    Address of the EVVM Core contract
     * @param _stakingAddress Address of the EVVM Staking contract
     * @param _trustedEOA     Address of the operator that executes the CCTP calls
     */
    constructor(
        address _coreAddress,
        address _stakingAddress,
        address _trustedEOA
    ) EvvmService(_coreAddress, _stakingAddress) {
        trustedEOA = _trustedEOA;
    }

    /**
     * @notice Initiates a gasless CCTP cross-chain transfer on behalf of a user
     * @dev Execution steps:
     *      1. `core.validateAndConsumeNonce` verifies `signature` and prevents replay
     *         for this specific `(destinationChain, amount)` combination.
     *      2. `requestPay` pulls `amount` (plus `priorityFeeEvvm`) from the user's
     *         EVVM balance into this contract, validated by `signatureEvvm`.
     *      3. `makeCaPay` forwards `amount` from this contract to `trustedEOA` via
     *         EVVM's contract-authorized payment, so the operator can execute the
     *         CCTP deposit and pay destination-chain gas.
     *
     *      Both signatures must be produced off-chain by `user` before calling.
     *
     * @param user              Address of the user initiating the bridge transfer
     * @param destinationChain  Human-readable identifier of the target chain (e.g. "ethereum")
     * @param amount            Amount of USDC (Arc native coin, 6 decimals) to bridge
     * @param nonce             Service-level nonce for replay protection of the bridge intent
     * @param isAsyncExec       `true` if `nonce` is an async nonce, `false` for sequential
     * @param signature         ECDSA signature from `user` over the bridge intent
     * @param priorityFeeEvvm   Extra fee in USDC paid to the executor via EVVM
     * @param nonceEvvm         EVVM payment nonce for the `requestPay` call
     * @param isAsyncExecEvvm   `true` if `nonceEvvm` is an async nonce, `false` for sequential
     * @param signatureEvvm     ECDSA signature from `user` authorizing the EVVM payment
     */
    function executeCrosschain(
        address user,
        string calldata destinationChain,
        uint256 amount,
        uint256 nonce,
        bool isAsyncExec,
        bytes memory signature,
        uint256 priorityFeeEvvm,
        uint256 nonceEvvm,
        bool isAsyncExecEvvm,
        bytes memory signatureEvvm
    ) external {
        core.validateAndConsumeNonce(
            user,
            address(0),
            keccak256(
                abi.encode("executeCrosschain", destinationChain, amount)
            ),
            trustedEOA,
            nonce,
            isAsyncExec,
            signature
        );

        requestPay(
            user,
            core.getChainHostCoinAddress(),
            amount,
            priorityFeeEvvm,
            trustedEOA,
            nonceEvvm,
            isAsyncExecEvvm,
            signatureEvvm
        );

        makeCaPay(trustedEOA, core.getChainHostCoinAddress(), amount);
    }
}
