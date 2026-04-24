import { createConfig, http } from "wagmi";
import { hardhat, sepolia, mainnet } from "wagmi/chains";
import { metaMask, walletConnect, injected } from "wagmi/connectors";

const WC_PROJECT_ID = import.meta.env.VITE_WC_PROJECT_ID as string;

export const config = createConfig({
  chains: [hardhat, sepolia, mainnet],
  connectors: [
    injected(),
    metaMask(),
    walletConnect({ projectId: WC_PROJECT_ID || "placeholder" }),
  ],
  transports: {
    [hardhat.id]: http("http://localhost:8545"),
    [sepolia.id]: http(import.meta.env.VITE_SEPOLIA_RPC || "https://rpc.sepolia.org"),
    [mainnet.id]: http(import.meta.env.VITE_MAINNET_RPC || "https://eth.llamarpc.com"),
  },
});
