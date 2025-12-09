#!/usr/bin/env python3
"""
Generate timelock payloads for GaugeLiquidityV4 upgrade.

Usage:
    uv run --with web3 python generate_upgrade_payload.py <new_implementation_address> <eta_timestamp>

Output:
    - queueTransaction() calldata for queueing the upgrade
    - executeTransaction() calldata for executing after delay
"""

import sys
import time
from web3 import Web3

# Constants
PROXY_ADMIN = "0xfE612c237A81527a86f2Cac1FD19939CF4F91B9B"
TIMELOCK = "0xD3cFc4E65a73BB6C482383EB38f5C3E1d1411616"
SDYB_GAUGE = "0x28604Ff7B4aEAE28d4d9e54d14038c910844343a"
DELAY = 86400  # 1 day

# Function selectors (Compound-style Timelock)
# queueTransaction(address target, uint256 value, string signature, bytes data, uint256 eta)
QUEUE_SELECTOR = bytes.fromhex("3a66f901")
# executeTransaction(address target, uint256 value, string signature, bytes data, uint256 eta)
EXECUTE_SELECTOR = bytes.fromhex("0825f38f")


def generate_payloads(new_impl: str, eta: int) -> tuple[str, str]:
    """Generate queue and execute payloads."""
    w3 = Web3()
    new_impl = Web3.to_checksum_address(new_impl)

    # ProxyAdmin.upgradeAndCall(proxy, implementation, data)
    # We pass the signature as string and encode the params separately
    signature = "upgradeAndCall(address,address,bytes)"

    # Encode the parameters for upgradeAndCall
    upgrade_params = w3.codec.encode(
        ["address", "address", "bytes"], [SDYB_GAUGE, new_impl, b""]
    )

    # queueTransaction(target, value, signature, data, eta)
    queue_calldata = QUEUE_SELECTOR + w3.codec.encode(
        ["address", "uint256", "string", "bytes", "uint256"],
        [PROXY_ADMIN, 0, signature, upgrade_params, eta],
    )

    # executeTransaction(target, value, signature, data, eta)
    execute_calldata = EXECUTE_SELECTOR + w3.codec.encode(
        ["address", "uint256", "string", "bytes", "uint256"],
        [PROXY_ADMIN, 0, signature, upgrade_params, eta],
    )

    return queue_calldata.hex(), execute_calldata.hex()


def main():
    if len(sys.argv) < 2:
        print(
            "Usage: uv run --with web3 python generate_upgrade_payload.py <new_implementation_address> [eta_timestamp]"
        )
        print()
        print(
            "If eta_timestamp is not provided, it defaults to now + 86400 + 60 (1 day + 1 min buffer)"
        )
        sys.exit(1)

    new_impl = sys.argv[1]

    # ETA must be at least delay seconds in the future
    if len(sys.argv) >= 3:
        eta = int(sys.argv[2])
    else:
        eta = int(time.time()) + DELAY + 60  # 1 day + 1 min buffer

    queue_payload, execute_payload = generate_payloads(new_impl, eta)

    print("=" * 80)
    print("GaugeLiquidityV4 Upgrade Timelock Payloads (Compound-style)")
    print("=" * 80)
    print()
    print(f"New Implementation: {new_impl}")
    print(f"Target Gauge:       {SDYB_GAUGE}")
    print(f"Proxy Admin:        {PROXY_ADMIN}")
    print(f"Timelock:           {TIMELOCK}")
    print(f"Timelock Admin:     0xF930EBBd05eF8b25B1797b9b2109DDC9B0d43063")
    print(f"Delay:              {DELAY} seconds (1 day)")
    print(f"ETA:                {eta}")
    print()
    print("-" * 80)
    print("1. QUEUE TRANSACTION (call from timelock admin)")
    print("-" * 80)
    print(f"To: {TIMELOCK}")
    print(f"Data: 0x{queue_payload}")
    print()
    print("-" * 80)
    print("2. EXECUTE TRANSACTION (after ETA has passed)")
    print("-" * 80)
    print(f"To: {TIMELOCK}")
    print(f"Data: 0x{execute_payload}")
    print()


if __name__ == "__main__":
    main()
