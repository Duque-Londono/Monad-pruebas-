import { ethers } from 'ethers';
import dotenv from 'dotenv';

dotenv.config();

const provider = new ethers.JsonRpcProvider(process.env.MONAD_RPC_URL);
const wallet = new ethers.Wallet(process.env.PRIVATE_KEY, provider);

// ABI Exacto basado en las firmas reales de tus contratos
const EXECUTOR_ABI = [
    "function executeBatch(uint256 channelId, address[] calldata accounts, uint128[] calldata amounts, bytes32[] calldata payloadHashes) external"
];

const executorContract = new ethers.Contract(process.env.FABRIC_EXECUTOR_ADDRESS, EXECUTOR_ABI, wallet);

/**
 * Envía un lote de transacciones estructurado al canal paralelo correspondiente
 */
export async function processOnChainBatch(channelId, accounts, amounts, payloadHashes) {
    try {
        console.log(`🚀 Enviando batch al FabricExecutor en el Canal [${channelId}]...`);
        console.log(`📦 Transacciones en este lote: ${payloadHashes.length}`);
        
        // Llamada con la firma real del contrato
        const tx = await executorContract.executeBatch(channelId, accounts, amounts, payloadHashes);
        console.log(`⏳ Transacción enviada. Hash: ${tx.hash}`);
        
        const receipt = await tx.wait();
        console.log(`✅ Canal [${channelId}] procesado con éxito en el bloque: ${receipt.blockNumber}`);
    } catch (error) {
        console.error(`❌ Error crítico al ejecutar el lote del Canal [${channelId}]:`, error.message);
    }
}