

from eth_abi import encode, decode
from eth_utils import keccak, to_checksum_address
import json
import subprocess

# ============================================================================
# CONFIG
# ============================================================================

DEPLOYED_ADDRESSES = {
    # Timelock & Protocol Controller (existing contracts)
    "PROTOCOL_TIMELOCK": "0xB27AFc7844988948fbD6210aEf4e1362BC2D8E6A",
    "PROTOCOL_CONTROLLER": "0x2d8BcE1FaE00a959354aCD9eBf9174337A64d4fb",

    # Old contracts to remove
    "OLD_FACTORY": "0x37b015FA4bA976c57e8e3a0084288d9dcEa06003",
    "OLD_CONVEX_SIDECAR_FACTORY": "0x7Fa7fDb80B17f502C323d14FA654A1e56b03c592",
    "OLD_STRATEGY": "0x7D0775442d5961AE7090e4EC6C76180e8EEeEf54",

    # New deployed contracts
    "MODULE": "0x2C043dD5aDEE81c93A5B5C2CCda00DE9c4Cbfd46",  # RewardReceiverMigrationModule
    "FACTORY": "0xEf9bef9AB7b578eb0654F0cD2C75519c9A3f7FE1",  # CurveFactory
    "SIDECAR_FACTORY": "0x6DfA6232eC23e029d4322115f491a912dE9CF9e7",  # ConvexSidecarFactory
    "ALLOCATOR": "0xf59f24907d03C9288d884dC2100B739E49e3F507",  # OnlyBoostAllocator
    "STRATEGY": "0x9306EB2C5210085dba34d61F0A911Fa9876962e7",  # CurveStrategy

    # Existing contracts
    "GATEWAY": "0xe5d6D047DF95c6627326465cB27B64A8b77A8b91",
    "LOCKER": "0x52f541764E6e90eeBc5c21FF570De0e2D63766B6",
    "MINTER": "0xd061D61a4d941c39E5453435B6345Dc261C2fcE0",
    "DAO_GOVERNANCE": "0xb0552B6860ce5C0202976db056B5e3cc4F9cC765",

    "PREV_MODULE_FOR_OLD_STRATEGY": None,
    "PREV_MODULE_FOR_OLD_FACTORY": None,
}

RPC_URL = "https://eth.llamarpc.com"

PROTOCOL_ID = bytes.fromhex(keccak(text="CURVE").hex()[:8])
PREDECESSOR = bytes32_zero = bytes(32)
SALT = keccak(text="RewardReceiverMigration")
MIN_DELAY = 172800



def cast_call(contract, signature, *args):
    try:
        cmd = ["cast", "call", contract, signature] + [str(arg) for arg in args] + ["--rpc-url", RPC_URL]
        result = subprocess.run(cmd, capture_output=True, text=True, check=True)
        return result.stdout.strip()
    except subprocess.CalledProcessError:
        return None


def get_prev_module(gateway_address, module_to_find):
    sentinel = "0x0000000000000000000000000000000000000001"
    result = cast_call(gateway_address, "getModulesPaginated(address,uint256)", sentinel, "100")

    if not result:
        return "0x0000000000000000000000000000000000000000"

    try:
        data = bytes.fromhex(result[2:] if result.startswith('0x') else result)
        decoded = decode(['address[]', 'address'], data)
        modules = decoded[0]

        prev_module = sentinel
        for module in modules:
            if module.lower() == module_to_find.lower():
                return prev_module
            prev_module = module

        return sentinel
    except Exception:
        return "0x0000000000000000000000000000000000000000"


def auto_fill_prev_modules():
    addrs = DEPLOYED_ADDRESSES

    if addrs["PREV_MODULE_FOR_OLD_STRATEGY"] is None:
        prev = get_prev_module(addrs["GATEWAY"], addrs["OLD_STRATEGY"])
        addrs["PREV_MODULE_FOR_OLD_STRATEGY"] = prev

    if addrs["PREV_MODULE_FOR_OLD_FACTORY"] is None:
        temp_prev = get_prev_module(addrs["GATEWAY"], addrs["OLD_FACTORY"])
        if temp_prev.lower() == addrs["OLD_STRATEGY"].lower():
            addrs["PREV_MODULE_FOR_OLD_FACTORY"] = addrs["PREV_MODULE_FOR_OLD_STRATEGY"]
        else:
            addrs["PREV_MODULE_FOR_OLD_FACTORY"] = temp_prev


def encode_function_call(signature, *args):
    selector = keccak(text=signature)[:4]

    param_types = signature.split('(')[1].split(')')[0]
    if param_types:
        types = [t.strip() for t in param_types.split(',')]
        encoded_params = encode(types, args)
        return selector + encoded_params
    return selector


