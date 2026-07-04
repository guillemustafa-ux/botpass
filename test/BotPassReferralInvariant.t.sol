// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {BotPassReferral} from "../src/BotPassReferral.sol";

/// @dev "Handler" que llama al contrato con inputs acotados (bound) y wallets
///      fijas, en vez de dejar que el fuzzer llame con cualquier dirección al
///      azar (que casi nunca repite address = casi nunca prueba interacciones
///      entre los mismos actores, que es donde viven los bugs interesantes).
contract BotPassReferralHandler is Test {
    BotPassReferral public pass;
    address[] internal actors;

    constructor(BotPassReferral _pass) {
        pass = _pass;
        for (uint256 i = 0; i < 5; i++) {
            actors.push(makeAddr(string(abi.encodePacked("referralActor", i))));
        }
    }

    function actorsLength() external view returns (uint256) {
        return actors.length;
    }

    function actorAt(uint256 i) external view returns (address) {
        return actors[i];
    }

    /// @dev El fuzzer llama esto con seeds aleatorios; nosotros los acotamos
    ///      (bound / módulo) a rangos y actores válidos.
    function subscribe(uint256 payerSeed, uint256 referrerSeed, uint256 paySeed) external {
        address payer = actors[payerSeed % actors.length];
        address referrer = actors[referrerSeed % actors.length];
        uint256 price = pass.price();
        uint256 pay = bound(paySeed, price, price * 10);

        vm.deal(payer, pay);
        vm.prank(payer);
        pass.subscribe{value: pay}(referrer);
    }

    function claim(uint256 actorSeed) external {
        address user = actors[actorSeed % actors.length];
        vm.prank(user);
        try pass.claim() {} catch {}
    }
}

/// @title Invariant test — BotPassReferral nunca debe poder deber más de lo que tiene
/// @notice El patrón "pull payment" (pending[] + claim()) es una fuente clásica de
///         bugs de solvencia: si en algún punto el contrato queda con MENOS ETH del
///         que la suma de saldos pendientes promete, alguien no va a poder cobrar.
///         Este invariante corre cientos de secuencias aleatorias de
///         subscribe/claim y verifica, después de CADA una, que:
///
///             address(this).balance >= sum(pending[todos los actores])
///
///         Es la propiedad de seguridad real detrás de "el pull-payment está bien
///         implementado", no solo un test feliz de un caso puntual.
contract BotPassReferralInvariantTest is StdInvariant, Test {
    BotPassReferral internal pass;
    BotPassReferralHandler internal handler;

    function setUp() public {
        pass = new BotPassReferral(1 ether, 30 days, 1000); // 10% de comisión
        handler = new BotPassReferralHandler(pass);

        targetContract(address(handler));
    }

    function invariant_SolvencyBalanceCoversAllPending() public view {
        uint256 totalPending = pass.pending(pass.owner());
        uint256 n = handler.actorsLength();
        for (uint256 i = 0; i < n; i++) {
            totalPending += pass.pending(handler.actorAt(i));
        }
        assertGe(address(pass).balance, totalPending, "contrato no puede pagar todo lo pendiente");
    }
}
