// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {BotPassNFT} from "../src/BotPassNFT.sol";

/// @dev Handler con actores fijos: mintea y renueva pases entre ellos con
///      inputs acotados, para que el fuzzer explore secuencias realistas.
contract BotPassNFTHandler is Test {
    BotPassNFT public nft;
    address[] internal actors;

    constructor(BotPassNFT _nft) {
        nft = _nft;
        for (uint256 i = 0; i < 5; i++) {
            actors.push(makeAddr(string(abi.encodePacked("nftActor", i))));
        }
    }

    function actorsLength() external view returns (uint256) {
        return actors.length;
    }

    function actorAt(uint256 i) external view returns (address) {
        return actors[i];
    }

    function subscribe(uint256 actorSeed, uint256 paySeed) external {
        address user = actors[actorSeed % actors.length];
        uint256 price = nft.price();
        uint256 pay = bound(paySeed, price, price * 5);

        vm.deal(user, pay);
        vm.prank(user);
        nft.subscribe{value: pay}();
    }

    /// @dev renew() acepta cualquier tokenId existente y cualquiera puede pagarlo
    ///      (es un "regalo" válido por diseño); acotamos el tokenId al rango minteado.
    function renew(uint256 actorSeed, uint256 tokenIdSeed, uint256 paySeed) external {
        uint256 nextId = nft.nextId();
        if (nextId <= 1) return; // todavia no minteo nadie
        uint256 tokenId = bound(tokenIdSeed, 1, nextId - 1);

        address payer = actors[actorSeed % actors.length];
        uint256 price = nft.price();
        uint256 pay = bound(paySeed, price, price * 5);

        vm.deal(payer, pay);
        vm.prank(payer);
        nft.renew{value: pay}(tokenId);
    }
}

/// @title Invariant test — BotPassNFT: el contador de mints y el ERC-721 nunca se desalinean
/// @notice El NFT confía en `nextId` para asignar tokenIds únicos y en la contabilidad
///         interna de OpenZeppelin (`balanceOf`/`ownerOf`) para la propiedad. Este
///         invariante corre secuencias aleatorias de subscribe/renew y verifica, tras
///         cada una, dos propiedades que DEBEN sostenerse siempre:
///
///         1. `sum(balanceOf(actor))` == `nextId - 1` (todo lo minteado está en manos
///            de alguno de los actores; no aparecen ni desaparecen NFTs de la nada).
///         2. Todo tokenId ya minteado (`1..nextId-1`) tiene un dueño válido
///            (`ownerOf` no revierte) — ningún mint queda "roto" o huérfano.
contract BotPassNFTInvariantTest is StdInvariant, Test {
    BotPassNFT internal nft;
    BotPassNFTHandler internal handler;

    function setUp() public {
        nft = new BotPassNFT(1 ether, 30 days, "ipfs://test/");
        handler = new BotPassNFTHandler(nft);

        targetContract(address(handler));
    }

    function invariant_TotalSupplyMatchesMintCounter() public view {
        uint256 total = 0;
        uint256 n = handler.actorsLength();
        for (uint256 i = 0; i < n; i++) {
            total += nft.balanceOf(handler.actorAt(i));
        }
        assertEq(total, nft.nextId() - 1, "supply de NFTs no coincide con el contador de mints");
    }

    function invariant_AllMintedTokensHaveAnOwner() public view {
        uint256 nextId = nft.nextId();
        for (uint256 tokenId = 1; tokenId < nextId; tokenId++) {
            address owner = nft.ownerOf(tokenId); // revierte si el token no existe/esta corrupto
            assertTrue(owner != address(0), "token minteado sin owner valido");
        }
    }
}