def build_disable_module_payload(prev_module, module_to_disable, timelock_address, gateway_address):
    disable_data = encode_function_call(
        "disableModule(address,address)",
        prev_module,
        module_to_disable
    )

    signature = keccak(text="execTransaction(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,bytes)")[:4]

    timelock_uint = int(timelock_address, 16)
    safe_signature = timelock_uint.to_bytes(32, 'big') + bytes([0]) + (1).to_bytes(32, 'big')

    params = encode(
        ['address', 'uint256', 'bytes', 'uint8', 'uint256', 'uint256', 'uint256', 'address', 'address', 'bytes'],
        [
            gateway_address,
            0,
            disable_data,
            0,
            0,
            0,
            0,
            '0x0000000000000000000000000000000000000000',
            '0x0000000000000000000000000000000000000000',
            safe_signature
        ]
    )

    return signature + params


def build_enable_module_payload(module_to_enable, timelock_address, gateway_address):
    enable_data = encode_function_call(
        "enableModule(address)",
        module_to_enable
    )

    signature = keccak(text="execTransaction(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,bytes)")[:4]

    timelock_uint = int(timelock_address, 16)
    safe_signature = timelock_uint.to_bytes(32, 'big') + bytes([0]) + (1).to_bytes(32, 'big')

    params = encode(
        ['address', 'uint256', 'bytes', 'uint8', 'uint256', 'uint256', 'uint256', 'address', 'address', 'bytes'],
        [
            gateway_address,
            0,
            enable_data,
            0,
            0,
            0,
            0,
            '0x0000000000000000000000000000000000000000',
            '0x0000000000000000000000000000000000000000',
            safe_signature
        ]
    )

    return signature + params


def build_locker_execute_payload(locker_address, target, call_data, timelock_address, gateway_address):
    locker_execute_data = encode_function_call(
        "execute(address,uint256,bytes)",
        target,
        0,
        call_data
    )

    signature = keccak(text="execTransaction(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,bytes)")[:4]

    timelock_uint = int(timelock_address, 16)
    safe_signature = timelock_uint.to_bytes(32, 'big') + bytes([0]) + (1).to_bytes(32, 'big')

    params = encode(
        ['address', 'uint256', 'bytes', 'uint8', 'uint256', 'uint256', 'uint256', 'address', 'address', 'bytes'],
        [
            locker_address,
            0,
            locker_execute_data,
            0,
            0,
            0,
            0,
            '0x0000000000000000000000000000000000000000',
            '0x0000000000000000000000000000000000000000',
            safe_signature
        ]
    )

    return signature + params


