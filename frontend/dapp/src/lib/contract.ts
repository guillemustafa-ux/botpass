import { ethers } from "ethers";

export interface NetworkConfig {
  name: string;
  explorer: string;
  contract: string;
  hexId: string;
}

export const NETWORKS: Record<number, NetworkConfig> = {
  11155111: {
    name: "Sepolia",
    explorer: "https://sepolia.etherscan.io",
    contract: "0x39D0AE0B7eeEEf371D209453F0c81D75bCA02dEc",
    hexId: "0xaa36a7",
  },
  84532: {
    name: "Base Sepolia",
    explorer: "https://sepolia.basescan.org",
    contract: "0x39D0AE0B7eeEEf371D209453F0c81D75bCA02dEc",
    hexId: "0x14a34",
  },
};

export const ABI = [
  "function price() view returns (uint256)",
  "function subscribe() payable returns (uint256)",
  "function renew(uint256 tokenId) payable",
  "function isActive(uint256 tokenId) view returns (bool)",
  "function timeLeft(uint256 tokenId) view returns (uint256)",
  "function balanceOf(address owner) view returns (uint256)",
  "event PassMinted(address indexed to, uint256 indexed tokenId, uint256 expiry)",
];

export function getContract(
  address: string,
  signerOrProvider: ethers.Signer | ethers.Provider
) {
  return new ethers.Contract(address, ABI, signerOrProvider);
}

export function fmtDuration(secs: bigint): string {
  const n = Number(secs);
  if (n <= 0) return "vencido";
  const d = Math.floor(n / 86400);
  const h = Math.floor((n % 86400) / 3600);
  const m = Math.floor((n % 3600) / 60);
  return (
    [d && `${d}d`, h && `${h}h`, m && `${m}m`].filter(Boolean).join(" ") || "<1m"
  );
}
