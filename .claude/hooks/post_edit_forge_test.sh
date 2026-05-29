#!/bin/bash
EVENT=$(cat)
AFFECTED=$(echo "$EVENT" | jq -r '.tool_input.path // ""')

if echo "$AFFECTED" | grep -q "\.sol$"; then
    echo "[Hook] Detectado cambio en: $AFFECTED. Validando con Foundry..."
    CONTRACT=$(basename "$AFFECTED" .sol)
    OUTPUT=$(forge test --match-contract "${CONTRACT}T" --gas-report 2>&1)
    EXIT_CODE=$?
    
    if [ $EXIT_CODE -ne 0 ]; then
        echo "FOUNDRY_ERROR_LOG:"
        echo "$OUTPUT"
        exit 2
    else
        echo "[Hook Success] Tests de $CONTRACT pasaron."
        exit 0
    fi
fi