def build_transaction_arrays():
    addrs = DEPLOYED_ADDRESSES

    targets = []
    values = []
    payloads = []

    targets.append(addrs["PROTOCOL_CONTROLLER"])
    values.append(0)
    payloads.append(encode_function_call(
        "setRegistrar(address,bool)",
        addrs["OLD_FACTORY"],
        False
    ))

    targets.append(addrs["PROTOCOL_CONTROLLER"])
    values.append(0)
    payloads.append(encode_function_call(
        "setRegistrar(address,bool)",
        addrs["OLD_CONVEX_SIDECAR_FACTORY"],
        False
    ))

    targets.append(addrs["PROTOCOL_CONTROLLER"])
    values.append(0)
    payloads.append(encode_function_call(
        "setRegistrar(address,bool)",
        addrs["MODULE"],
        True
    ))

    targets.append(addrs["PROTOCOL_CONTROLLER"])
    values.append(0)
    payloads.append(encode_function_call(
        "setRegistrar(address,bool)",
        addrs["FACTORY"],
        True
    ))

    targets.append(addrs["PROTOCOL_CONTROLLER"])
    values.append(0)
    payloads.append(encode_function_call(
        "setRegistrar(address,bool)",
        addrs["SIDECAR_FACTORY"],
        True
    ))

    targets.append(addrs["PROTOCOL_CONTROLLER"])
    values.append(0)
    payloads.append(encode_function_call(
        "setFactory(bytes4,address)",
        PROTOCOL_ID,
        addrs["FACTORY"]
    ))

    targets.append(addrs["PROTOCOL_CONTROLLER"])
    values.append(0)
    payloads.append(encode_function_call(
        "setAllocator(bytes4,address)",
        PROTOCOL_ID,
        addrs["ALLOCATOR"]
    ))

    targets.append(addrs["PROTOCOL_CONTROLLER"])
    values.append(0)
    payloads.append(encode_function_call(
        "setStrategy(bytes4,address)",
        PROTOCOL_ID,
        addrs["STRATEGY"]
    ))

    targets.append(addrs["GATEWAY"])
    values.append(0)
    payloads.append(build_disable_module_payload(
        addrs["PREV_MODULE_FOR_OLD_STRATEGY"],
        addrs["OLD_STRATEGY"],
        addrs["PROTOCOL_TIMELOCK"],
        addrs["GATEWAY"]
    ))

    targets.append(addrs["GATEWAY"])
    values.append(0)
    payloads.append(build_enable_module_payload(
        addrs["STRATEGY"],
        addrs["PROTOCOL_TIMELOCK"],
        addrs["GATEWAY"]
    ))

    targets.append(addrs["GATEWAY"])
    values.append(0)
    payloads.append(build_disable_module_payload(
        addrs["PREV_MODULE_FOR_OLD_FACTORY"],
        addrs["OLD_FACTORY"],
        addrs["PROTOCOL_TIMELOCK"],
        addrs["GATEWAY"]
    ))

    targets.append(addrs["GATEWAY"])
    values.append(0)
    payloads.append(build_enable_module_payload(
        addrs["FACTORY"],
        addrs["PROTOCOL_TIMELOCK"],
        addrs["GATEWAY"]
    ))

    targets.append(addrs["GATEWAY"])
    values.append(0)
    payloads.append(build_enable_module_payload(
        addrs["MODULE"],
        addrs["PROTOCOL_TIMELOCK"],
        addrs["GATEWAY"]
    ))

    toggle_approve_mint_data = encode_function_call(
        "toggle_approve_mint(address)",
        addrs["STRATEGY"]
    )
    targets.append(addrs["GATEWAY"])
    values.append(0)
    payloads.append(build_locker_execute_payload(
        addrs["LOCKER"],
        addrs["MINTER"],
        toggle_approve_mint_data,
        addrs["PROTOCOL_TIMELOCK"],
        addrs["GATEWAY"]
    ))

    toggle_approve_mint_old_data = encode_function_call(
        "toggle_approve_mint(address)",
        addrs["OLD_STRATEGY"]
    )
    targets.append(addrs["GATEWAY"])
    values.append(0)
    payloads.append(build_locker_execute_payload(
        addrs["LOCKER"],
        addrs["MINTER"],
        toggle_approve_mint_old_data,
        addrs["PROTOCOL_TIMELOCK"],
        addrs["GATEWAY"]
    ))

    targets.append(addrs["PROTOCOL_CONTROLLER"])
    values.append(0)
    payloads.append(encode_function_call(
        "setPermissionSetter(address,bool)",
        addrs["DAO_GOVERNANCE"],
        True
    ))

    return targets, values, payloads


def generate_schedule_calldata(targets, values, payloads):
    selector = keccak(text="scheduleBatch(address[],uint256[],bytes[],bytes32,bytes32,uint256)")[:4]

    encoded_params = encode(
        ['address[]', 'uint256[]', 'bytes[]', 'bytes32', 'bytes32', 'uint256'],
        [targets, values, payloads, PREDECESSOR, SALT, MIN_DELAY]
    )

    return '0x' + (selector + encoded_params).hex()


def generate_execute_calldata(targets, values, payloads):
    selector = keccak(text="executeBatch(address[],uint256[],bytes[],bytes32,bytes32)")[:4]

    encoded_params = encode(
        ['address[]', 'uint256[]', 'bytes[]', 'bytes32', 'bytes32'],
        [targets, values, payloads, PREDECESSOR, SALT]
    )

    return '0x' + (selector + encoded_params).hex()


def calculate_operation_id(targets, values, payloads):
    encoded = encode(
        ['address[]', 'uint256[]', 'bytes[]', 'bytes32', 'bytes32'],
        [targets, values, payloads, PREDECESSOR, SALT]
    )
    return '0x' + keccak(encoded).hex()


def main():
    auto_fill_prev_modules()
    targets, values, payloads = build_transaction_arrays()
    operation_id = calculate_operation_id(targets, values, payloads)
    
    schedule_calldata = generate_schedule_calldata(targets, values, payloads)
    execute_calldata = generate_execute_calldata(targets, values, payloads)

    output = {
        "timelock": to_checksum_address(DEPLOYED_ADDRESSES["PROTOCOL_TIMELOCK"]),
        "operation_id": operation_id,
        "salt": "0x" + SALT.hex(),
        "schedule": {
            "to": to_checksum_address(DEPLOYED_ADDRESSES["PROTOCOL_TIMELOCK"]),
            "value": "0",
            "data": schedule_calldata
        },
        "execute": {
            "to": to_checksum_address(DEPLOYED_ADDRESSES["PROTOCOL_TIMELOCK"]),
            "value": "0",
            "data": execute_calldata
        }
    }

    with open("timelock_transactions.json", "w") as f:
        json.dump(output, f, indent=2)


if __name__ == "__main__":
    main()
