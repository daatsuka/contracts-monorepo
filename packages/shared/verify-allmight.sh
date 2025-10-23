#!/bin/bash

# Source environment variables
source .env

# Export placeholders for missing keys
export LINEA_KEY="${LINEA_KEY:-placeholder}"
export SONIC_KEY="${SONIC_KEY:-placeholder}"

# Contract details
CONTRACT_ADDRESS="0xDBd24b092f686b12650EC1450e3A7138F714506c"
CONSTRUCTOR_ARGS="0x000000000000000000000000b0552b6860ce5c0202976db056b5e3cc4f9cc765"
COMPILER_VERSION="0.8.28"
OPTIMIZER_RUNS="200"

echo "========================================="
echo "Verifying AllMight contract on multiple chains"
echo "Contract: $CONTRACT_ADDRESS"
echo "========================================="

# Arbitrum
echo -e "\n[1/4] Verifying on Arbitrum..."
ETHERSCAN_API_KEY="$ARBISCAN_KEY" forge verify-contract $CONTRACT_ADDRESS \
    --chain arbitrum \
    --compiler-version $COMPILER_VERSION \
    --num-of-optimizations $OPTIMIZER_RUNS \
    --constructor-args $CONSTRUCTOR_ARGS \
    --verifier etherscan \
    AllMight 2>&1 | grep -E "(already verified|Submitted|GUID|Error)"

# Base  
echo -e "\n[2/4] Verifying on Base..."
ETHERSCAN_API_KEY="$BASESCAN_KEY" forge verify-contract $CONTRACT_ADDRESS \
    --chain base \
    --compiler-version $COMPILER_VERSION \
    --num-of-optimizations $OPTIMIZER_RUNS \
    --constructor-args $CONSTRUCTOR_ARGS \
    --verifier etherscan \
    AllMight 2>&1 | grep -E "(already verified|Submitted|GUID|Error)"

# Optimism
echo -e "\n[3/4] Verifying on Optimism..."
ETHERSCAN_API_KEY="$OPTIMISTICSCAN_KEY" forge verify-contract $CONTRACT_ADDRESS \
    --chain optimism \
    --compiler-version $COMPILER_VERSION \
    --num-of-optimizations $OPTIMIZER_RUNS \
    --constructor-args $CONSTRUCTOR_ARGS \
    --verifier etherscan \
    AllMight 2>&1 | grep -E "(already verified|Submitted|GUID|Error)"

# Sonic - Try with blockscout or sourcify as fallback
echo -e "\n[4/4] Verifying on Sonic..."
forge verify-contract $CONTRACT_ADDRESS \
    --chain sonic \
    --compiler-version $COMPILER_VERSION \
    --num-of-optimizations $OPTIMIZER_RUNS \
    --constructor-args $CONSTRUCTOR_ARGS \
    AllMight 2>&1 | grep -E "(already verified|Submitted|GUID|Error|Verification)"

echo -e "\n========================================="
echo "Verification process completed!"
echo "========================================="