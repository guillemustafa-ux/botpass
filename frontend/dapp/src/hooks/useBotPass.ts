import { useState, useEffect, useCallback } from "react";
import { ethers } from "ethers";
import { NETWORKS, getContract } from "../lib/contract";

export type TxStatus = "idle" | "pending" | "confirmed" | "error";

export interface BotPassState {
  price: bigint | null;
  myTokenId: bigint | null;
  isActive: boolean;
  timeLeftSecs: bigint;
  txStatus: TxStatus;
  txHash: string | null;
  txError: string | null;
  isLoading: boolean;
  doSubscribe: () => Promise<void>;
  doRenew: () => Promise<void>;
  resetTx: () => void;
}

export function useBotPass(
  signer: ethers.JsonRpcSigner | null,
  account: string | null,
  chainId: number | null
): BotPassState {
  const [price, setPrice] = useState<bigint | null>(null);
  const [myTokenId, setMyTokenId] = useState<bigint | null>(null);
  const [isActive, setIsActive] = useState(false);
  const [timeLeftSecs, setTimeLeftSecs] = useState<bigint>(0n);
  const [txStatus, setTxStatus] = useState<TxStatus>("idle");
  const [txHash, setTxHash] = useState<string | null>(null);
  const [txError, setTxError] = useState<string | null>(null);
  const [isLoading, setIsLoading] = useState(false);

  const refresh = useCallback(async () => {
    if (!signer || !account || !chainId) return;
    const net = NETWORKS[chainId];
    if (!net) return;
    try {
      setIsLoading(true);
      const c = getContract(net.contract, signer);
      const p: bigint = await c.price();
      setPrice(p);

      // BotPassNFT doesn't implement ERC721Enumerable, so we recover the
      // tokenId by querying indexed PassMinted events for this address.
      const filter = c.filters.PassMinted(account);
      const events = await c.queryFilter(filter, 0, "latest");
      if (events.length > 0) {
        const last = events[events.length - 1] as ethers.EventLog;
        const tokenId = last.args[1] as bigint;
        setMyTokenId(tokenId);
        const active: boolean = await c.isActive(tokenId);
        const left: bigint = await c.timeLeft(tokenId);
        setIsActive(active);
        setTimeLeftSecs(left);
      } else {
        setMyTokenId(null);
        setIsActive(false);
        setTimeLeftSecs(0n);
      }
    } catch {
      // read errors are non-fatal in the UI
    } finally {
      setIsLoading(false);
    }
  }, [signer, account, chainId]);

  useEffect(() => {
    refresh();
  }, [refresh]);

  const sendTx = useCallback(
    async (fn: () => Promise<ethers.TransactionResponse>) => {
      try {
        setTxStatus("pending");
        setTxError(null);
        setTxHash(null);
        const tx = await fn();
        setTxHash(tx.hash);
        await tx.wait();
        setTxStatus("confirmed");
        await refresh();
      } catch (e: unknown) {
        setTxStatus("error");
        const err = e as { shortMessage?: string; message?: string };
        setTxError(err.shortMessage ?? err.message ?? "Error en la transacción");
      }
    },
    [refresh]
  );

  const doSubscribe = useCallback(async () => {
    if (!signer || !chainId || price === null) return;
    const net = NETWORKS[chainId];
    if (!net) return;
    const c = getContract(net.contract, signer);
    await sendTx(
      () => c.subscribe({ value: price }) as Promise<ethers.TransactionResponse>
    );
  }, [signer, chainId, price, sendTx]);

  const doRenew = useCallback(async () => {
    if (!signer || !chainId || price === null || myTokenId === null) return;
    const net = NETWORKS[chainId];
    if (!net) return;
    const c = getContract(net.contract, signer);
    await sendTx(
      () =>
        c.renew(myTokenId, { value: price }) as Promise<ethers.TransactionResponse>
    );
  }, [signer, chainId, price, myTokenId, sendTx]);

  const resetTx = useCallback(() => {
    setTxStatus("idle");
    setTxHash(null);
    setTxError(null);
  }, []);

  return {
    price,
    myTokenId,
    isActive,
    timeLeftSecs,
    txStatus,
    txHash,
    txError,
    isLoading,
    doSubscribe,
    doRenew,
    resetTx,
  };
}
