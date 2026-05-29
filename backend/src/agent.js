import dotenv from "dotenv";
import fetch from "node-fetch";

dotenv.config();

export async function analyzeGasMetrics(currentGasUsed, pendingTxCount) {
    const prompt = `Analiza el estado de FabricVM en Monad:\n- Gas consumido en el slot actual: ${currentGasUsed} unidades.\n- Transacciones esperando en PulseState: ${pendingTxCount}.\n\nTu objetivo es maximizar la ejecucion paralela sin saturar el GasAuditor (limite 50,000).\nResponde ESTRICTAMENTE en formato JSON plano con esta estructura:\n{"shouldExecute": boolean, "reason": "breve explicacion en espanol"}\nNo agregues texto markdown, saludos ni explicaciones fuera del JSON.`;

    try {
        const response = await fetch(`${process.env.OLLAMA_API_URL}/api/generate`, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
                model: process.env.OLLAMA_MODEL,
                prompt: prompt,
                stream: false,
                format: "json"
            })
        });

        if (!response.ok) {
            throw new Error(`Ollama HTTP ${response.status}: ${response.statusText}`);
        }

        const data = await response.json();

        if (!data.response) {
            throw new Error("Ollama devolvio respuesta vacia");
        }

        const parsed = JSON.parse(data.response.trim());

        if (typeof parsed.shouldExecute !== "boolean") {
            throw new Error(`Campo shouldExecute invalido: ${JSON.stringify(parsed)}`);
        }

        return parsed;
    } catch (error) {
        console.error("Ollama fallback activado:", error.message);
        const shouldExecute = currentGasUsed > 40000 || pendingTxCount >= 5;
        return {
            shouldExecute,
            reason: `Fallback de seguridad: Ollama no disponible. Logica: gas=${currentGasUsed} > 40000 o pending=${pendingTxCount} >= 5.`
        };
    }
}
