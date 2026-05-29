#!/bin/bash
EVENT=$(cat)
CMD=$(echo "$EVENT" | jq -r '.tool_input.command // ""')

DESTRUCTIVE_GIT_PATTERNS=(
    "git push --force"
    "git push -f"
    "git reset --hard"
    "git clean -fd"
    "git clean -fxd"
    "git rebase --abort"
)

for PATTERN in "${DESTRUCTIVE_GIT_PATTERNS[@]}"; do
    if echo "$CMD" | grep -qF "$PATTERN"; then
        echo "[BLOCK] Comando git destructivo bloqueado: $PATTERN"
        exit 2
    fi
done

if echo "$CMD" | grep -qE "rm\s+-rf\s+[^/~]"; then
    echo "[BLOCK] rm -rf relativo bloqueado."
    exit 2
fi

if echo "$CMD" | grep -qiE "(cat|echo|print).*(\.env|private_key|secret|mnemonic)"; then
    echo "[BLOCK] Posible exposición de secrets detectada."
    exit 2
fi

echo "[OK] Comando validado."
exit 0