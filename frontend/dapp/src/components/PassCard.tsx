import type { ReactNode } from "react";
import { ethers } from "ethers";
import { fmtDuration } from "../lib/contract";
import type { BotPassState } from "../hooks/useBotPass";
import { TxStatus } from "./TxStatus";

interface Props {
  account: string | null;
  chainId: number | null;
  pass: BotPassState;
}

export function PassCard({ account, chainId, pass }: Props) {
  const {
    price,
    myTokenId,
    isActive,
    timeLeftSecs,
    isLoading,
    txStatus,
    txHash,
    txError,
    doSubscribe,
    doRenew,
    resetTx,
  } = pass;

  const isTxBusy = txStatus === "pending";
  const hasPass = myTokenId !== null;

  const isUnsupportedNetwork = account !== null && chainId !== null && price === null && !isLoading;

  let lockIcon = "🔐";
  let statusText = "Conectá tu wallet para empezar";
  let statusColor = "text-slate-400";

  if (account) {
    if (isLoading) {
      statusText = "Cargando estado…";
      statusColor = "text-slate-400";
      lockIcon = "🔒";
    } else if (isUnsupportedNetwork) {
      statusText = "Red no soportada";
      statusColor = "text-yellow-400";
      lockIcon = "⚠️";
    } else if (isActive) {
      lockIcon = "🔓";
      statusText = "Acceso ACTIVO";
      statusColor = "text-green-400";
    } else {
      lockIcon = "🔒";
      statusText = hasPass ? "Pase EXPIRADO" : "Sin pase activo";
      statusColor = hasPass ? "text-orange-400" : "text-red-400";
    }
  }

  const actionLabel = hasPass
    ? isActive
      ? "Renovar pase"
      : "Reactivar pase"
    : "Obtener BotPass";

  const onAction = hasPass ? doRenew : doSubscribe;
  const showAction = !!account && !isUnsupportedNetwork;

  return (
    <div className="w-full max-w-md bg-slate-900 border border-slate-800 rounded-2xl p-7 shadow-2xl">
      {/* Lock */}
      <div
        className={`text-6xl text-center mb-2 transition-transform duration-300 select-none ${
          isActive ? "scale-110" : "scale-100"
        }`}
      >
        {lockIcon}
      </div>

      {/* Status */}
      <p className={`text-center font-semibold mb-6 ${statusColor}`}>
        {statusText}
      </p>

      {/* Info table */}
      <div className="border border-slate-800 rounded-xl overflow-hidden mb-5 text-sm">
        <InfoRow label="Precio">
          {price !== null ? `${ethers.formatEther(price)} ETH` : "—"}
        </InfoRow>
        <InfoRow label="Tu pase (tokenId)">
          {myTokenId !== null ? `#${myTokenId.toString()}` : "—"}
        </InfoRow>
        <InfoRow label="Tiempo restante" last>
          {myTokenId !== null ? fmtDuration(timeLeftSecs) : "—"}
        </InfoRow>
      </div>

      {/* Action button */}
      {showAction && (
        <button
          onClick={onAction}
          disabled={isTxBusy || isLoading || price === null}
          className="w-full py-3 rounded-xl bg-blue-600 hover:bg-blue-500 active:bg-blue-700 disabled:opacity-40 disabled:cursor-not-allowed text-white font-semibold text-base transition-colors cursor-pointer"
        >
          {isTxBusy ? "Procesando…" : actionLabel}
        </button>
      )}

      {/* Tx feedback */}
      <TxStatus
        status={txStatus}
        txHash={txHash}
        txError={txError}
        chainId={chainId}
        onDismiss={resetTx}
      />
    </div>
  );
}

function InfoRow({
  label,
  children,
  last,
}: {
  label: string;
  children: ReactNode;
  last?: boolean;
}) {
  return (
    <div
      className={`flex justify-between items-center px-4 py-3 bg-slate-800/40 ${
        last ? "" : "border-b border-slate-800"
      }`}
    >
      <span className="text-slate-400">{label}</span>
      <code className="text-slate-100 font-mono text-xs">{children}</code>
    </div>
  );
}
