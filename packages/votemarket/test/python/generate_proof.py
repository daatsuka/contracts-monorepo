import sys, rlp, os, json

from web3 import Web3
from eth_abi import encode
from hexbytes import HexBytes
from dotenv import load_dotenv

load_dotenv()

args = sys.argv[1:]

# Alchemy
RPC_URL = (
    "https://eth-mainnet.g.alchemy.com/v2/" + os.getenv("ALCHEMY_KEY")
    if args[0] == "mainnet"
    else "http://localhost:8545"
)

web3 = Web3(Web3.HTTPProvider(RPC_URL))

BLOCK_HEADER = (
    "parentHash",
    "sha3Uncles",
    "miner",
    "stateRoot",
    "transactionsRoot",
    "receiptsRoot",
    "logsBloom",
    "difficulty",
    "number",
    "gasLimit",
    "gasUsed",
    "timestamp",
    "extraData",
    "mixHash",
    "nonce",
    "baseFeePerGas",
    "withdrawalsRoot",
    "blobGasUsed",
    "excessBlobGas",
    "parentBeaconBlockRoot",
    "requestsHash",
)


def generate_proofs(account, proof, block_number):
    block = web3.eth.get_block(int(block_number))

    # Encode RLP block
    rlp_block = encode_rlp_block(block)

    # Encode RLP proofs
    account_proof, rlp_proof = encode_rlp_proofs(
        web3.eth.get_proof(account, proof, block_identifier=int(block_number))
    )

    data = encode(
        ["bytes32", "bytes", "bytes", "bytes"],
        [block["hash"], rlp_block, account_proof, rlp_proof],
    ).hex()

    print("0x" + data)


def encode_rlp_block(block):
    block_header = [
        (
            HexBytes("0x")
            if isinstance((block[k]), int) and block[k] == 0
            else HexBytes(block[k])
        )
        for k in BLOCK_HEADER
        if k in block
    ]
    return rlp.encode(block_header)


def encode_rlp_proofs(proofs):
    account_proof = list(map(rlp.decode, map(HexBytes, proofs["accountProof"])))
    storage_proofs = [
        list(map(rlp.decode, map(HexBytes, proof["proof"])))
        for proof in proofs["storageProof"]
    ]
    return rlp.encode(account_proof), rlp.encode(storage_proofs)


def generate_block_data_json(account, block_number):
    """
    Generate block_header_rlp and gc_proof (account proof) as JSON.

    Usage: python generate_proof.py mainnet --json <account> <block_number>

    Output: JSON with block_header_rlp and gc_proof fields
    """
    block = web3.eth.get_block(int(block_number))

    # Encode RLP block header
    rlp_block = encode_rlp_block(block)

    # Get account proof (no storage keys needed for gc_proof)
    proofs = web3.eth.get_proof(account, [], block_identifier=int(block_number))
    account_proof, _ = encode_rlp_proofs(proofs)

    result = {
        "block_number": int(block_number),
        "block_hash": block["hash"].hex(),
        "block_header_rlp": "0x" + rlp_block.hex(),
        "gc_proof": "0x" + account_proof.hex(),
    }

    print(json.dumps(result, indent=2))


def update_mpt_proof_json(account, block_number, mpt_proof_path):
    """
    Update an existing mpt_proof.json file with block_header_rlp and gc_proof.

    Usage: python generate_proof.py mainnet --update-mpt <account> <block_number> <mpt_proof.json>
    """
    block = web3.eth.get_block(int(block_number))

    # Encode RLP block header
    rlp_block = encode_rlp_block(block)

    # Get account proof (no storage keys needed for gc_proof)
    proofs = web3.eth.get_proof(account, [], block_identifier=int(block_number))
    account_proof, _ = encode_rlp_proofs(proofs)

    # Read existing file
    with open(mpt_proof_path, 'r') as f:
        data = json.load(f)

    # Add new fields
    data["block_header_rlp"] = "0x" + rlp_block.hex()
    data["gc_proof"] = "0x" + account_proof.hex()

    # Write back
    with open(mpt_proof_path, 'w') as f:
        json.dump(data, f, indent=2)

    print(f"Updated {mpt_proof_path} with block_header_rlp and gc_proof")


def main():
    # Check for --json flag: python generate_proof.py mainnet --json <account> <block_number>
    if len(args) >= 2 and args[1] == "--json":
        account = args[2]
        block_number = args[3]
        return generate_block_data_json(account, block_number)

    # Check for --update-mpt flag: python generate_proof.py mainnet --update-mpt <account> <block_number> <mpt_proof.json>
    if len(args) >= 2 and args[1] == "--update-mpt":
        account = args[2]
        block_number = args[3]
        mpt_proof_path = args[4]
        return update_mpt_proof_json(account, block_number, mpt_proof_path)

    # Default behavior: python generate_proof.py mainnet <account> <block_number> [keys...]
    account = args[1]
    block_number = args[2]
    # All the remaining args are the keys. Can be any number of keys. As list.
    keys = [int(x) for x in args[3:]]

    return generate_proofs(account, keys, block_number)


__name__ == "__main__" and main()