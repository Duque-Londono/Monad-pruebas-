import dotenv from 'dotenv';
import { ethers } from 'ethers';
import { analyzeGasMetrics } from './src/agent.js';
import { processOnChainBatch } from './src/executor.js';

dotenv.config();

const provider = new ethers.JsonRpcProvider(process.env.MONAD_RPC_URL);

// ABIs que coinciden exactamente con los contratos desplegados
const AUDITOR_ABI = [
    "function maxGasPerOp() external view returns (uint256)",
    "function auditBatch(uint256 channelId, uint256 opCount) external view returns (bool)"
];
const PULSE_ABI = [
    "function get(uint256 channelId) external view returns (uint128 totalVolume, uint64 batchCount, uint64 lastBatchTime)"
];

const auditor = new ethers.Contract(process.env.GAS_AUDITOR_ADDRESS, AUDITOR_ABI, provider);
const pulse   = new ethers.Contract(process.env.PULSE_STATE_ADDRESS, PULSE_ABI, provider);

const CHANNELS_TO_MONITOR = [1, 2, 3];

async function monitorPipeline() {
    console.log("\n🔍 [Monitoreo] Escaneando canales en PulseState...");
    try {
        const maxGas = Number(await auditor.maxGasPerOp());

        for (const channelId of CHANNELS_TO_MONITOR) {
            const [totalVolume, batchCount, lastBatchTime] = await pulse.get(channelId);
            const pendingCount = Number(batchCount);

            console.log(`📊 Canal [${channelId}] -> Volumen: ${totalVolume} | Batches: ${pendingCount} | UltimoTs: ${lastBatchTime}`);

            if (pendingCount > 0) {
                const wouldPass = await auditor.auditBatch(channelId, pendingCount);
                console.log(`   Audit: ${wouldPass} | MaxGas: ${maxGas}`);

                const decision = await analyzeGasMetrics(maxGas, pendingCount);
                console.log(`   IA [Ejecutar=${decision.shouldExecute}]: ${decision.reason}`);

                if (decision.shouldExecute && wouldPass) {
                    const mockAccounts  = Array(pendingCount).fill("0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266");
                    const mockAmounts   = Array(pendingCount).fill(1000n);
                    const mockPayloads  = Array(pendingCount).fill(ethers.id("tx-payload-mock-" + Date.now()));

                    await processOnChainBatch(channelId, mockAccounts, mockAmounts, mockPayloads);
                } else if (!wouldPass) {
                    console.log(`   Bloqueado por GasAuditor.`);
                }
            }
        }
    } catch (error) {
        console.error("⚠️ Error en el ciclo de monitoreo:", error.message);
        console.error(error.stack);
    }
}

async function main() {
    console.log("==========================================================");
    console.log("    FABRIC VM SYNC ENGINE & AI AGENT - ACTIVADO");
    console.log("==========================================================");
    console.log(`RPC:    ${process.env.MONAD_RPC_URL}`);
    console.log(`Modelo: ${process.env.OLLAMA_MODEL}`);
    console.log("----------------------------------------------------------");
    setInterval(monitorPipeline, 4000);
}

main().catch(err => console.error("Error fatal:", err));