# FabricVM — Reglas de Desarrollo de la Hackatón

## Qué es FabricVM

FabricVM es un motor de ejecución paralela de lotes (batches) sobre Monad. Explota el modelo de concurrencia de Monad usando mappings anidados indexados por `channelId` para garantizar accesos de estado disjunto: cada canal opera en su propio shard de storage sin colisionar con otros hilos en el mismo bloque.

El sistema tiene dos capas:
- **Capa Solidity** (`src/core/`): 5 contratos que gestionan permisos, estado, auditoría de gas y ejecución atómica.
- **Capa Backend** (`backend/`): Agente Node.js que monitorea canales, consulta un LLM local (Ollama) y dispara batches on-chain.

---

## Stack Tecnológico

| Capa | Herramienta |
|------|-------------|
| Smart Contracts | Solidity 0.8.24, Foundry (forge/cast/anvil) |
| Testing | Forge Test + Fuzz (256 runs por default) |
| Backend | Node.js ESM, ethers.js v6, node-fetch |
| IA local | Ollama + deepseek-coder:7b |
| Red local | Anvil (chain 31337) |

---

## Los 5 Contratos

### 1. `FabricCore.sol`
Registro de particiones de balance. Cada `Partition` ocupa exactamente 1 slot (uint128 + uint64 + uint64 = 256 bits). Acceso siempre a través de `mapping(channelId => mapping(account => Partition))`.

Funciones públicas: `deposit`, `withdraw`, `getPartition`.

### 2. `PulseState.sol`
Registro de estado por canal: volumen acumulado, conteo de batches y timestamp. El executor se fija como `immutable` en el constructor — no existe función `link()` ni vector de front-running. Solo el executor puede llamar `record()`.

Funciones públicas: `record` (solo executor), `get` (view), `executor` (immutable getter).

### 3. `GasAuditor.sol`
Auditor de presupuesto de gas por batch. Verifica `gasleft() >= opCount * maxGasPerOp` antes de aprobar ejecución. El owner puede ajustar `maxGasPerOp`. Usa `unchecked` en la multiplicación + división post-check para detectar overflow sin panic.

Funciones públicas: `auditBatch` (view), `setMaxGasPerOp` (onlyOwner), `maxGasPerOp` (view).

### 4. `AegisNet.sol`
Registro de permisos por canal. `mapping(address => mapping(uint256 => bool))`. El owner autoriza/revoca cuentas por canal. `isAuthorized()` es un SLOAD puro — único acceso en el hot path.

Funciones públicas: `authorize` (onlyOwner), `revoke` (onlyOwner), `isAuthorized` (view).

### 5. `FabricExecutor.sol`
Orquestador principal. Protegido con `ReentrancyGuard`. Guard order en `executeBatch`: input validation → AegisNet auth (1 SLOAD) → GasAuditor → storage loop → PulseState.record → emit BatchPush.

Funciones públicas: `executeBatch` (nonReentrant).

---

## Comandos

### Testing
```bash
# Todos los tests
forge test

# Un contrato específico con gas report
forge test --match-contract FabricExecutorTest --gas-report

# Con trazas completas
forge test -vvv
```

### Build
```bash
forge build
forge build --sizes   # ver tamaño de cada contrato
```

### Deploy local (Anvil)
```bash
# 1. Levantar nodo local
anvil

# 2. Deployar todos los contratos
forge script script/Deploy.s.sol --rpc-url http://127.0.0.1:8545 --broadcast \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80

# 3. Autorizar deployer en AegisNet (canal 1)
cast send <AEGIS_NET_ADDRESS> "authorize(address,uint256)" \
  0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266 1 \
  --rpc-url http://127.0.0.1:8545 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
```

### Backend
```bash
cd backend
pnpm install
pnpm start
```

---

## Regla Operativa de AegisNet

**Antes de llamar `executeBatch`, el `msg.sender` DEBE estar autorizado para el `channelId` específico.**

El script `Deploy.s.sol` NO autoriza cuentas automáticamente. Después de cada deploy limpio, ejecutar:
```bash
cast send $AEGIS_NET_ADDRESS "authorize(address,uint256)" $SENDER $CHANNEL_ID \
  --rpc-url $RPC_URL --private-key $PRIVATE_KEY
```

Sin esta autorización, `executeBatch` revierte con `NotAuthorized()` y el backend loguea el error.

---

## Arquitectura Monad & Concurrencia

1. **Evitar almacenamiento global plano:** Usar mappings anidados indexados por `channelId` para garantizar accesos de estado disjunto.
2. **Empaquetado de Storage estricto:** Agrupar tipos de datos (uint128, uint64) de forma contigua para reducir mloads/sstores.
3. **Immutables sobre storage donde sea posible:** Ver PulseState.executor — lectura desde bytecode, no SLOAD.
4. **Guard order en funciones críticas:** Validaciones baratas primero, SLOADs después, escrituras al final.
